/// Plain-language advice for a trouble code: likely causes, whether the car
/// can still be driven, what an owner can check without tools, whether it
/// needs a workshop, and what clearing the code will (and will not) do.
///
/// Lookup goes from narrow to broad, and [DtcAdvice.match] says which level
/// answered, so the screen never presents family-level or general advice as
/// if it were specific to the exact code:
///
/// 1. [DtcAdviceMatch.exact]  — an entry written for this one code;
/// 2. [DtcAdviceMatch.family] — a block of SAE codes that share a cause
///    (P0301–P0312 misfires, P0440–P0457 EVAP, U0100–U01FF lost
///    communication…);
/// 3. [DtcAdviceMatch.general] — the code's system letter only. This is
///    also the answer for every manufacturer-controlled code (P1xxx,
///    P30–P33, B1/B2, C1/C2, U1/U2), whose meaning differs per maker.
///
/// On top of that, `lookup(code, maker: 'bmw')` adds what is known to go
/// wrong on that maker's cars for that code ([makerCauses], [makerNote]) —
/// only for SAE codes, whose meaning is the same on every car.
///
/// Everything here is guidance for an owner, not a diagnosis: the causes
/// are the common ones for that code on most cars, listed most likely first.
library;

/// A string in English and Arabic.
class Bi {
  const Bi(this.en, this.ar);

  final String en;
  final String ar;

  String of(String languageCode) => languageCode == 'ar' ? ar : en;
}

/// Can the car still be driven with this fault?
enum DtcUrgency {
  /// Driving on risks engine damage or safety: stop, or drive only gently
  /// to the nearest workshop.
  stop,

  /// Drivable with care; have it checked within days.
  soon,

  /// Safe to drive; fix when convenient.
  ok,

  /// Not knowable from the code alone: depends on the symptoms.
  depends,
}

/// What clearing the code does.
enum DtcClearing {
  /// Clear only after the repair; with the cause still there it returns.
  afterRepair,

  /// Once fixed, the light goes off by itself after a few drives.
  selfClears,

  /// Stays stored after the repair until it is cleared (airbag modules).
  mustClear,

  /// Often a one-off (battery change, jump start): clear it and scan again.
  clearToTest,
}

/// Who can fix it.
enum DtcFixer { owner, either, workshop }

enum DtcAdviceMatch { exact, family, general }

/// The part or system an advice is about. `DtcPartGuide.of` turns it into
/// the illustrated explanation shown on the code details screen.
enum DtcPart {
  misfire,
  ignitionCoil,
  catalyst,
  evap,
  thermostat,
  overheating,
  coolantSensor,
  coolingFan,
  transmission,
  timing,
  oxygenSensor,
  fuelDelivery,
  maf,
  intakeAirTemp,
  mapSensor,
  throttle,
  idleControl,
  leanMixture,
  richMixture,
  injector,
  turbo,
  knockSensor,
  crankSensor,
  camSensor,
  glowPlug,
  egr,
  secondaryAir,
  speedSensor,
  oilPressure,
  chargingSystem,
  ecu,
  hybridBattery,
  wheelSpeed,
  airbag,
  network,

  /// System-level fallbacks, for codes with no group of their own and for
  /// manufacturer-controlled codes.
  engineGeneral,
  chassisGeneral,
  bodyGeneral,
}

class DtcAdvice {
  const DtcAdvice({
    required this.causes,
    required this.part,
    required this.urgency,
    required this.fixer,
    required this.clearing,
    this.checks = const [],
    this.note,
    this.match = DtcAdviceMatch.exact,
    this.maker,
    this.makerCauses = const [],
    this.makerNote,
  });

  /// Likely causes, most common first.
  final List<Bi> causes;

  /// The part or system these causes are about.
  final DtcPart part;

  final DtcUrgency urgency;

  /// What the owner can look at without special tools (may be empty).
  final List<Bi> checks;

  final DtcFixer fixer;

  final DtcClearing clearing;

  /// One warning or remark that matters more than the rest.
  final Bi? note;

  final DtcAdviceMatch match;

  /// The maker id (a `VehicleProfile.id`, e.g. 'bmw') whose own known
  /// weak points are in [makerCauses]; null when there are none.
  final String? maker;

  /// Causes that are common on [maker]'s cars for this code, most common
  /// first. Shown ahead of [causes], which hold for any car.
  final List<Bi> makerCauses;

  /// A remark that only applies to [maker]'s cars.
  final Bi? makerNote;

  DtcAdvice _as(DtcAdviceMatch m) => DtcAdvice(
        causes: causes,
        part: part,
        urgency: urgency,
        checks: checks,
        fixer: fixer,
        clearing: clearing,
        note: note,
        match: m,
      );

  DtcAdvice _withMaker(String id, _MakerFamily f) => DtcAdvice(
        causes: causes,
        part: part,
        urgency: urgency,
        checks: checks,
        fixer: fixer,
        clearing: clearing,
        note: note,
        match: match,
        maker: id,
        makerCauses: f.causes,
        makerNote: f.note,
      );

  /// The severity the code list shows for this advice: `critical` when the
  /// car should not be driven, `warning` when it needs a check soon, `info`
  /// otherwise; null when the urgency depends on the symptoms.
  String? get severity => switch (urgency) {
        DtcUrgency.stop => 'critical',
        DtcUrgency.soon => 'warning',
        DtcUrgency.ok => 'info',
        DtcUrgency.depends => null,
      };

  static final RegExp _shape = RegExp(r'^[PCBU][0-3][0-9A-F]{3}$');

  static final RegExp _manufacturer = RegExp(r'^(?:P1|P3[0-3]|[BCU][12])');

  /// Advice for [raw] (case and a leading `~` ignored), or null when it is
  /// not a well-formed trouble code. With [maker] (a `VehicleProfile.id`)
  /// the maker's own known causes are added when there are any.
  static DtcAdvice? lookup(String raw, {String? maker}) {
    var code = raw.trim().toUpperCase();
    if (code.startsWith('~')) code = code.substring(1);
    if (!_shape.hasMatch(code)) return null;
    final base = _base(code);
    if (maker == null || _manufacturer.hasMatch(code)) return base;
    final n = int.parse(code.substring(1), radix: 16);
    for (final f in _makerFamilies[maker] ?? const <_MakerFamily>[]) {
      if (f.letter == code[0] && n >= f.from && n <= f.to) {
        return base._withMaker(maker, f);
      }
    }
    return base;
  }

  static DtcAdvice _base(String code) {
    if (!_manufacturer.hasMatch(code)) {
      final exact = _exact[code];
      if (exact != null) return exact;
      final n = int.parse(code.substring(1), radix: 16);
      for (final f in _families) {
        if (f.letter == code[0] && n >= f.from && n <= f.to) {
          return f.advice._as(DtcAdviceMatch.family);
        }
      }
    }
    return _general[code[0]]!._as(DtcAdviceMatch.general);
  }

