import 'vin_decoder.dart';

// Manufacturer-specific diagnostics (UDS, ISO 14229) for the control modules
// a standard OBD-II scan never reaches: ABS, airbag, steering, body…
//
// Standard OBD-II (modes 01–0A) is a broadcast that only the emission-related
// computers answer. Every other module has to be addressed on its own CAN ID,
// and those IDs are chosen by the manufacturer — hence a [VehicleProfile] per
// maker, picked from the VIN.

/// A control module outside standard OBD-II.
enum VehicleModule { abs, airbag, steering, body, cluster }

/// 11-bit CAN IDs of one module: where to send a request and where its
/// answer comes from.
class ModuleAddress {
  const ModuleAddress(this.request, this.response, {this.extendedAddress});

  /// BMW: every request goes to the tester ID 6F1 with the module's
  /// address as first data byte (ISO-TP extended addressing), and the
  /// module answers on 600 + its address.
  const ModuleAddress.bmw(int ecu)
      : request = 0x6F1,
        response = 0x600 + ecu,
        extendedAddress = ecu;

  final int request;
  final int response;

  /// Target address carried as the first data byte, when the maker uses
  /// ISO-TP extended addressing; null for normal addressing.
  final int? extendedAddress;

  String? get extendedHex => extendedAddress
      ?.toRadixString(16)
      .toUpperCase()
      .padLeft(2, '0');

  String get requestHex => _hex3(request);
  String get responseHex => _hex3(response);

  static String _hex3(int id) =>
      id.toRadixString(16).toUpperCase().padLeft(3, '0');
}

/// A maker's diagnostic central-locking command: the module that drives the
/// lock motors, the data identifier written with UDS service 0x2E, and the
/// values that lock and unlock.
///
/// This is a manufacturer function, not part of OBD-II — standard OBD has
/// no way to move an actuator. Each maker needs its own entry, found in that
/// maker's own diagnostic description; there is nothing to guess here, and a
/// wrong identifier writes to whatever else answers to it.
class CentralLocking {
  const CentralLocking({
    required this.address,
    required this.did,
    required this.lock,
    required this.unlock,
  });

  final ModuleAddress address;

  /// Data identifier written with WriteDataByIdentifier (0x2E).
  final int did;

  /// Values of the action byte.
  final int lock;
  final int unlock;

  /// The command to lock or unlock, two bytes first (see
  /// [ModuleWrite.alternate]).
  ModuleCommand write({required bool lock}) {
    final action = lock ? this.lock : unlock;
    return ModuleCommand.write(
      address,
      did,
      [0x00, action],
      alternate: [action],
    );
  }

  /// BMW F / G series: the JBBF (junction box electronics, diagnostic
  /// address 0x00) drives the lock motors. CAS is only the logical
  /// "Zentralverriegelungs-Master" and carries ZV *status* — its
  /// Verriegeln/Entriegeln jobs are about the EWS immobiliser key, not the
  /// doors.
  ///
  /// From BMW's own SGBD jbbf3.prg (which names F06 among its chassis):
  /// function `ZV_STEUERN`, DID 0xDA88, written with service 0x2E, action
  /// byte 0x01 Verriegeln / 0x02 Sichern / 0x03 Entsichern /
  /// 0x04 Entriegeln / 0x05 selektiv FA / 0x06 selektiv Heckklappe.
  /// The SGBD states no required session and no precondition, and the
  /// module has no SecurityAccess job at all.
  static const bmwJbbf = CentralLocking(
    address: ModuleAddress.bmw(0x00),
    did: 0xDA88,
    lock: 0x01,
    unlock: 0x04,
  );
}

/// One manufacturer command: bytes written to [did] on [address] with UDS
/// service 0x2E.
class ModuleCommand {
  /// WriteDataByIdentifier: `2E` + identifier + [data].
  const ModuleCommand.write(
    this.address,
    this.id,
    this.data, {
    this.alternate,
  }) : service = 0x2E;

  /// RoutineControl startRoutine: `31 01` + routine identifier + [data].
  const ModuleCommand.routine(
    this.address,
    this.id,
    this.data, {
    this.alternate,
  }) : service = 0x31;

