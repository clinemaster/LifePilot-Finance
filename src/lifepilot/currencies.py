"""Currencies, and how many minor units make one.

## Why this exists

`money.py` was written when every amount was in one unnamed currency with
two decimal places, which is why its functions talk about cents. Tanzania
breaks that assumption on the first screen: the shilling is quoted in whole
units, so TSh 12,500 has no fractional part and "TSh 12,500.00" looks like it
was localised by someone who has never seen a Tanzanian price tag.

So an amount now needs its currency to be interpretable, and a currency needs
to say how many digits it carries. That is all this module is: a small table,
and the two facts the rest of the system asks of it.

## What the stored integer means

`transactions.amount_cents` holds **the amount in its currency's minor
units**. For the two-decimal currencies the column was built for, a minor unit
is a cent and nothing has changed. For TZS a minor unit is one shilling, so
12500 means TSh 12,500 — not TSh 125.00.

That is a change in meaning for a column that cannot be renamed without
breaking the rule against destructive migrations, so the rule that keeps it
honest is: **a row's integer is only meaningful next to its `currency`.** Rows
written before the currency column existed are stamped with
[LEGACY_CURRENCY] by the migration precisely so that their cents keep meaning
cents.

No conversion happens anywhere. A rate table would be the only honest way to
add one, and an app that silently converts currencies is an app that quietly
invents figures.
"""

from __future__ import annotations

import os
from dataclasses import dataclass


@dataclass(frozen=True, slots=True)
class Currency:
    """One currency, with the facts needed to store and render an amount."""

    code: str
    symbol: str
    decimal_digits: int

    #: The currency's English name, for a picker somebody searches.
    #:
    #: Added in Release 2 Phase L. §11 asks for search by name as well as
    #: by code and symbol, and with 155 currencies a code-only picker is
    #: one nobody can use: *Naira* is findable and *NGN* is a thing you
    #: already have to know.
    #:
    #: English only, and deliberately not on the translation catalogue. A
    #: currency's name is close to a proper noun — *Yen* is *Yen* on a
    #: Kiswahili screen — and 155 of them in two languages is 310 strings
    #: nobody would check. The **code** is the identity and travels with
    #: every amount; this is a search key.
    name: str = ""

    @property
    def minor_units_per_unit(self) -> int:
        """100 for a two-decimal currency, 1 for a whole-unit one."""
        return 10**self.decimal_digits


