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

    #: ISO 4217. The currency new records default to, not a conversion rate:
    #: currencies are never summed (Rule 2) and never converted.
    preferred_currency = models.CharField(max_length=3, default="TZS")

    preferred_language = models.CharField(max_length=2, choices=LANGUAGES, default="en")

    is_active = models.BooleanField(default=True)
    created_at = models.DateTimeField(default=timezone.now)

    #: Updated on each authenticated request, cheaply — see
    #: `api.authentication.touch`.
    last_seen_at = models.DateTimeField(null=True, blank=True)

    #: Set when deletion is requested; the purge is a separate job, so that a
    #: request made by mistake is recoverable for as long as the retention
    #: window allows. Strategy §7 promises deletion, not instant deletion.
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
        site: an account is unusable if it was deactivated *or* if deletion
        has been requested and the purge has not run yet.
        """
        return self.is_active and self.deleted_at is None