  /// Display name of a maker id that has its own advice.
  static String? makerName(String? id) => switch (id) {
        'bmw' => 'BMW',
        _ => null,
      };
}

/// A block of SAE codes with causes that are common on one maker's cars.
class _MakerFamily {
  const _MakerFamily(this.letter, this.from, this.to, this.causes, [this.note]);

  final String letter;
  final int from;
  final int to;
  final List<Bi> causes;
  final Bi? note;
}

class _Family {
  const _Family(this.letter, this.from, this.to, this.advice);

  final String letter;

  /// Inclusive bounds on the four hex digits after the letter
  /// (P0301 → 0x0301).
  final int from;
  final int to;

  final DtcAdvice advice;
}

// ── Shared texts ──────────────────────────────────────────────────────────

const _wiring = Bi(
  'Damaged wiring or a loose, corroded connector at the part',
  'تلف في الأسلاك أو موصل مرتخٍ أو متأكسد عند القطعة',
);
const _checkConnector = Bi(
  'With the engine off, look at the part\'s connector: it should be fully '
      'clicked in, with no green corrosion or melted plastic.',
  'والمحرك مطفأ، افحص موصل القطعة: يجب أن يكون مثبتاً بالكامل، بلا صدأ '
      'أخضر أو بلاستيك ذائب.',
);
const _checkOil = Bi(
  'Check the engine oil level and when it was last changed.',
  'افحص مستوى زيت المحرك ومتى تم تغييره آخر مرة.',
);
const _checkCoolant = Bi(
  'With the engine cold, check the coolant level in the expansion tank. '
      'Never open it while the engine is hot.',
  'والمحرك بارد، افحص مستوى سائل التبريد في خزان التمدد. لا تفتحه أبداً '
      'والمحرك ساخن.',
);
const _checkBattery = Bi(
  'Check the battery terminals are tight and clean. A healthy battery reads '
      'about 12.6 V with the engine off and 13.8–14.7 V with it running.',
  'تأكد أن أطراف البطارية مشدودة ونظيفة. البطارية السليمة تقيس نحو 12.6 '
      'فولت والمحرك مطفأ، و13.8–14.7 فولت والمحرك يعمل.',
);
const _checkFuses = Bi(
  'Check the fuse for that system in the fuse box (the owner\'s manual '
      'shows which one).',
  'افحص فيوز هذا النظام في علبة الفيوزات (دليل المالك يوضح أيّها).',
);
const _checkVacuum = Bi(
  'With the engine idling, listen for a hiss around the intake and look '
      'for cracked or disconnected rubber hoses.',
  'والمحرك في وضع الخمول، استمع لصوت تسريب هواء (فحيح) حول مجرى السحب '
      'وابحث عن خراطيم مطاطية متشققة أو مفصولة.',
);

// ── Exact codes ───────────────────────────────────────────────────────────

const _fuelCap = Bi(
  'Fuel cap loose, missing or with a worn seal',
  'غطاء خزان الوقود مرتخٍ أو مفقود أو جلدته تالفة',
);
const _tightenCap = Bi(
  'Tighten the fuel cap until it clicks, and check its rubber seal for '
      'cracks.',
  'أحكم غطاء خزان الوقود حتى تسمع صوت النقرة، وافحص جلدته المطاطية بحثاً '
      'عن تشققات.',
);

const Map<String, DtcAdvice> _exact = {
  'P0300': DtcAdvice(
    causes: [
      Bi('Worn spark plugs', 'شمعات احتراق (بواجي) متآكلة'),
      Bi('A failing ignition coil', 'كويل إشعال تالف'),
      Bi('A vacuum leak', 'تسريب هواء في مجرى السحب'),
      Bi('Low fuel pressure or dirty injectors',
          'ضغط وقود منخفض أو بخاخات متسخة'),
      Bi('Low compression (worn engine)', 'ضغط احتراق منخفض (محرك متآكل)'),
    ],
    part: DtcPart.misfire,
    urgency: DtcUrgency.soon,
    checks: [_checkVacuum],
    fixer: DtcFixer.either,
    clearing: DtcClearing.afterRepair,
    note: Bi(
      'If the check-engine light flashes, stop driving: unburned fuel is '
          'overheating the catalytic converter and can destroy it.',
      'إذا كان مصباح فحص المحرك يومض، توقف عن القيادة: الوقود غير المحترق '
          'يرفع حرارة المحوّل الحفاز (الدبة) وقد يتلفه.',
    ),
  ),
  'P0420': _catalyst,
  'P0430': _catalyst,
  'P0442': DtcAdvice(
    causes: [
      _fuelCap,
      Bi('A small crack in an EVAP hose', 'شق صغير في أحد خراطيم نظام الأبخرة'),
      Bi('A leaking purge or vent valve', 'تسريب في صمام التنفيس أو صمام التهوية'),
    ],
    part: DtcPart.evap,
    urgency: DtcUrgency.ok,
    checks: [_tightenCap],
    fixer: DtcFixer.either,
    clearing: DtcClearing.selfClears,
  ),
  'P0455': DtcAdvice(
    causes: [
      _fuelCap,
      Bi('A disconnected or split EVAP hose', 'خرطوم أبخرة مفصول أو مشقوق'),
      Bi('A purge valve stuck open', 'صمام التنفيس عالق مفتوحاً'),
    ],
    part: DtcPart.evap,
    urgency: DtcUrgency.ok,
    checks: [_tightenCap],
    fixer: DtcFixer.either,
    clearing: DtcClearing.selfClears,
    note: Bi(
      'A strong fuel smell is not normal: have it checked promptly.',
      'رائحة البنزين القوية ليست طبيعية: افحصها في أقرب وقت.',
    ),
  ),
  'P0456': DtcAdvice(
    causes: [
      _fuelCap,
      Bi('A tiny leak in an EVAP hose or seal',
          'تسريب صغير جداً في خرطوم أو جلدة بنظام الأبخرة'),
    ],
    part: DtcPart.evap,
    urgency: DtcUrgency.ok,
    checks: [_tightenCap],
    fixer: DtcFixer.either,
    clearing: DtcClearing.selfClears,
  ),
  'P0457': DtcAdvice(
    causes: [_fuelCap],
    part: DtcPart.evap,
    urgency: DtcUrgency.ok,
    checks: [_tightenCap],
    fixer: DtcFixer.owner,
    clearing: DtcClearing.selfClears,
  ),
  'P0128': DtcAdvice(
    causes: [
      Bi('Thermostat stuck open', 'الثرموستات عالق مفتوحاً'),
      Bi('Faulty coolant temperature sensor', 'حساس حرارة الماء تالف'),
      Bi('Low coolant level', 'مستوى سائل التبريد منخفض'),
    ],
    part: DtcPart.thermostat,
    urgency: DtcUrgency.ok,
    checks: [_checkCoolant],
    fixer: DtcFixer.workshop,
    clearing: DtcClearing.afterRepair,
    note: Bi(
      'The engine takes too long to warm up: fuel use rises and the heater '
          'may blow cool air.',
      'المحرك يتأخر في الوصول لحرارة التشغيل: يزيد استهلاك الوقود وقد يكون '
          'هواء الدفاية بارداً.',
    ),
  ),
  'P0217': DtcAdvice(
    causes: [
      Bi('Low coolant from a leak', 'نقص سائل التبريد بسبب تسريب'),
      Bi('Radiator fan not working', 'مروحة الرديتر لا تعمل'),
      Bi('Thermostat stuck closed', 'الثرموستات عالق مغلقاً'),
      Bi('Failing water pump', 'طرمبة الماء تالفة'),
      Bi('Head gasket failure', 'تلف وجه الرأس (الجوان)'),
    ],
    part: DtcPart.overheating,
    urgency: DtcUrgency.stop,
    checks: [_checkCoolant],
    fixer: DtcFixer.workshop,
    clearing: DtcClearing.afterRepair,
    note: Bi(
      'The engine overheated. Driving on can warp the cylinder head: pull '
          'over, switch off and let it cool.',
      'المحرك تعرّض لارتفاع حرارة. الاستمرار في القيادة قد يُتلف رأس المحرك: '
          'توقف جانباً وأطفئ المحرك واتركه يبرد.',
    ),
  ),
  'P0700': DtcAdvice(
    causes: [
      Bi('A fault stored in the transmission computer — this code only '
          'reports that one exists',
          'عطل مخزّن في كمبيوتر ناقل الحركة — هذا الرمز يخبر فقط بوجوده'),
    ],
    part: DtcPart.transmission,
    urgency: DtcUrgency.soon,
    checks: [
      Bi('Have the transmission computer\'s own code read with a scan tool '
          'that reaches it: P0700 alone does not say what is wrong.',
          'اطلب قراءة رمز كمبيوتر ناقل الحركة نفسه بجهاز فحص يصل إليه: '
          'الرمز P0700 وحده لا يحدد المشكلة.'),
    ],
    fixer: DtcFixer.workshop,
    clearing: DtcClearing.afterRepair,
  ),
  'P0016': _timing,
  'P0017': _timing,
  'P0018': _timing,
  'P0019': _timing,
};

