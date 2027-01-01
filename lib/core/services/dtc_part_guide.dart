/// The illustrated explanation of a fault: what the part is and does, what
/// the code says went wrong with it, what the driver may notice, what
/// happens if it is left, and where the part sits on the car — with one or
/// two drawings of the part.
///
/// A guide is chosen by the [DtcPart] of the code's [DtcAdvice], so it is
/// exactly as specific as that advice: a group of SAE codes shares a guide,
/// and a manufacturer-controlled code gets the guide of its system only.
/// [DtcPartGuide.lookup] returns the advice's match level with the guide so
/// the screen can say which of the two it is showing.
///
/// A fault read from one module in a deep check carries one more clue: the
/// module that stored it. When its code says nothing more specific — a
/// maker's own numbering such as BMW's "930A12", or a manufacturer-range
/// code — the guide of that module's system is used ([DtcPartGuide.ofModule]).
///
/// The drawings are schematic illustrations made for this app, not photos
/// of any particular car: the real part looks different on each model.
library;

import 'dtc_advice.dart';
import 'obd_modules.dart' show VehicleModule;

/// A drawing in `assets/dtc_guide/` and what it shows.
class DtcFigure {
  const DtcFigure(this.name, this.caption);

  /// File name without extension.
  final String name;

  final Bi caption;

  String get asset => 'assets/dtc_guide/$name.svg';
}

/// A point on the side-view car drawing, as fractions of its width and
/// height (the car faces left).
class DtcSpot {
  const DtcSpot(this.x, this.y);

  final double x;
  final double y;
}

/// Where a part usually sits, marked on [DtcZone.carAsset].
enum DtcZone {
  engine([DtcSpot(0.212, 0.629)]),
  intake([DtcSpot(0.181, 0.571)]),
  front([DtcSpot(0.094, 0.643)]),
  exhaustFront([DtcSpot(0.419, 0.750)]),
  exhaust([DtcSpot(0.472, 0.793)]),
  transmission([DtcSpot(0.350, 0.671)]),
  fuelTank([DtcSpot(0.606, 0.721)]),
  fuelFiller([DtcSpot(0.838, 0.514)]),
  wheels([DtcSpot(0.256, 0.743), DtcSpot(0.756, 0.743)]),
  cabin([DtcSpot(0.406, 0.486)]),
  battery([DtcSpot(0.156, 0.557)]),
  rearSeat([DtcSpot(0.669, 0.600)]),

  /// The ABS unit in the engine bay and the sensors at the wheels.
  brakes([
    DtcSpot(0.165, 0.560),
    DtcSpot(0.256, 0.743),
    DtcSpot(0.756, 0.743),
  ]),

  /// The steering rack, between the front wheels.
  steering([DtcSpot(0.300, 0.650)]);

  const DtcZone(this.spots);

  final List<DtcSpot> spots;

  static const String carAsset = 'assets/dtc_guide/car_side.svg';

  /// Width / height of [carAsset].
  static const double carAspect = 320 / 140;
}

class DtcPartGuide {
  const DtcPartGuide({
    required this.name,
    required this.what,
    required this.fault,
    required this.symptoms,
    required this.ifIgnored,
    required this.where,
    required this.figures,
    this.zone,
  });

  /// The part or system, as a workshop would call it.
  final Bi name;

  /// What the part is and what it does.
  final Bi what;

  /// What the code says went wrong.
  final Bi fault;

  /// What the driver may notice.
  final List<Bi> symptoms;

  /// What happens if the fault is left.
  final Bi ifIgnored;

  /// Where the part sits, in words.
  final Bi where;

  /// Null when the part has no usual place (it differs too much between
  /// cars, or it is spread through the whole car).
  final DtcZone? zone;

  /// One or two drawings, the main one first.
  final List<DtcFigure> figures;

  static DtcPartGuide of(DtcPart part) => _guides[part]!;

  /// The guide of the system [module] looks after.
  static DtcPartGuide ofModule(VehicleModule module) => _moduleGuides[module]!;

  /// The guide for [code] and how specific it is, or null when nothing is
  /// known about it.
  ///
  /// [module] is the module the fault was read from, in a deep check. Its
  /// system's guide answers whenever [code] has no group of its own — and
  /// when it is not a well-formed trouble code at all (a maker's own
  /// numbering) — always at the general level, since it is about the
  /// system, not the exact part.
  static ({DtcPartGuide guide, DtcAdviceMatch match})? lookup(
    String code, {
    VehicleModule? module,
  }) {
    final advice = DtcAdvice.lookup(code);
    if (module != null &&
        (advice == null || advice.match == DtcAdviceMatch.general)) {
      return (guide: ofModule(module), match: DtcAdviceMatch.general);
    }
    if (advice == null) return null;
    return (guide: of(advice.part), match: advice.match);
  }

  DtcPartGuide _withFault(Bi fault) => DtcPartGuide(
        name: name,
        what: what,
        fault: fault,
        symptoms: symptoms,
        ifIgnored: ifIgnored,
        where: where,
        zone: zone,
        figures: figures,
      );
}

// ── Drawings ──────────────────────────────────────────────────────────────

const _figSparkPlug = DtcFigure(
  'spark_plug',
  Bi(
    'A spark plug. The spark jumps the small gap at its tip (highlighted); '
        'a worn or dirty tip gives a weak spark.',
    'شمعة احتراق (بوجي). الشرارة تقفز في الفجوة الصغيرة عند طرفها (الجزء '
        'المظلَّل)، والطرف المتآكل أو المتسخ يعطي شرارة ضعيفة.',
  ),
);
const _figCoil = DtcFigure(
  'ignition_coil',
  Bi(
    'An ignition coil. It sits on top of the spark plug and gives it its '
        'high voltage.',
    'كويل الإشعال. يركب فوق البوجي مباشرة ويمدّه بالجهد العالي.',
  ),
);
const _figO2 = DtcFigure(
  'oxygen_sensor',
  Bi(
    'An oxygen sensor screwed into the exhaust pipe. Its tip (highlighted) '
        'sits in the exhaust gas.',
    'حساس الأكسجين مثبَّت في ماسورة العادم. طرفه (المظلَّل) داخل غازات '
        'العادم.',
  ),
);
const _figCatalyst = DtcFigure(
  'catalytic_converter',
  Bi(
    'The catalytic converter, opened to show its honeycomb (highlighted). '
        'The two oxygen sensors, before and after it, are in violet.',
    'المحوّل الحفاز (الدبة) مقطوعاً ليظهر قرص الخلايا بداخله (المظلَّل). '
        'حساسا الأكسجين قبله وبعده باللون البنفسجي.',
  ),
);
const _figEvap = DtcFigure(
  'fuel_cap_evap',
  Bi(
    'The fuel tank with its cap (highlighted), the charcoal canister that '
        'holds the vapour, and the valve that sends it to the engine.',
    'خزان الوقود وغطاؤه (المظلَّل)، وعلبة الكربون التي تحبس الأبخرة، '
        'والصمام الذي يرسلها إلى المحرك.',
  ),
);
const _figCooling = DtcFigure(
  'cooling_system',
  Bi(
    'The cooling circuit: radiator on the left, engine on the right. The '
        'thermostat (highlighted) sits between them; the temperature '
        'sensor is in violet.',
    'دورة التبريد: الرديتر يساراً والمحرك يميناً. الثرموستات (بلف '
        'الحرارة، المظلَّل) بينهما، وحساس الحرارة باللون البنفسجي.',
  ),
);
const _figFan = DtcFigure(
  'radiator_fan',
  Bi(
    'The electric fan (highlighted) in front of the radiator.',
    'المروحة الكهربائية (المظلَّلة) أمام الرديتر.',
  ),
);
const _figTransmission = DtcFigure(
  'transmission',
  Bi(
    'An automatic gearbox. The gears inside are highlighted; the oil pan '
        'with the valve body is underneath.',
    'ناقل الحركة الأوتوماتيكي (القير). التروس الداخلية مظلَّلة، وأسفله '
        'كرتير الزيت وبداخله لوحة الصمامات.',
  ),
);
const _figTiming = DtcFigure(
  'timing_chain',
  Bi(
    'The timing chain (highlighted) links the crankshaft at the bottom to '
        'the two camshafts at the top. The tensioner is in violet.',
    'جنزير التوقيت (المظلَّل) يربط عمود الكرنك في الأسفل بعمودي الكامات '
        'في الأعلى. الشدّاد باللون البنفسجي.',
  ),
);
const _figInjector = DtcFigure(
  'fuel_injector',
  Bi(
    'A fuel injector on the fuel rail, spraying a fine mist of fuel '
        '(highlighted).',
    'بخاخ الوقود مركَّب على مسطرة الوقود، ويرش رذاذاً ناعماً من الوقود '
        '(المظلَّل).',
  ),
);
const _figFuelPump = DtcFigure(
  'fuel_pump',
  Bi(
    'The fuel pump (highlighted) sits inside the tank, in the fuel, and '
        'pushes it up the line to the engine.',
    'طرمبة البنزين (المظلَّلة) داخل الخزان مغمورة في الوقود، وتدفعه عبر '
        'الخط إلى المحرك.',
  ),
);
const _figMaf = DtcFigure(
  'maf_sensor',
  Bi(
    'The air-flow sensor (highlighted) in the intake tube, right after the '
        'air filter box.',
    'حساس الهواء (المظلَّل) في مجرى السحب بعد علبة فلتر الهواء مباشرة.',
  ),
);
const _figThrottle = DtcFigure(
  'throttle_body',
  Bi(
    'The throttle body. The flap (highlighted) opens to let air in; the '
        'electric motor that moves it is on the right.',
    'بوابة الهواء (الثروتل). القرص (المظلَّل) يفتح ليدخل الهواء، والموتور '
        'الكهربائي الذي يحركه على اليمين.',
  ),
);
const _figTurbo = DtcFigure(
  'turbocharger',
  Bi(
    'A turbocharger. Exhaust gas spins the hot side (highlighted), which '
        'drives the cold side (violet) that pumps air into the engine.',
    'التيربو. غاز العادم يدير الجهة الساخنة (المظلَّلة) فتدير الجهة '
        'الباردة (البنفسجية) التي تضغط الهواء إلى المحرك.',
  ),
);
const _figKnock = DtcFigure(
  'knock_sensor',
  Bi(
    'The knock sensor (highlighted), bolted to the engine block where it '
        'can feel its vibrations.',
    'حساس الطرق (المظلَّل) مربوط ببلوك المحرك ليلتقط اهتزازاته.',
  ),
);
const _figReluctor = DtcFigure(
  'crank_sensor',
  Bi(
    'A position sensor (highlighted) reading the teeth of a wheel as it '
        'turns.',
    'حساس الوضع (المظلَّل) يقرأ أسنان العجلة أثناء دورانها.',
  ),
);
const _figWheelSpeed = DtcFigure(
  'wheel_speed_sensor',
  Bi(
    'A wheel hub with its brake disc. The sensor on the right reads the '
        'toothed ring (both highlighted).',
    'محور العجلة مع قرص الفرامل. الحساس على اليمين يقرأ الحلقة المسننة '
        '(كلاهما مظلَّل).',
  ),
);
const _figGlowPlug = DtcFigure(
  'glow_plug',
  Bi(
    'A glow plug. Its tip (highlighted) glows red-hot to heat the cylinder.',
    'شمعة التوهج (التسخين). طرفها (المظلَّل) يتوهج ليسخّن الأسطوانة.',
  ),
);
const _figEgr = DtcFigure(
  'egr_valve',
  Bi(
    'The EGR valve (highlighted) between the exhaust, at the bottom, and '
        'the intake, at the top.',
    'صمام EGR (المظلَّل) بين العادم في الأسفل ومجرى السحب في الأعلى.',
  ),
);
const _figAirPump = DtcFigure(
  'air_pump',
  Bi(
    'The air pump (highlighted) pushes fresh air through a one-way valve '
        'into the exhaust manifold.',
    'مضخة الهواء (المظلَّلة) تدفع هواءً نقياً عبر صمام باتجاه واحد إلى '
        'مجمع العادم.',
  ),
);
const _figOil = DtcFigure(
  'oil_pressure',
  Bi(
    'The engine with its oil pan. The oil-pressure sensor (highlighted) is '
        'on the side of the block.',
    'المحرك مع كرتير الزيت. حساس ضغط الزيت (المظلَّل) على جانب البلوك.',
  ),
);
const _figCharging = DtcFigure(
  'battery_alternator',
  Bi(
    'The battery with its two terminals (highlighted) and the alternator '
        'that charges it.',
    'البطارية وطرفاها (المظلَّلان) والدينمو الذي يشحنها.',
  ),
);
const _figEcu = DtcFigure(
  'ecu',
  Bi(
    'A control unit: the processor (highlighted) and the large connector '
        'that carries every sensor and actuator wire.',
    'وحدة تحكم (كمبيوتر): المعالج (المظلَّل) والموصل الكبير الذي تمر به '
        'أسلاك كل الحساسات.',
  ),
);
const _figNetwork = DtcFigure(
  'can_network',
  Bi(
    'The car\'s computers share one pair of wires. The highlighted one has '
        'dropped off the network.',
    'كمبيوترات السيارة تتشارك زوجاً واحداً من الأسلاك. الوحدة المظلَّلة '
        'انقطعت عن الشبكة.',
  ),
);
const _figHybrid = DtcFigure(
  'hybrid_battery',
  Bi(
    'The high-voltage battery pack. One weak module (highlighted) is '
        'enough to set a fault; the thick cables are high-voltage.',
    'بطارية الجهد العالي. خلية ضعيفة واحدة (المظلَّلة) تكفي لتسجيل العطل، '
        'والكابلات السميكة هي كابلات الجهد العالي.',
  ),
);
const _figAirbag = DtcFigure(
  'airbag',
  Bi(
    'The driver\'s airbag (highlighted) inside the steering wheel, wired '
        'to the airbag control unit.',
    'وسادة السائق الهوائية (المظلَّلة) داخل المقود، موصولة بوحدة تحكم '
        'الوسائد.',
  ),
);
const _figEngine = DtcFigure(
  'engine',
  Bi(
    'An engine from the side: ignition coils on top, the cylinders '
        '(highlighted) in the block, the oil pan underneath.',
    'المحرك من الجانب: الكويلات في الأعلى، والأسطوانات (المظلَّلة) داخل '
        'البلوك، وكرتير الزيت في الأسفل.',
  ),
);
const _figLeak = DtcFigure(
  'intake_leak',
  Bi(
    'The intake manifold. A cracked rubber hose (highlighted) lets in air '
        'the engine computer never measured.',
    'مجمع السحب. خرطوم مطاطي مشقوق (المظلَّل) يُدخل هواءً لم يحسبه '
        'كمبيوتر المحرك.',
  ),
);
const _figConnector = DtcFigure(
  'sensor_connector',
  Bi(
    'A sensor and its plug. Loose or corroded pins (highlighted) are a '
        'very common cause of circuit faults.',
    'حساس مع فيشته. الأطراف المرتخية أو المتأكسدة (المظلَّلة) سبب شائع '
        'جداً لأعطال الدوائر.',
  ),
);
const _figFuses = DtcFigure(
  'fuse_box',
  Bi(
    'A fuse box. A blown fuse (highlighted) has a broken strip inside.',
    'علبة الفيوزات. الفيوز المحروق (المظلَّل) يكون شريطه الداخلي مقطوعاً.',
  ),
);

