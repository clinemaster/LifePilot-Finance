import '../money/money.dart';

/// A country somebody can onboard from, and the currency it suggests.
///
/// ## Generated — do not hand-edit a row
///
/// Release 2 Phase L. This was five countries; §2 of the global-currency
/// directive asks for the world, so the table is now **generated from
/// `src/lifepilot/countries.py`** and held equal to it by
/// `tests/test_countries.py`. A country the client offers and the server
/// has never heard of is a bug nobody sees until somebody from that
/// country signs up.
///
/// The engine owns it because the country-to-currency map is a **rule**,
/// and Rule 1 puts rules there.
///
/// ## The suggestion is never a constraint
///
/// Selecting a country pre-fills the currency field instead of asking a
/// question somebody has already answered — and that is all it does. §2 is
/// explicit that country and preferred currency stay separate settings: a
/// Tanzanian who budgets in USD is a real case, not a mistake, and
/// `accounts.User` has held the two in separate columns since onboarding
/// was built.
class Country {
  const Country({
    required this.code,
    required this.name,
    required this.dialCode,
    required this.currencyCode,
  });

  /// ISO 3166-1 alpha-2.
  final String code;

  final String name;

  /// E.164 calling prefix, shown beside the phone field so somebody knows
  /// what format is expected.
  final String dialCode;

  /// The ISO 4217 code this country suggests.
  ///
  /// A **code**, not a `Currency`, which Phase L had to change: a
  /// `Country` is `const` and `Currency.byCode` is a lookup, so holding
  /// the object would have cost every country its const-ness. [currency]
  /// resolves it, so nothing that reads `country.currency` changed.
  final String currencyCode;

  /// The currency pre-selected when this country is chosen.
  Currency get currency => Currency.byCode(currencyCode);

  // --- GENERATED: tools/generate_dart_countries.py ----------------
  //
  // Everything to the END marker is rendered from
  // `src/lifepilot/countries.py`. Do not hand-edit a row: change the
  // engine's table and regenerate. `tests/test_countries.py` fails the
  // build on any drift between the two.

  static const Country tanzania = Country(code: 'TZ', name: 'Tanzania', dialCode: '+255', currencyCode: 'TZS');

  static const Country kenya = Country(code: 'KE', name: 'Kenya', dialCode: '+254', currencyCode: 'KES');

  static const Country unitedStates = Country(code: 'US', name: 'United States', dialCode: '+1', currencyCode: 'USD');

  static const Country unitedKingdom = Country(code: 'GB', name: 'United Kingdom', dialCode: '+44', currencyCode: 'GBP');

  static const Country germany = Country(code: 'DE', name: 'Germany', dialCode: '+49', currencyCode: 'EUR');