const _catalyst = DtcAdvice(
  causes: [
    Bi('Ageing catalytic converter', 'المحوّل الحفاز (الدبة) قديم وضعيف'),
    Bi('Faulty rear oxygen sensor', 'حساس الأكسجين الخلفي تالف'),
    Bi('Exhaust leak near the sensors', 'تسريب في العادم قرب الحساسات'),
    Bi('Misfires or a rich mixture damaging the converter',
        'تقطيع في الاحتراق أو خليط غني يتلف المحوّل'),
  ],
  part: DtcPart.catalyst,
  urgency: DtcUrgency.ok,
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
  note: Bi(
    'Fix any misfire or fuel-mixture code first: replacing the converter '
        'before that just ruins the new one.',
    'أصلح أي رمز تقطيع أو خلل في الخليط أولاً: تغيير المحوّل قبل ذلك سيتلف '
        'الجديد أيضاً.',
  ),
);

const _timing = DtcAdvice(
  causes: [
    Bi('Low or old engine oil', 'زيت المحرك ناقص أو قديم'),
    Bi('Stretched timing chain', 'جنزير التوقيت (الكاتينة) مرتخٍ'),
    Bi('Faulty camshaft adjuster (VANOS / VVT) solenoid',
        'بلف ضبط عمود الكامات (VANOS / VVT) تالف'),
    Bi('Faulty crankshaft or camshaft sensor',
        'حساس عمود الكرنك أو الكامات تالف'),
  ],
  part: DtcPart.timing,
  urgency: DtcUrgency.soon,
  checks: [_checkOil],
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
  note: Bi(
    'A rattle at cold start points to the timing chain: do not put it off, '
        'a chain that jumps can wreck the engine.',
    'صوت طقطقة عند التشغيل البارد يشير إلى جنزير التوقيت: لا تؤجل الفحص، '
        'فقفز الجنزير قد يدمّر المحرك.',
  ),
);

// ── Families ──────────────────────────────────────────────────────────────

const _misfireCylinder = DtcAdvice(
  causes: [
    Bi('Ignition coil on that cylinder', 'كويل الإشعال على هذه الأسطوانة'),
    Bi('Worn spark plug on that cylinder', 'شمعة الاحتراق (البوجي) متآكلة'),
    Bi('Clogged or leaking injector', 'بخاخ مسدود أو يسرّب'),
    Bi('Low compression on that cylinder', 'ضغط منخفض في هذه الأسطوانة'),
  ],
  part: DtcPart.misfire,
  urgency: DtcUrgency.soon,
  checks: [
    Bi('The last digit is the cylinder number. Swapping that cylinder\'s '
        'coil with its neighbour and scanning again shows whether the coil '
        'is at fault: if the code moves cylinder, it is.',
        'الرقم الأخير هو رقم الأسطوانة. بتبديل كويل هذه الأسطوانة مع المجاورة '
        'ثم إعادة الفحص تعرف إن كان الكويل هو السبب: إذا انتقل الرمز '
        'للأسطوانة الأخرى فهو التالف.'),
  ],
  fixer: DtcFixer.either,
  clearing: DtcClearing.afterRepair,
  note: Bi(
    'If the check-engine light flashes, stop driving: the misfire is '
        'overheating the catalytic converter.',
    'إذا كان مصباح فحص المحرك يومض، توقف عن القيادة: التقطيع يرفع حرارة '
        'المحوّل الحفاز.',
  ),
);

const _lean = DtcAdvice(
  causes: [
    Bi('A vacuum leak (cracked hose, intake gasket, PCV valve)',
        'تسريب هواء (خرطوم متشقق، جوان مجرى السحب، صمام PCV)'),
    Bi('Dirty or faulty air-flow sensor (MAF)',
        'حساس تدفق الهواء (MAF) متسخ أو تالف'),
    Bi('Weak fuel pump or clogged fuel filter',
        'طرمبة وقود ضعيفة أو فلتر وقود مسدود'),
    Bi('Clogged injectors', 'بخاخات مسدودة'),
  ],
  part: DtcPart.leanMixture,
  urgency: DtcUrgency.soon,
  checks: [_checkVacuum],
  fixer: DtcFixer.either,
  clearing: DtcClearing.afterRepair,
);

