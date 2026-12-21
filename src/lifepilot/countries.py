"""Countries, and the currency each one suggests.

Release 2 Phase L. §2 of the global-currency directive asks for a country
selection that *suggests* a currency, and is explicit about what the
suggestion must not become:

> A user's country and preferred currency must remain separate settings. A
> user living in Tanzania may still hold USD, EUR or KES.

So this module answers one question — *what would somebody in this country
most likely use?* — and nothing here decides anything. The answer is a
default for a form field, and `accounts.User` has held `country` and
`preferred_currency` as separate columns since onboarding was built.

## Why it is in the engine

It is a **rule**, and Rule 1 puts rules here. The Flutter app's
`Country.supported` is generated from this table and held equal to it by
`tests/test_countries.py`, which is the arrangement
`currencies.SUPPORTED` and `money.dart` already use — a country the client
offers and the server has never heard of is a bug nobody sees until
somebody from that country signs up.

## What a dial code is doing in a financial engine

Carrying it here rather than in the app is the lesser of two evils. It is
presentation, and it has no business in `src/lifepilot/` — but the
alternative is a second country table in Dart holding *only* dial codes,
which is the duplication §12 asks to avoid and the thing that drifts.
Nothing in the engine reads it; `services.py` and `db.py` never import
this module. The app does.

## The currency is the country's, not the country's people's

`XOF` for eight West African states and `EUR` for twenty is correct and
occasionally surprising. Where a country uses a currency this catalogue
does not carry — a handful use another country's notes informally — the
entry names the official one, because a suggestion that cannot be stored
is worse than one somebody changes.
"""

from __future__ import annotations

from dataclasses import dataclass

from . import currencies


@dataclass(frozen=True, slots=True)
class Country:
    """One country, and what somebody there probably counts in."""

    code: str
    name: str
    dial_code: str
    currency: str

    @property
    def suggested(self) -> currencies.Currency:
        """The currency a form should pre-fill. Never a constraint."""
        return currencies.get(self.currency)


