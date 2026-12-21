/// Money for display.
///
/// ## The rule this file exists to enforce
///
/// LifePilot has exactly one financial engine, and it is the Python backend
/// (`docs/PROPOSED_SYSTEM_ARCHITECTURE.md`, Rule 1). The app formats figures;
/// it never computes them. So [Money] carries an integer minor-unit amount
/// and knows how to render it — and deliberately has **no `+`, `-`, `*` or
/// `/` operator**. A developer who tries to total a list of amounts on the
/// client finds no API to do it with, which is the point.
///
/// Amounts are integer **minor units** (cents, or whole shillings where the
/// currency has no subunit), matching the backend's `*_cents` contract
/// (Rule 2). `double` is never used for money: binary floating point cannot
/// represent 0.10 exactly, and a cent of drift in a ledger is a defect.
library;

/// A currency, with the formatting facts the UI needs.
///
/// Tanzania ships first, so TZS is the default — and TZS matters here beyond
/// the symbol: the shilling is quoted in **whole units**, so [decimalDigits]
/// is 0. An app that renders "TSh 12,500.00" looks like it was localised by
/// someone who has never seen a Tanzanian price tag.
class Currency {
  const Currency({
    required this.code,
    required this.symbol,
    required this.decimalDigits,
    this.name = '',
    this.symbolOnLeft = true,
    this.spaceBetweenSymbolAndAmount = true,
  });

  /// ISO 4217 code, e.g. `TZS`.
  final String code;

  /// Display symbol, e.g. `TSh`.
  final String symbol;

  /// Fractional digits, from ISO 4217: **0** for TZS, JPY and the CFA
  /// francs, **2** for most, **3** for the Gulf dinars.
  ///
  /// Assuming two everywhere is a factor-of-ten error on seventeen of the
  /// currencies in [supported], which is why this travels with every
  /// amount on the wire as `currency_digits`.
  final int decimalDigits;

  /// The currency's English name, for a picker somebody searches.
  ///
  /// Release 2 Phase L. A code-only picker over 155 currencies is one
  /// nobody can use: *Naira* is findable and *NGN* is a thing you already
  /// have to know. English, and deliberately not translated — a currency's
  /// name is close to a proper noun, and 155 of them in two languages is
  /// 310 strings nobody would check. [CurrencyField.nameFor] still prefers
  /// a translated name where the app has one.
  final String name;

  final bool symbolOnLeft;
  final bool spaceBetweenSymbolAndAmount;

  // --- GENERATED: tools/generate_dart_currencies.py ---------------
  //
  // Everything to the END marker is rendered from
  // `src/lifepilot/currencies.py`. Do not hand-edit a row: change the
  // engine's table and regenerate. `tests/test_countries.py` fails the
  // build on any drift between the two.

  /// The five this product shipped with, and the only ones named here.
  ///
  /// `const`, not `final`, and that is load-bearing: `Money`'s
  /// constructor defaults its currency to `Currency.tzs`, and a default
  /// value has to be a compile-time constant.
  ///
  /// They are **referenced** from [supported] rather than declared a
  /// second time, so every currency in this file has one literal.
  static const Currency tzs = Currency(code: 'TZS', symbol: 'TSh', decimalDigits: 0, name: 'Tanzanian Shilling');

  static const Currency kes = Currency(code: 'KES', symbol: 'KSh', decimalDigits: 2, name: 'Kenyan Shilling');

  static const Currency usd = Currency(code: 'USD', symbol: r'$', decimalDigits: 2, name: 'US Dollar', spaceBetweenSymbolAndAmount: false);

  static const Currency eur = Currency(code: 'EUR', symbol: '€', decimalDigits: 2, name: 'Euro', spaceBetweenSymbolAndAmount: false);

  static const Currency gbp = Currency(code: 'GBP', symbol: '£', decimalDigits: 2, name: 'British Pound', spaceBetweenSymbolAndAmount: false);