const _figAbsUnit = DtcFigure(
  'abs_unit',
  Bi(
    'The ABS unit: a valve block (highlighted) with the brake pipes on top, '
        'its pump motor on the left and its computer on the right.',
    'وحدة ABS: بلوك الصمامات (المظلَّل) وفوقه مواسير الفرامل، وموتور '
        'المضخة يساراً والكمبيوتر يميناً.',
  ),
);
const _figSteering = DtcFigure(
  'steering_rack',
  Bi(
    'The steering rack with its electric motor (highlighted). The sensor '
        'that feels how hard you turn the wheel is in violet.',
    'جهاز التوجيه مع موتوره الكهربائي (المظلَّل). الحساس الذي يقيس قوة '
        'تدويرك للمقود باللون البنفسجي.',
  ),
);
const _figCluster = DtcFigure(
  'instrument_cluster',
  Bi(
    'The instrument cluster: two gauges with the display and the warning '
        'lamps (highlighted) between them.',
    'لوحة العدادات: عدادان وبينهما الشاشة ومصابيح التحذير (المظلَّلة).',
  ),
);

// ── Guides ────────────────────────────────────────────────────────────────

const Map<DtcPart, DtcPartGuide> _guides = {
  DtcPart.misfire: DtcPartGuide(
    name: Bi(
      'Spark plugs and ignition coils (misfire)',
      'البواجي وكويلات الإشعال (تفتفة المحرك)',
    ),
    what: Bi(
      'Each cylinder has a spark plug that lights the fuel and air, and an '
          'ignition coil that turns the battery\'s 12 volts into the tens '
          'of thousands of volts the spark needs.',
      'في كل أسطوانة شمعة احتراق (بوجي) تشعل خليط الوقود والهواء، وكويل '
          'إشعال يحوّل 12 فولت من البطارية إلى عشرات الآلاف من الفولتات '
          'اللازمة للشرارة.',
    ),
    fault: Bi(
      'A cylinder did not fire properly. The engine computer notices it '
          'because the crankshaft slows down for an instant. P0300 means '
          'the misfire moves between cylinders; P0301 to P0312 name the '
          'cylinder in the last two digits.',
      'إحدى الأسطوانات لم تشتعل كما يجب. كمبيوتر المحرك يكتشف ذلك لأن عمود '
          'الكرنك يتباطأ للحظة. الرمز P0300 يعني أن الخلل يتنقل بين '
          'الأسطوانات، والرموز من P0301 إلى P0312 تحدد رقم الأسطوانة في '
          'آخر خانتين.',
    ),
    symptoms: [
      Bi('The engine shakes at idle', 'اهتزاز المحرك والسيارة واقفة'),
      Bi(
        'Jerking or loss of power when accelerating',
        'تقطيع أو ضعف في العزم عند الدعس',
      ),
      Bi(
        'The check-engine light flashes while it is misfiring',
        'وميض مصباح فحص المحرك أثناء التفتفة',
      ),
      Bi(
        'Higher fuel use and a fuel smell from the exhaust',
        'زيادة صرف الوقود ورائحة بنزين من العادم',
      ),
    ],
    ifIgnored: Bi(
      'The unburned fuel goes into the exhaust, overheats the catalytic '
          'converter and can destroy it — a far more expensive repair than '
          'plugs or a coil.',
      'الوقود غير المحترق يذهب إلى العادم فيرفع حرارة المحوّل الحفاز '
          '(الدبة) وقد يتلفه، وإصلاحه أغلى بكثير من البواجي أو الكويل.',
    ),
    where: Bi(
      'On top of the engine: one coil per cylinder on the valve cover, '
          'with the spark plug underneath it.',
      'أعلى المحرك: كويل لكل أسطوانة فوق غطاء الصمامات، والبوجي تحته '
          'مباشرة.',
    ),
    zone: DtcZone.engine,
    figures: [_figSparkPlug, _figCoil],
  ),
  DtcPart.ignitionCoil: DtcPartGuide(
    name: Bi('Ignition coil circuit', 'دائرة كويل الإشعال'),
    what: Bi(
      'An ignition coil turns the battery\'s 12 volts into the very high '
          'voltage the spark plug needs. The engine computer switches each '
          'coil on and off at exactly the right moment.',
      'كويل الإشعال يحوّل 12 فولت من البطارية إلى الجهد العالي جداً الذي '
          'يحتاجه البوجي. كمبيوتر المحرك يشغّل كل كويل ويطفئه في اللحظة '
          'المحددة تماماً.',
    ),
    fault: Bi(
      'The computer found an electrical fault in the circuit of one coil: '
          'the coil itself, its plug or the wiring to it. The last letter '
          'or digit of the code says which coil.',
      'الكمبيوتر وجد خللاً كهربائياً في دائرة أحد الكويلات: الكويل نفسه أو '
          'فيشته أو أسلاكه. الخانة الأخيرة من الرمز تحدد أي كويل.',
    ),
    symptoms: [
      Bi('The engine shakes and misfires', 'اهتزاز وتفتفة في المحرك'),
      Bi('Clear loss of power', 'ضعف واضح في العزم'),
      Bi('Hard starting', 'صعوبة في التشغيل'),
      Bi('Fuel smell from the exhaust', 'رائحة بنزين من العادم'),
    ],
    ifIgnored: Bi(
      'A cylinder with no spark sends raw fuel into the exhaust, which '
          'overheats and damages the catalytic converter.',
      'الأسطوانة التي بلا شرارة ترسل وقوداً خاماً إلى العادم فترتفع حرارة '
          'المحوّل الحفاز (الدبة) ويتلف.',
    ),
    where: Bi(
      'On top of the engine, one coil above each spark plug.',
      'أعلى المحرك، كويل فوق كل بوجي.',
    ),
    zone: DtcZone.engine,
    figures: [_figCoil, _figConnector],
  ),
  DtcPart.catalyst: DtcPartGuide(
    name: Bi('Catalytic converter', 'المحوّل الحفاز (الدبة)'),
    what: Bi(
      'A honeycomb coated with precious metals inside the exhaust. As the '
          'hot gas passes through it, harmful gases are turned into less '
          'harmful ones.',
      'قرص خلايا مطلي بمعادن ثمينة داخل العادم. عند مرور الغاز الساخن '
          'خلاله تتحول الغازات الضارة إلى غازات أقل ضرراً.',
    ),
    fault: Bi(
      'The computer compares the oxygen sensor before the converter with '
          'the one after it. When the rear sensor starts to copy the front '
          'one, the converter is no longer cleaning the gas well enough.',
      'الكمبيوتر يقارن حساس الأكسجين قبل المحوّل بالحساس الذي بعده. إذا '
          'صارت قراءة الخلفي تشبه الأمامي فالمحوّل لم يعد ينظف الغازات '
          'كما يجب.',
    ),
    symptoms: [
      Bi(
        'Often nothing but the check-engine light',
        'غالباً لا شيء سوى مصباح فحص المحرك',
      ),
      Bi(
        'A rotten-egg smell from the exhaust',
        'رائحة كبريت (بيض فاسد) من العادم',
      ),
      Bi(
        'Weak acceleration if it is clogged',
        'ضعف في التسارع إذا كان مسدوداً',
      ),
      Bi(
        'A rattle from under the car',
        'صوت خشخشة من أسفل السيارة',
      ),
    ],
    ifIgnored: Bi(
      'A clogged converter chokes the exhaust: the engine loses power and '
          'runs hot. It rarely fails by itself — a misfire or burning oil '
          'usually killed it, so that cause has to be fixed first.',
      'المحوّل المسدود يخنق العادم فيضعف المحرك وترتفع حرارته. ونادراً ما '
          'يتلف وحده؛ غالباً أتلفته تفتفة المحرك أو حرق الزيت، فيجب إصلاح '
          'ذلك السبب أولاً.',
    ),
    where: Bi(
      'Under the car, in the exhaust pipe just after the engine.',
      'أسفل السيارة، في ماسورة العادم بعد المحرك مباشرة.',
    ),
    zone: DtcZone.exhaust,
    figures: [_figCatalyst],
  ),
  DtcPart.evap: DtcPartGuide(
    name: Bi(
      'Fuel vapour system (EVAP) and fuel cap',
      'نظام أبخرة الوقود (EVAP) وغطاء الخزان',
    ),
    what: Bi(
      'Petrol gives off vapour. Instead of letting it escape, this system '
          'holds it in a charcoal canister and later feeds it to the '
          'engine to be burned. The fuel cap is what seals the system.',
      'البنزين يتبخر. بدل أن تتسرب الأبخرة إلى الهواء، يحبسها هذا النظام '
          'في علبة كربون ثم يرسلها إلى المحرك لتُحرق. وغطاء الخزان هو ما '
          'يُحكم إغلاق النظام.',
    ),
    fault: Bi(
      'The computer closed the system and checked that it holds pressure. '
          'It found a leak — small or large, depending on the code — or a '
          'valve that does not work.',
      'الكمبيوتر أغلق النظام واختبر احتفاظه بالضغط، فوجد تسريباً — صغيراً '
          'أو كبيراً بحسب الرمز — أو صماماً لا يعمل.',
    ),
    symptoms: [
      Bi(
        'Usually nothing but the check-engine light',
        'غالباً لا شيء سوى مصباح فحص المحرك',
      ),
      Bi('A fuel smell around the car', 'رائحة بنزين حول السيارة'),
      Bi(
        'A fuel cap that no longer clicks',
        'غطاء الخزان لا يُصدر صوت النقرة عند شدّه',
      ),
      Bi(
        'Hard starting right after refuelling',
        'صعوبة في التشغيل بعد تعبئة الوقود مباشرة',
      ),
    ],
    ifIgnored: Bi(
      'It does not harm the engine, but fuel vapour escapes, and a light '
          'that is always on will hide the next, more serious fault. The '
          'car may also fail its periodic inspection.',
      'لا يضر المحرك، لكن أبخرة الوقود تتسرب، والمصباح المضاء دائماً سيخفي '
          'عنك أي عطل جديد أخطر. وقد لا تجتاز السيارة الفحص الدوري.',
    ),
    where: Bi(
      'The cap is behind the fuel flap. The canister and its valves are '
          'near the fuel tank, and one valve is in the engine bay.',
      'الغطاء خلف باب تعبئة الوقود. علبة الكربون وصماماتها قرب الخزان، '
          'وأحد الصمامات في حجرة المحرك.',
    ),
    zone: DtcZone.fuelFiller,
    figures: [_figEvap],
  ),
  DtcPart.thermostat: DtcPartGuide(
    name: Bi('Thermostat', 'الثرموستات (بلف الحرارة)'),
    what: Bi(
      'A valve that keeps the coolant inside the engine until it has '
          'warmed up, then opens to send it to the radiator.',
      'صمام يُبقي سائل التبريد داخل المحرك حتى يسخن، ثم يفتح ليرسله إلى '
          'الرديتر.',
    ),
    fault: Bi(
      'The engine took too long to reach its normal temperature (about '
          '90 °C). That is almost always a thermostat stuck open.',
      'المحرك تأخر كثيراً في الوصول إلى حرارته الطبيعية (نحو 90 درجة '
          'مئوية). السبب في أغلب الحالات ثرموستات عالق مفتوحاً.',
    ),
    symptoms: [
      Bi(
        'The temperature gauge stays low',
        'مؤشر الحرارة يبقى منخفضاً',
      ),
      Bi(
        'The heater blows lukewarm air',
        'الدفاية تعطي هواءً فاتراً',
      ),
      Bi('Higher fuel use', 'زيادة في صرف الوقود'),
    ],
    ifIgnored: Bi(
      'An engine that runs cold uses more fuel and wears faster. It is not '
          'urgent, but do not leave it for months.',
      'المحرك الذي يعمل بارداً يصرف وقوداً أكثر ويتآكل أسرع. ليس عاجلاً، '
          'لكن لا تتركه شهوراً.',
    ),
    where: Bi(
      'Where the upper radiator hose meets the engine.',
      'عند التقاء خرطوم الرديتر العلوي بالمحرك.',
    ),
    zone: DtcZone.engine,
    figures: [_figCooling],
  ),
  DtcPart.overheating: DtcPartGuide(
    name: Bi('Engine overheating', 'ارتفاع حرارة المحرك'),
    what: Bi(
      'The cooling system — radiator, water pump, thermostat, fan and the '
          'coolant itself — carries heat away from the engine.',
      'نظام التبريد — الرديتر وطرمبة الماء والثرموستات والمروحة وسائل '
          'التبريد نفسه — ينقل الحرارة بعيداً عن المحرك.',
    ),
    fault: Bi(
      'The computer saw the engine temperature go above the safe limit.',
      'الكمبيوتر سجّل أن حرارة المحرك تجاوزت الحد الآمن.',
    ),
    symptoms: [
      Bi(
        'The temperature gauge in the red, or a temperature warning',
        'مؤشر الحرارة في المنطقة الحمراء أو تحذير حرارة',
      ),
      Bi(
        'Steam or a sweet smell from the engine bay',
        'بخار أو رائحة حلوة من حجرة المحرك',
      ),
      Bi(
        'The air conditioning turns warm',
        'المكيف يصير حاراً',
      ),
      Bi('Reduced power', 'انخفاض في قوة المحرك'),
    ],
    ifIgnored: Bi(
      'Driving an overheated engine warps the cylinder head and blows the '
          'head gasket — it can destroy the engine. Stop, switch off and '
          'let it cool. Never open the coolant cap while it is hot.',
      'القيادة والمحرك ساخن تلوي رأس المحرك وتحرق وجه الرأس، وقد تتلف '
          'المحرك كله. توقف وأطفئ المحرك واتركه يبرد. لا تفتح غطاء سائل '
          'التبريد أبداً وهو ساخن.',
    ),
    where: Bi(
      'The radiator and fan are at the very front; hoses connect them to '
          'the engine.',
      'الرديتر والمروحة في مقدمة السيارة، وتربطهما الخراطيم بالمحرك.',
    ),
    zone: DtcZone.front,
    figures: [_figCooling, _figFan],
  ),
  DtcPart.coolantSensor: DtcPartGuide(
    name: Bi(
      'Coolant temperature sensor',
      'حساس حرارة سائل التبريد',
    ),
    what: Bi(
      'A small sensor screwed into the engine that tells the computer how '
          'hot the coolant is. The computer uses it to set the fuel, the '
          'fan and the gauge.',
      'حساس صغير مثبَّت في المحرك يخبر الكمبيوتر بحرارة سائل التبريد. '
          'الكمبيوتر يعتمد عليه في ضبط الوقود والمروحة ومؤشر الحرارة.',
    ),
    fault: Bi(
      'Its signal is missing or makes no sense: the sensor, its plug or '
          'its wiring.',
      'إشارته مفقودة أو غير منطقية: الحساس نفسه أو فيشته أو أسلاكه.',
    ),
    symptoms: [
      Bi(
        'The temperature gauge reads wrong or not at all',
        'مؤشر الحرارة يقرأ خطأ أو لا يتحرك',
      ),
      Bi(
        'The fan runs all the time, or never',
        'المروحة تعمل طوال الوقت أو لا تعمل أبداً',
      ),
      Bi('Hard starting', 'صعوبة في التشغيل'),
      Bi(
        'High fuel use and black smoke',
        'صرف وقود عالٍ ودخان أسود',
      ),
    ],
    ifIgnored: Bi(
      'Without the real temperature the computer guesses: the fuel mixture '
          'is wrong, and real overheating can go unnoticed.',
      'بدون الحرارة الحقيقية الكمبيوتر يخمّن: خليط الوقود يصير خاطئاً، '
          'وقد ترتفع الحرارة فعلاً دون أن تنتبه.',
    ),
    where: Bi(
      'On the engine, near the thermostat housing.',
      'على المحرك، قرب بيت الثرموستات.',
    ),
    zone: DtcZone.engine,
    figures: [_figCooling, _figConnector],
  ),
  DtcPart.coolingFan: DtcPartGuide(
    name: Bi('Radiator cooling fan', 'مروحة تبريد الرديتر'),
    what: Bi(
      'An electric fan that pulls air through the radiator when the car '
          'is slow or stopped, and whenever the air conditioning is on.',
      'مروحة كهربائية تسحب الهواء عبر الرديتر عندما تكون السيارة بطيئة أو '
          'واقفة، وكلما كان المكيف يعمل.',
    ),
    fault: Bi(
      'The computer found an electrical fault in the fan circuit: the '
          'fuse, the relay, the fan motor or the wiring.',
      'الكمبيوتر وجد خللاً كهربائياً في دائرة المروحة: الفيوز أو الريليه '
          'أو موتور المروحة أو الأسلاك.',
    ),
    symptoms: [
      Bi(
        'The temperature climbs in traffic but is fine on the highway',
        'الحرارة ترتفع في الزحام وتعتدل على الخط السريع',
      ),
      Bi(
        'The air conditioning turns warm when the car is stopped',
        'المكيف يصير حاراً والسيارة واقفة',
      ),
      Bi(
        'The fan never runs, or never stops',
        'المروحة لا تعمل أبداً أو لا تتوقف',
      ),
    ],
    ifIgnored: Bi(
      'The engine will overheat in traffic — quickly in hot weather — and '
          'overheating can destroy it.',
      'المحرك سترتفع حرارته في الزحام — وبسرعة في الجو الحار — وارتفاع '
          'الحرارة قد يتلفه.',
    ),
    where: Bi(
      'At the very front of the car, attached to the radiator.',
      'في مقدمة السيارة، مثبتة على الرديتر.',
    ),
    zone: DtcZone.front,
    figures: [_figFan, _figFuses],
  ),
  DtcPart.transmission: DtcPartGuide(
    name: Bi('Automatic transmission', 'ناقل الحركة الأوتوماتيكي (القير)'),
    what: Bi(
      'The gearbox changes gear using oil pressure that electric valves '
          '(solenoids) direct, under the control of its own computer.',
      'القير يبدّل السرعات بضغط الزيت الذي توجّهه صمامات كهربائية '
          '(سلونويدات)، وله كمبيوتر خاص يتحكم به.',
    ),
    fault: Bi(
      'P0700 only says that the gearbox computer has stored a fault of its '
          'own — the real code is inside that computer. The other codes of '
          'this group point to a speed sensor, a shift valve or a gear '
          'that is slipping.',
      'الرمز P0700 يقول فقط إن كمبيوتر القير سجّل عطلاً عنده، والرمز '
          'الحقيقي داخل ذلك الكمبيوتر. باقي رموز هذه المجموعة تشير إلى '
          'حساس سرعة أو صمام تعشيق أو سرعة تنزلق.',
    ),
    symptoms: [
      Bi('Harsh or late gear changes', 'تعشيق عنيف أو متأخر'),
      Bi(
        'Stuck in one gear (limp mode)',
        'القير يثبت على سرعة واحدة (وضع الطوارئ)',
      ),
      Bi(
        'Revs rise without the car speeding up',
        'ارتفاع دورات المحرك دون أن تتسارع السيارة',
      ),
      Bi(
        'A delay when selecting D or R',
        'تأخر عند وضع الناقل على D أو R',
      ),
    ],
    ifIgnored: Bi(
      'A slipping gearbox burns its clutches and its oil quickly: what '
          'starts as a cheap valve or oil problem ends as a full rebuild.',
      'القير الذي ينزلق يحرق صحونه وزيته بسرعة: ما يبدأ بصمام رخيص أو '
          'مشكلة زيت ينتهي بتوضيب كامل.',
    ),
    where: Bi(
      'Bolted to the back of the engine (beside it on front-wheel-drive '
          'cars).',
      'مربوط بالمحرك من الخلف (وبجانبه في سيارات الدفع الأمامي).',
    ),
    zone: DtcZone.transmission,
    figures: [_figTransmission],
  ),
  DtcPart.timing: DtcPartGuide(
    name: Bi(
      'Camshaft timing (chain and variable valve timing)',
      'توقيت الكامات (الجنزير ونظام توقيت الصمامات المتغير)',
    ),
    what: Bi(
      'A chain or belt ties the crankshaft to the camshafts so the valves '
          'open exactly in step with the pistons. Variable valve timing '
          '(VVT, VANOS…) then shifts that timing using oil pressure.',
      'جنزير أو سير يربط عمود الكرنك بأعمدة الكامات لتفتح الصمامات بتوافق '
          'تام مع المكابس. ثم يغيّر نظام التوقيت المتغير (VVT أو VANOS…) '
          'هذا التوقيت باستخدام ضغط الزيت.',
    ),
    fault: Bi(
      'The camshaft is not where the computer asked for, or does not line '
          'up with the crankshaft: a stretched chain, a sticking valve of '
          'the timing system, or low or dirty oil.',
      'عمود الكامات ليس في الوضع الذي طلبه الكمبيوتر، أو لا يتوافق مع '
          'الكرنك: جنزير متمدد، أو صمام نظام التوقيت عالق، أو زيت ناقص '
          'أو متسخ.',
    ),
    symptoms: [
      Bi(
        'A rattle for a few seconds on a cold start',
        'صوت خشخشة لثوانٍ عند التشغيل على البارد',
      ),
      Bi('Rough idle or stalling', 'خمول غير مستقر أو انطفاء'),
      Bi('Less power, more fuel', 'ضعف في العزم وزيادة في الصرف'),
      Bi('Hard starting', 'صعوبة في التشغيل'),
    ],
    ifIgnored: Bi(
      'A stretched chain can jump a tooth or break. In most engines the '
          'valves then hit the pistons, which destroys the engine.',
      'الجنزير المتمدد قد يقفز سنّاً أو ينقطع. في أغلب المحركات تصطدم '
          'الصمامات عندها بالمكابس فيتلف المحرك.',
    ),
    where: Bi(
      'At the front of the engine behind a cover; the timing valves are '
          'on the cylinder head.',
      'في مقدمة المحرك خلف غطاء، وصمامات التوقيت على رأس المحرك.',
    ),
    zone: DtcZone.engine,
    figures: [_figTiming],
  ),
  DtcPart.oxygenSensor: DtcPartGuide(
    name: Bi('Oxygen (lambda) sensor', 'حساس الأكسجين (اللمبدا)'),
    what: Bi(
      'Sensors in the exhaust that measure the oxygen left after burning. '
          'The one before the catalytic converter lets the computer '
          'fine-tune the fuel; the one after it checks the converter.',
      'حساسات في العادم تقيس الأكسجين المتبقي بعد الاحتراق. الذي قبل '
          'المحوّل الحفاز يساعد الكمبيوتر على ضبط الوقود بدقة، والذي بعده '
          'يراقب عمل المحوّل.',
    ),
    fault: Bi(
      'The sensor\'s signal is stuck, slow or out of range, or the small '
          'heater inside it — which gets it working quickly after a cold '
          'start — has failed.',
      'إشارة الحساس ثابتة أو بطيئة أو خارج المدى، أو تعطّل السخان الصغير '
          'بداخله الذي يجعله يعمل بسرعة بعد التشغيل على البارد.',
    ),
    symptoms: [
      Bi(
        'Often nothing but the check-engine light',
        'غالباً لا شيء سوى مصباح فحص المحرك',
      ),
      Bi('Higher fuel use', 'زيادة في صرف الوقود'),
      Bi('Rough idle or hesitation', 'خمول غير مستقر أو تردد عند الدعس'),
      Bi('A strong exhaust smell', 'رائحة عادم قوية'),
    ],
    ifIgnored: Bi(
      'A wrong fuel mixture for months wastes fuel and can overheat and '
          'damage the catalytic converter.',
      'خليط وقود خاطئ لشهور يهدر الوقود وقد يرفع حرارة المحوّل الحفاز '
          '(الدبة) ويتلفه.',
    ),
    where: Bi(
      'Screwed into the exhaust pipe. "Bank 1" is the side of cylinder 1; '
          '"sensor 1" is before the catalytic converter, "sensor 2" after '
          'it.',
      'مثبَّت في ماسورة العادم. «Bank 1» هي جهة الأسطوانة رقم 1، و'
          '«Sensor 1» قبل المحوّل الحفاز و«Sensor 2» بعده.',
    ),
    zone: DtcZone.exhaustFront,
    figures: [_figO2, _figCatalyst],
  ),
  DtcPart.fuelDelivery: DtcPartGuide(
    name: Bi(
      'Fuel pump and fuel pressure',
      'طرمبة البنزين وضغط الوقود',
    ),
    what: Bi(
      'An electric pump in the tank sends fuel to the engine, and a sensor '
          'on the fuel rail reports its pressure. Direct-injection engines '
          'add a second, high-pressure pump on the engine.',
      'طرمبة كهربائية داخل الخزان ترسل الوقود إلى المحرك، وحساس على مسطرة '
          'الوقود يقيس ضغطه. محركات الحقن المباشر فيها طرمبة ثانية عالية '
          'الضغط على المحرك.',
    ),
    fault: Bi(
      'The fuel pressure is too low or too high, or there is an '
          'electrical fault in the circuit of the pump or of the pressure '
          'sensor.',
      'ضغط الوقود أقل أو أعلى من المطلوب، أو يوجد خلل كهربائي في دائرة '
          'الطرمبة أو دائرة حساس الضغط.',
    ),
    symptoms: [
      Bi(
        'Long cranking before the engine starts',
        'السلف يدور طويلاً قبل أن يشتغل المحرك',
      ),
      Bi(
        'Loss of power when accelerating hard or uphill',
        'ضعف في العزم عند الدعس القوي أو في الطلعات',
      ),
      Bi('Stalling', 'انطفاء المحرك'),
      Bi(
        'A whine from the fuel tank',
        'صوت صفير أو أنين من جهة الخزان',
      ),
    ],
    ifIgnored: Bi(
      'With too little fuel the engine runs lean and hot under load, '
          'which can damage it, and the car may stop without warning.',
      'مع نقص الوقود يعمل المحرك بخليط فقير وحرارة عالية تحت الحمل وقد '
          'يتضرر، وقد تتوقف السيارة دون إنذار.',
    ),
    where: Bi(
      'The pump is inside the fuel tank, reached from under the rear seat '
          'or the boot floor. The pressure sensor is on the fuel rail, on '
          'the engine.',
      'الطرمبة داخل خزان الوقود ويوصل إليها من تحت المقعد الخلفي أو أرضية '
          'الشنطة. حساس الضغط على مسطرة الوقود فوق المحرك.',
    ),
    zone: DtcZone.fuelTank,
    figures: [_figFuelPump, _figInjector],
  ),
  DtcPart.maf: DtcPartGuide(
    name: Bi('Mass air flow (MAF) sensor', 'حساس الهواء (MAF)'),
    what: Bi(
      'It sits right after the air filter and measures how much air the '
          'engine is breathing, so the computer can add the right amount '
          'of fuel.',
      'يقع بعد فلتر الهواء مباشرة ويقيس كمية الهواء الداخلة للمحرك، ليضيف '
          'الكمبيوتر كمية الوقود المناسبة.',
    ),
    fault: Bi(
      'Its reading is missing, or does not match what the engine should '
          'be breathing: a dirty or failed sensor, or air getting in after '
          'it.',
      'قراءته مفقودة أو لا تطابق ما يفترض أن يسحبه المحرك: حساس متسخ أو '
          'تالف، أو هواء يدخل من بعده.',
    ),
    symptoms: [
      Bi(
        'Hesitation or jerking when accelerating',
        'تردد أو تقطيع عند الدعس',
      ),
      Bi('Rough idle or stalling', 'خمول غير مستقر أو انطفاء'),
      Bi(
        'High fuel use, sometimes black smoke',
        'صرف وقود عالٍ وأحياناً دخان أسود',
      ),
      Bi('Hard starting', 'صعوبة في التشغيل'),
    ],
    ifIgnored: Bi(
      'The fuel mixture stays wrong: the car drives badly, uses more fuel '
          'and, in time, damages the catalytic converter.',
      'خليط الوقود يبقى خاطئاً: قيادة سيئة وصرف أعلى، ومع الوقت يتضرر '
          'المحوّل الحفاز (الدبة).',
    ),
    where: Bi(
      'In the air intake tube, between the air filter box and the '
          'throttle body.',
      'في مجرى الهواء بين علبة الفلتر وبوابة الهواء (الثروتل).',
    ),
    zone: DtcZone.intake,
    figures: [_figMaf],
  ),
  DtcPart.intakeAirTemp: DtcPartGuide(
    name: Bi(
      'Intake air temperature sensor',
      'حساس حرارة هواء السحب',
    ),
    what: Bi(
      'A small sensor, often built into the air-flow sensor, that measures '
          'the temperature of the incoming air. Hot air is thinner and '
          'needs less fuel.',
      'حساس صغير، غالباً مدمج في حساس الهواء، يقيس حرارة الهواء الداخل. '
          'الهواء الحار أقل كثافة ويحتاج وقوداً أقل.',
    ),
    fault: Bi(
      'Its signal is missing or makes no sense: the sensor, its plug or '
          'its wiring.',
      'إشارته مفقودة أو غير منطقية: الحساس نفسه أو فيشته أو أسلاكه.',
    ),
    symptoms: [
      Bi(
        'Usually nothing but the check-engine light',
        'غالباً لا شيء سوى مصباح فحص المحرك',
      ),
      Bi('Slightly higher fuel use', 'زيادة بسيطة في صرف الوقود'),
      Bi(
        'Harder starting in very hot or very cold weather',
        'تشغيل أصعب في الجو الحار جداً أو البارد جداً',
      ),
    ],
    ifIgnored: Bi(
      'The computer uses a fixed stand-in value. The car is drivable, but '
          'fuel and ignition are less precise.',
      'الكمبيوتر يستخدم قيمة ثابتة بديلة. السيارة تمشي، لكن ضبط الوقود '
          'والإشعال يصير أقل دقة.',
    ),
    where: Bi(
      'In the air intake tube, usually inside the air-flow sensor.',
      'في مجرى هواء السحب، وغالباً داخل حساس الهواء نفسه.',
    ),
    zone: DtcZone.intake,
    figures: [_figConnector, _figMaf],
  ),
  DtcPart.mapSensor: DtcPartGuide(
    name: Bi(
      'Manifold pressure (MAP) sensor',
      'حساس ضغط مجمع السحب (MAP)',
    ),
    what: Bi(
      'It measures the air pressure inside the intake manifold. The '
          'computer uses it to work out how hard the engine is working — '
          'and the boost pressure on turbo engines.',
      'يقيس ضغط الهواء داخل مجمع السحب. الكمبيوتر يستخدمه لمعرفة الحمل '
          'على المحرك — وضغط التيربو في المحركات المزودة به.',
    ),
    fault: Bi(
      'Its signal is missing or does not fit the conditions: a failed '
          'sensor, a cracked vacuum hose to it, or its wiring.',
      'إشارته مفقودة أو لا تتوافق مع ظروف التشغيل: حساس تالف، أو خرطوم '
          'تفريغ مشقوق موصول به، أو أسلاكه.',
    ),
    symptoms: [
      Bi('Rough idle', 'خمول غير مستقر'),
      Bi('Hesitation when accelerating', 'تردد عند الدعس'),
      Bi(
        'High fuel use, sometimes black smoke',
        'صرف وقود عالٍ وأحياناً دخان أسود',
      ),
      Bi('Loss of power', 'ضعف في العزم'),
    ],
    ifIgnored: Bi(
      'The wrong fuel mixture wastes fuel, dirties the spark plugs and, in '
          'time, damages the catalytic converter.',
      'خليط الوقود الخاطئ يهدر الوقود ويوسّخ البواجي، ومع الوقت يتلف '
          'المحوّل الحفاز (الدبة).',
    ),
    where: Bi(
      'On the intake manifold, or joined to it by a short hose.',
      'على مجمع السحب، أو موصول به بخرطوم قصير.',
    ),
    zone: DtcZone.intake,
    figures: [_figConnector, _figLeak],
  ),
  DtcPart.throttle: DtcPartGuide(
    name: Bi(
      'Throttle body and accelerator pedal sensors',
      'بوابة الهواء (الثروتل) وحساسات دواسة البنزين',
    ),
    what: Bi(
      'The throttle is a flap that controls how much air the engine gets. '
          'In modern cars an electric motor moves it, following sensors on '
          'the pedal; two sensors at each end check each other.',
      'الثروتل قرص يتحكم بكمية الهواء الداخلة للمحرك. في السيارات الحديثة '
          'يحركه موتور كهربائي يتبع حساسات الدواسة، وفي كل طرف حساسان '
          'يراقب أحدهما الآخر.',
    ),
    fault: Bi(
      'Two position sensors disagree or are out of range, or the flap does '
          'not reach the position the computer asked for.',
      'حساسا الوضع يختلفان في القراءة أو خارج المدى، أو القرص لا يصل إلى '
          'الوضع الذي طلبه الكمبيوتر.',
    ),
    symptoms: [
      Bi(
        'Very little response to the pedal (limp mode)',
        'استجابة ضعيفة جداً للدواسة (وضع الطوارئ)',
      ),
      Bi(
        'An EPC or engine warning light',
        'مصباح EPC أو مصباح فحص المحرك',
      ),
      Bi(
        'Idle speed going up and down, or stalling',
        'دورات الخمول ترتفع وتنخفض، أو انطفاء',
      ),
      Bi('Delayed response', 'تأخر في الاستجابة'),
    ],
    ifIgnored: Bi(
      'For safety the computer cuts the power, and it can do so suddenly '
          'while overtaking or joining a road.',
      'لدواعي السلامة يحدّ الكمبيوتر من القوة، وقد يحدث ذلك فجأة أثناء '
          'التجاوز أو الدخول إلى طريق.',
    ),
    where: Bi(
      'The throttle body is on the intake manifold, at the end of the air '
          'intake tube. The pedal sensor is on the accelerator pedal.',
      'الثروتل على مجمع السحب في نهاية مجرى الهواء. حساس الدواسة على دواسة '
          'البنزين نفسها.',
    ),
    zone: DtcZone.intake,
    figures: [_figThrottle],
  ),
  DtcPart.idleControl: DtcPartGuide(
    name: Bi('Idle speed control', 'التحكم بدورات الخمول (السلانسيه)'),
    what: Bi(
      'With your foot off the pedal the computer holds the engine at a '
          'steady speed (about 650–850 rpm) by letting a little air past '
          'the throttle.',
      'عند رفع القدم عن الدواسة يثبّت الكمبيوتر المحرك على دورات مستقرة '
          '(نحو 650–850 دورة في الدقيقة) بتمرير قليل من الهواء عبر '
          'الثروتل.',
    ),
    fault: Bi(
      'The idle speed is higher or lower than it should be and the '
          'computer cannot correct it: a dirty throttle body, an air leak '
          'or a stuck idle valve.',
      'دورات الخمول أعلى أو أقل من المطلوب والكمبيوتر لا يستطيع تصحيحها: '
          'ثروتل متسخ، أو تسريب هواء، أو صمام خمول عالق.',
    ),
    symptoms: [
      Bi(
        'Idle too high, too low, or going up and down',
        'خمول مرتفع أو منخفض أو متذبذب',
      ),
      Bi(
        'Stalling when stopping or when the AC comes on',
        'انطفاء عند التوقف أو عند تشغيل المكيف',
      ),
      Bi('Vibration at idle', 'اهتزاز والسيارة واقفة'),
    ],
    ifIgnored: Bi(
      'The engine can stall in traffic or at a junction, and a high idle '
          'wastes fuel.',
      'قد ينطفئ المحرك في الزحام أو عند التقاطعات، والخمول المرتفع يهدر '
          'الوقود.',
    ),
    where: Bi(
      'At the throttle body, on the intake manifold.',
      'عند بوابة الهواء (الثروتل) على مجمع السحب.',
    ),
    zone: DtcZone.intake,
    figures: [_figThrottle, _figLeak],
  ),
  DtcPart.leanMixture: DtcPartGuide(
    name: Bi(
      'Fuel mixture too lean',
      'خليط الوقود فقير (هواء زائد)',
    ),
    what: Bi(
      'A petrol engine needs about 14.7 parts of air to 1 part of fuel. '
          'The computer keeps that balance by adding or removing fuel '
          'according to the oxygen sensors.',
      'محرك البنزين يحتاج نحو 14.7 جزء هواء لكل جزء وقود. الكمبيوتر يحافظ '
          'على هذا التوازن بزيادة الوقود أو تقليله حسب قراءة حساسات '
          'الأكسجين.',
    ),
    fault: Bi(
      'Lean means too much air or too little fuel, and the computer has '
          'reached the limit of what it can add. Usually air is leaking in '
          'unmeasured, the air-flow sensor is dirty, or fuel delivery is '
          'weak.',
      'الخليط الفقير يعني هواءً زائداً أو وقوداً ناقصاً، والكمبيوتر وصل إلى '
          'حد ما يستطيع إضافته. السبب غالباً هواء يتسرب دون قياس، أو حساس '
          'هواء متسخ، أو ضعف في وصول الوقود.',
    ),
    symptoms: [
      Bi('Rough or high idle', 'خمول غير مستقر أو مرتفع'),
      Bi(
        'Stumbling when accelerating',
        'تعثر عند الدعس',
      ),
      Bi(
        'A hissing sound from the engine bay',
        'صوت فحيح (تسريب هواء) من حجرة المحرك',
      ),
      Bi('Misfires and hard starting', 'تفتفة وصعوبة في التشغيل'),
    ],
    ifIgnored: Bi(
      'A lean engine runs hot: it misfires and, over time, damages the '
          'valves, the pistons and the catalytic converter.',
      'المحرك بخليط فقير يعمل بحرارة أعلى: يفتفت، ومع الوقت تتضرر '
          'الصمامات والمكابس والمحوّل الحفاز (الدبة).',
    ),
    where: Bi(
      'Leaks are usually in the rubber hoses and gaskets around the '
          'intake manifold.',
      'التسريب يكون غالباً في الخراطيم المطاطية والجلد حول مجمع السحب.',
    ),
    zone: DtcZone.intake,
    figures: [_figLeak, _figMaf],
  ),
  DtcPart.richMixture: DtcPartGuide(
    name: Bi(
      'Fuel mixture too rich',
      'خليط الوقود غني (وقود زائد)',
    ),
    what: Bi(
      'A petrol engine needs about 14.7 parts of air to 1 part of fuel. '
          'The computer keeps that balance by adding or removing fuel '
          'according to the oxygen sensors.',
      'محرك البنزين يحتاج نحو 14.7 جزء هواء لكل جزء وقود. الكمبيوتر يحافظ '
          'على هذا التوازن بزيادة الوقود أو تقليله حسب قراءة حساسات '
          'الأكسجين.',
    ),
    fault: Bi(
      'Rich means too much fuel or too little air, and the computer has '
          'reached the limit of what it can remove: a leaking injector, '
          'fuel pressure too high, a clogged air filter or a sensor that '
          'reads wrong.',
      'الخليط الغني يعني وقوداً زائداً أو هواءً ناقصاً، والكمبيوتر وصل إلى '
          'حد ما يستطيع تقليله: بخاخ يسرّب، أو ضغط وقود مرتفع، أو فلتر '
          'هواء مسدود، أو حساس يقرأ خطأ.',
    ),
    symptoms: [
      Bi(
        'Black smoke and a fuel smell from the exhaust',
        'دخان أسود ورائحة بنزين من العادم',
      ),
      Bi('High fuel use', 'صرف وقود عالٍ'),
      Bi('Rough idle', 'خمول غير مستقر'),
      Bi('Black, sooty spark plugs', 'بواجي سوداء عليها كربون'),
    ],
    ifIgnored: Bi(
      'The extra fuel washes the oil off the cylinder walls and thins the '
          'engine oil, dirties the spark plugs, and overheats and destroys '
          'the catalytic converter.',
      'الوقود الزائد يغسل الزيت عن جدران الأسطوانات ويخفف زيت المحرك، '
          'ويوسّخ البواجي، ويرفع حرارة المحوّل الحفاز (الدبة) ويتلفه.',
    ),
    where: Bi(
      'The injectors are on the engine; the air filter is in its box at '
          'the start of the intake.',
      'البخاخات على المحرك، وفلتر الهواء في علبته عند بداية مجرى السحب.',
    ),
    zone: DtcZone.engine,
    figures: [_figInjector, _figO2],
  ),
  DtcPart.injector: DtcPartGuide(
    name: Bi('Fuel injector circuit', 'دائرة بخاخ الوقود'),
    what: Bi(
      'An injector is an electric valve that sprays a precisely timed mist '
          'of fuel for its cylinder. There is one per cylinder.',
      'البخاخ صمام كهربائي يرش رذاذاً من الوقود لأسطوانته في توقيت دقيق. '
          'لكل أسطوانة بخاخ.',
    ),
    fault: Bi(
      'The computer found an electrical fault in the circuit of one '
          'injector: the injector itself, its plug or the wiring. The last '
          'digits of the code say which cylinder.',
      'الكمبيوتر وجد خللاً كهربائياً في دائرة أحد البخاخات: البخاخ نفسه أو '
          'فيشته أو أسلاكه. الخانات الأخيرة من الرمز تحدد الأسطوانة.',
    ),
    symptoms: [
      Bi(
        'The engine shakes: one cylinder is not working',
        'اهتزاز المحرك: أسطوانة لا تعمل',
      ),
      Bi('Loss of power', 'ضعف في العزم'),
      Bi('A fuel smell', 'رائحة بنزين'),
      Bi('Hard starting', 'صعوبة في التشغيل'),
    ],
    ifIgnored: Bi(
      'The cylinder gets either no fuel, and misfires, or too much, which '
          'washes away its oil and damages the catalytic converter.',
      'الأسطوانة إما لا يصلها وقود فتفتفت، أو يصلها أكثر من اللازم فيغسل '
          'زيتها ويتلف المحوّل الحفاز (الدبة).',
    ),
    where: Bi(
      'On the engine, plugged into the fuel rail.',
      'على المحرك، مركَّبة في مسطرة الوقود.',
    ),
    zone: DtcZone.engine,
    figures: [_figInjector, _figConnector],
  ),
  DtcPart.turbo: DtcPartGuide(
    name: Bi('Turbocharger and boost pressure', 'التيربو وضغط الشحن'),
    what: Bi(
      'A turbocharger uses the exhaust gas to spin a turbine, which drives '
          'a compressor that packs more air into the engine for more '
          'power. A valve limits the pressure it builds.',
      'التيربو يستخدم غاز العادم لتدوير توربين يدير ضاغطاً يدفع هواءً أكثر '
          'إلى المحرك لزيادة القوة. وصمام يحدّ من الضغط المتولد.',
    ),
    fault: Bi(
      'The pressure is lower than the computer asked for (P0299), higher '
          '(P0234), or the pressure sensor has an electrical fault.',
      'الضغط أقل مما طلبه الكمبيوتر (P0299) أو أعلى (P0234)، أو يوجد خلل '
          'كهربائي في حساس الضغط.',
    ),
    symptoms: [
      Bi('A clear loss of power', 'ضعف واضح في العزم'),
      Bi(
        'A whistle or hiss when accelerating',
        'صفير أو فحيح عند الدعس',
      ),
      Bi('Limp mode', 'دخول وضع الطوارئ'),
      Bi(
        'Blue smoke (oil leaking from the turbo)',
        'دخان أزرق (زيت يتسرب من التيربو)',
      ),
    ],
    ifIgnored: Bi(
      'Too much pressure can damage the engine. A failing turbo can send '
          'oil, or pieces of itself, into the engine.',
      'الضغط الزائد قد يضر المحرك. والتيربو التالف قد يرسل زيتاً أو قطعاً '
          'منه إلى داخل المحرك.',
    ),
    where: Bi(
      'Bolted to the exhaust manifold at the side of the engine, with '
          'pipes to the intercooler at the front.',
      'مربوط بمجمع العادم على جانب المحرك، وتخرج منه مواسير إلى مبرّد '
          'الهواء (الإنتركولر) في المقدمة.',
    ),
    zone: DtcZone.engine,
    figures: [_figTurbo],
  ),
  DtcPart.knockSensor: DtcPartGuide(
    name: Bi('Knock sensor', 'حساس الطرق (النوك)'),
    what: Bi(
      'A sensor bolted to the engine block that "hears" knock — fuel '
          'igniting too early — so the computer can delay the spark and '
          'protect the engine.',
      'حساس مربوط ببلوك المحرك «يسمع» الطرق — أي اشتعال الوقود قبل أوانه — '
          'ليؤخر الكمبيوتر الشرارة ويحمي المحرك.',
    ),
    fault: Bi(
      'The sensor\'s signal is missing or out of range: the sensor, its '
          'plug or its wiring.',
      'إشارة الحساس مفقودة أو خارج المدى: الحساس نفسه أو فيشته أو أسلاكه.',
    ),
    symptoms: [
      Bi(
        'Often nothing but the check-engine light',
        'غالباً لا شيء سوى مصباح فحص المحرك',
      ),
      Bi('Less power and slower pick-up', 'ضعف في العزم والتسارع'),
      Bi('Higher fuel use', 'زيادة في صرف الوقود'),
      Bi(
        'A metallic pinging under load',
        'صوت طرق معدني تحت الحمل',
      ),
    ],
    ifIgnored: Bi(
      'Without it the computer plays safe — less power, more fuel — and '
          'real knock, which can damage the pistons, goes unheard.',
      'بدونه يعمل الكمبيوتر بحذر — قوة أقل وصرف أعلى — والطرق الحقيقي الذي '
          'قد يتلف المكابس لن يُكتشف.',
    ),
    where: Bi(
      'On the engine block, often hidden under the intake manifold.',
      'على بلوك المحرك، وغالباً مخفي تحت مجمع السحب.',
    ),
    zone: DtcZone.engine,
    figures: [_figKnock],
  ),
  DtcPart.crankSensor: DtcPartGuide(
    name: Bi(
      'Crankshaft position sensor',
      'حساس عمود الكرنك',
    ),
    what: Bi(
      'It reads a toothed wheel on the crankshaft and tells the computer '
          'the engine speed and the exact position of the pistons — the '
          'basis for timing every spark and every injection.',
      'يقرأ عجلة مسننة على عمود الكرنك ويخبر الكمبيوتر بسرعة المحرك وموضع '
          'المكابس بدقة — وهو أساس توقيت كل شرارة وكل رشة وقود.',
    ),
    fault: Bi(
      'Its signal is missing, cuts in and out, or makes no sense.',
      'إشارته مفقودة أو متقطعة أو غير منطقية.',
    ),
    symptoms: [
      Bi(
        'The engine cranks but does not start',
        'السلف يدور والمحرك لا يشتغل',
      ),
      Bi(
        'It cuts out suddenly, often when hot, and restarts once cooled',
        'ينطفئ فجأة، غالباً وهو حار، ثم يشتغل بعد أن يبرد',
      ),
      Bi(
        'The rev counter stays at zero while cranking',
        'عداد الدورات يبقى على الصفر أثناء السلف',
      ),
      Bi('Jerking or misfires', 'تقطيع أو تفتفة'),
    ],
    ifIgnored: Bi(
      'The engine can cut out without warning at any speed, and the '
          'steering and brakes then become heavy. Do not put this off.',
      'قد ينطفئ المحرك دون إنذار على أي سرعة، وعندها يثقل المقود والفرامل. '
          'لا تؤجل إصلاحه.',
    ),
    where: Bi(
      'Low on the engine, near the crankshaft pulley or where the engine '
          'meets the gearbox.',
      'أسفل المحرك، قرب بكرة الكرنك أو عند التقاء المحرك بالقير.',
    ),
    zone: DtcZone.engine,
    figures: [_figReluctor],
  ),
  DtcPart.camSensor: DtcPartGuide(
    name: Bi(
      'Camshaft position sensor',
      'حساس عمود الكامات',
    ),
    what: Bi(
      'It reads a toothed wheel on the camshaft. It tells the computer '
          'which cylinder is due to fire, and lets it check the valve '
          'timing.',
      'يقرأ عجلة مسننة على عمود الكامات. يخبر الكمبيوتر أي أسطوانة عليها '
          'الدور في الاشتعال، ويمكّنه من مراقبة توقيت الصمامات.',
    ),
    fault: Bi(
      'Its signal is missing, cuts in and out, or makes no sense.',
      'إشارته مفقودة أو متقطعة أو غير منطقية.',
    ),
    symptoms: [
      Bi(
        'Long cranking before the engine starts',
        'السلف يدور طويلاً قبل أن يشتغل المحرك',
      ),
      Bi('Rough running and less power', 'عمل غير منتظم وضعف في العزم'),
      Bi('Stalling', 'انطفاء المحرك'),
      Bi('Limp mode', 'دخول وضع الطوارئ'),
    ],
    ifIgnored: Bi(
      'The engine usually still runs, but starts badly and loses its '
          'variable valve timing. If the real cause is a stretched timing '
          'chain, driving on risks the engine.',
      'المحرك يبقى يعمل غالباً، لكن تشغيله يسوء ويتوقف نظام توقيت الصمامات '
          'المتغير. وإن كان السبب الحقيقي جنزير توقيت متمدداً فمواصلة '
          'القيادة تهدد المحرك.',
    ),
    where: Bi(
      'On the cylinder head or the valve cover, at the end of a camshaft.',
      'على رأس المحرك أو غطاء الصمامات، عند طرف عمود الكامات.',
    ),
    zone: DtcZone.engine,
    figures: [_figReluctor, _figTiming],
  ),
  DtcPart.glowPlug: DtcPartGuide(
    name: Bi('Glow plugs (diesel)', 'شمعات التوهج (ديزل)'),
    what: Bi(
      'Diesel engines have no spark plugs. A glow plug in each cylinder '
          'heats it so that a cold engine can start.',
      'محركات الديزل ليس فيها بواجي. شمعة توهج في كل أسطوانة تسخّنها ليتمكن '
          'المحرك البارد من الاشتغال.',
    ),
    fault: Bi(
      'The computer found an electrical fault in a glow plug, or in the '
          'relay or control unit that feeds them.',
      'الكمبيوتر وجد خللاً كهربائياً في إحدى شمعات التوهج، أو في الريليه أو '
          'وحدة التحكم التي تغذيها.',
    ),
    symptoms: [
      Bi('Hard starting when cold', 'صعوبة في التشغيل على البارد'),
      Bi(
        'White smoke and rough running for the first minute',
        'دخان أبيض وعمل غير منتظم في الدقيقة الأولى',
      ),
      Bi(
        'The glow-plug light flashes',
        'وميض مصباح شمعات التوهج',
      ),
    ],
    ifIgnored: Bi(
      'Mostly a cold-start problem, hardly noticed in hot weather. On '
          'modern diesels the glow plugs also help clean the particulate '
          'filter, which can clog in time.',
      'هي غالباً مشكلة تشغيل على البارد وقد لا تُلاحظ في الجو الحار. لكن '
          'في الديزل الحديث تساعد شمعات التوهج في تنظيف فلتر الجسيمات '
          '(DPF) الذي قد ينسد مع الوقت.',
    ),
    where: Bi(
      'Screwed into the cylinder head, one per cylinder, next to the '
          'injectors.',
      'مثبَّتة في رأس المحرك، واحدة لكل أسطوانة، بجانب البخاخات.',
    ),
    zone: DtcZone.engine,
    figures: [_figGlowPlug],
  ),
  DtcPart.egr: DtcPartGuide(
    name: Bi(
      'Exhaust gas recirculation (EGR) valve',
      'صمام إعادة تدوير غاز العادم (EGR)',
    ),
    what: Bi(
      'It sends a measured amount of exhaust gas back into the intake. '
          'That lowers the burning temperature and cuts a harmful gas '
          '(NOx).',
      'يعيد كمية محسوبة من غاز العادم إلى مجرى السحب. هذا يخفض حرارة '
          'الاحتراق ويقلل غازاً ضاراً (أكاسيد النيتروجين).',
    ),
    fault: Bi(
      'The flow is lower or higher than the computer asked for, or the '
          'valve has an electrical fault. Most often it is clogged or '
          'stuck with carbon.',
      'التدفق أقل أو أعلى مما طلبه الكمبيوتر، أو في الصمام خلل كهربائي. '
          'السبب الأغلب انسداده أو التصاقه بالكربون.',
    ),
    symptoms: [
      Bi(
        'Rough idle or stalling (valve stuck open)',
        'خمول غير مستقر أو انطفاء (الصمام عالق مفتوحاً)',
      ),
      Bi(
        'A metallic pinging under load (valve stuck closed)',
        'صوت طرق معدني تحت الحمل (الصمام عالق مغلقاً)',
      ),
      Bi(
        'Less power and more smoke on diesels',
        'ضعف في العزم ودخان أكثر في الديزل',
      ),
    ],
    ifIgnored: Bi(
      'Carbon keeps building up in the intake. A valve stuck open makes '
          'the engine stall and smoke, and on diesels the particulate '
          'filter clogs faster.',
      'الكربون يستمر في التراكم داخل مجرى السحب. الصمام العالق مفتوحاً '
          'يسبب الانطفاء والدخان، وفي الديزل ينسد فلتر الجسيمات أسرع.',
    ),
    where: Bi(
      'On the engine, between the exhaust manifold and the intake '
          'manifold.',
      'على المحرك، بين مجمع العادم ومجمع السحب.',
    ),
    zone: DtcZone.engine,
    figures: [_figEgr],
  ),
  DtcPart.secondaryAir: DtcPartGuide(
    name: Bi(
      'Secondary air injection',
      'نظام حقن الهواء الثانوي',
    ),
    what: Bi(
      'For the first minute or so after a cold start, an electric pump '
          'blows fresh air into the exhaust so that the catalytic '
          'converter heats up and starts working sooner.',
      'في الدقيقة الأولى تقريباً بعد التشغيل على البارد، تنفخ مضخة '
          'كهربائية هواءً نقياً في العادم ليسخن المحوّل الحفاز ويبدأ عمله '
          'أسرع.',
    ),
    fault: Bi(
      'When the pump ran, the oxygen sensor did not show the extra air — '
          'or the pump or its valve has an electrical fault: a dead pump, '
          'a stuck valve or a cracked hose.',
      'عند تشغيل المضخة لم يُظهر حساس الأكسجين الهواء الإضافي — أو يوجد '
          'خلل كهربائي في المضخة أو صمامها: مضخة تالفة، أو صمام عالق، أو '
          'خرطوم مشقوق.',
    ),
    symptoms: [
      Bi(
        'Usually nothing but the check-engine light',
        'غالباً لا شيء سوى مصباح فحص المحرك',
      ),
      Bi(
        'A loud whine on a cold start — or no pump sound at all',
        'صوت أنين عالٍ عند التشغيل على البارد — أو غياب صوت المضخة تماماً',
      ),
    ],
    ifIgnored: Bi(
      'It does not harm the engine or change how the car drives. '
          'Emissions are higher after a cold start, and the car may fail '
          'its periodic inspection.',
      'لا يضر المحرك ولا يغيّر قيادة السيارة. الانبعاثات تكون أعلى بعد '
          'التشغيل على البارد، وقد لا تجتاز السيارة الفحص الدوري.',
    ),
    where: Bi(
      'The pump is in the engine bay, usually low at the front or the '
          'side, with a hose to the exhaust manifold.',
      'المضخة في حجرة المحرك، غالباً في الأسفل من الأمام أو الجانب، '
          'ويخرج منها خرطوم إلى مجمع العادم.',
    ),
    zone: DtcZone.engine,
    figures: [_figAirPump],
  ),
  DtcPart.speedSensor: DtcPartGuide(
    name: Bi('Vehicle speed sensor', 'حساس سرعة السيارة'),
    what: Bi(
      'It tells the car\'s computers how fast the car is moving, for the '
          'speedometer, the gear changes and cruise control. Many modern '
          'cars take this from the wheel sensors of the ABS.',
      'يخبر كمبيوترات السيارة بسرعتها، من أجل عداد السرعة وتبديل الغيارات '
          'ومثبت السرعة. كثير من السيارات الحديثة تأخذ هذه القراءة من '
          'حساسات عجلات نظام ABS.',
    ),
    fault: Bi(
      'The speed signal is missing, jumps about or makes no sense.',
      'إشارة السرعة مفقودة أو تتقافز أو غير منطقية.',
    ),
    symptoms: [
      Bi(
        'The speedometer is dead or jumps',
        'عداد السرعة لا يعمل أو يتقافز',
      ),
      Bi(
        'Harsh or odd gear changes',
        'تعشيق عنيف أو غير طبيعي',
      ),
      Bi(
        'Cruise control does not work',
        'مثبت السرعة لا يعمل',
      ),
      Bi(
        'The ABS light may come on',
        'قد يضيء مصباح ABS',
      ),
    ],
    ifIgnored: Bi(
      'You cannot trust your speed, the automatic gearbox may change gear '
          'badly, which wears it, and ABS may be switched off.',
      'لن تثق بقراءة سرعتك، وقد يعشّق القير بشكل سيئ فيتآكل، وقد يتوقف '
          'نظام ABS.',
    ),
    where: Bi(
      'On the gearbox, or — on most modern cars — at the wheels.',
      'على القير، أو — في أغلب السيارات الحديثة — عند العجلات.',
    ),
    zone: DtcZone.transmission,
    figures: [_figReluctor, _figConnector],
  ),
  DtcPart.oilPressure: DtcPartGuide(
    name: Bi('Engine oil pressure', 'ضغط زيت المحرك'),
    what: Bi(
      'The oil pump pushes oil through the engine to lubricate and cool '
          'its moving parts. A sensor reports the pressure to the computer '
          'and to the red oil light.',
      'طرمبة الزيت تدفع الزيت داخل المحرك لتزييت أجزائه المتحركة '
          'وتبريدها. وحساس ينقل قيمة الضغط إلى الكمبيوتر وإلى مصباح الزيت '
          'الأحمر.',
    ),
    fault: Bi(
      'Either the sensor\'s signal is wrong, or the pressure really is '
          'too low or too high: low oil, the wrong or old oil, a worn '
          'pump — or just a faulty sensor.',
      'إما أن إشارة الحساس خاطئة، أو أن الضغط فعلاً أقل أو أعلى من '
          'المطلوب: زيت ناقص، أو زيت غير مناسب أو قديم، أو طرمبة متآكلة — '
          'أو مجرد حساس تالف.',
    ),
    symptoms: [
      Bi('The red oil light', 'مصباح الزيت الأحمر'),
      Bi(
        'Ticking or knocking from the engine',
        'صوت تكتكة أو طرق من المحرك',
      ),
      Bi(
        'A low level on the dipstick',
        'مستوى منخفض على عصا قياس الزيت',
      ),
    ],
    ifIgnored: Bi(
      'If the pressure really is low, metal runs on metal and the engine '
          'can be destroyed within minutes. Stop and switch off until the '
          'oil level has been checked.',
      'إذا كان الضغط منخفضاً فعلاً فالمعدن يحتك بالمعدن وقد يتلف المحرك '
          'خلال دقائق. توقف وأطفئ المحرك حتى يُفحص مستوى الزيت.',
    ),
    where: Bi(
      'The sensor is screwed into the engine block, usually near the oil '
          'filter.',
      'الحساس مثبَّت في بلوك المحرك، غالباً قرب فلتر الزيت.',
    ),
    zone: DtcZone.engine,
    figures: [_figOil],
  ),
  DtcPart.chargingSystem: DtcPartGuide(
    name: Bi(
      'Battery and charging system',
      'البطارية ونظام الشحن (الدينمو)',
    ),
    what: Bi(
      'The battery starts the car. Once the engine runs, the alternator, '
          'driven by a belt, powers everything and recharges the battery '
          'at about 13.8–14.7 volts.',
      'البطارية تشغّل السيارة. وبعد اشتغال المحرك يغذي الدينمو، الذي يديره '
          'السير، كل الكهرباء ويعيد شحن البطارية بنحو 13.8–14.7 فولت.',
    ),
    fault: Bi(
      'The computer measured a system voltage that is too low, too high '
          'or unsteady.',
      'الكمبيوتر قاس جهداً كهربائياً أقل أو أعلى من الطبيعي أو غير مستقر.',
    ),
    symptoms: [
      Bi('The battery light', 'مصباح البطارية'),
      Bi(
        'Slow cranking, or only a click',
        'سلف ثقيل أو مجرد صوت طقة',
      ),
      Bi(
        'Dim or flickering lights',
        'أنوار خافتة أو ترتعش',
      ),
      Bi(
        'Several unrelated warnings at once',
        'عدة تحذيرات غير مترابطة في وقت واحد',
      ),
    ],
    ifIgnored: Bi(
      'With low voltage the car will, sooner or later, stop and not '
          'restart. High voltage can damage the battery and the '
          'electronics.',
      'مع الجهد المنخفض ستتوقف السيارة عاجلاً أو آجلاً ولن تشتغل. والجهد '
          'المرتفع قد يتلف البطارية والإلكترونيات.',
    ),
    where: Bi(
      'The battery is in the engine bay or in the boot, depending on the '
          'car. The alternator is at the front of the engine, on the belt.',
      'البطارية في حجرة المحرك أو في الشنطة حسب السيارة. والدينمو في مقدمة '
          'المحرك على السير.',
    ),
    zone: DtcZone.battery,
    figures: [_figCharging],
  ),
  DtcPart.ecu: DtcPartGuide(
    name: Bi(
      'Engine control unit (computer)',
      'كمبيوتر المحرك (ECU)',
    ),
    what: Bi(
      'The computer that reads every engine sensor and controls the fuel, '
          'the spark and much more.',
      'الكمبيوتر الذي يقرأ كل حساسات المحرك ويتحكم بالوقود والشرارة وأمور '
          'كثيرة غيرها.',
    ),
    fault: Bi(
      'The computer reported an error inside itself — in its memory or '
          'its processor. A weak battery or a bad earth connection can '
          'set the same codes.',
      'الكمبيوتر أبلغ عن خطأ داخلي — في ذاكرته أو معالجه. والبطارية '
          'الضعيفة أو التأريض السيئ قد يسجّلان الرموز نفسها.',
    ),
    symptoms: [
      Bi(
        'The car may drive normally',
        'قد تمشي السيارة بشكل طبيعي',
      ),
      Bi(
        'Stalling or not starting, now and then',
        'انطفاء أو عدم اشتغال بين حين وآخر',
      ),
      Bi(
        'Several warning lights together',
        'عدة مصابيح تحذير معاً',
      ),
      Bi(
        'The code comes back as soon as it is cleared',
        'الرمز يعود فور مسحه',
      ),
    ],
    ifIgnored: Bi(
      'It is unpredictable: the engine may stop. Have the battery and the '
          'earth connections checked first — they are a far more common '
          'cause than a dead computer.',
      'لا يمكن التنبؤ به: قد ينطفئ المحرك. افحص البطارية ووصلات التأريض '
          'أولاً — فهي سبب أكثر شيوعاً بكثير من تلف الكمبيوتر.',
    ),
    where: Bi(
      'It differs from car to car: in the engine bay (often in a sealed '
          'box), behind the glovebox or under the dashboard.',
      'يختلف من سيارة لأخرى: في حجرة المحرك (غالباً داخل علبة محكمة)، أو '
          'خلف درج التابلوه، أو تحت الطبلون.',
    ),
    figures: [_figEcu],
  ),
  DtcPart.hybridBattery: DtcPartGuide(
    name: Bi(
      'Hybrid / electric drive system',
      'نظام الهايبرد / الدفع الكهربائي',
    ),
    what: Bi(
      'Hybrid and electric cars have a high-voltage battery of several '
          'hundred volts, one or more electric motors and an inverter, '
          'each with its own cooling.',
      'سيارات الهايبرد والكهرباء فيها بطارية جهد عالٍ بمئات الفولتات، '
          'وموتور كهربائي أو أكثر، وإنفرتر، ولكل منها تبريده الخاص.',
    ),
    fault: Bi(
      'The hybrid system\'s computer found a fault in the battery pack '
          '(weak modules, temperature, its cooling fan), in the inverter '
          'or in a motor.',
      'كمبيوتر نظام الهايبرد وجد عطلاً في البطارية (خلايا ضعيفة، حرارة، '
          'مروحة تبريدها) أو في الإنفرتر أو في أحد المواتير.',
    ),
    symptoms: [
      Bi(
        'A "check hybrid system" warning',
        'تحذير «افحص نظام الهايبرد»',
      ),
      Bi(
        'The petrol engine runs more than usual; fuel use goes up',
        'محرك البنزين يعمل أكثر من المعتاد ويزيد الصرف',
      ),
      Bi('Reduced power', 'انخفاض في القوة'),
      Bi(
        'A loud fan from the rear seat area',
        'صوت مروحة مرتفع من جهة المقعد الخلفي',
      ),
    ],
    ifIgnored: Bi(
      'The car may limit its power or refuse to start. The high-voltage '
          'parts and their orange cables can kill: never open or probe '
          'them yourself.',
      'قد تحدّ السيارة من قوتها أو ترفض الاشتغال. أجزاء الجهد العالي '
          'وكابلاتها البرتقالية قاتلة: لا تفتحها ولا تفحصها بنفسك أبداً.',
    ),
    where: Bi(
      'The battery is usually under or behind the rear seat, or under the '
          'floor on electric cars.',
      'البطارية غالباً تحت المقعد الخلفي أو خلفه، أو تحت الأرضية في '
          'السيارات الكهربائية.',
    ),
    zone: DtcZone.rearSeat,
    figures: [_figHybrid],
  ),
  DtcPart.wheelSpeed: DtcPartGuide(
    name: Bi(
      'Wheel speed (ABS) sensor',
      'حساس سرعة العجلة (ABS)',
    ),
    what: Bi(
      'Each wheel has a sensor that reads a toothed or magnetic ring on '
          'the hub. ABS, traction control and stability control work by '
          'comparing the four wheel speeds.',
      'في كل عجلة حساس يقرأ حلقة مسننة أو مغناطيسية على المحور. أنظمة ABS '
          'ومنع الانزلاق والثبات تعمل بمقارنة سرعات العجلات الأربع.',
    ),
    fault: Bi(
      'The signal of one wheel is missing or jumps about: the sensor, a '
          'wire broken near the wheel, a dirty or cracked ring, or a worn '
          'wheel bearing.',
      'إشارة إحدى العجلات مفقودة أو تتقافز: الحساس، أو سلك مقطوع قرب '
          'العجلة، أو حلقة متسخة أو مشقوقة، أو رمان بلي عجلة متآكل.',
    ),
    symptoms: [
      Bi(
        'The ABS and traction-control lights',
        'مصباحا ABS ومنع الانزلاق',
      ),
      Bi(
        'The brake pedal pulses at low speed for no reason',
        'دواسة الفرامل تنبض على السرعات المنخفضة دون سبب',
      ),
      Bi(
        'Cruise control switches off',
        'مثبت السرعة يتوقف',
      ),
    ],
    ifIgnored: Bi(
      'The brakes still work normally, but without ABS the wheels can '
          'lock under hard braking, and stability control is off. Take '
          'extra care on wet roads.',
      'الفرامل تبقى تعمل بشكل طبيعي، لكن بدون ABS قد تنقفل العجلات عند '
          'الفرملة القوية، ونظام الثبات متوقف. انتبه أكثر على الطرق '
          'المبللة.',
    ),
    where: Bi(
      'Behind each wheel, at the hub, next to the brake disc.',
      'خلف كل عجلة، عند المحور، بجانب قرص الفرامل.',
    ),
    zone: DtcZone.wheels,
    figures: [_figWheelSpeed],
  ),
  DtcPart.airbag: DtcPartGuide(
    name: Bi(
      'Airbags and seat-belt system (SRS)',
      'الوسائد الهوائية وأحزمة الأمان (SRS)',
    ),
    what: Bi(
      'Crash sensors, a control unit, the airbags in the steering wheel, '
          'dashboard, seats and roof, and the devices that tighten the '
          'seat belts in a crash.',
      'حساسات الاصطدام، ووحدة التحكم، والوسائد في المقود والطبلون '
          'والمقاعد والسقف، والأجهزة التي تشد أحزمة الأمان عند الاصطدام.',
    ),
    fault: Bi(
      'The control unit found a fault in one of its circuits: an airbag, '
          'a belt tightener, a sensor or the wiring — very often the plug '
          'under a seat or the ribbon cable behind the steering wheel.',
      'وحدة التحكم وجدت عطلاً في إحدى دوائرها: وسادة، أو شدّاد حزام، أو '
          'حساس، أو الأسلاك — وكثيراً ما يكون الفيشة تحت المقعد أو الشريط '
          'الحلزوني خلف المقود.',
    ),
    symptoms: [
      Bi('The airbag (SRS) light stays on', 'مصباح الوسائد (SRS) يبقى مضاءً'),
      Bi(
        'The horn or steering-wheel buttons stop working',
        'البوري أو أزرار المقود تتوقف عن العمل',
      ),
    ],
    ifIgnored: Bi(
      'While the light is on, the airbags may not open in a crash. Never '
          'probe or unplug airbag connectors yourself — an airbag can '
          'fire.',
      'ما دام المصباح مضاءً فقد لا تنفتح الوسائد عند الحادث. لا تفحص ولا '
          'تفصل فيش الوسائد بنفسك أبداً — فقد تنفجر الوسادة.',
    ),
    where: Bi(
      'In the steering wheel, dashboard, seats and roof; the control unit '
          'is under the centre console.',
      'في المقود والطبلون والمقاعد والسقف، ووحدة التحكم تحت الكونسول '
          'الأوسط.',
    ),
    zone: DtcZone.cabin,
    figures: [_figAirbag],
  ),
  DtcPart.network: DtcPartGuide(
    name: Bi(
      'Communication between the car\'s computers',
      'الاتصال بين كمبيوترات السيارة (شبكة CAN)',
    ),
    what: Bi(
      'The car\'s computers — engine, gearbox, ABS, airbags, instrument '
          'cluster and more — talk to each other over a pair of twisted '
          'wires called the CAN bus.',
      'كمبيوترات السيارة — المحرك والقير و ABS والوسائد والعدادات وغيرها — '
          'تتخاطب عبر زوج من الأسلاك المجدولة يسمى شبكة CAN.',
    ),
    fault: Bi(
      'One computer stopped answering, or its messages are missing or '
          'make no sense. The computer itself is often fine: a weak '
          'battery, a blown fuse, a corroded plug or a damaged wire are '
          'the usual causes.',
      'أحد الكمبيوترات توقف عن الرد، أو رسائله مفقودة أو غير منطقية. '
          'والكمبيوتر نفسه سليم غالباً: الأسباب المعتادة بطارية ضعيفة، أو '
          'فيوز محروق، أو فيشة متأكسدة، أو سلك تالف.',
    ),
    symptoms: [
      Bi(
        'Several warning lights at once',
        'عدة مصابيح تحذير في وقت واحد',
      ),
      Bi(
        'A feature stops working (a gauge, the AC, the windows)',
        'توقف إحدى الوظائف (عداد، المكيف، النوافذ)',
      ),
      Bi(
        'It comes and goes, often after a jump start or a battery change',
        'يظهر ويختفي، وغالباً بعد اشتراك بطارية أو تغييرها',
      ),
    ],
    ifIgnored: Bi(
      'It depends on which computer went silent: losing the ABS or the '
          'gearbox affects safety. A one-off after a weak battery usually '
          'only needs clearing.',
      'يعتمد على أي كمبيوتر انقطع: فقدان ABS أو القير يمس السلامة. أما '
          'ما يحدث مرة واحدة بعد ضعف البطارية فيكفيه المسح غالباً.',
    ),
    where: Bi(
      'The computers are spread through the whole car, and the network '
          'wiring runs the length of the body.',
      'الكمبيوترات موزعة في أنحاء السيارة كلها، وأسلاك الشبكة تمتد على '
          'طول الهيكل.',
    ),
    figures: [_figNetwork, _figFuses],
  ),
  DtcPart.engineGeneral: DtcPartGuide(
    name: Bi(
      'Engine and gearbox (powertrain)',
      'المحرك وناقل الحركة',
    ),
    what: Bi(
      'Codes that start with P come from the powertrain: the engine with '
          'its fuel, ignition and emission systems, and the gearbox.',
      'الرموز التي تبدأ بحرف P تأتي من مجموعة الحركة: المحرك بأنظمة '
          'الوقود والإشعال والانبعاثات، وناقل الحركة.',
    ),
    fault: Bi(
      'Only the system is known from the code itself. The title above '
          'names the fault; the exact part has to be confirmed by a '
          'workshop or the maker\'s own documentation.',
      'الرمز نفسه لا يحدد إلا النظام. العنوان أعلاه يسمّي العطل، أما '
          'القطعة بعينها فتحتاج تأكيداً من ورشة أو من مراجع الشركة '
          'الصانعة.',
    ),
    symptoms: [
      Bi('The check-engine light', 'مصباح فحص المحرك'),
      Bi(
        'Any change in idle, power, fuel use or gear changes',
        'أي تغيّر في الخمول أو العزم أو الصرف أو تبديل الغيارات',
      ),
      Bi('New sounds or smells', 'أصوات أو روائح جديدة'),
    ],
    ifIgnored: Bi(
      'It depends on the fault. Three signs always mean stop: the '
          'temperature gauge in the red, the red oil light, and a flashing '
          'check-engine light.',
      'يعتمد على العطل. لكن ثلاث علامات تعني التوقف دائماً: مؤشر الحرارة '
          'في الأحمر، ومصباح الزيت الأحمر، ووميض مصباح فحص المحرك.',
    ),
    where: Bi(
      'Under the bonnet; the gearbox is bolted to the engine.',
      'تحت غطاء المحرك (الكبوت)، والقير مربوط بالمحرك.',
    ),
    zone: DtcZone.engine,
    figures: [_figEngine],
  ),
  DtcPart.chassisGeneral: DtcPartGuide(
    name: Bi(
      'Chassis: brakes, ABS, steering, suspension',
      'الشاسيه: الفرامل و ABS والتوجيه والتعليق',
    ),
    what: Bi(
      'Codes that start with C come from the systems under the car that '
          'keep it on the road: brakes and ABS, stability control, power '
          'steering and suspension.',
      'الرموز التي تبدأ بحرف C تأتي من الأنظمة أسفل السيارة التي تبقيها '
          'ثابتة على الطريق: الفرامل و ABS، ونظام الثبات، والتوجيه '
          'المعزَّز، والتعليق.',
    ),
    fault: Bi(
      'Only the system is known from the code itself. The title above '
          'names the fault; the exact part has to be confirmed by a '
          'workshop or the maker\'s own documentation.',
      'الرمز نفسه لا يحدد إلا النظام. العنوان أعلاه يسمّي العطل، أما '
          'القطعة بعينها فتحتاج تأكيداً من ورشة أو من مراجع الشركة '
          'الصانعة.',
    ),
    symptoms: [
      Bi(
        'ABS, traction, brake or steering warning lights',
        'مصابيح ABS أو منع الانزلاق أو الفرامل أو التوجيه',
      ),
      Bi(
        'A change in how the brake pedal feels',
        'تغيّر في إحساس دواسة الفرامل',
      ),
      Bi(
        'Steering that is heavier than usual',
        'مقود أثقل من المعتاد',
      ),
    ],
    ifIgnored: Bi(
      'These are safety systems. If the brake pedal or the steering feels '
          'different, do not drive until it has been checked.',
      'هذه أنظمة سلامة. إذا تغيّر إحساس دواسة الفرامل أو المقود فلا تقد '
          'السيارة حتى تُفحص.',
    ),
    where: Bi(
      'At the wheels and under the car; the ABS unit is in the engine bay.',
      'عند العجلات وأسفل السيارة، ووحدة ABS في حجرة المحرك.',
    ),
    zone: DtcZone.wheels,
    figures: [_figWheelSpeed],
  ),
  DtcPart.bodyGeneral: DtcPartGuide(
    name: Bi(
      'Body electrics',
      'كهرباء الهيكل',
    ),
    what: Bi(
      'Codes that start with B come from the cabin and body: lights, '
          'windows, locks, air conditioning, seats, the instrument cluster '
          '— and the fuses and relays that feed them.',
      'الرموز التي تبدأ بحرف B تأتي من المقصورة والهيكل: الأنوار والنوافذ '
          'والأقفال والمكيف والمقاعد والعدادات — والفيوزات والريليهات '
          'التي تغذيها.',
    ),
    fault: Bi(
      'Only the system is known from the code itself. The title above '
          'names the fault; the exact part has to be confirmed by a '
          'workshop or the maker\'s own documentation.',
      'الرمز نفسه لا يحدد إلا النظام. العنوان أعلاه يسمّي العطل، أما '
          'القطعة بعينها فتحتاج تأكيداً من ورشة أو من مراجع الشركة '
          'الصانعة.',
    ),
    symptoms: [
      Bi(
        'A comfort feature stops working',
        'توقف إحدى وظائف الراحة',
      ),
      Bi(
        'A warning light or message in the cluster',
        'مصباح أو رسالة تحذير في العدادات',
      ),
    ],
    ifIgnored: Bi(
      'Most body faults do not affect driving. The exception is anything '
          'to do with airbags or seat belts: have those checked promptly.',
      'أغلب أعطال الهيكل لا تؤثر على القيادة. الاستثناء كل ما يتعلق '
          'بالوسائد الهوائية أو أحزمة الأمان: افحصها دون تأخير.',
    ),
    where: Bi(
      'The fuse boxes are under the dashboard and in the engine bay; the '
          'owner\'s manual shows which fuse is which.',
      'علب الفيوزات تحت الطبلون وفي حجرة المحرك، ودليل المالك يبيّن وظيفة '
          'كل فيوز.',
    ),
    zone: DtcZone.cabin,
    figures: [_figFuses],
  ),
};

