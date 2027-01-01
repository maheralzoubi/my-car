/// Decodes a 17-character OBD-II VIN into human-readable fields.
class VinDecoder {
  VinDecoder._();

  /// Value used for any field that cannot be determined from the VIN
  /// (unassigned WMI / region, or a model year that is not encoded).
  static const unknown = 'Unknown';

  /// [now] is only used by the model-year heuristic for non-North-American
  /// VINs (defaults to the current date; injectable for tests).
  static Map<String, String> decode(String vin, {DateTime? now}) {
    if (vin.length < 17) return {'vin': vin, 'error': 'Incomplete VIN'};
    // ISO 3779: a VIN is exactly 17 characters.
    if (vin.length > 17) return {'vin': vin, 'error': 'Invalid VIN'};

    final v = vin.toUpperCase();
    return {
      'vin':          vin,
      'manufacturer': _manufacturer(v.substring(0, 3)),
      'country':      _country(v),
      'year':         _modelYear(v, now ?? DateTime.now()),
      'plant':        vin[10],
      'serial':       vin.substring(11),
    };
  }

  // ── Model year (position 10, char index 9) ────────────────────────────────
  // SAE J853: letters A-Y (skipping I, O, Q, U, Z) and digits 1-9.
  // The cycle repeats every 30 years: A=1980/2010, …, 9=2009/2039.
  static const _yearCodes = 'ABCDEFGHJKLMNPRSTVWXY123456789';

  // WMI regions assigned to North America (ISO 3780: 1, 4, 5, 7 United
  // States, 2 Canada, 3 Mexico / Central America / Puerto Rico). VINs from
  // these regions follow 49 CFR 565.15: position 10 is always the model year.
  static const _northAmerica = '123457';

  // ISO 3779 leaves position 10 free outside North America, and many
  // European makers use it for something else (Mercedes ECE: drive side
  // 1 = LHD / 2 = RHD; Renault/Dacia, PSA, Fiat, Ford of Europe, BMW: plant or
  // filler codes). The year is therefore only decoded for:
  //  * Japan (J), South Korea (K) and China (L, H). China's GB 16735 makes
  //    position 10 the model year (and position 9 a check digit); Japanese and
  //    Korean makers use the SAE model-year code in their export VINs.
  //  * The WMIs below, whose makers encode position 10 in every market.
  // Chinese brands built elsewhere (GWM Thailand MNU, Haval Russia XZG) and
  // Proton (PL1, Malaysia) are not covered by GB 16735 and no source shows
  // them encoding position 10, so their year stays Unknown.
  static const _yearRegions = 'JKLH';
  static const _yearWmis = {
    // Volkswagen group
    'WVW', 'WVG', 'WV1', 'WV2', 'WAU', 'WA1', 'WUA', 'WP0', 'WP1',
    'TMB', 'VSS',
    // Volvo Cars, Saab
    'YV1', 'YV4', 'YS3',
    // Jaguar Land Rover
    'SAJ', 'SAD', 'SAL',
    // Toyota Motor Thailand (Hilux / Fortuner)
    'MR0',
  };
  // Inside a year region but built to European rules.
  static const _noYearWmis = {
    'JMZ', // Mazda for Europe export
  };

  static String _modelYear(String vin, DateTime now) {
    final i = _yearCodes.indexOf(vin[9]);
    if (i == -1) return unknown;

    // 49 CFR 565.15 (North American light vehicles): position 7 numeric →
    // 1980–2009 cycle, alphabetic → 2010–2039 cycle.
    if (_northAmerica.contains(vin[0])) {
      final pos7Alpha = RegExp('[A-Z]').hasMatch(vin[6]);
      return '${(pos7Alpha ? 2010 : 1980) + i}';
    }

    final wmi = vin.substring(0, 3);
    final encoded = _yearWmis.contains(wmi) ||
        (_yearRegions.contains(vin[0]) && !_noYearWmis.contains(wmi));
    if (!encoded) return unknown;

    // Position 7 carries no year information here. Prefer the recent cycle
    // unless it lies in the future (a model year can be at most one year
    // ahead of the calendar), e.g. '7' → 2007 rather than 2037.
    final recent = 2010 + i;
    return '${recent > now.year + 1 ? recent - 30 : recent}';
  }

