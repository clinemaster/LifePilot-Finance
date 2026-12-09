"""The wallet's rules, away from HTTP and mostly away from a database.

`wallet.kinds` and `wallet.expiry` import no Django (decision D67), which is
what lets the awkward cases be written as a table rather than driven through
a view. `wallet.quota`'s arithmetic is pure for the same reason; only its two
aggregates touch the ORM.

`lifepilot_api.fieldcrypt` is here too, because the thing it protects is the
wallet's and the rules about what is kept in the clear are rules about a
document rather than about cryptography.
"""

from __future__ import annotations

from datetime import date

import pytest

from wallet import expiry, kinds, quota

TODAY = date(2026, 11, 29)


# --- the kinds ------------------------------------------------------------


def test_every_kind_is_complete_in_both_languages():
    """The same property `test_phrases.py` holds for the CLI's words and
    `translations_test.dart` holds for the app's. A kind with one language
    is a picker that reads half in English."""
    from lifepilot.wording import ENGLISH, SWAHILI

    for kind in kinds.ALL:
        assert set(kind.labels) == {ENGLISH, SWAHILI}, kind.id
        for tongue, label in kind.labels.items():
            assert label.strip(), (kind.id, tongue)


def test_no_kiswahili_label_is_a_copy_of_the_english():
    """A copy looks translated, which is worse than missing: the next person
    who wants that word writes a second copy rather than the first."""
    from lifepilot.wording import ENGLISH, SWAHILI

    copied = [
        kind.id
        for kind in kinds.ALL
        if kind.labels[ENGLISH].strip().lower() == kind.labels[SWAHILI].strip().lower()
    ]

    assert copied == [], copied


def test_the_ids_are_unique_and_stable_looking():
    ids = [kind.id for kind in kinds.ALL]

    assert len(ids) == len(set(ids))
    for identifier in ids:
        assert identifier == identifier.lower()
        assert " " not in identifier


def test_the_directives_categories_are_all_there():
    """Every category the brief names, by the id a client switches on."""
    for wanted in (
        "nida",
        "nssf",
        "driving_licence",
        "staff_id",
        "academic_certificate",
        "professional_certificate",
        "insurance",
        "other",
    ):
        assert kinds.is_valid(wanted), wanted


def test_a_kind_is_found_however_it_is_cased():
    assert kinds.find("NIDA") is not None
    assert kinds.find("  nida  ") is not None
    assert kinds.find("telepathy") is None
    assert kinds.find(None) is None


def test_a_label_is_served_in_the_language_asked_for():
    assert kinds.label_for("driving_licence", "en") == "Driving licence"
    assert kinds.label_for("driving_licence", "sw") == "Leseni ya udereva"
    # An unknown language is English rather than nothing: a header this
    # server does not recognise is not a reason to give somebody no words.
    assert kinds.label_for("driving_licence", "fr") == "Driving licence"


def test_an_unknown_kind_reads_as_itself_rather_than_as_nothing():
    """The read path. A row filed under a kind this build has never heard of
    — an older server's — is better shown as "Fishing permit" than blank."""
    assert kinds.label_for("fishing_permit", "en") == "Fishing permit"


def test_a_missing_kind_falls_back_to_other():
    assert kinds.label_for(None, "en") == kinds.label_for(kinds.DEFAULT, "en")


def test_the_served_set_carries_both_the_value_and_the_label():
    served = kinds.served("sw")

    assert len(served) == len(kinds.ALL)
    assert served[0]["id"] == "nida"
    assert "Kitambulisho" in served[0]["label"]


# --- expiry ---------------------------------------------------------------


@pytest.mark.parametrize(
    "expires_on, expected",
    [
        (None, None),
        (date(2026, 11, 29), 0),
        (date(2026, 11, 30), 1),
        (date(2026, 12, 29), 30),
        (date(2026, 11, 28), -1),
        (date(2025, 11, 29), -365),
    ],
)
def test_days_until_counts_whole_days_and_keeps_its_sign(expires_on, expected):
    """Negative once it has passed, so a client can say "47 days ago"
    without a second field telling it which way round the number goes."""
    assert expiry.days_until(expires_on, today=TODAY) == expected