// ── Module systems (deep check) ───────────────────────────────────────────

final Map<VehicleModule, DtcPartGuide> _moduleGuides = {
  VehicleModule.airbag: _guides[DtcPart.airbag]!,
  VehicleModule.crashSensor: _guides[DtcPart.airbag]!,
  VehicleModule.transmission: _guides[DtcPart.transmission]!._withFault(
    const Bi(
      'The gearbox\'s own computer stored this fault — the real code '
          'behind the engine\'s P0700. It points to a speed sensor, a shift '
          'valve, the oil (its level, age or temperature) or a gear that '
          'is slipping.',
      'كمبيوتر القير نفسه سجّل هذا العطل — وهو الرمز الحقيقي وراء P0700 '
          'الذي يبلّغ به المحرك. يشير إلى حساس سرعة، أو صمام تعشيق، أو '
          'الزيت (مستواه أو عمره أو حرارته)، أو سرعة تنزلق.',
    ),
  ),
  VehicleModule.abs: const DtcPartGuide(
    name: Bi(
      'ABS and stability control unit',
      'وحدة ABS ونظام الثبات',
    ),
    what: Bi(
      'A hydraulic unit with its own computer. It reads the four wheel '
          'sensors, the steering angle and how the car is moving, and can '
          'release or apply the brake of a single wheel in a fraction of '
          'a second: that is ABS, traction control and stability control.',
      'وحدة هيدروليكية لها كمبيوتر خاص. تقرأ حساسات العجلات الأربع وزاوية '
          'المقود وحركة السيارة، وتستطيع تخفيف فرملة عجلة واحدة أو شدّها '
          'في جزء من الثانية: هذا هو عمل ABS ومنع الانزلاق ونظام الثبات.',
    ),
    fault: Bi(
      'This computer stored the fault. Most often it is a wheel sensor or '
          'its wiring; less often the pump motor, a valve, a pressure '
          'sensor or the steering-angle sensor.',
      'هذا الكمبيوتر هو من سجّل العطل. السبب الأغلب حساس عجلة أو أسلاكه، '
          'وبدرجة أقل موتور المضخة أو أحد الصمامات أو حساس الضغط أو حساس '
          'زاوية المقود.',
    ),
    symptoms: [
      Bi(
        'The ABS, traction or stability lights',
        'مصابيح ABS أو منع الانزلاق أو الثبات',
      ),
      Bi(
        'The brake pedal pulses at low speed for no reason',
        'دواسة الفرامل تنبض على السرعات المنخفضة دون سبب',
      ),
      Bi(
        'Hill-hold or cruise control stops working',
        'توقف مساعد صعود المرتفعات أو مثبت السرعة',
      ),
    ],
    ifIgnored: Bi(
      'The normal brakes still work, but without ABS the wheels can lock '
          'under hard braking, and stability control is off. If the red '
          'brake light is on too, or the pedal feels soft, do not drive.',
      'الفرامل العادية تبقى تعمل، لكن بدون ABS قد تنقفل العجلات عند '
          'الفرملة القوية، ونظام الثبات متوقف. وإذا أضاء معه مصباح '
          'الفرامل الأحمر أو صارت الدواسة رخوة فلا تقد السيارة.',
    ),
    where: Bi(
      'The unit is in the engine bay, with the brake pipes running into '
          'it; its sensors are at the wheels.',
      'الوحدة في حجرة المحرك وتدخل إليها مواسير الفرامل، وحساساتها عند '
          'العجلات.',
    ),
    zone: DtcZone.brakes,
    figures: [_figAbsUnit, _figWheelSpeed],
  ),
  VehicleModule.steering: const DtcPartGuide(
    name: Bi(
      'Electric power steering',
      'التوجيه الكهربائي المعزَّز (الباور)',
    ),
    what: Bi(
      'An electric motor on the steering rack or column adds to the force '
          'of your hands. A sensor measures how hard you turn the wheel, '
          'and the steering computer decides how much help to give: more '
          'when parking, less at speed.',
      'موتور كهربائي على جهاز التوجيه أو عمود المقود يضيف قوة إلى قوة '
          'يديك. حساس يقيس قوة تدويرك للمقود، وكمبيوتر التوجيه يحدد مقدار '
          'المساعدة: أكثر عند الاصطفاف وأقل على السرعة.',
    ),
    fault: Bi(
      'This computer stored the fault. The usual causes are the torque or '
          'steering-angle sensor, the motor, low battery voltage — the '
          'motor draws a lot of current — or a lost link to the other '
          'computers.',
      'هذا الكمبيوتر هو من سجّل العطل. الأسباب المعتادة حساس العزم أو حساس '
          'زاوية المقود، أو الموتور، أو ضعف جهد البطارية — فالموتور يسحب '
          'تياراً كبيراً — أو انقطاع الاتصال مع الكمبيوترات الأخرى.',
    ),
    symptoms: [
      Bi('The steering warning light', 'مصباح تحذير التوجيه'),
      Bi(
        'Steering that turns heavy, always or now and then',
        'مقود يثقل، دائماً أو بين حين وآخر',
      ),
      Bi(
        'The wheel does not return to centre by itself',
        'المقود لا يرجع إلى الوسط من تلقاء نفسه',
      ),
      Bi(
        'Lane or parking assistance is unavailable',
        'توقف مساعد المسار أو مساعد الاصطفاف',
      ),
    ],
    ifIgnored: Bi(
      'The car can still be steered, but with far more effort — most of '
          'all when parking — and losing the help in the middle of a bend '
          'is a shock. Have it checked before driving far.',
      'السيارة تبقى قابلة للتوجيه لكن بجهد أكبر بكثير — خصوصاً عند '
          'الاصطفاف — وفقدان المساعدة وسط منعطف مفاجأة خطرة. افحصها قبل '
          'أي مشوار طويل.',
    ),
    where: Bi(
      'On the steering rack, low down between the front wheels, or on the '
          'steering column under the dashboard, depending on the car.',
      'على جهاز التوجيه في الأسفل بين العجلتين الأماميتين، أو على عمود '
          'المقود تحت الطبلون، حسب السيارة.',
    ),
    zone: DtcZone.steering,
    figures: [_figSteering],
  ),
  VehicleModule.body: const DtcPartGuide(
    name: Bi(
      'Body control module',
      'كمبيوتر الهيكل (وحدة التحكم بالهيكل)',
    ),
    what: Bi(
      'The computer that runs the electrics of the cabin and body: lights, '
          'wipers, windows, central locking, the horn. It reads the '
          'switches and feeds each consumer through its own fuses and '
          'relays.',
      'الكمبيوتر الذي يدير كهرباء المقصورة والهيكل: الأنوار والمساحات '
          'والنوافذ والقفل المركزي والبوري. يقرأ المفاتيح ويغذي كل جهاز '
          'عبر فيوزاته وريليهاته.',
    ),
    fault: Bi(
      'This computer stored the fault. It is usually one circuit: a bulb '
          'or motor that draws too much or too little current, a switch, a '
          'blown fuse or a corroded plug — rarely the computer itself.',
      'هذا الكمبيوتر هو من سجّل العطل. وهو غالباً في دائرة واحدة: لمبة أو '
          'موتور يسحب تياراً أكثر أو أقل من الطبيعي، أو مفتاح، أو فيوز '
          'محروق، أو فيشة متأكسدة — ونادراً الكمبيوتر نفسه.',
    ),
    symptoms: [
      Bi(
        'A light, window, lock or wiper that does not work — or works by '
            'itself',
        'نور أو نافذة أو قفل أو مساحة لا تعمل — أو تعمل من تلقاء نفسها',
      ),
      Bi(
        'A bulb warning in the instrument cluster',
        'تحذير لمبة في لوحة العدادات',
      ),
      Bi(
        'A battery that goes flat overnight',
        'بطارية تفرغ خلال الليل',
      ),
    ],
    ifIgnored: Bi(
      'Most of these do not change how the car drives. Take the outside '
          'lights, the wipers and a draining battery seriously: they '
          'affect safety or leave you stranded.',
      'أغلب هذه الأعطال لا يغيّر قيادة السيارة. لكن خذ الأنوار الخارجية '
          'والمساحات وتفريغ البطارية بجدية: فهي تمس السلامة أو تتركك '
          'عالقاً.',
    ),
    where: Bi(
      'Usually behind the glovebox or under the dashboard, next to the '
          'cabin fuse box.',
      'غالباً خلف درج التابلوه أو تحت الطبلون، بجانب علبة فيوزات '
          'المقصورة.',
    ),
    zone: DtcZone.cabin,
    figures: [_figFuses, _figEcu],
  ),
  VehicleModule.cluster: const DtcPartGuide(
    name: Bi('Instrument cluster', 'لوحة العدادات'),
    what: Bi(
      'The panel behind the steering wheel: speedometer, rev counter, fuel '
          'and temperature gauges, warning lamps and the display. It is a '
          'computer too: it collects what the other computers send and, '
          'on many cars, keeps the mileage and the service data.',
      'اللوحة خلف المقود: عداد السرعة وعداد الدورات ومؤشرا الوقود والحرارة '
          'ومصابيح التحذير والشاشة. وهي كمبيوتر أيضاً: تجمع ما ترسله '
          'الكمبيوترات الأخرى، وفي كثير من السيارات تحفظ عداد المسافة '
          'وبيانات الصيانة.',
    ),
    fault: Bi(
      'This computer stored the fault. Typical causes are a signal it is '
          'not getting from another computer, a sender such as the fuel '
          'level or the outside temperature, low voltage, or a fault '
          'inside the cluster.',
      'هذا الكمبيوتر هو من سجّل العطل. الأسباب المعتادة إشارة لا تصله من '
          'كمبيوتر آخر، أو حساس مثل مستوى الوقود أو الحرارة الخارجية، أو '
          'ضعف في الجهد، أو عطل داخل اللوحة نفسها.',
    ),
    symptoms: [
      Bi(
        'A gauge that is dead, stuck or wrong',
        'عداد متوقف أو عالق أو قراءته خاطئة',
      ),
      Bi(
        'Warning lamps that light together, or never light',
        'مصابيح تحذير تضيء معاً أو لا تضيء أبداً',
      ),
      Bi(
        'A blank or flickering display',
        'شاشة مطفأة أو ترتعش',
      ),
    ],
    ifIgnored: Bi(
      'The car drives the same, but you may lose your speed reading or a '
          'warning you need. A temperature or oil warning that cannot '
          'light is a real risk.',
      'السيارة تمشي كما هي، لكنك قد تفقد قراءة السرعة أو تحذيراً تحتاجه. '
          'وتحذير حرارة أو زيت لا يستطيع أن يضيء خطر حقيقي.',
    ),
    where: Bi(
      'Behind the steering wheel, in the dashboard.',
      'خلف المقود، في الطبلون.',
    ),
    zone: DtcZone.cabin,
    figures: [_figCluster],
  ),
};