  /// Every currency this app knows, which is the whole of ISO 4217.
  ///
  /// Release 2 Phase L. This was five until then, under a comment
  /// calling the list "the whole extent of adding a currency to the
  /// UI" — true, and the reason somebody in Lagos or Osaka could not
  /// record what they actually hold.
  ///
  /// Sorted **by code**, which is what lets a test catch a duplicate
  /// row — and is not an order anybody should scroll, since it puts
  /// AED first and TZS between TRY and UAH. [offered] is the order a
  /// person sees.
  ///
  /// It is a **catalogue, not a menu**: 155 entries in a dropdown is
  /// not a picker, which is why `CurrencyField` searches it. Eight
  /// other call sites read it as a lookup table, which is what it is
  /// for.
  static const List<Currency> supported = [
    Currency(code: 'AED', symbol: 'د.إ', decimalDigits: 2, name: 'UAE Dirham'),
    Currency(code: 'AFN', symbol: '؋', decimalDigits: 2, name: 'Afghan Afghani', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'ALL', symbol: 'L', decimalDigits: 2, name: 'Albanian Lek'),
    Currency(code: 'AMD', symbol: '֏', decimalDigits: 2, name: 'Armenian Dram', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'ANG', symbol: 'ƒ', decimalDigits: 2, name: 'Netherlands Antillean Guilder'),
    Currency(code: 'AOA', symbol: 'Kz', decimalDigits: 2, name: 'Angolan Kwanza'),
    Currency(code: 'ARS', symbol: r'$', decimalDigits: 2, name: 'Argentine Peso', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'AUD', symbol: r'A$', decimalDigits: 2, name: 'Australian Dollar', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'AWG', symbol: 'ƒ', decimalDigits: 2, name: 'Aruban Florin'),
    Currency(code: 'AZN', symbol: '₼', decimalDigits: 2, name: 'Azerbaijani Manat', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'BAM', symbol: 'KM', decimalDigits: 2, name: 'Bosnia-Herzegovina Convertible Mark'),
    Currency(code: 'BBD', symbol: r'Bds$', decimalDigits: 2, name: 'Barbadian Dollar'),
    Currency(code: 'BDT', symbol: '৳', decimalDigits: 2, name: 'Bangladeshi Taka', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'BGN', symbol: 'лв', decimalDigits: 2, name: 'Bulgarian Lev'),
    Currency(code: 'BHD', symbol: '.د.ب', decimalDigits: 3, name: 'Bahraini Dinar'),
    Currency(code: 'BIF', symbol: 'FBu', decimalDigits: 0, name: 'Burundian Franc'),
    Currency(code: 'BMD', symbol: r'BD$', decimalDigits: 2, name: 'Bermudian Dollar'),
    Currency(code: 'BND', symbol: r'B$', decimalDigits: 2, name: 'Brunei Dollar', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'BOB', symbol: 'Bs', decimalDigits: 2, name: 'Bolivian Boliviano'),
    Currency(code: 'BRL', symbol: r'R$', decimalDigits: 2, name: 'Brazilian Real', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'BSD', symbol: r'B$', decimalDigits: 2, name: 'Bahamian Dollar', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'BTN', symbol: 'Nu.', decimalDigits: 2, name: 'Bhutanese Ngultrum'),
    Currency(code: 'BWP', symbol: 'P', decimalDigits: 2, name: 'Botswanan Pula'),
    Currency(code: 'BYN', symbol: 'Br', decimalDigits: 2, name: 'Belarusian Ruble'),
    Currency(code: 'BZD', symbol: r'BZ$', decimalDigits: 2, name: 'Belize Dollar'),
    Currency(code: 'CAD', symbol: r'C$', decimalDigits: 2, name: 'Canadian Dollar', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'CDF', symbol: 'FC', decimalDigits: 2, name: 'Congolese Franc'),
    Currency(code: 'CHF', symbol: 'CHF', decimalDigits: 2, name: 'Swiss Franc'),
    Currency(code: 'CLP', symbol: r'$', decimalDigits: 0, name: 'Chilean Peso', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'CNY', symbol: '¥', decimalDigits: 2, name: 'Chinese Yuan', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'COP', symbol: r'$', decimalDigits: 2, name: 'Colombian Peso', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'CRC', symbol: '₡', decimalDigits: 2, name: 'Costa Rican Colón', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'CUP', symbol: r'$', decimalDigits: 2, name: 'Cuban Peso', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'CVE', symbol: r'$', decimalDigits: 2, name: 'Cape Verdean Escudo', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'CZK', symbol: 'Kč', decimalDigits: 2, name: 'Czech Koruna'),
    Currency(code: 'DJF', symbol: 'Fdj', decimalDigits: 0, name: 'Djiboutian Franc'),
    Currency(code: 'DKK', symbol: 'kr', decimalDigits: 2, name: 'Danish Krone'),
    Currency(code: 'DOP', symbol: r'RD$', decimalDigits: 2, name: 'Dominican Peso'),
    Currency(code: 'DZD', symbol: 'د.ج', decimalDigits: 2, name: 'Algerian Dinar'),
    Currency(code: 'EGP', symbol: 'E£', decimalDigits: 2, name: 'Egyptian Pound', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'ERN', symbol: 'Nfk', decimalDigits: 2, name: 'Eritrean Nakfa'),
    Currency(code: 'ETB', symbol: 'Br', decimalDigits: 2, name: 'Ethiopian Birr'),
    eur,
    Currency(code: 'FJD', symbol: r'FJ$', decimalDigits: 2, name: 'Fijian Dollar'),
    Currency(code: 'FKP', symbol: '£', decimalDigits: 2, name: 'Falkland Islands Pound', spaceBetweenSymbolAndAmount: false),
    gbp,
    Currency(code: 'GEL', symbol: '₾', decimalDigits: 2, name: 'Georgian Lari', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'GHS', symbol: 'GH₵', decimalDigits: 2, name: 'Ghanaian Cedi'),
    Currency(code: 'GIP', symbol: '£', decimalDigits: 2, name: 'Gibraltar Pound', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'GMD', symbol: 'D', decimalDigits: 2, name: 'Gambian Dalasi'),
    Currency(code: 'GNF', symbol: 'FG', decimalDigits: 0, name: 'Guinean Franc'),
    Currency(code: 'GTQ', symbol: 'Q', decimalDigits: 2, name: 'Guatemalan Quetzal'),
    Currency(code: 'GYD', symbol: r'G$', decimalDigits: 2, name: 'Guyanaese Dollar', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'HKD', symbol: r'HK$', decimalDigits: 2, name: 'Hong Kong Dollar'),
    Currency(code: 'HNL', symbol: 'L', decimalDigits: 2, name: 'Honduran Lempira'),
    Currency(code: 'HTG', symbol: 'G', decimalDigits: 2, name: 'Haitian Gourde'),
    Currency(code: 'HUF', symbol: 'Ft', decimalDigits: 2, name: 'Hungarian Forint'),
    Currency(code: 'IDR', symbol: 'Rp', decimalDigits: 2, name: 'Indonesian Rupiah'),
    Currency(code: 'ILS', symbol: '₪', decimalDigits: 2, name: 'Israeli New Shekel', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'INR', symbol: '₹', decimalDigits: 2, name: 'Indian Rupee', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'IQD', symbol: 'ع.د', decimalDigits: 3, name: 'Iraqi Dinar'),
    Currency(code: 'IRR', symbol: '﷼', decimalDigits: 2, name: 'Iranian Rial', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'ISK', symbol: 'kr', decimalDigits: 0, name: 'Icelandic Króna'),
    Currency(code: 'JMD', symbol: r'J$', decimalDigits: 2, name: 'Jamaican Dollar', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'JOD', symbol: 'د.ا', decimalDigits: 3, name: 'Jordanian Dinar'),
    Currency(code: 'JPY', symbol: '¥', decimalDigits: 0, name: 'Japanese Yen', spaceBetweenSymbolAndAmount: false),
    kes,
    Currency(code: 'KGS', symbol: 'с', decimalDigits: 2, name: 'Kyrgystani Som'),
    Currency(code: 'KHR', symbol: '៛', decimalDigits: 2, name: 'Cambodian Riel', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'KMF', symbol: 'CF', decimalDigits: 0, name: 'Comorian Franc'),
    Currency(code: 'KPW', symbol: '₩', decimalDigits: 2, name: 'North Korean Won', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'KRW', symbol: '₩', decimalDigits: 0, name: 'South Korean Won', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'KWD', symbol: 'د.ك', decimalDigits: 3, name: 'Kuwaiti Dinar'),
    Currency(code: 'KYD', symbol: r'CI$', decimalDigits: 2, name: 'Cayman Islands Dollar'),
    Currency(code: 'KZT', symbol: '₸', decimalDigits: 2, name: 'Kazakhstani Tenge', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'LAK', symbol: '₭', decimalDigits: 2, name: 'Laotian Kip', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'LBP', symbol: 'ل.ل', decimalDigits: 2, name: 'Lebanese Pound'),
    Currency(code: 'LKR', symbol: 'Rs', decimalDigits: 2, name: 'Sri Lankan Rupee'),
    Currency(code: 'LRD', symbol: r'L$', decimalDigits: 2, name: 'Liberian Dollar', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'LSL', symbol: 'L', decimalDigits: 2, name: 'Lesotho Loti'),
    Currency(code: 'LYD', symbol: 'ل.د', decimalDigits: 3, name: 'Libyan Dinar'),
    Currency(code: 'MAD', symbol: 'د.م.', decimalDigits: 2, name: 'Moroccan Dirham'),
    Currency(code: 'MDL', symbol: 'L', decimalDigits: 2, name: 'Moldovan Leu'),
    Currency(code: 'MGA', symbol: 'Ar', decimalDigits: 2, name: 'Malagasy Ariary'),
    Currency(code: 'MKD', symbol: 'ден', decimalDigits: 2, name: 'Macedonian Denar'),
    Currency(code: 'MMK', symbol: 'K', decimalDigits: 2, name: 'Myanmar Kyat'),
    Currency(code: 'MNT', symbol: '₮', decimalDigits: 2, name: 'Mongolian Tugrik', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'MOP', symbol: r'MOP$', decimalDigits: 2, name: 'Macanese Pataca'),
    Currency(code: 'MRU', symbol: 'UM', decimalDigits: 2, name: 'Mauritanian Ouguiya'),
    Currency(code: 'MUR', symbol: '₨', decimalDigits: 2, name: 'Mauritian Rupee', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'MVR', symbol: '.ރ', decimalDigits: 2, name: 'Maldivian Rufiyaa', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'MWK', symbol: 'MK', decimalDigits: 2, name: 'Malawian Kwacha'),
    Currency(code: 'MXN', symbol: r'$', decimalDigits: 2, name: 'Mexican Peso', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'MYR', symbol: 'RM', decimalDigits: 2, name: 'Malaysian Ringgit'),
    Currency(code: 'MZN', symbol: 'MT', decimalDigits: 2, name: 'Mozambican Metical'),
    Currency(code: 'NAD', symbol: r'N$', decimalDigits: 2, name: 'Namibian Dollar', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'NGN', symbol: '₦', decimalDigits: 2, name: 'Nigerian Naira', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'NIO', symbol: r'C$', decimalDigits: 2, name: 'Nicaraguan Córdoba', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'NOK', symbol: 'kr', decimalDigits: 2, name: 'Norwegian Krone'),
    Currency(code: 'NPR', symbol: '₨', decimalDigits: 2, name: 'Nepalese Rupee', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'NZD', symbol: r'NZ$', decimalDigits: 2, name: 'New Zealand Dollar'),
    Currency(code: 'OMR', symbol: 'ر.ع.', decimalDigits: 3, name: 'Omani Rial'),
    Currency(code: 'PAB', symbol: 'B/.', decimalDigits: 2, name: 'Panamanian Balboa'),
    Currency(code: 'PEN', symbol: 'S/', decimalDigits: 2, name: 'Peruvian Sol', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'PGK', symbol: 'K', decimalDigits: 2, name: 'Papua New Guinean Kina'),
    Currency(code: 'PHP', symbol: '₱', decimalDigits: 2, name: 'Philippine Peso', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'PKR', symbol: '₨', decimalDigits: 2, name: 'Pakistani Rupee', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'PLN', symbol: 'zł', decimalDigits: 2, name: 'Polish Zloty'),
    Currency(code: 'PYG', symbol: '₲', decimalDigits: 0, name: 'Paraguayan Guarani', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'QAR', symbol: 'ر.ق', decimalDigits: 2, name: 'Qatari Rial'),
    Currency(code: 'RON', symbol: 'lei', decimalDigits: 2, name: 'Romanian Leu'),
    Currency(code: 'RSD', symbol: 'дин', decimalDigits: 2, name: 'Serbian Dinar'),
    Currency(code: 'RUB', symbol: '₽', decimalDigits: 2, name: 'Russian Ruble', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'RWF', symbol: 'FRw', decimalDigits: 0, name: 'Rwandan Franc'),
    Currency(code: 'SAR', symbol: 'ر.س', decimalDigits: 2, name: 'Saudi Riyal'),
    Currency(code: 'SBD', symbol: r'SI$', decimalDigits: 2, name: 'Solomon Islands Dollar'),
    Currency(code: 'SCR', symbol: '₨', decimalDigits: 2, name: 'Seychellois Rupee', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'SDG', symbol: 'ج.س.', decimalDigits: 2, name: 'Sudanese Pound'),
    Currency(code: 'SEK', symbol: 'kr', decimalDigits: 2, name: 'Swedish Krona'),
    Currency(code: 'SGD', symbol: r'S$', decimalDigits: 2, name: 'Singapore Dollar', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'SHP', symbol: '£', decimalDigits: 2, name: 'Saint Helena Pound', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'SLE', symbol: 'Le', decimalDigits: 2, name: 'Sierra Leonean Leone'),
    Currency(code: 'SOS', symbol: 'Sh', decimalDigits: 2, name: 'Somali Shilling'),
    Currency(code: 'SRD', symbol: r'$', decimalDigits: 2, name: 'Surinamese Dollar', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'SSP', symbol: '£', decimalDigits: 2, name: 'South Sudanese Pound', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'STN', symbol: 'Db', decimalDigits: 2, name: 'São Tomé and Príncipe Dobra'),
    Currency(code: 'SVC', symbol: '₡', decimalDigits: 2, name: 'Salvadoran Colón', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'SYP', symbol: '£S', decimalDigits: 2, name: 'Syrian Pound', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'SZL', symbol: 'L', decimalDigits: 2, name: 'Swazi Lilangeni'),
    Currency(code: 'THB', symbol: '฿', decimalDigits: 2, name: 'Thai Baht', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'TJS', symbol: 'ЅМ', decimalDigits: 2, name: 'Tajikistani Somoni'),
    Currency(code: 'TMT', symbol: 'm', decimalDigits: 2, name: 'Turkmenistani Manat'),
    Currency(code: 'TND', symbol: 'د.ت', decimalDigits: 3, name: 'Tunisian Dinar'),
    Currency(code: 'TOP', symbol: r'T$', decimalDigits: 2, name: 'Tongan Paʻanga', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'TRY', symbol: '₺', decimalDigits: 2, name: 'Turkish Lira', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'TTD', symbol: r'TT$', decimalDigits: 2, name: 'Trinidad and Tobago Dollar'),
    Currency(code: 'TWD', symbol: r'NT$', decimalDigits: 2, name: 'New Taiwan Dollar'),
    tzs,
    Currency(code: 'UAH', symbol: '₴', decimalDigits: 2, name: 'Ukrainian Hryvnia', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'UGX', symbol: 'USh', decimalDigits: 0, name: 'Ugandan Shilling'),
    usd,
    Currency(code: 'UYU', symbol: r'$U', decimalDigits: 2, name: 'Uruguayan Peso', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'UZS', symbol: "so'm", decimalDigits: 2, name: 'Uzbekistani Som'),
    Currency(code: 'VES', symbol: 'Bs.', decimalDigits: 2, name: 'Venezuelan Bolívar'),
    Currency(code: 'VND', symbol: '₫', decimalDigits: 0, name: 'Vietnamese Dong', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'VUV', symbol: 'VT', decimalDigits: 0, name: 'Vanuatu Vatu'),
    Currency(code: 'WST', symbol: r'WS$', decimalDigits: 2, name: 'Samoan Tala'),
    Currency(code: 'XAF', symbol: 'FCFA', decimalDigits: 0, name: 'Central African CFA Franc'),
    Currency(code: 'XCD', symbol: r'EC$', decimalDigits: 2, name: 'East Caribbean Dollar'),
    Currency(code: 'XOF', symbol: 'CFA', decimalDigits: 0, name: 'West African CFA Franc'),
    Currency(code: 'XPF', symbol: 'CFP', decimalDigits: 0, name: 'CFP Franc'),
    Currency(code: 'YER', symbol: '﷼', decimalDigits: 2, name: 'Yemeni Rial', spaceBetweenSymbolAndAmount: false),
    Currency(code: 'ZAR', symbol: 'R', decimalDigits: 2, name: 'South African Rand'),
    Currency(code: 'ZMW', symbol: 'ZK', decimalDigits: 2, name: 'Zambian Kwacha'),
    Currency(code: 'ZWG', symbol: 'ZiG', decimalDigits: 2, name: 'Zimbabwe Gold'),
  ];