@pytest.mark.parametrize(
    "expires_on, window, expected",
    [
        # Nothing to say. Not expired, and not expiring soon.
        (None, 30, expiry.UNKNOWN),
        # A card that expires today is valid today — that is what an expiry
        # date means on a card.
        (date(2026, 11, 29), 30, expiry.EXPIRING_SOON),
        (date(2026, 11, 28), 30, expiry.EXPIRED),
        (date(2026, 12, 29), 30, expiry.EXPIRING_SOON),
        # Exactly at the edge of the window is inside it: a reminder that
        # starts a day late starts the day after the one the user chose.
        (date(2026, 12, 29), 30, expiry.EXPIRING_SOON),
        (date(2026, 12, 30), 30, expiry.VALID),
        # A long window makes a distant date imminent, which is the point
        # of letting a passport ask early.
        (date(2027, 6, 1), 365, expiry.EXPIRING_SOON),
        (date(2027, 6, 1), 30, expiry.VALID),
        # A window of zero still catches today.
        (date(2026, 11, 29), 0, expiry.EXPIRING_SOON),
        (date(2026, 11, 30), 0, expiry.VALID),
    ],
)
def test_the_state_of_a_date(expires_on, window, expected):
    assert (
        expiry.state_of(expires_on, today=TODAY, remind_days_before=window) == expected
    )


def test_every_state_is_one_of_the_four_a_client_switches_on():
    for case in (None, date(2020, 1, 1), TODAY, date(2030, 1, 1)):
        assert expiry.state_of(case, today=TODAY) in expiry.STATES


@pytest.mark.parametrize(
    "asked, expected",
    [
        (None, expiry.DEFAULT_REMIND_DAYS),
        (0, 0),
        (30, 30),
        (-5, 0),
        (99_999, expiry.MAX_REMIND_DAYS),
        ("nonsense", expiry.DEFAULT_REMIND_DAYS),
    ],
)
def test_a_window_is_clamped_to_something_that_can_mean_anything(asked, expected):
    """A window so wide that everything is permanently "expiring soon" is
    the same as no warning at all."""
    assert expiry.valid_window(asked) == expected


def test_an_expiry_filter_includes_what_has_already_expired():
    """Somebody asking "what needs renewing in the next 30 days" wants the
    licence that expired last week more than the one expiring next month."""
    assert expiry.is_expiring_within(date(2026, 10, 1), 30, today=TODAY) is True
    assert expiry.is_expiring_within(date(2026, 12, 1), 30, today=TODAY) is True
    assert expiry.is_expiring_within(date(2027, 12, 1), 30, today=TODAY) is False
    # Nothing to say is not "due in the next 30 days".
    assert expiry.is_expiring_within(None, 30, today=TODAY) is False


@pytest.mark.parametrize(
    "issued, expires, ok",
    [
        (None, None, True),
        (date(2022, 4, 11), None, True),
        (None, date(2027, 4, 10), True),
        (date(2022, 4, 11), date(2027, 4, 10), True),
        # A one-day permit is a real thing.
        (date(2026, 11, 29), date(2026, 11, 29), True),
        (date(2027, 4, 10), date(2022, 4, 11), False),
    ],
)
def test_the_two_dates_on_a_card_have_to_be_the_right_way_round(issued, expires, ok):
    assert expiry.issued_before_expiry(issued, expires) is ok


# --- the quota's arithmetic -----------------------------------------------


@pytest.mark.parametrize(
    "used, limit, expected",
    [(0, 100, 100), (40, 100, 60), (100, 100, 0), (140, 100, 0)],
)
def test_what_is_left_is_never_negative(used, limit, expected):
    """A negative remainder is not a thing a client can draw. Going over is
    visible as `used > limit` instead."""
    assert quota.remaining(used, limit) == expected


@pytest.mark.parametrize(
    "used, incoming, limit, fits",
    [
        (0, 10, 100, True),
        (90, 10, 100, True),
        (90, 11, 100, False),
        (100, 1, 100, False),
        # A zero-byte upload is refused by the store, not by the quota.
        (100, 0, 100, True),
    ],
)
def test_whether_one_more_file_fits(used, incoming, limit, fits):
    assert quota.fits(used, incoming, limit) is fits


def test_a_meter_never_goes_past_its_end():
    assert quota.portion(140, 100) == 1.0
    assert quota.portion(25, 100) == 0.25
    # A quota of zero is full, not a division by zero.
    assert quota.portion(0, 0) == 1.0


def test_the_payload_carries_the_numbers_as_well_as_the_fraction():
    """So a client that wants to say "40 MB of 100 MB" can, and one that
    only wants a bar does not have to compute anything."""
    payload = quota.payload(used=40, limit=100, document_count=3, file_count=5)

    assert payload == {
        "used_bytes": 40,
        "quota_bytes": 100,
        "remaining_bytes": 60,
        "portion_used": 0.4,
        "document_count": 3,
        "file_count": 5,
    }


# --- the document number --------------------------------------------------