  final ModuleAddress address;

  /// 0x2E (WriteDataByIdentifier) or 0x31 (RoutineControl).
  final int service;

  /// Data identifier (0x2E) or routine identifier (0x31).
  final int id;

  /// Bytes that follow the identifier.
  final List<int> data;

  /// The same command with each field the other width, sent when the
  /// module answers incorrectMessageLength (0x13).
  ///
  /// BMW's description gives each argument's *type*, not its width on the
  /// wire. A real F13 settled it for `ZV_STEUERN`: a one-byte action was
  /// refused with `7F 2E 13`, so an EDIABAS `int` argument is two bytes
  /// even where its documented range fits in one. Two bytes is therefore
  /// what every such command sends first, with the one-byte form kept as
  /// the fallback rather than deleted — the convention is evidence from
  /// one module, not a rule the documentation states.
  final List<int>? alternate;

  /// The request for [bytes], as the adapter sends it.
  String request(List<int> bytes) {
    final tail = bytes.map(Uds._hex2).join();
    return service == 0x31
        ? '3101${Uds._hex4(id)}$tail'
        : '2E${Uds._hex4(id)}$tail';
  }

  /// Whether [payload] is this command's positive response: `6E` + the
  /// identifier for a write, `71 01` + the routine identifier for a
  /// routine.
  bool accepted(String payload) {
    final hex = payload.toUpperCase();
    return service == 0x31
        ? hex.startsWith('7101${Uds._hex4(id)}')
        : hex.startsWith('6E${Uds._hex4(id)}');
  }
}

/// Something the app can make the car do, beyond locking.
///
/// Each is a manufacturer command, so a car whose maker has no entry for
/// one simply cannot do it — the app must not offer it.
enum CarAction {
  /// Hazards and horn, to find the car in a car park.
  findCar,

  /// Every window down, for a few seconds — worth more than the air
  /// conditioning on a hot day, and there is no command for that anyway.
  windowsOpen,

  /// Every window up. Moves glass: ask before sending it.
  windowsClose,

  /// A few wipes of the front wipers.
  wipersFront,

  /// The steering wheel heater, for a few minutes.
  steeringWheelHeater,

  /// The passenger seat heater, for a few minutes.
  seatHeaterPassenger,

  /// The interior light, for a few minutes.
  interiorLight,

  /// A few wipes of the rear wiper. Not every body style has one.
  wipersRear,

  /// The rear washer pump. Not every body style has one.
  washerRear,

  /// The mirrors' own check routine: they move through their range.
  mirrorSelfTest,

  /// The parking heater, where one is fitted.
  parkingHeaterOn,

  /// Puts the parking heater back into normal operation, which is how its
  /// test run is ended.
  parkingHeaterOff,
}

/// Where a maker reports the state of every door lock in one read, and how
/// to read it.
class LockStatus {
  const LockStatus({required this.address, required this.did});

  final ModuleAddress address;

  /// Data identifier read with ReadDataByIdentifier (0x22).
  final int did;

  /// BMW F / G series: the JBBF's `ZV_GESAMT` (DID 0xDA87, "Status aller
  /// ZV-Antriebe") answers with one byte per lock, in [CarLock] order,
  /// each a value of [DoorLock].
  static const bmwJbbf = LockStatus(
    address: ModuleAddress.bmw(0x00),
    did: 0xDA87,
  );

  /// The locks of [bytes], or null when the answer is not the expected
  /// length. Bytes beyond [CarLock.values] are ignored, and a value the
  /// table does not define reads as [DoorLock.unknown] rather than being
  /// dropped — an unreadable lock must not look like an unlocked one.
  static Map<CarLock, DoorLock>? decode(List<int>? bytes) {
    if (bytes == null || bytes.length < CarLock.values.length) return null;
    return {
      for (final (i, lock) in CarLock.values.indexed)
        lock: switch (bytes[i]) {
          0x00 => DoorLock.unlocked,
          0x01 => DoorLock.locked,
          0x02 => DoorLock.secured,
          0x03 => DoorLock.crashMode,
          _ => DoorLock.unknown,
        },
    };
  }
}