const _rich = DtcAdvice(
  causes: [
    Bi('Leaking injector', 'بخاخ يسرّب'),
    Bi('Fuel pressure too high', 'ضغط الوقود أعلى من اللازم'),
    Bi('Dirty air-flow sensor (MAF) or clogged air filter',
        'حساس تدفق الهواء متسخ أو فلتر هواء مسدود'),
    Bi('Faulty oxygen or coolant temperature sensor',
        'حساس أكسجين أو حساس حرارة ماء تالف'),
  ],
  part: DtcPart.richMixture,
  urgency: DtcUrgency.soon,
  checks: [
    Bi('Check the air filter: replace it if it is dark and clogged.',
        'افحص فلتر الهواء: غيّره إذا كان داكناً ومسدوداً.'),
  ],
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
);

const _o2 = DtcAdvice(
  causes: [
    Bi('Ageing oxygen sensor', 'حساس أكسجين قديم'),
    Bi('Damaged sensor wiring near the hot exhaust',
        'أسلاك الحساس تالفة بسبب حرارة العادم'),
    Bi('Blown fuse for the sensor heater', 'فيوز سخان الحساس محروق'),
    Bi('Exhaust leak before the sensor', 'تسريب في العادم قبل الحساس'),
  ],
  part: DtcPart.oxygenSensor,
  urgency: DtcUrgency.ok,
  checks: [_checkFuses],
  fixer: DtcFixer.either,
  clearing: DtcClearing.afterRepair,
  note: Bi(
    'The car runs, but fuel use may rise until the sensor is fixed.',
    'السيارة تعمل، لكن قد يزيد استهلاك الوقود حتى إصلاح الحساس.',
  ),
);

const _maf = DtcAdvice(
  causes: [
    Bi('Dirty air-flow sensor (MAF)', 'حساس تدفق الهواء (MAF) متسخ'),
    Bi('Torn intake hose after the sensor', 'خرطوم سحب الهواء ممزق بعد الحساس'),
    _wiring,
    Bi('Failed sensor', 'الحساس تالف'),
  ],
  part: DtcPart.maf,
  urgency: DtcUrgency.soon,
  checks: [
    _checkConnector,
    Bi('The sensor can be cleaned with MAF cleaner spray — never touch '
        'the sensing wire.',
        'يمكن تنظيف الحساس ببخاخ منظف MAF المخصص — لا تلمس سلك الاستشعار أبداً.'),
  ],
  fixer: DtcFixer.either,
  clearing: DtcClearing.afterRepair,
);

const _sensorCircuitOk = DtcAdvice(
  causes: [
    Bi('Failed sensor', 'الحساس تالف'),
    _wiring,
  ],
  part: DtcPart.intakeAirTemp,
  urgency: DtcUrgency.ok,
  checks: [_checkConnector],
  fixer: DtcFixer.either,
  clearing: DtcClearing.afterRepair,
);

const _sensorCircuitSoon = DtcAdvice(
  causes: [
    Bi('Failed sensor', 'الحساس تالف'),
    _wiring,
  ],
  part: DtcPart.mapSensor,
  urgency: DtcUrgency.soon,
  checks: [_checkConnector],
  fixer: DtcFixer.either,
  clearing: DtcClearing.afterRepair,
);

const _coolantSensor = DtcAdvice(
  causes: [
    Bi('Failed coolant temperature sensor', 'حساس حرارة الماء تالف'),
    _wiring,
    Bi('Low coolant level', 'مستوى سائل التبريد منخفض'),
  ],
  part: DtcPart.coolantSensor,
  urgency: DtcUrgency.soon,
  checks: [_checkCoolant, _checkConnector],
  fixer: DtcFixer.either,
  clearing: DtcClearing.afterRepair,
  note: Bi(
    'Keep an eye on the temperature gauge: the car can no longer judge its '
        'own engine temperature reliably.',
    'راقب مؤشر الحرارة: السيارة لم تعد تقيس حرارة محركها بدقة.',
  ),
);

const _throttle = DtcAdvice(
  causes: [
    Bi('Dirty throttle body', 'بوابة الهواء (الثروتل) متسخة'),
    Bi('Failing throttle body motor or sensor',
        'محرك أو حساس بوابة الهواء تالف'),
    Bi('Faulty accelerator pedal sensor', 'حساس دواسة البنزين تالف'),
    _wiring,
  ],
  part: DtcPart.throttle,
  urgency: DtcUrgency.soon,
  checks: [_checkConnector],
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
  note: Bi(
    'The car may drop into reduced power (limp) mode: take care when '
        'overtaking or joining a highway.',
    'قد تدخل السيارة وضع الطوارئ بقوة محدودة: انتبه عند التجاوز أو الدخول '
        'إلى الطريق السريع.',
  ),
);

const _fuelPressure = DtcAdvice(
  causes: [
    Bi('Weak fuel pump', 'طرمبة وقود ضعيفة'),
    Bi('Clogged fuel filter', 'فلتر وقود مسدود'),
    Bi('Failing high-pressure fuel pump (direct-injection engines)',
        'طرمبة الضغط العالي تالفة (في محركات الحقن المباشر)'),
    Bi('Faulty fuel pressure sensor', 'حساس ضغط الوقود تالف'),
  ],
  part: DtcPart.fuelDelivery,
  urgency: DtcUrgency.soon,
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
  note: Bi(
    'The engine may hesitate, lose power or stall: avoid long trips until '
        'it is checked.',
    'قد يتردد المحرك أو يفقد القوة أو ينطفئ: تجنّب الرحلات الطويلة حتى '
        'يُفحص.',
  ),
);

const _turbo = DtcAdvice(
  causes: [
    Bi('Boost leak: split hose or intercooler',
        'تسريب ضغط التيربو: خرطوم مشقوق أو إنتركولر'),
    Bi('Faulty wastegate or its actuator', 'صمام تصريف التيربو (ويست قيت) تالف'),
    Bi('Faulty boost pressure sensor', 'حساس ضغط التيربو تالف'),
    Bi('Worn turbocharger', 'التيربو متآكل'),
  ],
  part: DtcPart.turbo,
  urgency: DtcUrgency.soon,
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
  note: Bi(
    'Avoid hard acceleration until it is checked.',
    'تجنّب التسارع القوي حتى يتم الفحص.',
  ),
);

const _knock = DtcAdvice(
  causes: [
    Bi('Faulty knock sensor', 'حساس الصفع (النوك) تالف'),
    _wiring,
    Bi('Fuel of lower octane than the car needs',
        'وقود بأوكتان أقل مما تحتاجه السيارة'),
  ],
  part: DtcPart.knockSensor,
  urgency: DtcUrgency.soon,
  checks: [
    Bi('Use the fuel grade the owner\'s manual asks for (often 95 or 98 '
        'for turbo engines).',
        'استخدم نوع الوقود الذي يحدده دليل المالك (غالباً 95 أو 98 لمحركات '
        'التيربو).'),
  ],
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
  note: Bi(
    'The engine computer retards the timing to protect itself, so power '
        'drops.',
    'كمبيوتر المحرك يؤخر الإشعال لحماية المحرك، فتقل القوة.',
  ),
);

