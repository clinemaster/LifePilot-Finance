"""Who the account belongs to.

This is the table decision D4 said would never be needed and D11 reversed.
Before it, authentication and authorisation were one string comparison —
`verified email == LIFEPILOT_OWNER_EMAIL` — and "which user is calling" was
not a question the service could ask. Now it is.

## Email as the identifier, and no usable password

Google Sign-In is the only credential at launch, so there is no username to
pick and nothing to type a password into. The identifier is the verified
email address, stored folded to lower case because Google is the authority on
the address and treats it case-insensitively.

`AbstractBaseUser` carries a `password` column, inherited and never
populated: every account is created with `set_unusable_password()`, which
stores a value no hash can ever match. Decision D13 called for "no password
field"; keeping Django's base class means the column exists, and the honest
statement is that there is **no usable password** rather than no column. That
trade buys `AUTH_USER_MODEL`, `get_user_model()` and a user object that
behaves the way every other Django user object does — and leaves the door
open for email sign-in later without a migration that adds a credential
column to a table full of accounts.

## `google_sub` is the join key, not the email

A Google account's subject id is stable; its email address is not — a user
can change the address on the same account, and an address can be reassigned
to a different person. So `for_google_claims` matches on the subject first
and only falls back to the email for an account that predates having one.
Matching on email alone would hand one person's ledger to whoever inherited
their address.

## What this model does not do

It carries no money, no totals and no financial rule. Rule 1 is unaffected:
the only numbers here are a phone number and a row id.
"""

from __future__ import annotations

from django.contrib.auth.base_user import AbstractBaseUser, BaseUserManager
from django.db import models
from django.utils import timezone

from lifepilot_api.ownership import OwnedManager

#: The two languages the whole product speaks. Not a free-text column: the
#: app, the CLI, the dashboard and every refusal are complete in both and in
#: nothing else, so a third value here would be a language with no words.
LANGUAGES = (("en", "English"), ("sw", "Kiswahili"))


class AccountConflict(Exception):
    """Two Google identities claiming one address.

    Raised rather than resolved, because either resolution is wrong: binding
    the new subject hands the account over, and silently creating a second
    row would break `email`'s uniqueness. `api.authentication` turns this
    into the same 401 any other unauthorised token gets.
    """


class UserManager(BaseUserManager):
    """Creating accounts, and finding the one a Google token belongs to."""

    use_in_migrations = True

    def normalize_email(self, email: str | None) -> str:
        """Fold the whole address, not just the domain.

        `BaseUserManager` lower-cases the domain and leaves the local part
        alone, which is correct in general — `A@x.com` and `a@x.com` may be
        different mailboxes under the standard. It is wrong here: Google
        treats the address case-insensitively, Google is the only issuer of
        credentials, and `email` is unique. Without folding the whole thing,
        the same person signing in from a client that capitalises differently
        gets a second account and an empty ledger.
        """
        return super().normalize_email(email or "").strip().lower()

    def create_user(self, email: str, **fields) -> User:
        address = self.normalize_email(email)
        if not address:
            raise ValueError("an account needs an email address")
        user = self.model(email=address, **fields)
        # No password is ever usable: the only credential is a Google token
        # verified at the door. This makes that explicit in storage rather
        # than leaving an empty string that a future code path might treat
        # as settable.
        user.set_unusable_password()
        user.save(using=self._db)
        return user

    def create_superuser(self, email: str, **fields) -> User:
        """Here because `createsuperuser` would otherwise crash.

        There is no admin site and no permission framework in this project,
        so a superuser is just an account. The command is not part of any
        workflow; this exists so the management command fails cleanly rather
        than with an AttributeError if someone runs it.
        """
        return self.create_user(email, **fields)

    def for_google_claims(self, claims: dict) -> User:
        """The account a verified Google token belongs to, creating it if new.

        Called only with claims that have already been verified — signature,
        expiry, issuer and audience — by `api.authentication`. This function
        trusts them completely, which is safe exactly because it is never
        reached by an unverified token.
        """
        subject = str(claims.get("sub", "")).strip()
        address = self.normalize_email(str(claims.get("email", "")))
        display_name = str(claims.get("name", "")).strip()

        existing = None
        if subject:
            existing = self.filter(google_sub=subject).first()
        if existing is None:
            # An account created before it had ever signed in with Google —
            # or, in step 3, the owner account the static token path made.
            existing = self.filter(email=address).first()

        if existing is None:
            return self.create_user(
                email=address,
                google_sub=subject or None,
                display_name=display_name,
            )

        # A subject is bound to an account that has none — and only to one
        # that has none. If the row already answers to a different subject,
        # this is a second Google identity presenting the same verified
        # address, and rebinding would hand the account to it. Refuse
        # instead: the owner keeps their account, and the caller gets the
        # same 401 any other unauthorised token gets.
        #
        # Reachable only in theory while the owner gate stands, because the
        # address has to match the configured owner's. It stops being
        # theoretical when step 5 opens registration, which is why it is
        # closed now rather than noted.
        if subject and existing.google_sub and existing.google_sub != subject:
            raise AccountConflict(
                "a different Google identity already owns this address"
            )

        changed = []
        if subject and not existing.google_sub:
            existing.google_sub = subject
            changed.append("google_sub")
        if address and existing.email != address:
            existing.email = address
            changed.append("email")
        if display_name and not existing.display_name:
            existing.display_name = display_name
            changed.append("display_name")
        if changed:
            existing.save(using=self._db, update_fields=changed)
        return existing