/// The locks `ZV_GESAMT` reports, in the order the module returns them.
enum CarLock {
  driver,
  passenger,
  driverRear,
  passengerRear,
  tailgate,
  rearScreen,
}

/// State of one lock (BMW's TAB_ZV_STATUS).
enum DoorLock {
  unlocked,
  locked,

  /// Deadlocked ("gesichert") — locked, and it counts as locked.
  secured,

  /// The car unlocked itself after a crash.
  crashMode,

  /// The module gave a value its own table does not define.
  unknown;

  /// Whether this lock is shut. [unknown] is deliberately not "shut": a
  /// lock we could not read must never be reported as secure.
  bool get isShut => this == locked || this == secured;
}

/// A second way of reading faults, for makers whose modules do not all
/// speak UDS service 0x19.
///
/// Tried only when 0x19 comes back as serviceNotSupported, never instead:
/// the same car has modules of both kinds, so neither can be assumed.
enum DtcFallback {
  /// Toyota's KWP-on-CAN modules: `13 80` answered with `53 <count>` and
  /// **two-byte** codes, with no status byte and no availability mask.
  ///
  /// This is not a legacy-car concern. On a 2023 RAV4 the engine, brakes
  /// and cluster are UDS while the **airbag, steering and body modules are
  /// KWP** — the split is per module, not per model year. Without this
  /// fallback a healthy Toyota airbag reads as refused.
  toyotaKwp,
}

/// Where a maker keeps its service / maintenance data, and what to read.
///
/// Read only — nothing here writes, so none of it can reset a service.
class ServiceData {
  const ServiceData({required this.address, required this.dids});

  final ModuleAddress address;

  /// Identifiers to read with ReadDataByIdentifier (0x22), in order. A
  /// module may implement only some of them; the ones that do not answer
  /// are simply absent from the result.
  final List<int> dids;

  /// BMW F / G series: the instrument cluster (KOMBI, diagnostic address
  /// 0x60) holds the Condition Based Service data — not CAS, whose SGBD
  /// has no CBS job at all. All of these are "Modus: Default", so no
  /// diagnostic session is needed.
  ///
  /// * 0x1001 — `CBS_DATEN_LESEN`: a record count followed by one record
  ///   per service item (oil, pads, brake fluid, inspection…). **The byte
  ///   layout inside a record is not documented in any of BMW's own
  ///   descriptions**, which is why this is read raw rather than decoded:
  ///   a guessed layout would show an owner a wrong service interval.
  /// * 0x1003 — `CBS_INTERNE_DATEN_LESEN`: the same data broken out with
  ///   absolute kilometres. Not declared for this cluster but present on
  ///   its siblings, so worth asking for.
  /// * 0xD10D odometer, 0xD113 on-board date and time, 0xD10A assumed
  ///   annual mileage — these three *are* documented, and are what turns
  ///   "x left" into a due reading and a due date.
  static const bmwKombi = ServiceData(
    address: ModuleAddress.bmw(0x60),
    dids: [0x1001, 0x1003, 0xD10D, 0xD113, 0xD10A],
  );
}

/// BMW's CBS service items (`CBSKENNUNG`), by the code that leads each
/// record of 0x1001. Kept here because it is the key to reading the layout
/// out of a real answer: every record has to start with one of these.
const bmwCbsItems = {
  0x01: 'engine oil',
  0x02: 'front brake pads',
  0x03: 'brake fluid',
  0x05: 'service inclusive',
  0x06: 'rear brake pads',
  0x0D: 'NOx additive',
  0x11: 'vehicle check',
  0x14: 'handover inspection',
  0x15: 'running-in check',
  0x20: 'statutory inspection',
  0x21: 'emissions test',
  0x64: 'vehicle check (linked)',
};

/// How a [CentralLocking] command ended.
enum CommandStatus {
  /// The module confirmed it.
  done,

  /// This car's maker has no known diagnostic locking command.
  unsupported,