const _crank = DtcAdvice(
  causes: [
    Bi('Failing crankshaft position sensor', 'حساس عمود الكرنك تالف'),
    _wiring,
    Bi('Damaged reluctor (tone) ring', 'حلقة الإشارة على الكرنك تالفة'),
  ],
  part: DtcPart.crankSensor,
  urgency: DtcUrgency.soon,
  checks: [_checkConnector],
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
  note: Bi(
    'The engine can stall while driving or refuse to start: avoid long '
        'trips until it is fixed.',
    'قد ينطفئ المحرك أثناء القيادة أو لا يشتغل: تجنّب الرحلات الطويلة حتى '
        'الإصلاح.',
  ),
);

const _cam = DtcAdvice(
  causes: [
    Bi('Failing camshaft position sensor', 'حساس عمود الكامات تالف'),
    _wiring,
    Bi('Low or dirty engine oil (variable valve timing)',
        'زيت المحرك ناقص أو متسخ (نظام توقيت الصمامات المتغير)'),
    Bi('Stretched timing chain', 'جنزير التوقيت مرتخٍ'),
  ],
  part: DtcPart.camSensor,
  urgency: DtcUrgency.soon,
  checks: [_checkOil, _checkConnector],
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
);

const _ignitionCircuit = DtcAdvice(
  causes: [
    Bi('Failed ignition coil', 'كويل إشعال تالف'),
    Bi('Loose or damaged coil connector', 'موصل الكويل مرتخٍ أو تالف'),
    _wiring,
  ],
  part: DtcPart.ignitionCoil,
  urgency: DtcUrgency.soon,
  checks: [_checkConnector],
  fixer: DtcFixer.either,
  clearing: DtcClearing.afterRepair,
);

const _injectorCircuit = DtcAdvice(
  causes: [
    Bi('Failed injector', 'بخاخ تالف'),
    Bi('Loose or damaged injector connector', 'موصل البخاخ مرتخٍ أو تالف'),
    _wiring,
  ],
  part: DtcPart.injector,
  urgency: DtcUrgency.soon,
  checks: [_checkConnector],
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
);

const _egr = DtcAdvice(
  causes: [
    Bi('Carbon build-up in the EGR valve or passages',
        'ترسبات كربون في صمام EGR أو ممراته'),
    Bi('Failed EGR valve', 'صمام EGR تالف'),
    Bi('Cracked vacuum hose to the valve', 'خرطوم الفاكيوم للصمام متشقق'),
  ],
  part: DtcPart.egr,
  urgency: DtcUrgency.ok,
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
);

const _secondaryAir = DtcAdvice(
  causes: [
    Bi('Failed secondary air pump', 'مضخة الهواء الثانوي تالفة'),
    Bi('Stuck check valve', 'صمام عدم الرجوع عالق'),
    Bi('Blown fuse or relay', 'فيوز أو ريليه محروق'),
  ],
  part: DtcPart.secondaryAir,
  urgency: DtcUrgency.ok,
  checks: [_checkFuses],
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
);

const _evap = DtcAdvice(
  causes: [
    _fuelCap,
    Bi('Cracked or disconnected EVAP hose', 'خرطوم أبخرة متشقق أو مفصول'),
    Bi('Faulty purge or vent valve', 'صمام التنفيس أو التهوية تالف'),
    Bi('Damaged charcoal canister', 'علبة الفحم (الكانستر) تالفة'),
  ],
  part: DtcPart.evap,
  urgency: DtcUrgency.ok,
  checks: [_tightenCap],
  fixer: DtcFixer.either,
  clearing: DtcClearing.selfClears,
);

const _fan = DtcAdvice(
  causes: [
    Bi('Failed radiator fan motor', 'موتور مروحة الرديتر تالف'),
    Bi('Blown fan fuse or relay', 'فيوز أو ريليه المروحة محروق'),
    _wiring,
  ],
  part: DtcPart.coolingFan,
  urgency: DtcUrgency.soon,
  checks: [_checkFuses],
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
  note: Bi(
    'In hot weather or slow traffic the engine can overheat: watch the '
        'temperature gauge.',
    'في الجو الحار أو الزحام قد ترتفع حرارة المحرك: راقب مؤشر الحرارة.',
  ),
);

const _speedSensor = DtcAdvice(
  causes: [
    Bi('Failed vehicle or wheel speed sensor', 'حساس السرعة أو حساس العجلة تالف'),
    _wiring,
  ],
  part: DtcPart.speedSensor,
  urgency: DtcUrgency.soon,
  checks: [_checkConnector],
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
  note: Bi(
    'The speedometer, gear changes, ABS or cruise control may misbehave.',
    'قد يتأثر عداد السرعة أو تبديل القير أو نظام ABS أو مثبت السرعة.',
  ),
);

const _idle = DtcAdvice(
  causes: [
    Bi('Dirty throttle body', 'بوابة الهواء (الثروتل) متسخة'),
    Bi('A vacuum leak', 'تسريب هواء في مجرى السحب'),
    Bi('Faulty idle control valve (older cars)',
        'بلف التحكم بالخمول تالف (في السيارات الأقدم)'),
  ],
  part: DtcPart.idleControl,
  urgency: DtcUrgency.ok,
  checks: [_checkVacuum],
  fixer: DtcFixer.either,
  clearing: DtcClearing.afterRepair,
);

const _oilPressure = DtcAdvice(
  causes: [
    Bi('Low engine oil level', 'مستوى زيت المحرك منخفض'),
    Bi('Faulty oil pressure sensor or switch', 'حساس أو مفتاح ضغط الزيت تالف'),
    _wiring,
    Bi('Worn oil pump', 'طرمبة الزيت متآكلة'),
  ],
  part: DtcPart.oilPressure,
  urgency: DtcUrgency.stop,
  checks: [_checkOil],
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
  note: Bi(
    'If the red oil-pressure light comes on, switch the engine off at once: '
        'running without oil pressure destroys an engine in minutes.',
    'إذا أضاء مصباح ضغط الزيت الأحمر، أطفئ المحرك فوراً: تشغيله بلا ضغط زيت '
        'يُتلفه خلال دقائق.',
  ),
);

const _voltage = DtcAdvice(
  causes: [
    Bi('Weak or old battery', 'بطارية ضعيفة أو قديمة'),
    Bi('Failing alternator (dynamo)', 'الدينمو (المولد) ضعيف'),
    Bi('Loose or corroded battery terminals', 'أطراف البطارية مرتخية أو متأكسدة'),
  ],
  part: DtcPart.chargingSystem,
  urgency: DtcUrgency.soon,
  checks: [_checkBattery],
  fixer: DtcFixer.either,
  clearing: DtcClearing.afterRepair,
  note: Bi(
    'Some cars (BMW among them) must have a new battery registered after '
        'it is fitted, or they keep charging it as if it were the old one.',
    'بعض السيارات (ومنها BMW) يجب تسجيل البطارية الجديدة فيها بعد تركيبها، '
        'وإلا ستستمر في شحنها كأنها البطارية القديمة.',
  ),
);