#: Two keys, so rotation can be exercised. Generated per run rather than
#: committed: a key in a test file is a key somebody copies into a
#: deployment.
@pytest.fixture
def keys():
    from lifepilot_api import fieldcrypt

    return f"k2:{fieldcrypt.generate_key()},k1:{fieldcrypt.generate_key()}"


@pytest.fixture
def crypto(keys, settings_override):
    from lifepilot_api import fieldcrypt

    with settings_override(LIFEPILOT_FIELD_KEYS=keys):
        yield fieldcrypt


def test_a_number_survives_a_round_trip(crypto):
    cipher, key_id, last4 = crypto.encrypt("19920411-12345-00001-23")

    assert cipher != b""
    assert key_id == "k2"
    assert crypto.decrypt(cipher, key_id) == "19920411-12345-00001-23"


def test_the_ciphertext_does_not_contain_the_number(crypto):
    """The point of the exercise: a database dump yields nothing readable."""
    cipher, _, _ = crypto.encrypt("19920411-12345-00001-23")

    assert b"19920411" not in cipher
    assert b"12345" not in cipher


def test_two_encryptions_of_one_number_differ(crypto):
    """Fernet carries a random IV, so a dump cannot be read by noticing that
    two accounts have the same ciphertext."""
    first, _, _ = crypto.encrypt("12345678")
    second, _, _ = crypto.encrypt("12345678")

    assert first != second


def test_the_newest_key_encrypts_and_the_older_one_still_decrypts(
    keys, settings_override
):
    """Which is the whole of what rotation needs: write with the new key,
    read everything written with either."""
    from lifepilot_api import fieldcrypt

    older = keys.split(",")[1]
    with settings_override(LIFEPILOT_FIELD_KEYS=older):
        cipher, key_id, _ = fieldcrypt.encrypt("87654321")
        assert key_id == "k1"

    with settings_override(LIFEPILOT_FIELD_KEYS=keys):
        # New values take the new key...
        assert fieldcrypt.current_key_id() == "k2"
        # ...and the old row still reads.
        assert fieldcrypt.decrypt(cipher, "k1") == "87654321"


def test_a_row_whose_key_has_been_dropped_is_found_rather_than_lost(
    keys, settings_override
):
    """`unreadable_with_current_keys` is how a rotation sweep finds the rows
    that still need re-encrypting, before the old key is removed for good."""
    from lifepilot_api import fieldcrypt

    older = keys.split(",")[1]
    with settings_override(LIFEPILOT_FIELD_KEYS=older):
        cipher, key_id, _ = fieldcrypt.encrypt("87654321")

    newer = keys.split(",")[0]
    with settings_override(LIFEPILOT_FIELD_KEYS=newer):
        assert fieldcrypt.unreadable_with_current_keys(cipher, key_id) is True

    with settings_override(LIFEPILOT_FIELD_KEYS=keys):
        assert fieldcrypt.unreadable_with_current_keys(cipher, key_id) is False


def test_a_key_id_is_only_a_hint(crypto):
    """A row whose id names the wrong key still reads, because the others are
    tried after it. A rotation that mislabelled a row must not lose it."""
    cipher, _, _ = crypto.encrypt("12345678")

    assert crypto.decrypt(cipher, "k1") == "12345678"
    assert crypto.decrypt(cipher, "") == "12345678"


def test_an_unreadable_row_raises_rather_than_reading_as_empty(crypto):
    """"" is what a document with no number looks like, and the two must not
    be confused: one is "there is nothing here" and the other is "there is
    something here and this server cannot show it"."""
    from lifepilot_api.fieldcrypt import FieldCryptUnavailable

    with pytest.raises(FieldCryptUnavailable):
        crypto.decrypt(b"not-a-fernet-token")


def test_with_no_key_configured_nothing_is_encrypted_and_nothing_pretends(
    settings_override,
):
    """The alternatives were storing it in plain text — the thing this is
    for — or deriving a key from `SECRET_KEY`, which would make rotating
    `SECRET_KEY` silently destroy every stored number."""
    from lifepilot_api import fieldcrypt
    from lifepilot_api.fieldcrypt import FieldCryptUnavailable

    with settings_override(LIFEPILOT_FIELD_KEYS=""):
        assert fieldcrypt.available() is False
        with pytest.raises(FieldCryptUnavailable):
            fieldcrypt.encrypt("12345678")