  /// Not connected, or the link cannot address single modules at all.
  unreachable,

  /// The module answered and refused; [CommandResult.detail] says how.
  refused,

  /// Nothing answered at the module's address.
  noReply,
}

class CommandResult {
  const CommandResult(this.status, [this.detail]);

  final CommandStatus status;

  /// The same one-line technical note as [ModuleScanResult.detail], so a
  /// failure can be read out without a log.
  final String? detail;

  bool get ok => status == CommandStatus.done;
}

/// Module addresses of one manufacturer (11-bit, 500 kbit/s diagnostic CAN).
///
/// A wrong or missing address is harmless — the module simply doesn't answer
/// and is reported as [ModuleScanStatus.noReply] — but the tables are only
/// as good as their sources: verify against a real car before relying on a
/// module being reported as fault-free.
class VehicleProfile {
  const VehicleProfile({
    required this.id,
    required this.brands,
    required this.modules,
    this.rawDtcs = false,
    this.centralLocking,
    this.lockStatus,
    this.serviceData,
    this.dtcFallback,
    this.actions = const {},
  });

  /// This maker's diagnostic lock / unlock command, when one is known.
  /// Null — the common case — means the app must not pretend it can lock
  /// this car.
  final CentralLocking? centralLocking;

  /// Where this maker reports every door's lock state, when it does.
  final LockStatus? lockStatus;

  /// Where this maker keeps its service data, when that is known.
  final ServiceData? serviceData;

  /// How this maker's modules read faults when they refuse UDS 0x19.
  /// Null means 0x19 is the only way we know for this maker.
  final DtcFallback? dtcFallback;

  /// What to send for each [CarAction] this maker can do, in order. An
  /// action missing from the map is one this car cannot be asked to do.
  final Map<CarAction, List<ModuleCommand>> actions;

  final String id;

  /// The maker numbers faults in its own scheme (BMW: "480A12"), not as
  /// SAE P/C/B/U codes: report the 3 DTC bytes as 6 hex digits.
  final bool rawDtcs;

  /// Lower-case brand names, matched against the start of the VIN's
  /// manufacturer as decoded by [VinDecoder].
  final List<String> brands;

  final Map<VehicleModule, ModuleAddress> modules;

  static const toyota = VehicleProfile(
    id: 'toyota',
    brands: ['toyota', 'lexus'],
    // Addresses confirmed against Techstream's own database, read back on a
    // real car, and against openpilot's fingerprints across ~40 platforms.
    // The airbag and steering modules are KWP, hence [dtcFallback].
    dtcFallback: DtcFallback.toyotaKwp,
    modules: {
      VehicleModule.abs: ModuleAddress(0x7B0, 0x7B8),
      VehicleModule.airbag: ModuleAddress(0x780, 0x788),
      VehicleModule.steering: ModuleAddress(0x7A1, 0x7A9),
      VehicleModule.cluster: ModuleAddress(0x7C0, 0x7C8),
    },
  );

  static const hyundaiKia = VehicleProfile(
    id: 'hyundai_kia',
    brands: ['hyundai', 'kia', 'genesis'],
    modules: {
      VehicleModule.abs: ModuleAddress(0x7D1, 0x7D9),
      VehicleModule.airbag: ModuleAddress(0x7D2, 0x7DA),
      VehicleModule.steering: ModuleAddress(0x7D4, 0x7DC),
      VehicleModule.body: ModuleAddress(0x7A0, 0x7A8),
      VehicleModule.cluster: ModuleAddress(0x7C6, 0x7CE),
    },
  );

  static const ford = VehicleProfile(
    id: 'ford',
    brands: ['ford', 'lincoln'],
    modules: {
      VehicleModule.abs: ModuleAddress(0x760, 0x768),
      VehicleModule.airbag: ModuleAddress(0x737, 0x73F),
      VehicleModule.steering: ModuleAddress(0x730, 0x738),
      VehicleModule.body: ModuleAddress(0x726, 0x72E),
      VehicleModule.cluster: ModuleAddress(0x720, 0x728),
    },
  );