const _computer = DtcAdvice(
  causes: [
    Bi('Internal fault in the control module', 'عطل داخلي في وحدة التحكم'),
    Bi('Poor power or ground to the module', 'ضعف في تغذية أو تأريض الوحدة'),
    Bi('Water getting into the module', 'دخول ماء إلى الوحدة'),
    Bi('Software that needs an update', 'برمجية تحتاج إلى تحديث'),
  ],
  part: DtcPart.ecu,
  urgency: DtcUrgency.soon,
  checks: [_checkBattery],
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
  note: Bi(
    'Software updates and module programming need a dealer or specialist '
        'workshop with the maker\'s tools: this app cannot do them.',
    'تحديث البرمجيات وبرمجة الوحدات يحتاجان إلى الوكالة أو ورشة متخصصة '
        'بأدوات الشركة المصنّعة: هذا التطبيق لا يستطيع ذلك.',
  ),
);

const _transmission = DtcAdvice(
  causes: [
    Bi('Low or old transmission fluid', 'زيت القير ناقص أو قديم'),
    Bi('Faulty shift solenoid', 'بلف (سلونويد) تبديل تالف'),
    Bi('Faulty speed or range sensor', 'حساس سرعة أو حساس وضعية القير تالف'),
    _wiring,
  ],
  part: DtcPart.transmission,
  urgency: DtcUrgency.soon,
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
  note: Bi(
    'Harsh shifts or being stuck in one gear (limp mode) are common with '
        'these codes: drive gently and avoid towing or long trips.',
    'التبديل العنيف أو الثبات على غيار واحد (وضع الطوارئ) شائع مع هذه '
        'الرموز: قُد بهدوء وتجنّب السحب والرحلات الطويلة.',
  ),
);

const _glowPlug = DtcAdvice(
  causes: [
    Bi('Failed glow plug', 'شمعة تسخين (بوجي ديزل) تالفة'),
    Bi('Faulty glow plug control module or relay',
        'وحدة أو ريليه التحكم بشمعات التسخين تالفة'),
    _wiring,
  ],
  part: DtcPart.glowPlug,
  urgency: DtcUrgency.ok,
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
  note: Bi(
    'A diesel engine may start hard in cold weather.',
    'قد يصعب تشغيل محرك الديزل في الجو البارد.',
  ),
);

const _hybrid = DtcAdvice(
  causes: [
    Bi('A fault in the hybrid battery, inverter or electric motor system',
        'عطل في بطارية الهايبرد أو العاكس أو نظام المحرك الكهربائي'),
  ],
  part: DtcPart.hybridBattery,
  urgency: DtcUrgency.soon,
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
  note: Bi(
    'Hybrid systems run at lethal voltage: do not open any orange cables '
        'or covers. Leave it to a hybrid-trained workshop.',
    'أنظمة الهايبرد تعمل بجهد كهربائي قاتل: لا تفتح أي كيابل أو أغطية '
        'برتقالية. اتركها لورشة متخصصة بالهايبرد.',
  ),
);

const _wheelSpeed = DtcAdvice(
  causes: [
    Bi('Failed wheel speed sensor', 'حساس سرعة العجلة تالف'),
    Bi('Dirty or damaged sensor ring', 'حلقة الحساس متسخة أو تالفة'),
    Bi('Worn wheel bearing', 'رولمان العجلة متآكل'),
    _wiring,
  ],
  part: DtcPart.wheelSpeed,
  urgency: DtcUrgency.soon,
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
  note: Bi(
    'Normal braking still works, but ABS and stability control are off: '
        'brake earlier on wet or loose roads.',
    'المكابح العادية تعمل، لكن نظامي ABS والثبات متوقفان: ابدأ الفرملة '
        'مبكراً على الطرق المبتلة أو الرملية.',
  ),
);

const _airbag = DtcAdvice(
  causes: [
    Bi('Loose connector under a seat (often after seats were moved or '
        'removed)',
        'موصل مرتخٍ تحت أحد المقاعد (غالباً بعد تحريك المقاعد أو فكها)'),
    Bi('Worn clock spring in the steering wheel',
        'شريط الإيرباق (الكلوك سبرنق) في الطارة تالف'),
    Bi('Faulty seat-belt pretensioner or occupant sensor',
        'شداد حزام الأمان أو حساس وجود الراكب تالف'),
    Bi('Low battery voltage when the car was started',
        'انخفاض جهد البطارية عند تشغيل السيارة'),
  ],
  part: DtcPart.airbag,
  urgency: DtcUrgency.soon,
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.mustClear,
  note: Bi(
    'The car drives normally, but the airbags may not deploy in a crash. '
        'Do not unplug or probe airbag connectors yourself.',
    'السيارة تسير بشكل طبيعي، لكن الوسائد الهوائية قد لا تنفتح عند الحادث. '
        'لا تفصل موصلات الإيرباق أو تفحصها بنفسك.',
  ),
);

const _lostComm = DtcAdvice(
  causes: [
    Bi('Low battery voltage, or a recent battery change or jump start',
        'انخفاض جهد البطارية، أو تغيير البطارية أو اشتراكها مؤخراً'),
    Bi('Blown fuse for the module that stopped answering',
        'فيوز الوحدة التي توقفت عن الرد محروق'),
    Bi('Loose or corroded module connector', 'موصل الوحدة مرتخٍ أو متأكسد'),
    Bi('Damaged network wiring or a failed module',
        'تلف في أسلاك الشبكة أو تعطل الوحدة'),
  ],
  part: DtcPart.network,
  urgency: DtcUrgency.depends,
  checks: [_checkBattery, _checkFuses],
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.clearToTest,
);

const _networkBus = DtcAdvice(
  causes: [
    Bi('Low battery voltage', 'انخفاض جهد البطارية'),
    Bi('Damaged or shorted network wiring', 'أسلاك الشبكة تالفة أو بها تماس'),
    Bi('A module pulling the network down', 'وحدة تحكم تعطّل الشبكة'),
  ],
  part: DtcPart.network,
  urgency: DtcUrgency.depends,
  checks: [_checkBattery],
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.clearToTest,
);