# --- the catalogue -------------------------------------------------------
#
# **The whole of ISO 4217**, not a launch set. This was five currencies
# until Release 2 Phase L, with a comment saying that adding one "means
# adding it in both places, and that is the whole of the work" — true, and
# the reason a user in Lagos or Osaka could not record what they actually
# hold.
#
# Three things about this table are load-bearing:
#
# - **The minor digits are ISO's, not a guess.** A currency with no subunit
#   (JPY, UGX, the CFA francs) carries 0 and a Gulf dinar carries 3, so
#   `1000` is one dinar rather than ten. Assuming two everywhere is the
#   factor-of-ten error this column exists to prevent, and seventeen of
#   these currencies would hit it.
# - **TZS is the one departure**, at 0 where ISO says 2, and it is here
#   rather than in a formatter so a reader of the table sees it. See
#   [TZS_DEPARTS].
# - **The symbol may be the code.** Plenty of currencies have no glyph
#   anybody would recognise, and §8's rule is to show the code where a
#   symbol is ambiguous — so a symbol is a convenience and the code is the
#   identity.
#
# Generated from the ISO table; `tests/test_currencies.py` holds the digit
# counts and `tests/test_api_categories.py` holds this list equal to the
# Flutter app's.
_TABLE: tuple[Currency, ...] = (
    Currency("AED", 'د.إ', 2, 'UAE Dirham'),
    Currency("AFN", '؋', 2, 'Afghan Afghani'),
    Currency("ALL", 'L', 2, 'Albanian Lek'),
    Currency("AMD", '֏', 2, 'Armenian Dram'),
    Currency("ANG", 'ƒ', 2, 'Netherlands Antillean Guilder'),
    Currency("AOA", 'Kz', 2, 'Angolan Kwanza'),
    Currency("ARS", '$', 2, 'Argentine Peso'),
    Currency("AUD", 'A$', 2, 'Australian Dollar'),
    Currency("AWG", 'ƒ', 2, 'Aruban Florin'),
    Currency("AZN", '₼', 2, 'Azerbaijani Manat'),
    Currency("BAM", 'KM', 2, 'Bosnia-Herzegovina Convertible Mark'),
    Currency("BBD", 'Bds$', 2, 'Barbadian Dollar'),
    Currency("BDT", '৳', 2, 'Bangladeshi Taka'),
    Currency("BGN", 'лв', 2, 'Bulgarian Lev'),
    Currency("BHD", '.د.ب', 3, 'Bahraini Dinar'),
    Currency("BIF", 'FBu', 0, 'Burundian Franc'),
    Currency("BMD", 'BD$', 2, 'Bermudian Dollar'),
    Currency("BND", 'B$', 2, 'Brunei Dollar'),
    Currency("BOB", 'Bs', 2, 'Bolivian Boliviano'),
    Currency("BRL", 'R$', 2, 'Brazilian Real'),
    Currency("BSD", 'B$', 2, 'Bahamian Dollar'),
    Currency("BTN", 'Nu.', 2, 'Bhutanese Ngultrum'),
    Currency("BWP", 'P', 2, 'Botswanan Pula'),
    Currency("BYN", 'Br', 2, 'Belarusian Ruble'),
    Currency("BZD", 'BZ$', 2, 'Belize Dollar'),
    Currency("CAD", 'C$', 2, 'Canadian Dollar'),
    Currency("CDF", 'FC', 2, 'Congolese Franc'),
    Currency("CHF", 'CHF', 2, 'Swiss Franc'),
    Currency("CLP", '$', 0, 'Chilean Peso'),
    Currency("CNY", '¥', 2, 'Chinese Yuan'),
    Currency("COP", '$', 2, 'Colombian Peso'),
    Currency("CRC", '₡', 2, 'Costa Rican Colón'),
    Currency("CUP", '$', 2, 'Cuban Peso'),
    Currency("CVE", '$', 2, 'Cape Verdean Escudo'),
    Currency("CZK", 'Kč', 2, 'Czech Koruna'),
    Currency("DJF", 'Fdj', 0, 'Djiboutian Franc'),
    Currency("DKK", 'kr', 2, 'Danish Krone'),
    Currency("DOP", 'RD$', 2, 'Dominican Peso'),
    Currency("DZD", 'د.ج', 2, 'Algerian Dinar'),
    Currency("EGP", 'E£', 2, 'Egyptian Pound'),
    Currency("ERN", 'Nfk', 2, 'Eritrean Nakfa'),
    Currency("ETB", 'Br', 2, 'Ethiopian Birr'),
    Currency("EUR", '€', 2, 'Euro'),
    Currency("FJD", 'FJ$', 2, 'Fijian Dollar'),
    Currency("FKP", '£', 2, 'Falkland Islands Pound'),
    Currency("GBP", '£', 2, 'British Pound'),
    Currency("GEL", '₾', 2, 'Georgian Lari'),
    Currency("GHS", 'GH₵', 2, 'Ghanaian Cedi'),
    Currency("GIP", '£', 2, 'Gibraltar Pound'),
    Currency("GMD", 'D', 2, 'Gambian Dalasi'),
    Currency("GNF", 'FG', 0, 'Guinean Franc'),
    Currency("GTQ", 'Q', 2, 'Guatemalan Quetzal'),
    Currency("GYD", 'G$', 2, 'Guyanaese Dollar'),
    Currency("HKD", 'HK$', 2, 'Hong Kong Dollar'),
    Currency("HNL", 'L', 2, 'Honduran Lempira'),
    Currency("HTG", 'G', 2, 'Haitian Gourde'),
    Currency("HUF", 'Ft', 2, 'Hungarian Forint'),
    Currency("IDR", 'Rp', 2, 'Indonesian Rupiah'),
    Currency("ILS", '₪', 2, 'Israeli New Shekel'),
    Currency("INR", '₹', 2, 'Indian Rupee'),
    Currency("IQD", 'ع.د', 3, 'Iraqi Dinar'),
    Currency("IRR", '﷼', 2, 'Iranian Rial'),
    Currency("ISK", 'kr', 0, 'Icelandic Króna'),
    Currency("JMD", 'J$', 2, 'Jamaican Dollar'),
    Currency("JOD", 'د.ا', 3, 'Jordanian Dinar'),
    Currency("JPY", '¥', 0, 'Japanese Yen'),
    Currency("KES", 'KSh', 2, 'Kenyan Shilling'),
    Currency("KGS", 'с', 2, 'Kyrgystani Som'),
    Currency("KHR", '៛', 2, 'Cambodian Riel'),
    Currency("KMF", 'CF', 0, 'Comorian Franc'),
    Currency("KPW", '₩', 2, 'North Korean Won'),
    Currency("KRW", '₩', 0, 'South Korean Won'),
    Currency("KWD", 'د.ك', 3, 'Kuwaiti Dinar'),
    Currency("KYD", 'CI$', 2, 'Cayman Islands Dollar'),
    Currency("KZT", '₸', 2, 'Kazakhstani Tenge'),
    Currency("LAK", '₭', 2, 'Laotian Kip'),
    Currency("LBP", 'ل.ل', 2, 'Lebanese Pound'),
    Currency("LKR", 'Rs', 2, 'Sri Lankan Rupee'),
    Currency("LRD", 'L$', 2, 'Liberian Dollar'),
    Currency("LSL", 'L', 2, 'Lesotho Loti'),
    Currency("LYD", 'ل.د', 3, 'Libyan Dinar'),
    Currency("MAD", 'د.م.', 2, 'Moroccan Dirham'),
    Currency("MDL", 'L', 2, 'Moldovan Leu'),
    Currency("MGA", 'Ar', 2, 'Malagasy Ariary'),
    Currency("MKD", 'ден', 2, 'Macedonian Denar'),
    Currency("MMK", 'K', 2, 'Myanmar Kyat'),
    Currency("MNT", '₮', 2, 'Mongolian Tugrik'),
    Currency("MOP", 'MOP$', 2, 'Macanese Pataca'),
    Currency("MRU", 'UM', 2, 'Mauritanian Ouguiya'),
    Currency("MUR", '₨', 2, 'Mauritian Rupee'),
    Currency("MVR", '.ރ', 2, 'Maldivian Rufiyaa'),
    Currency("MWK", 'MK', 2, 'Malawian Kwacha'),
    Currency("MXN", '$', 2, 'Mexican Peso'),
    Currency("MYR", 'RM', 2, 'Malaysian Ringgit'),
    Currency("MZN", 'MT', 2, 'Mozambican Metical'),
    Currency("NAD", 'N$', 2, 'Namibian Dollar'),
    Currency("NGN", '₦', 2, 'Nigerian Naira'),
    Currency("NIO", 'C$', 2, 'Nicaraguan Córdoba'),
    Currency("NOK", 'kr', 2, 'Norwegian Krone'),
    Currency("NPR", '₨', 2, 'Nepalese Rupee'),
    Currency("NZD", 'NZ$', 2, 'New Zealand Dollar'),
    Currency("OMR", 'ر.ع.', 3, 'Omani Rial'),
    Currency("PAB", 'B/.', 2, 'Panamanian Balboa'),
    Currency("PEN", 'S/', 2, 'Peruvian Sol'),
    Currency("PGK", 'K', 2, 'Papua New Guinean Kina'),
    Currency("PHP", '₱', 2, 'Philippine Peso'),
    Currency("PKR", '₨', 2, 'Pakistani Rupee'),
    Currency("PLN", 'zł', 2, 'Polish Zloty'),
    Currency("PYG", '₲', 0, 'Paraguayan Guarani'),
    Currency("QAR", 'ر.ق', 2, 'Qatari Rial'),
    Currency("RON", 'lei', 2, 'Romanian Leu'),
    Currency("RSD", 'дин', 2, 'Serbian Dinar'),
    Currency("RUB", '₽', 2, 'Russian Ruble'),
    Currency("RWF", 'FRw', 0, 'Rwandan Franc'),
    Currency("SAR", 'ر.س', 2, 'Saudi Riyal'),
    Currency("SBD", 'SI$', 2, 'Solomon Islands Dollar'),
    Currency("SCR", '₨', 2, 'Seychellois Rupee'),
    Currency("SDG", 'ج.س.', 2, 'Sudanese Pound'),
    Currency("SEK", 'kr', 2, 'Swedish Krona'),
    Currency("SGD", 'S$', 2, 'Singapore Dollar'),
    Currency("SHP", '£', 2, 'Saint Helena Pound'),
    Currency("SLE", 'Le', 2, 'Sierra Leonean Leone'),
    Currency("SOS", 'Sh', 2, 'Somali Shilling'),
    Currency("SRD", '$', 2, 'Surinamese Dollar'),
    Currency("SSP", '£', 2, 'South Sudanese Pound'),
    Currency("STN", 'Db', 2, 'São Tomé and Príncipe Dobra'),
    Currency("SVC", '₡', 2, 'Salvadoran Colón'),
    Currency("SYP", '£S', 2, 'Syrian Pound'),
    Currency("SZL", 'L', 2, 'Swazi Lilangeni'),
    Currency("THB", '฿', 2, 'Thai Baht'),
    Currency("TJS", 'ЅМ', 2, 'Tajikistani Somoni'),
    Currency("TMT", 'm', 2, 'Turkmenistani Manat'),
    Currency("TND", 'د.ت', 3, 'Tunisian Dinar'),
    Currency("TOP", 'T$', 2, 'Tongan Paʻanga'),
    Currency("TRY", '₺', 2, 'Turkish Lira'),
    Currency("TTD", 'TT$', 2, 'Trinidad and Tobago Dollar'),
    Currency("TWD", 'NT$', 2, 'New Taiwan Dollar'),
    Currency("TZS", 'TSh', 0, 'Tanzanian Shilling'),
    Currency("UAH", '₴', 2, 'Ukrainian Hryvnia'),
    Currency("UGX", 'USh', 0, 'Ugandan Shilling'),
    Currency("USD", '$', 2, 'US Dollar'),
    Currency("UYU", '$U', 2, 'Uruguayan Peso'),
    Currency("UZS", "so'm", 2, 'Uzbekistani Som'),
    Currency("VES", 'Bs.', 2, 'Venezuelan Bolívar'),
    Currency("VND", '₫', 0, 'Vietnamese Dong'),
    Currency("VUV", 'VT', 0, 'Vanuatu Vatu'),
    Currency("WST", 'WS$', 2, 'Samoan Tala'),
    Currency("XAF", 'FCFA', 0, 'Central African CFA Franc'),
    Currency("XCD", 'EC$', 2, 'East Caribbean Dollar'),
    Currency("XOF", 'CFA', 0, 'West African CFA Franc'),
    Currency("XPF", 'CFP', 0, 'CFP Franc'),
    Currency("YER", '﷼', 2, 'Yemeni Rial'),
    Currency("ZAR", 'R', 2, 'South African Rand'),
    Currency("ZMW", 'ZK', 2, 'Zambian Kwacha'),
    Currency("ZWG", 'ZiG', 2, 'Zimbabwe Gold'),
)