  // ── Country (ISO 3780 region, first one or two VIN characters) ────────────

  // Character order ISO 3780 uses for two-character ranges (no I, O, Q).
  static const _isoOrder = 'ABCDEFGHJKLMNPRSTUVWXYZ1234567890';

  // Regions split by the second character (ISO 3780 WMI country code chart,
  // revised 2021-04-13), so the first character alone is ambiguous there
  // (e.g. SA–SM UK but SU–SZ Poland; MA–ME India but ML–MR Thailand).
  // (first char, second-char range, country). Unlisted ranges are unassigned.
  static const _twoCharRanges = <(String, String, String, String)>[
    // Africa
    ('A', 'A', 'H', 'South Africa'),   ('A', 'J', 'K', 'Ivory Coast'),
    ('A', 'L', 'M', 'Lesotho'),        ('A', 'N', 'P', 'Botswana'),
    ('A', 'R', 'S', 'Namibia'),        ('A', 'T', 'U', 'Madagascar'),
    ('A', 'V', 'W', 'Mauritius'),      ('A', 'X', 'Y', 'Tunisia'),
    ('A', 'Z', '1', 'Cyprus'),         ('A', '2', '3', 'Zimbabwe'),
    ('A', '4', '5', 'Mozambique'),
    ('B', 'A', 'B', 'Angola'),         ('B', 'C', 'C', 'Ethiopia'),
    ('B', 'F', 'G', 'Kenya'),          ('B', 'H', 'H', 'Rwanda'),
    ('B', 'L', 'L', 'Nigeria'),        ('B', 'R', 'R', 'Algeria'),
    ('B', 'T', 'T', 'Eswatini'),       ('B', 'U', 'U', 'Uganda'),
    ('B', '3', '4', 'Libya'),
    ('C', 'A', 'B', 'Egypt'),          ('C', 'F', 'G', 'Morocco'),
    ('C', 'L', 'M', 'Zambia'),
    // Asia
    ('K', 'F', 'H', 'Israel'),         ('K', 'L', 'R', 'South Korea'),
    ('K', 'S', 'T', 'Jordan'),         ('K', '1', '3', 'South Korea'),
    ('K', '5', '5', 'Kyrgyzstan'),
    ('M', 'A', 'E', 'India'),          ('M', 'F', 'K', 'Indonesia'),
    ('M', 'L', 'R', 'Thailand'),       ('M', 'S', 'S', 'Myanmar'),
    ('M', 'U', 'U', 'Mongolia'),       ('M', 'X', 'X', 'Kazakhstan'),
    ('M', 'Y', '0', 'India'),
    ('N', 'A', 'E', 'Iran'),           ('N', 'F', 'G', 'Pakistan'),
    ('N', 'J', 'J', 'Iraq'),           ('N', 'L', 'R', 'Turkey'),
    ('N', 'S', 'T', 'Uzbekistan'),     ('N', 'V', 'V', 'Azerbaijan'),
    ('N', 'X', 'X', 'Tajikistan'),     ('N', 'Y', 'Y', 'Armenia'),
    ('N', '1', '5', 'Iran'),           ('N', '7', '8', 'Turkey'),
    ('P', 'A', 'C', 'Philippines'),    ('P', 'F', 'G', 'Singapore'),
    ('P', 'L', 'R', 'Malaysia'),       ('P', 'S', 'T', 'Bangladesh'),
    ('P', '5', '0', 'India'),
    ('R', 'A', 'B', 'United Arab Emirates'), ('R', 'F', 'K', 'Taiwan'),
    ('R', 'L', 'N', 'Vietnam'),        ('R', 'P', 'P', 'Laos'),
    ('R', 'S', 'T', 'Saudi Arabia'),   ('R', '1', '7', 'Hong Kong'),
    // Europe
    ('S', 'A', 'M', 'United Kingdom'), ('S', 'N', 'T', 'Germany'),
    ('S', 'U', 'Z', 'Poland'),         ('S', '1', '2', 'Latvia'),
    ('S', '3', '3', 'Georgia'),        ('S', '4', '4', 'Iceland'),
    ('T', 'A', 'H', 'Switzerland'),    ('T', 'J', 'P', 'Czech Republic'),
    ('T', 'R', 'V', 'Hungary'),        ('T', 'W', '2', 'Portugal'),
    ('T', '3', '5', 'Serbia'),         ('T', '6', '6', 'Andorra'),
    ('T', '7', '8', 'Netherlands'),
    ('U', 'A', 'C', 'Spain'),          ('U', 'H', 'M', 'Denmark'),
    ('U', 'N', 'R', 'Ireland'),        ('U', 'U', 'X', 'Romania'),
    ('U', '1', '2', 'North Macedonia'), ('U', '5', '7', 'Slovakia'),
    ('U', '8', '0', 'Bosnia and Herzegovina'),
    ('V', 'A', 'E', 'Austria'),        ('V', 'F', 'R', 'France'),
    ('V', 'S', 'W', 'Spain'),          ('V', 'X', '2', 'France'),
    ('V', '3', '5', 'Croatia'),        ('V', '6', '8', 'Estonia'),
    ('X', 'A', 'C', 'Bulgaria'),       ('X', 'D', 'E', 'Russia'),
    ('X', 'F', 'H', 'Greece'),         ('X', 'J', 'K', 'Russia'),
    ('X', 'L', 'R', 'Netherlands'),    ('X', 'S', 'W', 'Russia'),
    ('X', 'X', 'Y', 'Luxembourg'),     ('X', 'Z', '0', 'Russia'),
    ('Y', 'A', 'E', 'Belgium'),        ('Y', 'F', 'K', 'Finland'),
    ('Y', 'N', 'N', 'Malta'),          ('Y', 'S', 'W', 'Sweden'),
    ('Y', 'X', '2', 'Norway'),         ('Y', '3', '5', 'Belarus'),
    ('Y', '6', '9', 'Ukraine'),
    ('Z', 'A', 'U', 'Italy'),          ('Z', 'X', 'Z', 'Slovenia'),
    ('Z', '1', '1', 'San Marino'),     ('Z', '3', '5', 'Lithuania'),
    ('Z', '6', '0', 'Russia'),
    // North America (3 = Mexico + Central America), Oceania, South America
    ('3', 'A', 'X', 'Mexico'),         ('3', '4', '4', 'Nicaragua'),
    ('3', '5', '5', 'Dominican Republic'), ('3', '6', '6', 'Honduras'),
    ('3', '7', '7', 'Panama'),         ('3', '8', '9', 'Puerto Rico'),
    ('6', 'A', 'X', 'Australia'),      ('6', 'Y', '1', 'New Zealand'),
    ('8', 'A', 'E', 'Argentina'),      ('8', 'F', 'G', 'Chile'),
    ('8', 'L', 'N', 'Ecuador'),        ('8', 'S', 'W', 'Peru'),
    ('8', 'X', 'Z', 'Venezuela'),      ('8', '2', '2', 'Bolivia'),
    ('8', '4', '4', 'Costa Rica'),
    ('9', 'A', 'E', 'Brazil'),         ('9', 'F', 'G', 'Colombia'),
    ('9', 'S', 'V', 'Uruguay'),        ('9', '1', '0', 'Brazil'),
  ];