  static const nissan = VehicleProfile(
    id: 'nissan',
    brands: ['nissan', 'infiniti'],
    modules: {
      VehicleModule.abs: ModuleAddress(0x740, 0x760),
      VehicleModule.airbag: ModuleAddress(0x752, 0x772),
      VehicleModule.steering: ModuleAddress(0x742, 0x762),
      VehicleModule.body: ModuleAddress(0x745, 0x765),
      VehicleModule.cluster: ModuleAddress(0x743, 0x763),
    },
  );

  /// F / G series (2009+: D-CAN behind the central gateway), e.g. the
  /// 2014 640i (F06 / F12 / F13). DSC = stability control incl. ABS,
  /// ACSM = crash safety (airbags), EPS = steering, KOMBI = cluster,
  /// CAS = car access system (keys, central locking).
  ///
  /// The addresses come from BMW's own central-gateway description
  /// (zgw_01.prg, tables TabDiagAdressen and GROBNAME) — that table *is*
  /// the gateway's routing configuration, so an address in it is one the
  /// gateway is willing to route. Being routable is not the same as
  /// answering: a module may still be silent on a given car.
  static const bmw = VehicleProfile(
    id: 'bmw',
    brands: ['bmw', 'mini', 'rolls'],
    rawDtcs: true,
    centralLocking: CentralLocking.bmwJbbf,
    lockStatus: LockStatus.bmwJbbf,
    serviceData: ServiceData.bmwKombi,
    actions: _bmwActions,
    modules: {
      VehicleModule.abs: ModuleAddress.bmw(0x29),
      VehicleModule.airbag: ModuleAddress.bmw(0x01),
      VehicleModule.steering: ModuleAddress.bmw(0x30),
      VehicleModule.cluster: ModuleAddress.bmw(0x60),
      VehicleModule.body: ModuleAddress.bmw(0x40),
    },
  );

  // BMW's own argument tables give each field a type, and the F13 settled
  // the widths: EDIABAS `char` is one byte on the wire, `int` two. Every
  // payload below follows that, with the other width kept as a fallback.
  //
  // All of these are workshop actuator tests: time limited by design, and
  // the car may refuse them unless it is stationary.
  static const _jbbf = ModuleAddress.bmw(0x00);
  static const _frm = ModuleAddress.bmw(0x72);
  static const _ihka = ModuleAddress.bmw(0x78);