class User(AbstractBaseUser):
    """One person's account.

    The profile fields are the ones the app already collects during
    onboarding — name, phone, country, currency, language — so that signing
    in on a second device restores what was chosen on the first instead of
    asking again. They are stored here rather than in the ledger because
    they describe the person, not their money.
    """

    email = models.EmailField(unique=True)

    #: Google's subject id: stable for the life of the Google account, and
    #: the key `for_google_claims` matches on. Null for an account that has
    #: never completed a Google sign-in.
    google_sub = models.CharField(max_length=255, unique=True, null=True, blank=True)

    display_name = models.CharField(max_length=120, blank=True)
    phone = models.CharField(max_length=32, blank=True)

    #: ISO 3166-1 alpha-2. Tanzania is the launch market, so it is the
    #: default rather than a required choice during sign-up.
    country = models.CharField(max_length=2, default="TZ")

    #: ISO 4217. The currency new records **default to**.
    #:
    #: Not a conversion instruction — that is [reporting_currency], which
    #: Release 2 Phase L added beside it. This one decides what a form
    #: pre-fills; it never reaches a stored amount, and changing it leaves
    #: every record already written exactly as it was (§3).
    preferred_currency = models.CharField(max_length=3, default="TZS")

    #: ISO 4217, or **empty for each currency on its own**.
    #:
    #: Release 2 Phase L, §6. What consolidated figures are stated in: a
    #: Tanzanian holding TZS accounts, USD savings and EUR investments can
    #: read the lot in shillings. The app has had this choice since Phase
    #: J and held it **in memory**, so it lasted until the process did —
    #: §6 asks for a setting, which is a column.
    #:
    #: Three things it is not:
    #:
    #: - It is **not** `preferred_currency`. One pre-fills a form, the
    #:   other converts a report, and a user in Dar who earns in dollars
    #:   wants them set differently.
    #: - It **never reaches a stored amount**. Conversion happens where a
    #:   figure is read, carrying the rate and date it used, and
    #:   `services._post` still refuses a cross-currency journal entry.
    #:   §6 is explicit: changing this must not modify historical source
    #:   transactions, and it cannot, because nothing writes with it.
    #: - It is **not required**. Empty is the documented answer for *show
    #:   each currency on its own*, which is what every account has today
    #:   and what a single-currency account wants for ever. A default of
    #:   `"TZS"` here would have silently switched every existing account
    #:   into converted reporting on the day the column arrived.
    reporting_currency = models.CharField(max_length=3, default="", blank=True)

    preferred_language = models.CharField(max_length=2, choices=LANGUAGES, default="en")

    is_active = models.BooleanField(default=True)
    created_at = models.DateTimeField(default=timezone.now)

    #: Updated on each authenticated request, cheaply — see
    #: `api.authentication.touch`.
    last_seen_at = models.DateTimeField(null=True, blank=True)

    #: Set when the account asks to be deleted, and **the account keeps
    #: working**. Phase 2 Stage 13.
    #:
    #: Two columns rather than one, because the other one locks the account
    #: out: `is_usable` is false the moment `deleted_at` is set, and an
    #: account that cannot sign in cannot change its mind. The comment
    #: below always said a request made by mistake should be recoverable —
    #: recoverable *by the person who made it* needs a window they can
    #: still reach.
    #:
    #: So this is the grace period, `deleted_at` is the point of no return
    #: that the purge sets as it begins, and `POST /account/restore/`
    #: clears this one while it is still the only one set.
    deletion_requested_at = models.DateTimeField(null=True, blank=True)

    #: Set by the purge as it starts, which is the last thing that reads
    #: this account: from here the rows are going. The purge deletes this
    #: row too, so a value here on a live account means a purge that died
    #: part-way and has to be run again.
    #:
    #: Strategy §7 promises deletion, not instant deletion.
    deleted_at = models.DateTimeField(null=True, blank=True)

    objects = UserManager()

    USERNAME_FIELD = "email"
    REQUIRED_FIELDS: list[str] = []

    class Meta:
        indexes = [models.Index(fields=["google_sub"])]

    def __str__(self) -> str:
        return self.email

    @property
    def is_usable(self) -> bool:
        """Whether this account may be let in at all.

        Separate from `is_active` so the reason is readable at the call
        site: an account is unusable if it was deactivated *or* if its
        purge has begun.

        **A pending deletion request does not make an account unusable**,
        and that is the point of the two columns: somebody who asked for
        deletion by mistake has to be able to sign in and say so, and they
        have until the grace window closes.
        """
        return self.is_active and self.deleted_at is None

    @property
    def is_leaving(self) -> bool:
        """Whether deletion has been asked for and not yet carried out."""
        return self.deletion_requested_at is not None and self.deleted_at is None