const _softwareMismatch = DtcAdvice(
  causes: [
    Bi('A module that was replaced or swapped without being programmed or '
        'coded to this car',
        'وحدة تم تغييرها أو نقلها دون برمجتها أو ترميزها على هذه السيارة'),
    Bi('Mismatched software versions between modules',
        'اختلاف إصدارات البرمجيات بين الوحدات'),
  ],
  part: DtcPart.network,
  urgency: DtcUrgency.soon,
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.afterRepair,
  note: Bi(
    'Programming and coding need a dealer or specialist workshop with the '
        'maker\'s tools: this app cannot do them.',
    'البرمجة والترميز يحتاجان إلى الوكالة أو ورشة متخصصة بأدوات الشركة '
        'المصنّعة: هذا التطبيق لا يستطيع ذلك.',
  ),
);

const _invalidData = DtcAdvice(
  causes: [
    Bi('A fault in the module sending the data — scan that module',
        'عطل في الوحدة المرسلة للبيانات — افحص تلك الوحدة'),
    Bi('Low battery voltage', 'انخفاض جهد البطارية'),
    Bi('Software that needs an update', 'برمجية تحتاج إلى تحديث'),
  ],
  part: DtcPart.network,
  urgency: DtcUrgency.depends,
  checks: [_checkBattery],
  fixer: DtcFixer.workshop,
  clearing: DtcClearing.clearToTest,
);

/// SAE code blocks, checked in order after the exact codes. Ranges are on
/// the four hex digits after the letter (P0301 → 0x0301), inclusive.
const List<_Family> _families = [
  // Camshaft timing / VVT (P0010–P0025).
  _Family('P', 0x0010, 0x0025, _timing),
  // Oxygen sensor heater circuits (P0030–P0064).
  _Family('P', 0x0030, 0x0064, _o2),
  // Fuel rail pressure too low / high.
  _Family('P', 0x0087, 0x0088, _fuelPressure),
  // Air-flow sensor (P0100–P0104).
  _Family('P', 0x0100, 0x0104, _maf),
  // Manifold pressure, intake temperature (P0105–P0114).
  _Family('P', 0x0105, 0x0109, _sensorCircuitSoon),
  _Family('P', 0x0110, 0x0114, _sensorCircuitOk),
  // Coolant temperature sensor (P0115–P0119).
  _Family('P', 0x0115, 0x0119, _coolantSensor),
  // Throttle position sensor (P0120–P0124).
  _Family('P', 0x0120, 0x0124, _throttle),
  // Oxygen sensors (P0130–P0167).
  _Family('P', 0x0130, 0x0167, _o2),
  // Fuel trim: lean / rich.
  _Family('P', 0x0171, 0x0171, _lean),
  _Family('P', 0x0172, 0x0172, _rich),
  _Family('P', 0x0174, 0x0174, _lean),
  _Family('P', 0x0175, 0x0175, _rich),
  // Fuel rail pressure sensor (P0190–P0194).
  _Family('P', 0x0190, 0x0194, _fuelPressure),
  // Injector circuits (P0200–P0212).
  _Family('P', 0x0200, 0x0212, _injectorCircuit),
  // Throttle / pedal position sensor B–E (P0220–P0229).
  _Family('P', 0x0220, 0x0229, _throttle),
  // Fuel pump circuit (P0230–P0233).
  _Family('P', 0x0230, 0x0233, _fuelPressure),
  // Turbo overboost and boost sensor (P0234–P0238), underboost (P0299).
  _Family('P', 0x0234, 0x0238, _turbo),
  _Family('P', 0x0299, 0x0299, _turbo),
  // Cylinder misfires (P0301–P0312).
  _Family('P', 0x0301, 0x0312, _misfireCylinder),
  // Knock sensors (P0325–P0334).
  _Family('P', 0x0325, 0x0334, _knock),
  // Crankshaft position (P0335–P0339).
  _Family('P', 0x0335, 0x0339, _crank),
  // Camshaft position (P0340–P0349).
  _Family('P', 0x0340, 0x0349, _cam),
  // Ignition coil circuits (P0350–P0362).
  _Family('P', 0x0350, 0x0362, _ignitionCircuit),
  // Camshaft position B (P0365–P0369, P0390–P0394).
  _Family('P', 0x0365, 0x0369, _cam),
  _Family('P', 0x0380, 0x0384, _glowPlug),
  _Family('P', 0x0390, 0x0394, _cam),
  // EGR (P0400–P0409).
  _Family('P', 0x0400, 0x0409, _egr),
  // Secondary air injection (P0410–P0419).
  _Family('P', 0x0410, 0x0419, _secondaryAir),
  // Catalyst efficiency, both banks (P0420–P0439).
  _Family('P', 0x0420, 0x0439, _catalyst),
  // EVAP system (P0440–P0459).
  _Family('P', 0x0440, 0x0459, _evap),
  // Cooling fan control (P0480–P0485).
  _Family('P', 0x0480, 0x0485, _fan),
  // Vehicle speed sensor (P0500–P0503).
  _Family('P', 0x0500, 0x0503, _speedSensor),
  // Idle control (P0505–P0509).
  _Family('P', 0x0505, 0x0509, _idle),
  // Oil pressure sensor / switch (P0520–P0524).
  _Family('P', 0x0520, 0x0524, _oilPressure),
  // System voltage (P0560–P0563).
  _Family('P', 0x0560, 0x0563, _voltage),
  // Control module internal faults (P0600–P0606).
  _Family('P', 0x0600, 0x0606, _computer),
  // Glow plug module (P0670–P0684).
  _Family('P', 0x0670, 0x0684, _glowPlug),
  // Transmission (P0705–P0799).
  _Family('P', 0x0705, 0x0799, _transmission),
  // Hybrid / EV propulsion (P0A00–P0DFF).
  _Family('P', 0x0A00, 0x0DFF, _hybrid),
  // Throttle actuator and pedal position (P2100–P2138).
  _Family('P', 0x2100, 0x2138, _throttle),
  // Fuel trim after the catalyst (P2096–P2099).
  _Family('P', 0x2096, 0x2096, _lean),
  _Family('P', 0x2097, 0x2097, _rich),
  _Family('P', 0x2098, 0x2098, _lean),
  _Family('P', 0x2099, 0x2099, _rich),
  // Transmission (P2700–P27FF).
  _Family('P', 0x2700, 0x27FF, _transmission),

  // Wheel speed sensors (C0035–C0053).
  _Family('C', 0x0035, 0x0053, _wheelSpeed),

  // Restraints: airbags and belt pretensioners (B0000–B00FF).
  _Family('B', 0x0000, 0x00FF, _airbag),

  // Network wiring and bus-off (U0001–U0099).
  _Family('U', 0x0001, 0x0099, _networkBus),
  // Lost communication with a module (U0100–U02FF).
  _Family('U', 0x0100, 0x02FF, _lostComm),
  // Software incompatibility (U0300–U03FF).
  _Family('U', 0x0300, 0x03FF, _softwareMismatch),
  // Invalid data received (U0400–U04FF).
  _Family('U', 0x0400, 0x04FF, _invalidData),
];