  static const _bmwActions = {
    // FRM `LEUCHTEN_FUNKTION` 0xD542: lamp 0x08 is Warnblinken, time in
    // units of 100 ms. Then JBBF `HUPE` 0xD298, "1-2000 in ms".
    CarAction.findCar: [
      ModuleCommand.write(
        _frm,
        0xD542,
        [0x00, 0x08, 0x00, 30], // hazards, 3 s
        alternate: [0x08, 30],
      ),
      ModuleCommand.write(_jbbf, 0xD298, [0x01, 0x90]), // horn, 400 ms
    ],

    // JBBF `FH_VERFAHREN` routine 0xA178: ELEMENT (char) from
    // TAB_FH_AUSWAHL — 0x40 is every window — AKTION (char) 1 open /
    // 2 close, ZEIT (int) in units of 100 ms.
    CarAction.windowsOpen: [
      ModuleCommand.routine(
        _jbbf,
        0xA178,
        [0x40, 0x01, 0x00, 50], // all windows, open, 5 s
        alternate: [0x00, 0x40, 0x00, 0x01, 0x00, 50],
      ),
    ],
    CarAction.windowsClose: [
      ModuleCommand.routine(
        _jbbf,
        0xA178,
        [0x40, 0x02, 0x00, 50], // all windows, close, 5 s
        alternate: [0x00, 0x40, 0x00, 0x02, 0x00, 50],
      ),
    ],

    // JBBF `WISCHER_FRONT` 0xD35D: AKTION (int) 1 on, ZEIT (int) seconds.
    CarAction.wipersFront: [
      ModuleCommand.write(
        _jbbf,
        0xD35D,
        [0x00, 0x01, 0x00, 0x03], // on, 3 s
        alternate: [0x01, 0x03],
      ),
    ],

    // JBBF `LENKRADHEIZUNG` 0xD074: ZEIT (unsigned char), "0 off,
    // 1-255 on, in seconds" — so 255 s is its own maximum.
    CarAction.steeringWheelHeater: [
      ModuleCommand.write(
        _jbbf,
        0xD074,
        [0xFF],
        alternate: [0x00, 0xFF],
      ),
    ],

    // JBBF `SITZHEIZUNG_BF_STUFE` 0xD72A: STUFE (unsigned char) 0-3,
    // ZEIT (unsigned int) seconds. Passenger side only — the driver's
    // seat heater is not on this module.
    CarAction.seatHeaterPassenger: [
      ModuleCommand.write(
        _jbbf,
        0xD72A,
        [0x02, 0x00, 0xC8], // level 2, 200 s
        alternate: [0x02, 0xC8],
      ),
    ],

    // The same FRM lamp function as the hazards, with element 0x10
    // (Innenlicht). This is the way to switch the interior light on;
    // 0xD57C looks like the obvious one but its only argument is
    // DAUERAUS, which disables the light rather than lighting it.
    CarAction.interiorLight: [
      ModuleCommand.write(
        _frm,
        0xD542,
        [0x00, 0x10, 0x00, 0xFF], // interior light, 255 x 100 ms
        alternate: [0x10, 0xFF],
      ),
    ],

    // JBBF `WISCHER_HECK` 0xD35F and `WASCHERPUMPE_HINTEN` 0xD352, both
    // AKTION (int) then ZEIT (int) in seconds. A car without a rear
    // wiper simply refuses them.
    CarAction.wipersRear: [
      ModuleCommand.write(
        _jbbf,
        0xD35F,
        [0x00, 0x01, 0x00, 0x03],
        alternate: [0x01, 0x03],
      ),
    ],
    CarAction.washerRear: [
      ModuleCommand.write(
        _jbbf,
        0xD352,
        [0x00, 0x01, 0x00, 0x02],
        alternate: [0x01, 0x02],
      ),
    ],

    // Argless routines: FRM `AUSSENSPIEGEL_SELBSTTEST`, and the IHKA's
    // parking-heater pair — `SHZH_TESTLAUF` runs it, and
    // `SHZH_NORMALBETRIEB` is how that run is ended.
    CarAction.mirrorSelfTest: [ModuleCommand.routine(_frm, 0xA322, [])],
    CarAction.parkingHeaterOn: [ModuleCommand.routine(_ihka, 0xA880, [])],
    CarAction.parkingHeaterOff: [ModuleCommand.routine(_ihka, 0xA11A, [])],
  };

  static const all = [toyota, hyundaiKia, ford, nissan, bmw];

  /// The profile for the car with this [vin], or null when the maker is
  /// unknown or has no profile yet.
  static VehicleProfile? forVin(String? vin) {
    if (vin == null || vin.length != 17) return null;
    final maker = (VinDecoder.decode(vin)['manufacturer'] ?? '').toLowerCase();
    for (final p in all) {
      if (p.brands.any(maker.startsWith)) return p;
    }
    return null;
  }
}

enum ModuleScanStatus {
  /// The module answered the fault-code request; [ModuleScanResult.dtcs] is
  /// its (possibly empty) list.
  read,

  /// The module answered, but refused the request (it predates UDS, or needs
  /// a maker-specific service): its faults are unknown.
  refused,

  /// Nothing answered on this address: the car doesn't have the module, it
  /// uses another address, or the adapter can't reach it.
  noReply,
}

/// Fault codes of one module, read with UDS service 0x19.
class ModuleScanResult {
  const ModuleScanResult(
    this.module,
    this.status, [
    this.dtcs = const [],
    this.detail,
  ]);

  final VehicleModule module;
  final ModuleScanStatus status;

  /// One short technical line about what actually happened on the bus, for
  /// the user to read out when a module could not be read — the address
  /// asked and the answer, e.g. '6F1/01 -> no reply' or
  /// '6F1/01 -> 7F 19 33 securityAccessDenied'. Null when it was read.
  final String? detail;