  // --- END GENERATED ---------------------------------------------

  /// The order a picker should show: the launch five, then by code.
  ///
  /// [supported] is sorted by **code** so the generator's output can be
  /// checked for a duplicate row, which is not an order anybody wants to
  /// scroll — TZS would sit between TRY and UAH. `Country.offered` is the
  /// same idea for the same reason.
  ///
  /// It is a starting order and not a filter: the search in
  /// [CurrencyField] reaches all 155 either way.
  static List<Currency> get offered {
    const leading = ['TZS', 'KES', 'USD', 'EUR', 'GBP'];
    final rest = [
      for (final one in supported)
        if (!leading.contains(one.code)) one,
    ];
    return [for (final code in leading) byCode(code), ...rest];
  }

  /// The currency for [code], or one carrying the code itself.
  ///
  /// An unrecognised code comes back **as itself** rather than as the
  /// default — the engine's `currencies.get` took the same correction in
  /// Phase L and for the same reason: falling back to TZS rendered an
  /// unknown currency as shillings, which a reader cannot tell apart from a
  /// figure that really is in shillings.
  static Currency byCode(String code) {
    final wanted = code.toUpperCase();
    for (final currency in supported) {
      if (currency.code == wanted) return currency;
    }
    return Currency(code: wanted, symbol: wanted, decimalDigits: 2);
  }