// ── General (system letter only) ──────────────────────────────────────────

const Map<String, DtcAdvice> _general = {
  'P': DtcAdvice(
    causes: [
      Bi('A sensor or part named in the code\'s description',
          'حساس أو قطعة مذكورة في وصف الرمز'),
      _wiring,
    ],
    part: DtcPart.engineGeneral,
    urgency: DtcUrgency.depends,
    checks: [_checkConnector, _checkOil, _checkCoolant],
    fixer: DtcFixer.workshop,
    clearing: DtcClearing.afterRepair,
  ),
  'C': DtcAdvice(
    causes: [
      Bi('A sensor or part in the brakes, steering or suspension',
          'حساس أو قطعة في المكابح أو التوجيه أو التعليق'),
      _wiring,
    ],
    part: DtcPart.chassisGeneral,
    urgency: DtcUrgency.soon,
    fixer: DtcFixer.workshop,
    clearing: DtcClearing.afterRepair,
    note: Bi(
      'Brake, steering and suspension faults affect safety: have them '
          'checked before long or fast drives.',
      'أعطال المكابح والتوجيه والتعليق تؤثر على السلامة: افحصها قبل الرحلات '
          'الطويلة أو السريعة.',
    ),
  ),
  'B': DtcAdvice(
    causes: [
      Bi('A part of the body electrics: lights, locks, windows, seats, '
          'climate or airbags',
          'جزء من كهرباء الهيكل: الأنوار، الأقفال، النوافذ، المقاعد، '
          'التكييف أو الوسائد الهوائية'),
      _wiring,
      Bi('Low battery voltage', 'انخفاض جهد البطارية'),
    ],
    part: DtcPart.bodyGeneral,
    urgency: DtcUrgency.depends,
    checks: [_checkBattery, _checkFuses],
    fixer: DtcFixer.workshop,
    clearing: DtcClearing.afterRepair,
    note: Bi(
      'If the airbag warning light is on, have the airbag system checked '
          'promptly.',
      'إذا كان مصباح تحذير الوسائد الهوائية مضاءً، افحص نظامها في أقرب وقت.',
    ),
  ),
  'U': _lostComm,
};

// ── Maker-specific (SAE codes only) ───────────────────────────────────────

const _bmwVanos = [
  Bi('VANOS solenoids clogged by old oil — cleaning or replacing them is '
      'the usual fix',
      'بلوفات VANOS مسدودة بسبب الزيت القديم — تنظيفها أو تغييرها هو الحل '
      'المعتاد'),
  Bi('Worn timing chain guides (best known on the 4-cylinder N20 / N26)',
      'تآكل مجاري جنزير التوقيت (معروفة أكثر في محرك الأربع سلندر N20 / N26)'),
];

const _bmwBoost = [
  Bi('Cracked plastic charge pipe between the intercooler and the throttle '
      '— common on N55 and N20 engines',
      'أنبوب التيربو البلاستيكي بين الإنتركولر والثروتل متشقق — شائع في '
      'محركات N55 و N20'),
  Bi('Worn wastegate linkage (a rattle when lifting off the throttle)',
      'وصلة الويست قيت متآكلة (طقطقة عند رفع القدم عن البنزين)'),
];

const _bmwFuel = [
  Bi('High-pressure fuel pump — a known weak point on BMW direct-injection '
      'turbo engines',
      'طرمبة الضغط العالي — نقطة ضعف معروفة في محركات BMW التيربو ذات الحقن '
      'المباشر'),
  Bi('Low-pressure fuel pump in the tank', 'طرمبة الوقود داخل الخزان'),
];

const _bmwCooling = [
  Bi('Electric water pump — fails on many BMW engines, often with no '
      'warning beforehand',
      'طرمبة الماء الكهربائية — تتعطل في كثير من محركات BMW، وغالباً بدون '
      'إنذار مسبق'),
  Bi('Electrically heated (map) thermostat', 'الثرموستات الكهربائي'),
];

const Map<String, List<_MakerFamily>> _makerFamilies = {
  'bmw': [
    _MakerFamily('P', 0x0010, 0x0025, _bmwVanos),
    _MakerFamily('P', 0x0087, 0x0088, _bmwFuel),
    _MakerFamily('P', 0x0115, 0x0119, _bmwCooling),
    _MakerFamily('P', 0x0128, 0x0128, _bmwCooling),
    _MakerFamily('P', 0x0171, 0x0171, _bmwLean),
    _MakerFamily('P', 0x0174, 0x0174, _bmwLean),
    _MakerFamily('P', 0x0190, 0x0194, _bmwFuel),
    _MakerFamily('P', 0x0217, 0x0217, _bmwCooling),
    _MakerFamily('P', 0x0230, 0x0233, _bmwFuel),
    _MakerFamily('P', 0x0234, 0x0238, _bmwBoost),
    _MakerFamily('P', 0x0299, 0x0299, _bmwBoost),
    _MakerFamily('P', 0x0300, 0x0312, _bmwMisfire),
    _MakerFamily('P', 0x0440, 0x0459, _bmwEvap),
    _MakerFamily(
      'P', 0x0560, 0x0563, _bmwBattery,
      Bi('After fitting a new battery, register it — the Maintenance screen '
          'can do this for BMW.',
          'بعد تركيب بطارية جديدة سجّلها — شاشة الصيانة تقدر تسوي هذا لسيارات '
          'BMW.'),
    ),
  ],
};

const _bmwLean = [
  Bi('Cracked crankcase vent (PCV) valve built into the valve cover — very '
      'common on BMW, often with a whistle at idle',
      'صمام تهوية علبة المرافق (PCV) المدمج في غطاء البلوف متشقق — شائع جداً '
      'في BMW، وغالباً مع صفير عند الخمول'),
  Bi('Worn seal on the oil filler cap', 'جلدة غطاء فتحة الزيت تالفة'),
];

const _bmwMisfire = [
  Bi('Ignition coils and spark plugs — turbo BMW engines wear plugs out '
      'sooner than non-turbo ones',
      'الكويلات والبواجي — محركات BMW التيربو تستهلك البواجي أسرع من غير '
      'التيربو'),
  Bi('A leaking or failing injector (direct injection)',
      'بخاخ يسرّب أو تالف (حقن مباشر)'),
];

const _bmwEvap = [
  Bi('The DMTL leak-test pump next to the charcoal canister (BMW\'s own '
      'EVAP leak tester)',
      'مضخة فحص التسريب DMTL بجانب علبة الفحم (جهاز BMW لفحص تسريب الأبخرة)'),
];

const _bmwBattery = [
  Bi('Intelligent battery sensor (IBS) on the negative terminal',
      'حساس البطارية الذكي (IBS) على القطب السالب'),
  Bi('A new battery that was never registered',
      'بطارية جديدة لم يتم تسجيلها'),
];