  /// Codes in the same form as [OBDAdapter.getDtcs]: "C0035", with a '~'
  /// prefix when the fault is not confirmed (pending / failing now). Makers
  /// with [VehicleProfile.rawDtcs] give 6 hex digits instead ("480A12").
  final List<String> dtcs;

  bool get wasRead => status == ModuleScanStatus.read;
}

/// UDS message helpers, on reassembled payloads as hex strings ("5902FF…").
abstract final class Uds {
  /// ReadDTCInformation / reportDTCByStatusMask, asking for faults that are
  /// failing now (bit 0), pending (bit 2) or confirmed (bit 3).
  static const readDtcsRequest = '19020D';

  /// DiagnosticSessionControl → extended diagnostic session. Airbag and
  /// body modules commonly refuse [readDtcsRequest] in the default session
  /// (ABS usually answers it straight away) and allow it once this session
  /// is open.
  static const extendedSessionRequest = '1003';

  /// DiagnosticSessionControl → back to the default session, so a scan
  /// never leaves a module in a diagnostic session.
  static const defaultSessionRequest = '1001';

  /// Whether [payload] is the positive response ("5003 + timing
  /// parameters") to [extendedSessionRequest].
  static bool openedExtendedSession(String payload) =>
      payload.toUpperCase().startsWith('5003');

  /// ClearDiagnosticInformation for every fault in one module. The group
  /// `FF FF FF` means "all", and is the mandatory all-groups value in both
  /// UDS and KWP, so the same request works on either kind of module.
  static const clearDtcsRequest = '14FFFFFF';

  /// Whether [payload] is the positive response to [clearDtcsRequest].
  static bool clearedDtcs(String payload) =>
      payload.toUpperCase().startsWith('54');

  /// KWP2000 readDiagnosticTroubleCodesByStatus, all codes: the request
  /// Toyota's KWP modules answer in place of 0x19.
  static const kwpReadDtcsRequest = '1380';

  /// serviceNotSupported / subFunctionNotSupported — the module does not
  /// have service 0x19 at all, as opposed to refusing it for now.
  static const nrcServiceNotSupported = 0x11;
  static const nrcSubFunctionNotSupported = 0x12;

  /// Parses a KWP `53 <count>` answer: two-byte codes, no status byte, so
  /// everything it reports is a stored fault. Null when [payload] is not
  /// that response, or when it carries fewer codes than it promised — a
  /// cut-off answer must never read as "no faults".
  static List<String>? parseKwpDtcs(String payload) {
    final hex = payload.toUpperCase();
    if (!hex.startsWith('53') || hex.length < 4) return null;
    final count = int.parse(hex.substring(2, 4), radix: 16);
    final body = hex.substring(4);
    if (body.length % 4 != 0) return null;
    // A long list continues in further messages, whose count byte is FF
    // rather than a repeat of the total.
    if (count != 0xFF && body.length != count * 4) return null;
    final codes = <String>[];
    for (var i = 0; i + 4 <= body.length; i += 4) {
      final b1 = int.parse(body.substring(i, i + 2), radix: 16);
      final b2 = int.parse(body.substring(i + 2, i + 4), radix: 16);
      if (b1 == 0 && b2 == 0) continue; // padding
      final code =
          '${'PCBU'[(b1 >> 6) & 3]}'
          '${(b1 & 0x3F).toRadixString(16).toUpperCase().padLeft(2, '0')}'
          '${b2.toRadixString(16).toUpperCase().padLeft(2, '0')}';
      if (!codes.contains(code)) codes.add(code);
    }
    return codes;
  }

  static const _confirmed = 0x08;