SUPPORTED: dict[str, Currency] = {c.code: c for c in _TABLE}

#: The five this product shipped with, kept as names because code around
#: the engine and a good deal of the test suite reads them.
TZS = SUPPORTED["TZS"]
KES = SUPPORTED["KES"]
USD = SUPPORTED["USD"]
EUR = SUPPORTED["EUR"]
GBP = SUPPORTED["GBP"]

#: Why TZS is 0 here and 2 in ISO 4217.
#:
#: Every stored integer in every Tanzanian ledger in this product means
#: **whole shillings** — `transactions.amount_cents` has held them that way
#: since the currency column arrived, and `12500` is TSh 12,500. Giving TZS
#: its ISO digits would make that same stored integer mean TSh 125.00:
#: every transaction, budget, goal, opening balance and journal line out by
#: a factor of a hundred, with nothing in the system able to tell which
#: reading a given row was written under.
#:
#: Phase L put that choice to the owner rather than taking it, and the
#: answer was to keep 0 and adopt ISO digits for every other currency. The
#: directive's own §3 ("preserve the original transaction amount"), §9
#: ("not by destroying the original balance") and §12 ("without changing
#: their monetary values") all point the same way.
TZS_DEPARTS = "ISO 4217 assigns TZS 2 minor units; this product renders 0."