  static String _country(String vin) {
    final first = vin[0];
    final second = _isoOrder.indexOf(vin[1]);
    var splitRegion = false;
    for (final (c, from, to, country) in _twoCharRanges) {
      if (c != first) continue;
      splitRegion = true;
      if (second >= _isoOrder.indexOf(from) && second <= _isoOrder.indexOf(to)) {
        return country;
      }
    }
    if (splitRegion) return unknown;

    // Rows dedicated to a single country (D, F, G and 0 are unassigned).
    const map = {
      'E': 'Russia', 'H': 'China', 'J': 'Japan', 'L': 'China',
      'W': 'Germany',
      '1': 'United States', '2': 'Canada', '4': 'United States',
      '5': 'United States', '7': 'United States',
    };
    return map[first] ?? unknown;
  }

  // ── Manufacturer from WMI (first 3 chars) ─────────────────────────────────
  // Sources: NHTSA vPIC (DecodeWMI), the ISO 3780 / SAE J1044 based WMI list
  // on Wikipedia ("Vehicle identification number") and Wikibooks' WMI list.
  static String _manufacturer(String wmi) {
    const map = {
      // Japanese
      'JHM': 'Honda',      'JHL': 'Honda',
      'JTD': 'Toyota',     'JTE': 'Toyota',   'JTM': 'Toyota',
      'JTN': 'Toyota',     'JTJ': 'Lexus',    'JTH': 'Lexus',
      'JN1': 'Nissan',     'JN8': 'Nissan',   'JF1': 'Subaru',
      'JF2': 'Subaru',     'JM1': 'Mazda',    'JMZ': 'Mazda',
      'JM3': 'Mazda',      '3MZ': 'Mazda',    '3MV': 'Mazda',
      'JA3': 'Mitsubishi', 'JA4': 'Mitsubishi', 'JMY': 'Mitsubishi',
      'JS1': 'Suzuki',     'JS2': 'Suzuki',   'JS3': 'Suzuki',
      'JMB': 'Mitsubishi', 'JT3': 'Toyota',
      // Korean
      'KMH': 'Hyundai',    'KM8': 'Hyundai',  'KMJ': 'Hyundai',
      'KNA': 'Kia',        'KND': 'Kia',      'KNM': 'Renault Samsung',
      'KL1': 'Chevrolet (GM Korea)',
      // Korean brands built abroad
      'MAL': 'Hyundai',    '5NP': 'Hyundai',  'TMA': 'Hyundai',
      'NLH': 'Hyundai',    'LBE': 'Hyundai',  'U5Y': 'Kia',
      // Chinese (ISO 3780 rows L and H). Every entry below is on the
      // Wikibooks WMI list; most are also on Wikipedia's list or in vPIC.
      'LS5': 'Changan',    'LSJ': 'SAIC MG',  'L6T': 'Geely',
      'LVV': 'Chery',
      // GWM's umbrella WMI: Haval, Tank, Wey, Ora and the Poer/Wingle pickups.
      'LGW': 'Great Wall Motor (GWM)',
      'MNU': 'Great Wall Motor (GWM)',   // GWM Thailand (Rayong)
      'XZG': 'Haval (Great Wall Motor)', // Haval Motor Rus (Tula)
      'LVS': 'Ford (Changan)', 'LSV': 'Volkswagen China',
      'LB3': 'Geely',      'LMG': 'GAC',      'L10': 'Geely', // Emgrand brand
      // Changan group
      'LS4': 'Changan',    'LSC': 'Changan',  // MPV/SUV, light truck
      'LS6': 'Changan (Deepal/Avatr)',
      'LVR': 'Mazda (Changan)',
      // Jiangling (JMC) and its Ford joint venture
      'LEF': 'JMC',        'LJX': 'Ford (JMC)', 'LXW': 'Ford (JMC)',
      // Chery group
      'LVT': 'Chery (Exeed/Jetour)',
      'LVU': 'Chery (Jetour/Omoda/Jaecoo)',
      'LNN': 'Chery (Omoda/Jaecoo)',
      'HJR': 'Jetour (Chery)',  // Chery Commercial Vehicle (Anhui)
      'LVM': 'Chery Commercial',
      'L2C': 'Chery Jaguar Land Rover',
      // BAIC, JAC, FAW
      'LNB': 'BAIC',       'LJ1': 'JAC / Nio', // Nio cars are built by JAC
      'LFP': 'FAW (Hongqi/Bestune)', 'LFB': 'FAW',
      // Dongfeng
      'LDP': 'Dongfeng (Aeolus/Voyah)', 'LGJ': 'Dongfeng (Aeolus)',
      'LGG': 'Dongfeng (Forthing)',     'LMX': 'Dongfeng (Forthing)',
      // BYD, GAC Aion
      'LC0': 'BYD',        'LGX': 'BYD',      'LPE': 'BYD',
      'LNA': 'GAC Aion',
      // Malaysia
      'PL1': 'Proton',
      // German
      'WBA': 'BMW',        'WBS': 'BMW M',    'WBY': 'BMW',
      'WMW': 'MINI',       'WAP': 'Alpina',
      'WDB': 'Mercedes',   'WDD': 'Mercedes', 'WDC': 'Mercedes',
      'W1K': 'Mercedes',   'W1N': 'Mercedes', 'W1V': 'Mercedes',
      'WDF': 'Mercedes',   '4JG': 'Mercedes',
      'WVW': 'Volkswagen', 'WVG': 'Volkswagen',
      'WV1': 'Volkswagen', 'WV2': 'Volkswagen',
      'WAU': 'Audi',       'WA1': 'Audi',     'WUA': 'Audi',
      'WP0': 'Porsche',    'WP1': 'Porsche',
      'W0L': 'Opel',       'WF0': 'Ford',
      // American
      '1G1': 'Chevrolet',  '1G2': 'Pontiac',  '1G6': 'Cadillac',
      '1GC': 'Chevrolet',  '1GN': 'Chevrolet', '1GT': 'GMC',
      '1GK': 'GMC',        '1GY': 'Cadillac',
      '2GC': 'Chevrolet',  '2GT': 'GMC',
      '3GC': 'Chevrolet',  '3GN': 'Chevrolet',
      '1FA': 'Ford',       '1FB': 'Ford',     '1FC': 'Ford',
      '1FD': 'Ford',       '1FM': 'Ford',     '1FT': 'Ford',
      '1C3': 'Chrysler/Dodge', '1C4': 'Chrysler/Jeep/Dodge',
      '1J4': 'Jeep',       '1J8': 'Jeep',
      '1C6': 'Ram',        '3C6': 'Ram',      '3D7': 'Dodge',
      '2C3': 'Chrysler/Dodge', '3C4': 'Chrysler/Dodge',
      '2FM': 'Ford',       '1LN': 'Lincoln',  '5LM': 'Lincoln',
      '1G4': 'Buick',      '2GN': 'Chevrolet', '2GK': 'GMC',
      '5YJ': 'Tesla',
      '1HG': 'Honda',      '1N4': 'Nissan',
      '1NX': 'Toyota',     '1VW': 'Volkswagen', '1YV': 'Mazda',
      '2HG': 'Honda',      '2T1': 'Toyota',   '3FA': 'Ford Mexico',
      '3VW': 'Volkswagen Mexico',
      '4US': 'BMW',        '5UX': 'BMW',
      // Swedish
      'YV1': 'Volvo',      'YV4': 'Volvo',    'YS3': 'SAAB',
      // Italian
      'ZAR': 'Alfa Romeo', 'ZFF': 'Ferrari',  'ZHW': 'Lamborghini',
      'ZLA': 'Lancia',     'ZFA': 'Fiat',     'ZAM': 'Maserati',
      // French
      'VF1': 'Renault',    'VF3': 'Peugeot',  'VF7': 'Citroën',
      // Czech, Spanish
      'TMB': 'Škoda',      'VSS': 'SEAT',
      // British
      'SAJ': 'Jaguar',     'SAD': 'Jaguar',   'SAL': 'Land Rover',
      'SAR': 'Rover',      'SCB': 'Bentley',  'SCC': 'Lotus',
      'SCF': 'Aston Martin', 'SDB': 'Talbot',
      'SFD': 'Alexander Dennis', 'SCA': 'Rolls-Royce',
      // Others
      'NMT': 'Toyota Turkey', 'NM0': 'Ford Turkey',
      'MAJ': 'Ford India',   'MBJ': 'Toyota India',
      'MR0': 'Toyota',     'MHF': 'Toyota',   'MMB': 'Mitsubishi',
      'MNT': 'Nissan',     'MRH': 'Honda',    'MPA': 'Isuzu',
      'UU1': 'Dacia',

      // ── Plants outside each maker's home market, and models the short
      // list above missed. Without its WMI a car has no maker, so neither
      // its ABS, airbag nor any other module is ever asked. Every entry is
      // on the Wikibooks WMI list, and the 144 that NHTSA vPIC also lists
      // agree with it (2026-12).
      // Badge-engineered cars built on another maker's electronics (GR
      // Supra WZ1 / YBC, Honda Prologue 3GP, Mazda-built Toyota 3MY) are
      // left out: their badge's module addresses would be wrong.
      // Toyota
      '4T1': 'Toyota', '4T3': 'Toyota', '4T4': 'Toyota', '4TA': 'Toyota',
      '5TB': 'Toyota', '5TD': 'Toyota', '5TE': 'Toyota', '5TF': 'Toyota',
      '5YF': 'Toyota', '2T3': 'Toyota', '3TM': 'Toyota', '3TY': 'Toyota',
      '7MU': 'Toyota', '7SV': 'Toyota', 'JTF': 'Toyota', 'JTK': 'Toyota',
      'JTL': 'Toyota', 'JTP': 'Toyota', 'JT1': 'Toyota', 'JT2': 'Toyota',
      'JT4': 'Toyota', 'JT5': 'Toyota', 'AHT': 'Toyota', '8AJ': 'Toyota',
      '6T1': 'Toyota', 'SB1': 'Toyota', 'VNK': 'Toyota', 'XW7': 'Toyota',
      '9BR': 'Toyota', 'MR1': 'Toyota', 'MR2': 'Toyota', 'MR3': 'Toyota',
      'PN1': 'Toyota', 'PN2': 'Toyota', 'RKL': 'Toyota', 'RL4': 'Toyota',
      'LFM': 'Toyota', 'LTV': 'Toyota', 'LVG': 'Toyota',
      // Lexus
      '2T2': 'Lexus', '58A': 'Lexus', 'JT6': 'Lexus', 'JT8': 'Lexus',
      // Nissan
      '1N6': 'Nissan', '3N1': 'Nissan', '3N6': 'Nissan', '3N8': 'Nissan',
      '5N1': 'Nissan', 'JN3': 'Nissan', 'JN6': 'Nissan', 'MDH': 'Nissan',
      'MHB': 'Nissan', 'SJN': 'Nissan', 'VSK': 'Nissan', 'VNV': 'Nissan',
      'ADN': 'Nissan', '6F4': 'Nissan', '8AN': 'Nissan', '94D': 'Nissan',
      'PN8': 'Nissan', 'LGB': 'Nissan', 'LJN': 'Nissan', 'Z8N': 'Nissan',
      // Infiniti
      'JNK': 'Infiniti', 'JNR': 'Infiniti', 'JNX': 'Infiniti',
      '5N3': 'Infiniti', '3PC': 'Infiniti', 'SJK': 'Infiniti',
      // Honda
      '19X': 'Honda', '2HJ': 'Honda', '2HK': 'Honda', '3CZ': 'Honda',
      '3HG': 'Honda', '5FN': 'Honda', '5FP': 'Honda', '5J6': 'Honda',
      '5KB': 'Honda', '7FA': 'Honda', 'JH1': 'Honda', 'LHG': 'Honda',
      'LUC': 'Honda', 'LVH': 'Honda', 'MAK': 'Honda', 'MHR': 'Honda',
      'PAD': 'Honda', 'PMH': 'Honda', 'RLH': 'Honda', 'RK3': 'Honda',
      'SHH': 'Honda', 'SHS': 'Honda', 'NLA': 'Honda', 'NFB': 'Honda',
      '93H': 'Honda',
      // Acura
      '19U': 'Acura', '19V': 'Acura', '2HH': 'Acura', '2HN': 'Acura',
      '3HD': 'Acura', '5FR': 'Acura', '5J8': 'Acura', 'JH4': 'Acura',
      // Hyundai
      '2HM': 'Hyundai', '5NM': 'Hyundai', '5NT': 'Hyundai', 'KMC': 'Hyundai',
      'KMF': 'Hyundai', 'KMX': 'Hyundai', 'MB2': 'Hyundai', 'MF3': 'Hyundai',
      'TMC': 'Hyundai', 'NLJ': 'Hyundai', 'Z94': 'Hyundai', '9BH': 'Hyundai',
      'AC5': 'Hyundai', '95P': 'Hyundai', 'PFD': 'Hyundai', '7YA': 'Hyundai',
      // Genesis
      'KMT': 'Genesis', 'KMU': 'Genesis',
      // Kia
      '3KM': 'Kia', '3KP': 'Kia', '5XX': 'Kia', '5XY': 'Kia', 'KNC': 'Kia',
      'KNE': 'Kia', 'KNF': 'Kia', 'LJD': 'Kia', 'MZB': 'Kia', 'U6Y': 'Kia',
      'XWK': 'Kia',
      // BMW
      '3MW': 'BMW', '5YM': 'BMW', 'LBV': 'BMW', 'MMF': 'BMW', 'PM1': 'BMW',
      'WB5': 'BMW', 'WBX': 'BMW', 'X4X': 'BMW', 'ABM': 'BMW', '98M': 'BMW',
      // BMW M
      '3MF': 'BMW M', '5UM': 'BMW M',
      // MINI
      'WMZ': 'MINI',
      // Chevrolet
      '1GB': 'Chevrolet', '2G1': 'Chevrolet', '2GB': 'Chevrolet',
      '2CN': 'Chevrolet', '3G1': 'Chevrolet', '6G1': 'Chevrolet',
      '6G3': 'Chevrolet', 'KL8': 'Chevrolet', 'KL7': 'Chevrolet',
      'MMM': 'Chevrolet', '9BG': 'Chevrolet', '8AG': 'Chevrolet',
      '93C': 'Chevrolet',
      // GMC
      '1GD': 'GMC', '2CT': 'GMC', '2GD': 'GMC', '3GK': 'GMC', '3GT': 'GMC',
      'KL6': 'GMC',
      // Cadillac
      '1GE': 'Cadillac', '2G6': 'Cadillac', '2GE': 'Cadillac',
      '3GY': 'Cadillac', 'LRE': 'Cadillac',
      // Buick
      '2G4': 'Buick', '3G4': 'Buick', '3G5': 'Buick', '5GA': 'Buick',
      'KL4': 'Buick', 'LRB': 'Buick',
      // Chevrolet (GM Korea)
      'KLA': 'Chevrolet (GM Korea)', 'KLY': 'Chevrolet (GM Korea)',
      // Chevrolet (SAIC-GM)
      'LSG': 'Chevrolet (SAIC-GM)',
      // Oldsmobile
      '1G3': 'Oldsmobile',
      // Hummer
      '5GR': 'Hummer', '5GT': 'Hummer',
      // Ford
      '1ZV': 'Ford', '2FA': 'Ford', '2FT': 'Ford', '3FE': 'Ford', '3FM': 'Ford',
      '3FT': 'Ford', '6FP': 'Ford', 'AFA': 'Ford', 'MNA': 'Ford', 'MNB': 'Ford',
      'MNC': 'Ford', 'MPB': 'Ford', 'SFA': 'Ford', 'VS6': 'Ford', '8AF': 'Ford',
      '9BF': 'Ford', 'Z6F': 'Ford', 'PE1': 'Ford', 'RHA': 'Ford', 'RL0': 'Ford',
      // Lincoln
      '2LM': 'Lincoln', '2LN': 'Lincoln', '3LN': 'Lincoln', '5LT': 'Lincoln',
      // Volkswagen
      '1V1': 'Volkswagen', '1V2': 'Volkswagen', '3VV': 'Volkswagen',
      'AAV': 'Volkswagen', 'LFV': 'Volkswagen', 'VWV': 'Volkswagen',
      'WV3': 'Volkswagen', 'WV4': 'Volkswagen', 'WV5': 'Volkswagen',
      'XW8': 'Volkswagen', 'MEX': 'Volkswagen', '9BW': 'Volkswagen',
      '8AW': 'Volkswagen', 'PPV': 'Volkswagen',
      // Audi
      'TRU': 'Audi', 'WU1': 'Audi', 'AAA': 'Audi', '99A': 'Audi',
      // Mitsubishi
      '4A3': 'Mitsubishi', '4A4': 'Mitsubishi', 'JA7': 'Mitsubishi',
      'JE4': 'Mitsubishi', 'JMA': 'Mitsubishi', 'JMF': 'Mitsubishi',
      'JMP': 'Mitsubishi', 'JMR': 'Mitsubishi', 'ML3': 'Mitsubishi',
      'MMA': 'Mitsubishi', 'MMC': 'Mitsubishi', 'MMD': 'Mitsubishi',
      'MME': 'Mitsubishi', 'MMT': 'Mitsubishi', 'MK2': 'Mitsubishi',
      'LL6': 'Mitsubishi', 'PM7': 'Mitsubishi', 'XMC': 'Mitsubishi',
      'XMD': 'Mitsubishi', '6MM': 'Mitsubishi', 'RLA': 'Mitsubishi',
      // Mazda
      '4F2': 'Mazda', '4F4': 'Mazda', '7MM': 'Mazda', 'JM0': 'Mazda',
      'JM2': 'Mazda', 'JM4': 'Mazda', 'JM6': 'Mazda', 'JM7': 'Mazda',
      '3MD': 'Mazda', '3MJ': 'Mazda', 'PP1': 'Mazda',
      // Subaru
      '4S3': 'Subaru', '4S4': 'Subaru', 'JF3': 'Subaru', 'MMR': 'Subaru',
      'PLP': 'Subaru',
      // Suzuki
      'JS4': 'Suzuki', 'MA3': 'Suzuki', 'MBH': 'Suzuki', 'MHY': 'Suzuki',
      'MMS': 'Suzuki', 'TSM': 'Suzuki', '2S2': 'Suzuki', '2S3': 'Suzuki',
      '5Z6': 'Suzuki',
      // Isuzu
      'JAA': 'Isuzu', 'JAB': 'Isuzu', 'JAC': 'Isuzu', 'JAL': 'Isuzu',
      'MP1': 'Isuzu', 'M3G': 'Isuzu', 'ACV': 'Isuzu', '4S1': 'Isuzu',
      '4S2': 'Isuzu',
      // Dodge
      '1B3': 'Dodge', '1B4': 'Dodge', '1B7': 'Dodge', '1D3': 'Dodge',
      '1D4': 'Dodge', '1D7': 'Dodge', '1D8': 'Dodge', '2B3': 'Dodge',
      '2D4': 'Dodge', '2D8': 'Dodge', '3B7': 'Dodge', '3D3': 'Dodge',
      '3D4': 'Dodge', '3D6': 'Dodge',
      // Chrysler
      '1C8': 'Chrysler', '2C8': 'Chrysler', '3C8': 'Chrysler',
      // Chrysler/Dodge/Jeep
      '2C4': 'Chrysler/Dodge/Jeep',
      // Chrysler/Dodge/Fiat
      '3C3': 'Chrysler/Dodge/Fiat',
      // Ram
      '3C7': 'Ram',
      // Jeep
      '1J7': 'Jeep', '988': 'Jeep', 'MCA': 'Jeep', 'ZAC': 'Jeep', 'LWV': 'Jeep',
      // Mercedes
      '55S': 'Mercedes', 'ADB': 'Mercedes', 'LE4': 'Mercedes',
      'MBR': 'Mercedes', 'VSA': 'Mercedes', 'W1T': 'Mercedes',
      'W1W': 'Mercedes', 'W1X': 'Mercedes', 'W1Y': 'Mercedes',
      'WD3': 'Mercedes', 'WD4': 'Mercedes', 'WMX': 'Mercedes',
      'Z9M': 'Mercedes',
      // SAIC MG
      'MML': 'SAIC MG', 'MZ7': 'SAIC MG', 'SDP': 'SAIC MG',
      // BYD
      '99L': 'BYD',
      // Tesla
      '7SA': 'Tesla', '7G2': 'Tesla', 'LRW': 'Tesla', 'XP7': 'Tesla',
      // Volvo
      '7JD': 'Volvo', '7JR': 'Volvo', 'LVY': 'Volvo', 'LYV': 'Volvo',
      'XLB': 'Volvo',
      // Opel
      'W0V': 'Opel', 'VSX': 'Opel', 'VXK': 'Opel',
      // Renault
      'VS5': 'Renault', 'X7L': 'Renault', 'MEE': 'Renault', 'NM1': 'Renault',
      '93Y': 'Renault',
      // Peugeot
      'VR3': 'Peugeot', 'VS8': 'Peugeot',
      // Citroën
      'VR7': 'Citroën', 'VS7': 'Citroën',
      // Fiat
      'ZFB': 'Fiat', '9BD': 'Fiat', 'MAH': 'Fiat',
      // Jaguar Land Rover
      '99J': 'Jaguar Land Rover',
    };

    return map[wmi] ?? unknown;
  }
}