  /// Parses the positive response "59 02 + availability mask" followed by
  /// 4-byte records (3-byte DTC + status). The DTC's first two bytes are the
  /// same encoding as OBD-II (P/C/B/U + 4 hex digits); the third is a failure
  /// type the 5-character code doesn't carry, so records differing only in
  /// it collapse into one code (confirmed wins). Null when [payload] is not
  /// that response. With [raw] the 3 DTC bytes are kept as 6 hex digits
  /// (maker-specific numbering) and nothing is collapsed.
  static List<String>? parseDtcs(String payload, {bool raw = false}) {
    final hex = payload.toUpperCase();
    if (!hex.startsWith('5902') || hex.length < 6) return null;
    // Whole 4-byte records only: a cut-off answer (e.g. just the first
    // frame of a long one) must never read as "no faults".
    if ((hex.length - 6) % 8 != 0) return null;
    final confirmed = <String>{};
    final order = <String>[];
    for (var i = 6; i + 8 <= hex.length; i += 8) {
      final b1 = int.parse(hex.substring(i, i + 2), radix: 16);
      final rest = hex.substring(i + 2, i + 4);
      final status = int.parse(hex.substring(i + 6, i + 8), radix: 16);
      if (hex.substring(i, i + 6) == '000000') continue; // padding
      final code = raw
          ? hex.substring(i, i + 6)
          : '${'PCBU'[(b1 >> 6) & 3]}'
              '${(b1 & 0x3F).toRadixString(16).toUpperCase().padLeft(2, '0')}'
              '$rest';
      if (!order.contains(code)) order.add(code);
      if (status & _confirmed != 0) confirmed.add(code);
    }
    return [for (final c in order) confirmed.contains(c) ? c : '~$c'];
  }

  /// The negative response code when [payload] is "7F + service + code" for
  /// [service], else null. 0x78 (response pending) is not a refusal.
  static int? negativeCode(String payload, int service) {
    final m = RegExp('^7F${_hex2(service)}([0-9A-F]{2})')
        .firstMatch(payload.toUpperCase());
    if (m == null) return null;
    final code = int.parse(m.group(1)!, radix: 16);
    return code == 0x78 ? null : code;
  }

  /// ISO 14229-1 negative response codes worth naming: the ones a module
  /// that *is* there but will not answer typically sends back.
  static const _nrcNames = {
    0x10: 'generalReject',
    0x11: 'serviceNotSupported',
    0x12: 'subFunctionNotSupported',
    0x13: 'incorrectMessageLength',
    0x22: 'conditionsNotCorrect',
    0x31: 'requestOutOfRange',
    0x33: 'securityAccessDenied',
    0x7E: 'subFunctionNotSupportedInActiveSession',
    0x7F: 'serviceNotSupportedInActiveSession',
  };

  /// Name of negative response code [code], or its hex when unlisted.
  static String nrcName(int code) => _nrcNames[code] ?? '0x${_hex2(code)}';

  /// ReadDataByIdentifier request for [did], e.g. 0xF190 → "22F190".
  static String readDidRequest(int did) =>
      '22${did.toRadixString(16).toUpperCase().padLeft(4, '0')}';

  /// Data bytes of the positive response "62 + DID + data" to [did], else
  /// null.
  static List<int>? didData(String payload, int did) {
    final head = '62${did.toRadixString(16).toUpperCase().padLeft(4, '0')}';
    final hex = payload.toUpperCase();
    if (!hex.startsWith(head)) return null;
    return [
      for (var i = head.length; i + 2 <= hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ];
  }

  /// WriteDataByIdentifier request: service 0x2E, [did], then [data].
  static String writeDidRequest(int did, List<int> data) =>
      '2E${_hex4(did)}${data.map(_hex2).join()}';

  /// incorrectMessageLength: the module wanted a different number of data
  /// bytes than we sent.
  static const nrcWrongLength = 0x13;

  /// Whether [payload] is the positive response ("6E + DID") to writing
  /// [did].
  static bool wroteDid(String payload, int did) =>
      payload.toUpperCase().startsWith('6E${_hex4(did)}');

  static String _hex4(int v) =>
      v.toRadixString(16).toUpperCase().padLeft(4, '0');

  /// incorrectMessageLength, as a routine or a write may answer it.
  static const routineService = 0x31;

  /// VIN (ISO 14229-1 standard identifier).
  static const didVin = 0xF190;

  static String _hex2(int b) =>
      b.toRadixString(16).toUpperCase().padLeft(2, '0');
}