  @override
  bool operator ==(Object other) => other is Currency && other.code == code;

  @override
  int get hashCode => code.hashCode;

  @override
  String toString() => code;
}

/// An amount in integer minor units, plus its currency.
class Money {
  const Money(this.minorUnits, {this.currency = Currency.tzs});

  /// Cents, or whole shillings for a zero-decimal currency. Negative means
  /// money out, positive money in — the backend's sign convention.
  final int minorUnits;

  final Currency currency;

  bool get isNegative => minorUnits < 0;
  bool get isZero => minorUnits == 0;

  /// Format for display.
  ///
  /// [showSign] forces a leading `+` on positive values, useful in a list
  /// that mixes income and expenses.
  /// [showSymbol] can be turned off where a column header already names the
  /// currency.
  /// [abbreviate] renders large figures compactly (`1.2M`) for chart ticks —
  /// never for a figure the user may need exactly.
  String format({
    bool showSymbol = true,
    bool showSign = false,
    bool abbreviate = false,
  }) {
    final negative = minorUnits < 0;
    final absolute = minorUnits.abs();

    final String body;
    if (abbreviate) {
      body = _abbreviate(absolute);
    } else {
      final divisor = _pow10(currency.decimalDigits);
      final whole = absolute ~/ divisor;
      final grouped = _group(whole);
      if (currency.decimalDigits == 0) {
        body = grouped;
      } else {
        final fraction = (absolute % divisor).toString().padLeft(
          currency.decimalDigits,
          '0',
        );
        body = '$grouped.$fraction';
      }
    }

    final sign = negative ? '-' : (showSign && !isZero ? '+' : '');

    if (!showSymbol) return '$sign$body';

    final gap = currency.spaceBetweenSymbolAndAmount ? ' ' : '';
    return currency.symbolOnLeft
        ? '$sign${currency.symbol}$gap$body'
        : '$sign$body$gap${currency.symbol}';
  }