# --- the table -----------------------------------------------------------
#
# ISO 3166-1 alpha-2, the E.164 calling prefix, and the country's official
# currency. Alphabetical by code so a reader can find a row; the **app**
# orders them for a human, which is a different question.
#
# Tanzania is not first here. It is the launch market and the default, and
# `DEFAULT_COUNTRY` says so — putting it out of order in the table would
# make the one invariant worth checking (that this is sorted) impossible to
# check.
_TABLE: tuple[Country, ...] = (
    Country("AD", "Andorra", "+376", "EUR"),
    Country("AE", "United Arab Emirates", "+971", "AED"),
    Country("AF", "Afghanistan", "+93", "AFN"),
    Country("AG", "Antigua and Barbuda", "+1268", "XCD"),
    Country("AL", "Albania", "+355", "ALL"),
    Country("AM", "Armenia", "+374", "AMD"),
    Country("AO", "Angola", "+244", "AOA"),
    Country("AR", "Argentina", "+54", "ARS"),
    Country("AT", "Austria", "+43", "EUR"),
    Country("AU", "Australia", "+61", "AUD"),
    Country("AW", "Aruba", "+297", "AWG"),
    Country("AZ", "Azerbaijan", "+994", "AZN"),
    Country("BA", "Bosnia and Herzegovina", "+387", "BAM"),
    Country("BB", "Barbados", "+1246", "BBD"),
    Country("BD", "Bangladesh", "+880", "BDT"),
    Country("BE", "Belgium", "+32", "EUR"),
    Country("BF", "Burkina Faso", "+226", "XOF"),
    Country("BG", "Bulgaria", "+359", "BGN"),
    Country("BH", "Bahrain", "+973", "BHD"),
    Country("BI", "Burundi", "+257", "BIF"),
    Country("BJ", "Benin", "+229", "XOF"),
    Country("BM", "Bermuda", "+1441", "BMD"),
    Country("BN", "Brunei", "+673", "BND"),
    Country("BO", "Bolivia", "+591", "BOB"),
    Country("BR", "Brazil", "+55", "BRL"),
    Country("BS", "Bahamas", "+1242", "BSD"),
    Country("BT", "Bhutan", "+975", "BTN"),
    Country("BW", "Botswana", "+267", "BWP"),
    Country("BY", "Belarus", "+375", "BYN"),
    Country("BZ", "Belize", "+501", "BZD"),
    Country("CA", "Canada", "+1", "CAD"),
    Country("CD", "DR Congo", "+243", "CDF"),
    Country("CF", "Central African Republic", "+236", "XAF"),
    Country("CG", "Congo", "+242", "XAF"),
    Country("CH", "Switzerland", "+41", "CHF"),
    Country("CI", "Côte d'Ivoire", "+225", "XOF"),
    Country("CL", "Chile", "+56", "CLP"),
    Country("CM", "Cameroon", "+237", "XAF"),
    Country("CN", "China", "+86", "CNY"),
    Country("CO", "Colombia", "+57", "COP"),
    Country("CR", "Costa Rica", "+506", "CRC"),
    Country("CU", "Cuba", "+53", "CUP"),
    Country("CV", "Cape Verde", "+238", "CVE"),
    Country("CY", "Cyprus", "+357", "EUR"),
    Country("CZ", "Czechia", "+420", "CZK"),
    Country("DE", "Germany", "+49", "EUR"),
    Country("DJ", "Djibouti", "+253", "DJF"),
    Country("DK", "Denmark", "+45", "DKK"),
    Country("DO", "Dominican Republic", "+1809", "DOP"),
    Country("DZ", "Algeria", "+213", "DZD"),
    Country("EC", "Ecuador", "+593", "USD"),
    Country("EE", "Estonia", "+372", "EUR"),
    Country("EG", "Egypt", "+20", "EGP"),
    Country("ER", "Eritrea", "+291", "ERN"),
    Country("ES", "Spain", "+34", "EUR"),
    Country("ET", "Ethiopia", "+251", "ETB"),
    Country("FI", "Finland", "+358", "EUR"),
    Country("FJ", "Fiji", "+679", "FJD"),
    Country("FR", "France", "+33", "EUR"),
    Country("GA", "Gabon", "+241", "XAF"),
    Country("GB", "United Kingdom", "+44", "GBP"),
    Country("GD", "Grenada", "+1473", "XCD"),
    Country("GE", "Georgia", "+995", "GEL"),
    Country("GH", "Ghana", "+233", "GHS"),
    Country("GM", "Gambia", "+220", "GMD"),
    Country("GN", "Guinea", "+224", "GNF"),
    Country("GQ", "Equatorial Guinea", "+240", "XAF"),
    Country("GR", "Greece", "+30", "EUR"),
    Country("GT", "Guatemala", "+502", "GTQ"),
    Country("GY", "Guyana", "+592", "GYD"),
    Country("HK", "Hong Kong", "+852", "HKD"),
    Country("HN", "Honduras", "+504", "HNL"),
    Country("HR", "Croatia", "+385", "EUR"),
    Country("HT", "Haiti", "+509", "HTG"),
    Country("HU", "Hungary", "+36", "HUF"),
    Country("ID", "Indonesia", "+62", "IDR"),
    Country("IE", "Ireland", "+353", "EUR"),
    Country("IL", "Israel", "+972", "ILS"),
    Country("IN", "India", "+91", "INR"),
    Country("IQ", "Iraq", "+964", "IQD"),
    Country("IR", "Iran", "+98", "IRR"),
    Country("IS", "Iceland", "+354", "ISK"),
    Country("IT", "Italy", "+39", "EUR"),
    Country("JM", "Jamaica", "+1876", "JMD"),
    Country("JO", "Jordan", "+962", "JOD"),
    Country("JP", "Japan", "+81", "JPY"),
    Country("KE", "Kenya", "+254", "KES"),
    Country("KG", "Kyrgyzstan", "+996", "KGS"),
    Country("KH", "Cambodia", "+855", "KHR"),
    Country("KM", "Comoros", "+269", "KMF"),
    Country("KP", "North Korea", "+850", "KPW"),
    Country("KR", "South Korea", "+82", "KRW"),
    Country("KW", "Kuwait", "+965", "KWD"),
    Country("KY", "Cayman Islands", "+1345", "KYD"),
    Country("KZ", "Kazakhstan", "+7", "KZT"),
    Country("LA", "Laos", "+856", "LAK"),
    Country("LB", "Lebanon", "+961", "LBP"),
    Country("LK", "Sri Lanka", "+94", "LKR"),
    Country("LR", "Liberia", "+231", "LRD"),
    Country("LS", "Lesotho", "+266", "LSL"),
    Country("LT", "Lithuania", "+370", "EUR"),
    Country("LU", "Luxembourg", "+352", "EUR"),
    Country("LV", "Latvia", "+371", "EUR"),
    Country("LY", "Libya", "+218", "LYD"),
    Country("MA", "Morocco", "+212", "MAD"),
    Country("MD", "Moldova", "+373", "MDL"),
    Country("ME", "Montenegro", "+382", "EUR"),
    Country("MG", "Madagascar", "+261", "MGA"),
    Country("MK", "North Macedonia", "+389", "MKD"),
    Country("ML", "Mali", "+223", "XOF"),
    Country("MM", "Myanmar", "+95", "MMK"),
    Country("MN", "Mongolia", "+976", "MNT"),
    Country("MO", "Macao", "+853", "MOP"),
    Country("MR", "Mauritania", "+222", "MRU"),
    Country("MT", "Malta", "+356", "EUR"),
    Country("MU", "Mauritius", "+230", "MUR"),
    Country("MV", "Maldives", "+960", "MVR"),
    Country("MW", "Malawi", "+265", "MWK"),
    Country("MX", "Mexico", "+52", "MXN"),
    Country("MY", "Malaysia", "+60", "MYR"),
    Country("MZ", "Mozambique", "+258", "MZN"),
    Country("NA", "Namibia", "+264", "NAD"),
    Country("NE", "Niger", "+227", "XOF"),
    Country("NG", "Nigeria", "+234", "NGN"),
    Country("NI", "Nicaragua", "+505", "NIO"),
    Country("NL", "Netherlands", "+31", "EUR"),
    Country("NO", "Norway", "+47", "NOK"),
    Country("NP", "Nepal", "+977", "NPR"),
    Country("NZ", "New Zealand", "+64", "NZD"),
    Country("OM", "Oman", "+968", "OMR"),
    Country("PA", "Panama", "+507", "PAB"),
    Country("PE", "Peru", "+51", "PEN"),
    Country("PG", "Papua New Guinea", "+675", "PGK"),
    Country("PH", "Philippines", "+63", "PHP"),
    Country("PK", "Pakistan", "+92", "PKR"),
    Country("PL", "Poland", "+48", "PLN"),
    Country("PT", "Portugal", "+351", "EUR"),
    Country("PY", "Paraguay", "+595", "PYG"),
    Country("QA", "Qatar", "+974", "QAR"),
    Country("RO", "Romania", "+40", "RON"),
    Country("RS", "Serbia", "+381", "RSD"),
    Country("RU", "Russia", "+7", "RUB"),
    Country("RW", "Rwanda", "+250", "RWF"),
    Country("SA", "Saudi Arabia", "+966", "SAR"),
    Country("SB", "Solomon Islands", "+677", "SBD"),
    Country("SC", "Seychelles", "+248", "SCR"),
    Country("SD", "Sudan", "+249", "SDG"),
    Country("SE", "Sweden", "+46", "SEK"),
    Country("SG", "Singapore", "+65", "SGD"),
    Country("SI", "Slovenia", "+386", "EUR"),
    Country("SK", "Slovakia", "+421", "EUR"),
    Country("SL", "Sierra Leone", "+232", "SLE"),
    Country("SN", "Senegal", "+221", "XOF"),
    Country("SO", "Somalia", "+252", "SOS"),
    Country("SR", "Suriname", "+597", "SRD"),
    Country("SS", "South Sudan", "+211", "SSP"),
    Country("ST", "São Tomé and Príncipe", "+239", "STN"),
    Country("SV", "El Salvador", "+503", "USD"),
    Country("SY", "Syria", "+963", "SYP"),
    Country("SZ", "Eswatini", "+268", "SZL"),
    Country("TD", "Chad", "+235", "XAF"),
    Country("TG", "Togo", "+228", "XOF"),
    Country("TH", "Thailand", "+66", "THB"),
    Country("TJ", "Tajikistan", "+992", "TJS"),
    Country("TM", "Turkmenistan", "+993", "TMT"),
    Country("TN", "Tunisia", "+216", "TND"),
    Country("TO", "Tonga", "+676", "TOP"),
    Country("TR", "Türkiye", "+90", "TRY"),
    Country("TT", "Trinidad and Tobago", "+1868", "TTD"),
    Country("TW", "Taiwan", "+886", "TWD"),
    Country("TZ", "Tanzania", "+255", "TZS"),
    Country("UA", "Ukraine", "+380", "UAH"),
    Country("UG", "Uganda", "+256", "UGX"),
    Country("US", "United States", "+1", "USD"),
    Country("UY", "Uruguay", "+598", "UYU"),
    Country("UZ", "Uzbekistan", "+998", "UZS"),
    Country("VE", "Venezuela", "+58", "VES"),
    Country("VN", "Vietnam", "+84", "VND"),
    Country("VU", "Vanuatu", "+678", "VUV"),
    Country("WS", "Samoa", "+685", "WST"),
    Country("YE", "Yemen", "+967", "YER"),
    Country("ZA", "South Africa", "+27", "ZAR"),
    Country("ZM", "Zambia", "+260", "ZMW"),
    Country("ZW", "Zimbabwe", "+263", "ZWG"),
)

SUPPORTED: dict[str, Country] = {c.code: c for c in _TABLE}

#: The launch market, and what a profile gets when nobody has said.
#:
#: The same answer `accounts.User.country` has defaulted to since
#: onboarding was built, kept here so the app and the server read one
#: source rather than two literals.
DEFAULT_COUNTRY = "TZ"


def get(code: str | None) -> Country | None:
    """The country for [code], or None.

    **None rather than a default**, which is the opposite of
    `currencies.get` and deliberate: an unknown currency still has to
    render an amount somebody is looking at, and an unknown country has
    nothing to render. A caller that wants the launch market asks for it.
    """
    if not code:
        return None
    return SUPPORTED.get(code.upper())


def currency_for(code: str | None) -> str:
    """What a country suggests, falling back to the default currency.

    This is the whole of §2's *use the country selection to suggest an
    appropriate default currency*. It is a **suggestion**: nothing stores
    the result without the user having seen it in a field they can change.
    """
    found = get(code)
    return found.currency if found else currencies.DEFAULT_CURRENCY