  /// Every country, by code.
  ///
  /// Ordered by **code**, which is not the order a person should see
  /// them in — [offered] puts the launch market first and sorts the
  /// rest by name. Sorting the table itself is what lets a test check
  /// it is sorted, which is the cheap guard against a duplicate row.
  static const List<Country> supported = [
    Country(code: 'AD', name: 'Andorra', dialCode: '+376', currencyCode: 'EUR'),
    Country(code: 'AE', name: 'United Arab Emirates', dialCode: '+971', currencyCode: 'AED'),
    Country(code: 'AF', name: 'Afghanistan', dialCode: '+93', currencyCode: 'AFN'),
    Country(code: 'AG', name: 'Antigua and Barbuda', dialCode: '+1268', currencyCode: 'XCD'),
    Country(code: 'AL', name: 'Albania', dialCode: '+355', currencyCode: 'ALL'),
    Country(code: 'AM', name: 'Armenia', dialCode: '+374', currencyCode: 'AMD'),
    Country(code: 'AO', name: 'Angola', dialCode: '+244', currencyCode: 'AOA'),
    Country(code: 'AR', name: 'Argentina', dialCode: '+54', currencyCode: 'ARS'),
    Country(code: 'AT', name: 'Austria', dialCode: '+43', currencyCode: 'EUR'),
    Country(code: 'AU', name: 'Australia', dialCode: '+61', currencyCode: 'AUD'),
    Country(code: 'AW', name: 'Aruba', dialCode: '+297', currencyCode: 'AWG'),
    Country(code: 'AZ', name: 'Azerbaijan', dialCode: '+994', currencyCode: 'AZN'),
    Country(code: 'BA', name: 'Bosnia and Herzegovina', dialCode: '+387', currencyCode: 'BAM'),
    Country(code: 'BB', name: 'Barbados', dialCode: '+1246', currencyCode: 'BBD'),
    Country(code: 'BD', name: 'Bangladesh', dialCode: '+880', currencyCode: 'BDT'),
    Country(code: 'BE', name: 'Belgium', dialCode: '+32', currencyCode: 'EUR'),
    Country(code: 'BF', name: 'Burkina Faso', dialCode: '+226', currencyCode: 'XOF'),
    Country(code: 'BG', name: 'Bulgaria', dialCode: '+359', currencyCode: 'BGN'),
    Country(code: 'BH', name: 'Bahrain', dialCode: '+973', currencyCode: 'BHD'),
    Country(code: 'BI', name: 'Burundi', dialCode: '+257', currencyCode: 'BIF'),
    Country(code: 'BJ', name: 'Benin', dialCode: '+229', currencyCode: 'XOF'),
    Country(code: 'BM', name: 'Bermuda', dialCode: '+1441', currencyCode: 'BMD'),
    Country(code: 'BN', name: 'Brunei', dialCode: '+673', currencyCode: 'BND'),
    Country(code: 'BO', name: 'Bolivia', dialCode: '+591', currencyCode: 'BOB'),
    Country(code: 'BR', name: 'Brazil', dialCode: '+55', currencyCode: 'BRL'),
    Country(code: 'BS', name: 'Bahamas', dialCode: '+1242', currencyCode: 'BSD'),
    Country(code: 'BT', name: 'Bhutan', dialCode: '+975', currencyCode: 'BTN'),
    Country(code: 'BW', name: 'Botswana', dialCode: '+267', currencyCode: 'BWP'),
    Country(code: 'BY', name: 'Belarus', dialCode: '+375', currencyCode: 'BYN'),
    Country(code: 'BZ', name: 'Belize', dialCode: '+501', currencyCode: 'BZD'),
    Country(code: 'CA', name: 'Canada', dialCode: '+1', currencyCode: 'CAD'),
    Country(code: 'CD', name: 'DR Congo', dialCode: '+243', currencyCode: 'CDF'),
    Country(code: 'CF', name: 'Central African Republic', dialCode: '+236', currencyCode: 'XAF'),
    Country(code: 'CG', name: 'Congo', dialCode: '+242', currencyCode: 'XAF'),
    Country(code: 'CH', name: 'Switzerland', dialCode: '+41', currencyCode: 'CHF'),
    Country(code: 'CI', name: "Côte d'Ivoire", dialCode: '+225', currencyCode: 'XOF'),
    Country(code: 'CL', name: 'Chile', dialCode: '+56', currencyCode: 'CLP'),
    Country(code: 'CM', name: 'Cameroon', dialCode: '+237', currencyCode: 'XAF'),
    Country(code: 'CN', name: 'China', dialCode: '+86', currencyCode: 'CNY'),
    Country(code: 'CO', name: 'Colombia', dialCode: '+57', currencyCode: 'COP'),
    Country(code: 'CR', name: 'Costa Rica', dialCode: '+506', currencyCode: 'CRC'),
    Country(code: 'CU', name: 'Cuba', dialCode: '+53', currencyCode: 'CUP'),
    Country(code: 'CV', name: 'Cape Verde', dialCode: '+238', currencyCode: 'CVE'),
    Country(code: 'CY', name: 'Cyprus', dialCode: '+357', currencyCode: 'EUR'),
    Country(code: 'CZ', name: 'Czechia', dialCode: '+420', currencyCode: 'CZK'),
    germany,
    Country(code: 'DJ', name: 'Djibouti', dialCode: '+253', currencyCode: 'DJF'),
    Country(code: 'DK', name: 'Denmark', dialCode: '+45', currencyCode: 'DKK'),
    Country(code: 'DO', name: 'Dominican Republic', dialCode: '+1809', currencyCode: 'DOP'),
    Country(code: 'DZ', name: 'Algeria', dialCode: '+213', currencyCode: 'DZD'),
    Country(code: 'EC', name: 'Ecuador', dialCode: '+593', currencyCode: 'USD'),
    Country(code: 'EE', name: 'Estonia', dialCode: '+372', currencyCode: 'EUR'),
    Country(code: 'EG', name: 'Egypt', dialCode: '+20', currencyCode: 'EGP'),
    Country(code: 'ER', name: 'Eritrea', dialCode: '+291', currencyCode: 'ERN'),
    Country(code: 'ES', name: 'Spain', dialCode: '+34', currencyCode: 'EUR'),
    Country(code: 'ET', name: 'Ethiopia', dialCode: '+251', currencyCode: 'ETB'),
    Country(code: 'FI', name: 'Finland', dialCode: '+358', currencyCode: 'EUR'),
    Country(code: 'FJ', name: 'Fiji', dialCode: '+679', currencyCode: 'FJD'),
    Country(code: 'FR', name: 'France', dialCode: '+33', currencyCode: 'EUR'),
    Country(code: 'GA', name: 'Gabon', dialCode: '+241', currencyCode: 'XAF'),
    unitedKingdom,
    Country(code: 'GD', name: 'Grenada', dialCode: '+1473', currencyCode: 'XCD'),
    Country(code: 'GE', name: 'Georgia', dialCode: '+995', currencyCode: 'GEL'),
    Country(code: 'GH', name: 'Ghana', dialCode: '+233', currencyCode: 'GHS'),
    Country(code: 'GM', name: 'Gambia', dialCode: '+220', currencyCode: 'GMD'),
    Country(code: 'GN', name: 'Guinea', dialCode: '+224', currencyCode: 'GNF'),
    Country(code: 'GQ', name: 'Equatorial Guinea', dialCode: '+240', currencyCode: 'XAF'),
    Country(code: 'GR', name: 'Greece', dialCode: '+30', currencyCode: 'EUR'),
    Country(code: 'GT', name: 'Guatemala', dialCode: '+502', currencyCode: 'GTQ'),
    Country(code: 'GY', name: 'Guyana', dialCode: '+592', currencyCode: 'GYD'),
    Country(code: 'HK', name: 'Hong Kong', dialCode: '+852', currencyCode: 'HKD'),
    Country(code: 'HN', name: 'Honduras', dialCode: '+504', currencyCode: 'HNL'),
    Country(code: 'HR', name: 'Croatia', dialCode: '+385', currencyCode: 'EUR'),
    Country(code: 'HT', name: 'Haiti', dialCode: '+509', currencyCode: 'HTG'),
    Country(code: 'HU', name: 'Hungary', dialCode: '+36', currencyCode: 'HUF'),
    Country(code: 'ID', name: 'Indonesia', dialCode: '+62', currencyCode: 'IDR'),
    Country(code: 'IE', name: 'Ireland', dialCode: '+353', currencyCode: 'EUR'),
    Country(code: 'IL', name: 'Israel', dialCode: '+972', currencyCode: 'ILS'),
    Country(code: 'IN', name: 'India', dialCode: '+91', currencyCode: 'INR'),
    Country(code: 'IQ', name: 'Iraq', dialCode: '+964', currencyCode: 'IQD'),
    Country(code: 'IR', name: 'Iran', dialCode: '+98', currencyCode: 'IRR'),
    Country(code: 'IS', name: 'Iceland', dialCode: '+354', currencyCode: 'ISK'),
    Country(code: 'IT', name: 'Italy', dialCode: '+39', currencyCode: 'EUR'),
    Country(code: 'JM', name: 'Jamaica', dialCode: '+1876', currencyCode: 'JMD'),
    Country(code: 'JO', name: 'Jordan', dialCode: '+962', currencyCode: 'JOD'),
    Country(code: 'JP', name: 'Japan', dialCode: '+81', currencyCode: 'JPY'),
    kenya,
    Country(code: 'KG', name: 'Kyrgyzstan', dialCode: '+996', currencyCode: 'KGS'),
    Country(code: 'KH', name: 'Cambodia', dialCode: '+855', currencyCode: 'KHR'),
    Country(code: 'KM', name: 'Comoros', dialCode: '+269', currencyCode: 'KMF'),
    Country(code: 'KP', name: 'North Korea', dialCode: '+850', currencyCode: 'KPW'),
    Country(code: 'KR', name: 'South Korea', dialCode: '+82', currencyCode: 'KRW'),
    Country(code: 'KW', name: 'Kuwait', dialCode: '+965', currencyCode: 'KWD'),
    Country(code: 'KY', name: 'Cayman Islands', dialCode: '+1345', currencyCode: 'KYD'),
    Country(code: 'KZ', name: 'Kazakhstan', dialCode: '+7', currencyCode: 'KZT'),
    Country(code: 'LA', name: 'Laos', dialCode: '+856', currencyCode: 'LAK'),
    Country(code: 'LB', name: 'Lebanon', dialCode: '+961', currencyCode: 'LBP'),
    Country(code: 'LK', name: 'Sri Lanka', dialCode: '+94', currencyCode: 'LKR'),
    Country(code: 'LR', name: 'Liberia', dialCode: '+231', currencyCode: 'LRD'),
    Country(code: 'LS', name: 'Lesotho', dialCode: '+266', currencyCode: 'LSL'),
    Country(code: 'LT', name: 'Lithuania', dialCode: '+370', currencyCode: 'EUR'),
    Country(code: 'LU', name: 'Luxembourg', dialCode: '+352', currencyCode: 'EUR'),
    Country(code: 'LV', name: 'Latvia', dialCode: '+371', currencyCode: 'EUR'),
    Country(code: 'LY', name: 'Libya', dialCode: '+218', currencyCode: 'LYD'),
    Country(code: 'MA', name: 'Morocco', dialCode: '+212', currencyCode: 'MAD'),
    Country(code: 'MD', name: 'Moldova', dialCode: '+373', currencyCode: 'MDL'),
    Country(code: 'ME', name: 'Montenegro', dialCode: '+382', currencyCode: 'EUR'),
    Country(code: 'MG', name: 'Madagascar', dialCode: '+261', currencyCode: 'MGA'),
    Country(code: 'MK', name: 'North Macedonia', dialCode: '+389', currencyCode: 'MKD'),
    Country(code: 'ML', name: 'Mali', dialCode: '+223', currencyCode: 'XOF'),
    Country(code: 'MM', name: 'Myanmar', dialCode: '+95', currencyCode: 'MMK'),
    Country(code: 'MN', name: 'Mongolia', dialCode: '+976', currencyCode: 'MNT'),
    Country(code: 'MO', name: 'Macao', dialCode: '+853', currencyCode: 'MOP'),
    Country(code: 'MR', name: 'Mauritania', dialCode: '+222', currencyCode: 'MRU'),
    Country(code: 'MT', name: 'Malta', dialCode: '+356', currencyCode: 'EUR'),
    Country(code: 'MU', name: 'Mauritius', dialCode: '+230', currencyCode: 'MUR'),
    Country(code: 'MV', name: 'Maldives', dialCode: '+960', currencyCode: 'MVR'),
    Country(code: 'MW', name: 'Malawi', dialCode: '+265', currencyCode: 'MWK'),
    Country(code: 'MX', name: 'Mexico', dialCode: '+52', currencyCode: 'MXN'),
    Country(code: 'MY', name: 'Malaysia', dialCode: '+60', currencyCode: 'MYR'),
    Country(code: 'MZ', name: 'Mozambique', dialCode: '+258', currencyCode: 'MZN'),
    Country(code: 'NA', name: 'Namibia', dialCode: '+264', currencyCode: 'NAD'),
    Country(code: 'NE', name: 'Niger', dialCode: '+227', currencyCode: 'XOF'),
    Country(code: 'NG', name: 'Nigeria', dialCode: '+234', currencyCode: 'NGN'),
    Country(code: 'NI', name: 'Nicaragua', dialCode: '+505', currencyCode: 'NIO'),
    Country(code: 'NL', name: 'Netherlands', dialCode: '+31', currencyCode: 'EUR'),
    Country(code: 'NO', name: 'Norway', dialCode: '+47', currencyCode: 'NOK'),
    Country(code: 'NP', name: 'Nepal', dialCode: '+977', currencyCode: 'NPR'),
    Country(code: 'NZ', name: 'New Zealand', dialCode: '+64', currencyCode: 'NZD'),
    Country(code: 'OM', name: 'Oman', dialCode: '+968', currencyCode: 'OMR'),
    Country(code: 'PA', name: 'Panama', dialCode: '+507', currencyCode: 'PAB'),
    Country(code: 'PE', name: 'Peru', dialCode: '+51', currencyCode: 'PEN'),
    Country(code: 'PG', name: 'Papua New Guinea', dialCode: '+675', currencyCode: 'PGK'),
    Country(code: 'PH', name: 'Philippines', dialCode: '+63', currencyCode: 'PHP'),
    Country(code: 'PK', name: 'Pakistan', dialCode: '+92', currencyCode: 'PKR'),
    Country(code: 'PL', name: 'Poland', dialCode: '+48', currencyCode: 'PLN'),
    Country(code: 'PT', name: 'Portugal', dialCode: '+351', currencyCode: 'EUR'),
    Country(code: 'PY', name: 'Paraguay', dialCode: '+595', currencyCode: 'PYG'),
    Country(code: 'QA', name: 'Qatar', dialCode: '+974', currencyCode: 'QAR'),
    Country(code: 'RO', name: 'Romania', dialCode: '+40', currencyCode: 'RON'),
    Country(code: 'RS', name: 'Serbia', dialCode: '+381', currencyCode: 'RSD'),
    Country(code: 'RU', name: 'Russia', dialCode: '+7', currencyCode: 'RUB'),
    Country(code: 'RW', name: 'Rwanda', dialCode: '+250', currencyCode: 'RWF'),
    Country(code: 'SA', name: 'Saudi Arabia', dialCode: '+966', currencyCode: 'SAR'),
    Country(code: 'SB', name: 'Solomon Islands', dialCode: '+677', currencyCode: 'SBD'),
    Country(code: 'SC', name: 'Seychelles', dialCode: '+248', currencyCode: 'SCR'),
    Country(code: 'SD', name: 'Sudan', dialCode: '+249', currencyCode: 'SDG'),
    Country(code: 'SE', name: 'Sweden', dialCode: '+46', currencyCode: 'SEK'),
    Country(code: 'SG', name: 'Singapore', dialCode: '+65', currencyCode: 'SGD'),
    Country(code: 'SI', name: 'Slovenia', dialCode: '+386', currencyCode: 'EUR'),
    Country(code: 'SK', name: 'Slovakia', dialCode: '+421', currencyCode: 'EUR'),
    Country(code: 'SL', name: 'Sierra Leone', dialCode: '+232', currencyCode: 'SLE'),
    Country(code: 'SN', name: 'Senegal', dialCode: '+221', currencyCode: 'XOF'),
    Country(code: 'SO', name: 'Somalia', dialCode: '+252', currencyCode: 'SOS'),
    Country(code: 'SR', name: 'Suriname', dialCode: '+597', currencyCode: 'SRD'),
    Country(code: 'SS', name: 'South Sudan', dialCode: '+211', currencyCode: 'SSP'),
    Country(code: 'ST', name: 'São Tomé and Príncipe', dialCode: '+239', currencyCode: 'STN'),
    Country(code: 'SV', name: 'El Salvador', dialCode: '+503', currencyCode: 'USD'),
    Country(code: 'SY', name: 'Syria', dialCode: '+963', currencyCode: 'SYP'),
    Country(code: 'SZ', name: 'Eswatini', dialCode: '+268', currencyCode: 'SZL'),
    Country(code: 'TD', name: 'Chad', dialCode: '+235', currencyCode: 'XAF'),
    Country(code: 'TG', name: 'Togo', dialCode: '+228', currencyCode: 'XOF'),
    Country(code: 'TH', name: 'Thailand', dialCode: '+66', currencyCode: 'THB'),
    Country(code: 'TJ', name: 'Tajikistan', dialCode: '+992', currencyCode: 'TJS'),
    Country(code: 'TM', name: 'Turkmenistan', dialCode: '+993', currencyCode: 'TMT'),
    Country(code: 'TN', name: 'Tunisia', dialCode: '+216', currencyCode: 'TND'),
    Country(code: 'TO', name: 'Tonga', dialCode: '+676', currencyCode: 'TOP'),
    Country(code: 'TR', name: 'Türkiye', dialCode: '+90', currencyCode: 'TRY'),
    Country(code: 'TT', name: 'Trinidad and Tobago', dialCode: '+1868', currencyCode: 'TTD'),
    Country(code: 'TW', name: 'Taiwan', dialCode: '+886', currencyCode: 'TWD'),
    tanzania,
    Country(code: 'UA', name: 'Ukraine', dialCode: '+380', currencyCode: 'UAH'),
    Country(code: 'UG', name: 'Uganda', dialCode: '+256', currencyCode: 'UGX'),
    unitedStates,
    Country(code: 'UY', name: 'Uruguay', dialCode: '+598', currencyCode: 'UYU'),
    Country(code: 'UZ', name: 'Uzbekistan', dialCode: '+998', currencyCode: 'UZS'),
    Country(code: 'VE', name: 'Venezuela', dialCode: '+58', currencyCode: 'VES'),
    Country(code: 'VN', name: 'Vietnam', dialCode: '+84', currencyCode: 'VND'),
    Country(code: 'VU', name: 'Vanuatu', dialCode: '+678', currencyCode: 'VUV'),
    Country(code: 'WS', name: 'Samoa', dialCode: '+685', currencyCode: 'WST'),
    Country(code: 'YE', name: 'Yemen', dialCode: '+967', currencyCode: 'YER'),
    Country(code: 'ZA', name: 'South Africa', dialCode: '+27', currencyCode: 'ZAR'),
    Country(code: 'ZM', name: 'Zambia', dialCode: '+260', currencyCode: 'ZMW'),
    Country(code: 'ZW', name: 'Zimbabwe', dialCode: '+263', currencyCode: 'ZWG'),
  ];

  // --- END GENERATED ---------------------------------------------

  /// The market the app ships into first, and the default selection.
  static const Country initial = tanzania;

  /// The country for [code], or null.
  ///
  /// Null rather than the default, matching `countries.get` on the server:
  /// an unknown country has nothing to render, where an unknown currency
  /// still has an amount somebody is looking at.
  static Country? byCode(String? code) {
    if (code == null || code.isEmpty) return null;
    final wanted = code.toUpperCase();
    for (final country in supported) {
      if (country.code == wanted) return country;
    }
    return null;
  }

  /// The list a human should see: the launch market, then by name.
  static List<Country> get offered {
    final rest = [...supported]..removeWhere((one) => one.code == initial.code);
    rest.sort((a, b) => a.name.compareTo(b.name));
    return [initial, ...rest];
  }

  @override
  bool operator ==(Object other) => other is Country && other.code == code;

  @override
  int get hashCode => code.hashCode;

  @override
  String toString() => code;
}