  /// A screen-reader friendly rendering.
  ///
  /// "-TSh 12,500" is read by TalkBack as a run of characters that can be
  /// ambiguous; this spells out the direction and the currency instead, so a
  /// user hears "12,500 Tanzanian shillings out" rather than a symbol salad.
  String get semanticLabel {
    final amount = Money(
      minorUnits.abs(),
      currency: currency,
    ).format(showSymbol: false);
    final direction = isZero ? '' : (isNegative ? ' out' : ' in');
    return '$amount ${currency.code}$direction';
  }

  @override
  String toString() => format();

  static int _pow10(int exponent) {
    var result = 1;
    for (var i = 0; i < exponent; i++) {
      result *= 10;
    }
    return result;
  }

  /// Thousands separators, inserted without touching the value.
  static String _group(int value) {
    final digits = value.toString();
    if (digits.length <= 3) return digits;
    final buffer = StringBuffer();
    final leading = digits.length % 3;
    if (leading > 0) buffer.write(digits.substring(0, leading));
    for (var i = leading; i < digits.length; i += 3) {
      if (buffer.isNotEmpty) buffer.write(',');
      buffer.write(digits.substring(i, i + 3));
    }
    return buffer.toString();
  }

  /// Compact form, for axis ticks only.
  String _abbreviate(int absoluteMinor) {
    final units = absoluteMinor / _pow10(currency.decimalDigits);
    if (units >= 1000000000) return '${_trim(units / 1000000000)}B';
    if (units >= 1000000) return '${_trim(units / 1000000)}M';
    if (units >= 1000) return '${_trim(units / 1000)}K';
    return _group(units.round());
  }

  static String _trim(double value) {
    final fixed = value.toStringAsFixed(1);
    return fixed.endsWith('.0') ? fixed.substring(0, fixed.length - 2) : fixed;
  }
}