def test_a_malformed_key_list_fails_at_configuration_not_at_the_first_save(
    settings_override,
):
    from lifepilot_api import fieldcrypt
    from lifepilot_api.fieldcrypt import FieldCryptUnavailable

    for broken in ("no-colon-here", "k1:", ":abc", "a b:abc"):
        with settings_override(LIFEPILOT_FIELD_KEYS=broken):
            with pytest.raises(FieldCryptUnavailable):
                fieldcrypt.encrypt("12345678")


def test_an_empty_number_is_not_encrypted_at_all(crypto):
    assert crypto.encrypt("") == (b"", "", "")
    assert crypto.encrypt("   ") == (b"", "", "")
    assert crypto.decrypt(b"") == ""


# --- what is kept in the clear --------------------------------------------


@pytest.mark.parametrize(
    "number, tail",
    [
        ("19920411-12345-00001-23", "0123"),
        ("AB-123-4567", "4567"),
        ("1234", "1234"),
        ("12", "12"),
        ("", ""),
        # Letters are not the identifying tail, and a mask that showed a
        # series prefix would be showing the wrong four characters.
        ("ABCDEF", ""),
    ],
)
def test_the_last_four_are_digits_however_the_number_is_punctuated(number, tail):
    from lifepilot_api import fieldcrypt

    assert fieldcrypt.last_four(number) == tail


def test_the_mask_is_built_in_one_place(crypto):
    """So it cannot drift between the two endpoints that show it."""
    assert crypto.masked("7781") == "••••7781"
    assert crypto.masked("") == ""
    assert crypto.masked(None) == ""


# --- sharing: the rules, away from HTTP -----------------------------------


def test_a_token_is_long_random_and_not_what_is_stored():
    from wallet import shares

    token, stored = shares.new_token()

    assert len(token) > 30
    assert stored != token
    assert len(stored) == 64
    # And the stored form is reproducible from the token, which is how a
    # resolution looks one up.
    assert shares.hash_token(token) == stored


def test_two_tokens_are_never_the_same():
    from wallet import shares

    tokens = {shares.new_token()[0] for _ in range(50)}

    assert len(tokens) == 50


@pytest.mark.parametrize(
    "asked, expected",
    [
        (1, 1),
        (24, 24),
        (168, 168),
        # Refused rather than clamped: a share's lifetime is a decision
        # somebody is making about another person's access.
        (0, None),
        (-1, None),
        (169, None),
        (10_000, None),
        ("nonsense", None),
        (None, None),
    ],
)
def test_a_lifetime_is_accepted_or_refused_and_never_quietly_changed(asked, expected):
    from wallet import shares

    assert shares.valid_hours(asked) == expected


def test_there_is_no_permanent_share():
    from wallet import shares

    assert shares.valid_hours(shares.MAX_HOURS) == shares.MAX_HOURS
    assert shares.valid_hours(shares.MAX_HOURS + 1) is None


@pytest.mark.parametrize(
    "revoked, expires_in, views, cap, expected",
    [
        (None, 1, 0, None, "active"),
        (None, 1, 5, None, "active"),
        (None, 1, 2, 3, "active"),
        # Revoked first, because somebody who revoked a link wants to see
        # that they did, even if it has since also expired.
        ("yes", -1, 0, None, "revoked"),
        ("yes", 1, 9, 1, "revoked"),
        (None, -1, 0, None, "expired"),
        (None, -1, 9, 1, "expired"),
        (None, 1, 3, 3, "exhausted"),
        (None, 1, 4, 3, "exhausted"),
    ],
)
def test_the_state_of_a_share(revoked, expires_in, views, cap, expected):
    from datetime import datetime, timedelta, timezone as tz

    from wallet import shares

    now = datetime(2026, 12, 9, 12, 0, tzinfo=tz.utc)
    assert (
        shares.state_of(
            now=now,
            expires=now + timedelta(hours=expires_in),
            revoked=now if revoked else None,
            views=views,
            max_views=cap,
        )
        == expected
    )


def test_every_state_is_one_a_client_can_switch_on():
    from datetime import datetime, timedelta, timezone as tz

    from wallet import shares

    now = datetime(2026, 12, 9, 12, 0, tzinfo=tz.utc)
    for cap in (None, 1):
        for revoked in (None, now):
            state = shares.state_of(
                now=now,
                expires=now + timedelta(hours=1),
                revoked=revoked,
                views=0,
                max_views=cap,
            )
            assert state in shares.STATES


@pytest.mark.parametrize(
    "views, cap, left",
    [(0, None, None), (0, 3, 3), (2, 3, 1), (3, 3, 0), (9, 3, 0)],
)
def test_how_many_opens_are_left_is_never_negative(views, cap, left):
    from wallet import shares

    assert shares.views_left(views, cap) == left