class AccountExport(models.Model):
    """One copy of everything an account holds, waiting to be fetched.

    Phase 2 Stage 13, strategy §7. The document itself is built by
    `lifepilot_api.export` in a `Kind.EXPORT` job and written to the
    storage seam; this row is the only record of where it went.

    ## Why a table and not a column on the job

    `ProcessingJob` holds ids, states, counts and times and **no content**,
    for the reason the audit trail has none. A storage key is not content,
    but a key *is* the one thing that leads to the most sensitive object
    this product can produce, and a column on the job table would put it
    beside every OCR and transcription row in the system. Byte custody is
    the ORM's by decision D67, and it is this row's only job.

    ## It is the shortest-lived row in the product

    The artefact holds every document number and every transcript the
    account has, so the retention policy removes it after a day
    (`LIFEPILOT_RETAIN_EXPORT_HOURS`) — bytes first, like everything else.
    There is deliberately no way to ask for a longer one.

    Short-lived *and* sealed since Stage 17: it used to be readable JSON
    in the store, which made this the one object in the product that undid
    the encryption every other row has (risk R62). The object is now an
    envelope and this row holds the key id, so the bytes without the row
    are worth nothing. `lifepilot_api.sealed` is both halves of that, and
    `api.account.AccountExportDownload` is what opens it — plaintext
    exists in flight and nowhere else.
    """

    owner = models.ForeignKey(
        # Named as a string rather than through `AUTH_USER_MODEL`: this
        # module *defines* that model, and a setting pointing back at the
        # class above it is a circle with no benefit.
        "accounts.User",
        on_delete=models.CASCADE,
        related_name="exports",
        db_index=True,
    )

    #: Server-generated, `"{owner}/{random}"`, never supplied by a caller.
    storage_key = models.CharField(max_length=120, unique=True)

    #: **What the owner receives**, not what the store holds.
    #:
    #: Sealing adds base64, so the object in the store is about a third
    #: bigger than this figure. The number worth reporting is the one a
    #: person can check against the file they saved, which is why these
    #: two describe the plaintext.
    byte_size = models.BigIntegerField(default=0)

    #: So somebody can tell the file arrived whole. Of the plaintext, for
    #: the reason above.
    checksum_sha256 = models.CharField(max_length=64, blank=True)

    #: Which key sealed it (Stage 17). Blank for an artefact written
    #: before that stage, which is readable in the store and gone within a
    #: day — `lifepilot_api.sealed.opened` is where that is handled.
    key_id = models.CharField(max_length=32, blank=True, default="")

    created_at = models.DateTimeField(default=timezone.now, db_index=True)

    objects = OwnedManager()

    #: Housekeeping crosses accounts by name. The retention sweep is the
    #: only caller.
    across_accounts = models.Manager()

    class Meta:
        base_manager_name = "across_accounts"
        default_manager_name = "across_accounts"
        indexes = [models.Index(fields=["owner", "-created_at"])]

    def __str__(self) -> str:
        return f"Export #{self.pk}"