#: What a transaction gets when the client does not say. Tanzania ships first.
DEFAULT_CURRENCY = "TZS"

#: What rows written before the currency column existed are stamped with.
#:
#: Those rows hold cents, because every amount in the system was cents when
#: they were written. Stamping them with a two-decimal currency is what keeps
#: their stored integers meaning exactly what they meant before the migration
#: ran — the alternative, defaulting them to TZS, would multiply every
#: historical amount by a hundred in one statement.
#:
#: A database whose history is in shillings rather than dollars can set
#: ``LIFEPILOT_LEGACY_CURRENCY`` before the migration runs. It is read once,
#: at migration time, and never again.
LEGACY_CURRENCY = "USD"


def legacy_currency() -> str:
    """The currency stamped onto pre-currency rows."""
    code = os.environ.get("LIFEPILOT_LEGACY_CURRENCY", LEGACY_CURRENCY).upper()
    return code if code in SUPPORTED else LEGACY_CURRENCY


def get(code: str | None) -> Currency:
    """The currency for [code]; an unknown one is reported as itself.

    Unknown codes do not raise, because this is the **read** path: a row
    written by a later build, carrying a currency this one has never heard
    of, must still be listable. The *write* path validates instead — see
    `is_supported`.

    ## What an unknown code must not become

    This returned `SUPPORTED[DEFAULT_CURRENCY]` until Release 2 Phase L,
    which meant an unrecognised code was rendered **as Tanzanian
    shillings**. With five currencies that was close to unreachable. With
    155 it is a mislabelling hazard with real money behind it: a row
    stamped `XYZ` would have come back reading *TSh 12,500*, and a reader
    has no way to tell that from a figure that really is in shillings.

    So an unknown code now comes back **as itself** — the code as its own
    symbol, ISO's modal two digits, and no name. The amount may render with
    the wrong number of decimals, which is visible and recoverable; wearing
    another currency's symbol is neither.

    An empty code is a different question and still answers with the
    default: *nobody said* is what every row written before the currency
    column means, and `DEFAULT_CURRENCY` is the documented answer to it.
    """
    if not code:
        return SUPPORTED[DEFAULT_CURRENCY]

    wanted = code.upper()
    known = SUPPORTED.get(wanted)
    if known is not None:
        return known

    return Currency(code=wanted, symbol=wanted, decimal_digits=2, name="")


def is_supported(code: str | None) -> bool:
    return bool(code) and code.upper() in SUPPORTED


def normalize(code: str | None) -> str:
    """The canonical code to store: upper case, defaulted when absent."""
    if not code:
        return DEFAULT_CURRENCY
    return code.upper()
