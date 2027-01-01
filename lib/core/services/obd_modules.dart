import 'dart:convert';

import 'vin_decoder.dart';

// Manufacturer-specific diagnostics (UDS, ISO 14229) for the control modules
// a standard OBD-II scan never reaches: ABS, airbag, steering, body…
//
// Standard OBD-II (modes 01–0A) is a broadcast that only the emission-related
// computers answer. Every other module has to be addressed on its own CAN ID,
// and those IDs are chosen by the manufacturer — hence a [VehicleProfile] per
// maker, picked from the VIN.

/// A control module outside standard OBD-II.
enum VehicleModule {
  abs,
  airbag,
  steering,
  body,
  cluster,

  /// The automatic gearbox's own computer. Its faults rarely reach a
  /// standard scan: the engine only reports P0700 ("the transmission has a
  /// fault") while the real code stays in here.
  transmission,

  /// A crash sensor that lives outside the airbag module — on BMW F-series
  /// the central crash sensor sits in the ICM, so airbag-lamp faults are
  /// often stored there rather than in the ACSM. Shown with the airbag.
  crashSensor,
}

/// 11-bit CAN IDs of one module: where to send a request and where its
/// answer comes from.
class ModuleAddress {
  /// With [extendedAddress] and no [replyAddress], replies are expected to
  /// lead with the same byte — Toyota's scheme: behind gateway 0x750 the
  /// first byte of every frame, in both directions, is the module's own
  /// address ("750 40 …" out, "758 40 …" back).
  const ModuleAddress(
    this.request,
    this.response, {
    this.extendedAddress,
    int? replyAddress,
  }) : _replyAddress = replyAddress,
       receiveMask = null;

  /// BMW: every request goes to the tester ID 6F1 with the module's
  /// address as first data byte (ISO-TP extended addressing), and the
  /// module answers on 600 + its address, leading with the tester's
  /// address F1 rather than its own.
  const ModuleAddress.bmw(int ecu)
      : request = 0x6F1,
        response = 0x600 + ecu,
        extendedAddress = ecu,
        _replyAddress = 0xF1,
        receiveMask = null;

  /// Honda / Acura: 29-bit normal fixed addressing (ISO 15765-4), the
  /// tester always F1 — requests on `18DA<target>F1`, answers on
  /// `18DAF1<target>`. Nothing on these cars answers 11-bit diagnostics.
  const ModuleAddress.honda(int target)
      : request = 0x18DA00F1 | (target << 8),
        response = 0x18DAF100 | target,
        extendedAddress = null,
        _replyAddress = null,
        receiveMask = null;

  /// The same 29-bit scheme on any other maker's car.
  const ModuleAddress.normalFixed(int target) : this.honda(target);

  /// A discovery probe to an 11-bit [request] ID: nobody knows where an
  /// answer would come from, so every ID 0x700–0x7FF is listened to
  /// ([response] is the filter, [receiveMask] its mask) and printed with
  /// its header, to tell who answered.
  const ModuleAddress.probe(this.request)
      : response = 0x700,
        receiveMask = 0x700,
        extendedAddress = null,
        _replyAddress = null;

  /// A discovery probe to 29-bit target [target] (`18DA<target>F1`),
  /// listening to any `18DAF1xx`.
  const ModuleAddress.probe29(int target)
      : request = 0x18DA00F1 | (target << 8),
        response = 0x18DAF100,
        receiveMask = 0x1FFFFF00,
        extendedAddress = null,
        _replyAddress = null;

  /// A GM (GMLAN, ~2007–2018) diagnostic node: requests go to
  /// `0x240 + node`, and the module answers on `0x540 + node` or
  /// `0x640 + node` — both are listened to (filter `0x440 + node` under
  /// mask `0x4FF`), and printed with their header.
  ///
  /// Only ever used on a car whose VIN says GM ([VehicleProfile.isGmVin]):
  /// on other makers these low IDs carry live vehicle traffic.
  const ModuleAddress.gm(int node)
    : request = 0x240 + node,
      response = 0x440 + node,
      receiveMask = 0x4FF,
      extendedAddress = null,
      _replyAddress = null;

  /// Set for a discovery probe: listen to every ID matching [response]
  /// under this mask (ATCF / ATCM) instead of [response] alone.
  final int? receiveMask;

  bool get isProbe => receiveMask != null;

  String? get receiveMaskHex => receiveMask == null ? null : _hex(receiveMask!);

  final int request;
  final int response;

  /// A 29-bit CAN ID pair rather than an 11-bit one.
  bool get is29Bit => request > 0x7FF;

  /// Target address carried as the first data byte, when the maker uses
  /// ISO-TP extended addressing; null for normal addressing.
  final int? extendedAddress;

  final int? _replyAddress;

  /// First byte of every reply frame under extended addressing; null for
  /// normal addressing.
  int? get replyAddress =>
      extendedAddress == null ? null : _replyAddress ?? extendedAddress;

  String? get extendedHex => extendedAddress
      ?.toRadixString(16)
      .toUpperCase()
      .padLeft(2, '0');

  String? get replyHex =>
      replyAddress?.toRadixString(16).toUpperCase().padLeft(2, '0');

  /// Three hex digits for an 11-bit ID, eight for a 29-bit one.
  String get requestHex => _hex(request);
  String get responseHex => _hex(response);

  static String _hex(int id) => id
      .toRadixString(16)
      .toUpperCase()
      .padLeft(id > 0x7FF ? 8 : 3, '0');
}

/// A maker's diagnostic central-locking command: what to send to the module
/// that drives the lock motors to lock, and what to send to unlock.
///
/// This is a manufacturer function, not part of OBD-II — standard OBD has
/// no way to move an actuator. Each maker needs its own entry, found in that
/// maker's own diagnostic description or a captured workshop session; there
/// is nothing to guess here, and a wrong identifier writes to whatever else
/// answers to it.
class CentralLocking {
  const CentralLocking({
    required this.lockCommand,
    required this.unlockCommand,
    this.verified = false,
  });

  final ModuleCommand lockCommand;
  final ModuleCommand unlockCommand;

  /// The command has locked and unlocked a real car of this maker through
  /// this app. False means it comes from published sources only, so a
  /// confirmation from the module is not proof the doors did what was
  /// asked — the screen must tell the driver to check.
  final bool verified;

  ModuleAddress get address => lockCommand.address;

  /// The command to lock or unlock.
  ModuleCommand write({required bool lock}) =>
      lock ? lockCommand : unlockCommand;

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
  /// module has no SecurityAccess job at all. The action is two bytes
  /// first (see [ModuleCommand.alternate]). Confirmed on a 2014 F13.
  static const bmwJbbf = CentralLocking(
    lockCommand: ModuleCommand.write(
      ModuleAddress.bmw(0x00),
      0xDA88,
      [0x00, 0x01],
      alternate: [0x01],
    ),
    unlockCommand: ModuleCommand.write(
      ModuleAddress.bmw(0x00),
      0xDA88,
      [0x00, 0x04],
      alternate: [0x04],
    ),
    verified: true,
  );

  /// Nissan / Infiniti: the body computer at 0x745, answering on 0x765,
  /// inside the 0xC0 session ([VehicleProfile.moduleSession]). KWP
  /// InputOutputControlByLocalIdentifier (0x30), local identifier 0x07,
  /// function byte 0x00 (a one-shot, not a self-cancelling test), value
  /// 0x01 lock all / 0x02 unlock all. 0x03 would unlock the driver's door
  /// only. No SecurityAccess.
  ///
  /// Unlike the hazards and horn, this one persists: it is a real lock on
  /// a real car, not a five-second actuator test.
  static const nissanBcm = CentralLocking(
    lockCommand: ModuleCommand.ioLocal(
      ModuleAddress(0x745, 0x765),
      0x07,
      [0x00, 0x01],
    ),
    unlockCommand: ModuleCommand.ioLocal(
      ModuleAddress(0x745, 0x765),
      0x07,
      [0x00, 0x02],
    ),
  );

  /// Toyota / Lexus: the Main Body ECU, behind gateway 0x750 at extended
  /// address 0x40, answering on 0x758. KWP2000 InputOutputControlByLocal
  /// Identifier (0x30), local identifier 0x11 — the door-lock active test
  /// Techstream sends. Bit 0x80 of the second byte is "lock all", 0x40
  /// "unlock all".
  ///
  /// NOT verified on a car through this app. Sources: a 2014 Prius PHV
  /// (PriusChat, ErikJ, reported working) and a 2016 Prius+ (same bytes);
  /// a 2011 Prius α post has 0x06 instead of 0x00 in the first byte; and
  /// one untested open-source sketch for 2015–2022 TNGA cars has 0x80 and
  /// 0x40 the other way round. Legacy local identifiers are per ECU
  /// generation, so on another model the same bytes could be refused or
  /// mean something else — hence [verified] false.
  static const toyotaBody = CentralLocking(
    lockCommand: ModuleCommand.ioLocal(
      ModuleAddress(0x750, 0x758, extendedAddress: 0x40),
      0x11,
      [0x00, 0x80, 0x00],
    ),
    unlockCommand: ModuleCommand.ioLocal(
      ModuleAddress(0x750, 0x758, extendedAddress: 0x40),
      0x11,
      [0x00, 0x40, 0x00],
    ),
  );

  /// Hyundai / Kia / Genesis: the IGMP (integrated gateway and power
  /// control module) at 0x770, answering on 0x778 — not the BCM at 0x7A0.
  /// UDS InputOutputControlByIdentifier (0x2F), identifier 0xBC10 lock /
  /// 0xBC11 unlock, control parameter 0x03 (short-term adjustment), in the
  /// extended session (which [ModuleCommand] escalates to on a refusal).
  /// No SecurityAccess.
  ///
  /// From OVMS (MIT), vehicle_kianiroev: lock/unlock is listed as working
  /// on the Kia e-Niro, Hyundai Kona EV and Ioniq FL, and an Ioniq owner
  /// confirmed it on the forum. OVMS only sends it in Park. The 2015–19
  /// Soul EV takes the same bytes on its smart junction box at 0x771
  /// instead, so it will not answer here. For combustion cars the only
  /// evidence is that the IGMP at 0x770 answers door-status reads
  /// (22 BC03) on most current models — the command itself is untested
  /// there. A 2020+ car with a security gateway may refuse it outright.
  static const hyundaiIgmp = CentralLocking(
    lockCommand: ModuleCommand.ioControl(
      ModuleAddress(0x770, 0x778),
      0xBC10,
      [0x03],
    ),
    unlockCommand: ModuleCommand.ioControl(
      ModuleAddress(0x770, 0x778),
      0xBC11,
      [0x03],
    ),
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

  /// KWP2000 InputOutputControlByLocalIdentifier: `30` + one-byte local
  /// identifier + [data]. Older Toyota body ECUs drive actuators this way.
  const ModuleCommand.ioLocal(this.address, this.id, this.data)
      : service = 0x30,
        alternate = null;

  /// UDS InputOutputControlByIdentifier: `2F` + identifier + [data] (the
  /// control parameter and any control state).
  const ModuleCommand.ioControl(this.address, this.id, this.data)
      : service = 0x2F,
        alternate = null;

  final ModuleAddress address;

  /// 0x2E (WriteDataByIdentifier), 0x31 (RoutineControl), 0x2F
  /// (InputOutputControlByIdentifier) or 0x30 (KWP
  /// InputOutputControlByLocalIdentifier).
  final int service;

  /// Data identifier (0x2E, 0x2F), routine identifier (0x31) or one-byte
  /// local identifier (0x30).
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
    return switch (service) {
      0x31 => '3101${Uds._hex4(id)}$tail',
      0x30 => '30${Uds._hex2(id)}$tail',
      0x2F => '2F${Uds._hex4(id)}$tail',
      _ => '2E${Uds._hex4(id)}$tail',
    };
  }

  /// Whether [payload] is this command's positive response: `6E` + the
  /// identifier for a write, `71 01` + the routine identifier for a
  /// routine, `6F` for an I/O control, `70` for a KWP actuator control.
  bool accepted(String payload) {
    final hex = payload.toUpperCase();
    return switch (service) {
      0x31 => hex.startsWith('7101${Uds._hex4(id)}'),
      // ISO 14230 echoes the local identifier after 0x70, but Toyota's
      // KWP body ECUs are reported to answer a flat `70 00`. 0x70 is only
      // ever the positive answer to 0x30 (a refusal is `7F 30 xx`), so
      // the service byte alone is the safe read: a lock that happened
      // must not be reported as refused, or the driver retries.
      0x30 => hex.startsWith('70'),
      // UDS echoes the identifier after 0x6F, but the only source for the
      // Hyundai command checks the service byte alone — so do the same,
      // for the reason above.
      0x2F => hex.startsWith('6F'),
      _ => hex.startsWith('6E${Uds._hex4(id)}'),
    };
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

  /// Tells the car a new battery has been fitted, so it charges to the new
  /// one's state rather than the old one's.
  ///
  /// A service job, not a comfort control: it belongs with maintenance and
  /// is deliberately kept off the smart key screen.
  registerBattery;

  /// Whether this is one of the comfort controls the smart key screen
  /// offers. False for service jobs, which have their own place and their
  /// own warnings.
  bool get isComfort => this != CarAction.registerBattery;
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
/// Tried when 0x19 comes back as serviceNotSupported — or, for a maker
/// whose non-engine modules are all KWP ([primary]), sent in its place.
enum DtcFallback {
  /// Toyota's KWP-on-CAN modules: `13 80` answered with `53 <count>` and
  /// **two-byte** codes, with no status byte and no availability mask.
  ///
  /// This is not a legacy-car concern. On a 2023 RAV4 the engine, brakes
  /// and cluster are UDS while the **airbag, steering and body modules are
  /// KWP** — the split is per module, not per model year, so 0x19 is
  /// still asked first. Without this a healthy Toyota airbag reads as
  /// refused.
  toyotaKwp(read: Uds.kwpReadDtcsRequest, service: 0x13),

  /// Mitsubishi: every module but the engine and gearbox is KWP and
  /// answers `18 00 FF 00` (readDiagnosticTroubleCodesByStatus, all
  /// groups) with `58 <count>` and **three-byte** records — two-byte code
  /// plus status — inside the `10 92` session. Cleared with `14 FF 00`
  /// (group FF00 = all); the UDS `14 FF FF FF` is a byte too long for it.
  ///
  /// From MPS-Android, an ELM327 diagnostics app for the Pajero Sport,
  /// Pajero, Triton, Outlander, Eclipse Cross and Xpander, which sends
  /// only this to those modules — never 0x19.
  mitsubishiKwp(
    read: '1800FF00',
    service: 0x18,
    primary: true,
    clear: '14FF00',
  ),

  /// The same `18 00 FF 00` read, for a module found by a discovery sweep
  /// that refused both 0x19 and `13 80`: asked after 0x19, not instead.
  kwpByStatus(read: '1800FF00', service: 0x18, clear: '14FF00');

  const DtcFallback({
    required this.read,
    required this.service,
    this.primary = false,
    this.clear,
  });

  /// The request that reads every stored fault.
  final String read;

  /// Its service byte, for reading a refusal (`7F <service> <code>`).
  final int service;

  /// Sent instead of 0x19 rather than after it: on this maker 0x19 would
  /// only cost every module a refusal first.
  final bool primary;

  /// The request that clears every fault, when it differs from UDS
  /// [Uds.clearDtcsRequest].
  final String? clear;

  /// The codes in [payload], or null when it is not this answer (or a
  /// cut-off one).
  List<String>? parse(String payload) => switch (this) {
    toyotaKwp => Uds.parseKwpDtcs(payload),
    mitsubishiKwp || kwpByStatus => Uds.parseKwpStatusDtcs(payload),
  };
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

  /// Volkswagen group: the instrument cluster (`0x714`) holds the service
  /// interval, readable in the default session with no security.
  ///
  /// Unlike BMW's, these identifiers come with captured answers, so their
  /// meaning is known: 0x2243 distance since the last service (×100 km),
  /// 0x2244 days since, 0x2260 distance remaining, 0x2261 days remaining,
  /// 0x22A0 the interval's maximum distance (×100 km), 0x22A1 its maximum
  /// time. Which of them a car answers depends on the cluster's part
  /// number, so treat a missing one as normal.
  ///
  /// 0x2203 is the odometer, included because the maintenance screen needs
  /// it to turn "x left" into a due reading. **It is read here and must
  /// never be written** — altering a car's recorded mileage is a crime,
  /// and nothing in this app has any business doing it.
  static const vagCluster = ServiceData(
    address: ModuleAddress(0x714, 0x77E),
    dids: [0x2243, 0x2244, 0x2260, 0x2261, 0x22A0, 0x22A1, 0x2203],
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
    this.failureTypeDtcs = false,
    this.centralLocking,
    this.lockStatus,
    this.serviceData,
    this.dtcFallback,
    this.moduleSession,
    this.actions = const {},
    this.alternates = const {},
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

  /// A DiagnosticSessionControl request this maker's modules need accepted
  /// before they answer anything at all, or null when none is needed.
  ///
  /// Nissan is the case this exists for: its non-powertrain modules return
  /// an error to every read until `10 C0` has been accepted, so without it
  /// a perfectly healthy car scans as five modules that said nothing. BMW
  /// and Toyota need none — for them the extended session is an escalation
  /// after a refusal, which is a different thing.
  final String? moduleSession;

  /// Other addresses a module has had on this maker's cars, asked in
  /// order only when the one in [modules] answers nothing at all — for a
  /// maker that moved a module between generations. Each costs a timeout
  /// on a car that has neither, so only addresses with a source go here.
  final Map<VehicleModule, List<ModuleAddress>> alternates;

  /// What to send for each [CarAction] this maker can do, in order. An
  /// action missing from the map is one this car cannot be asked to do.
  final Map<CarAction, List<ModuleCommand>> actions;

  final String id;

  /// The maker numbers faults in its own scheme (BMW: "480A12"), not as
  /// SAE P/C/B/U codes: report the 3 DTC bytes as 6 hex digits.
  final bool rawDtcs;

  /// The maker's faults carry a failure-type byte that is part of the
  /// code (Honda: "B1183-11"): keep it as a suffix rather than drop it.
  final bool failureTypeDtcs;

  /// Lower-case brand names, matched against the start of the VIN's
  /// manufacturer as decoded by [VinDecoder].
  final List<String> brands;

  final Map<VehicleModule, ModuleAddress> modules;

  /// The gearbox computer, where ISO 15765-4 puts the second emission ECU
  /// (7E1 → 7E9): the code behind a bare P0700 is in here. Real gearbox
  /// firmware answers there in openpilot's Hyundai / Kia, Mazda, VW,
  /// Subaru and Chrysler fingerprints, and it polls the same address on
  /// Toyotas; for Ford and Nissan it rests on the standard alone. A car whose engine computer runs the gearbox too
  /// has nothing there and simply reads "no reply".
  static const _gearbox = ModuleAddress(0x7E1, 0x7E9);

  static const toyota = VehicleProfile(
    id: 'toyota',
    brands: ['toyota', 'lexus'],
    // Addresses confirmed against Techstream's own database, read back on a
    // real car, and against openpilot's fingerprints across ~40 platforms.
    // The airbag and steering modules are KWP, hence [dtcFallback].
    dtcFallback: DtcFallback.toyotaKwp,
    centralLocking: CentralLocking.toyotaBody,
    modules: {
      VehicleModule.abs: ModuleAddress(0x7B0, 0x7B8),
      VehicleModule.airbag: ModuleAddress(0x780, 0x788),
      VehicleModule.steering: ModuleAddress(0x7A1, 0x7A9),
      VehicleModule.cluster: ModuleAddress(0x7C0, 0x7C8),
      // The Main Body ECU is not on an address of its own: 0x750 is a
      // gateway shared by the body, chassis and driver-assistance
      // modules, each picked out by the first byte of every frame. That
      // is the same extended addressing BMW uses, except the reply leads
      // with the module's own address rather than the tester's — and
      // since several modules answer on 0x758 at once, the reply filter
      // is what keeps their frames apart.
      VehicleModule.body: ModuleAddress(0x750, 0x758, extendedAddress: 0x40),
      VehicleModule.transmission: _gearbox,
    },
  );

  /// Addresses checked against public sources (2026-12): ABS 0x7D1 and
  /// MDPS 0x7D4 carry real firmware in openpilot's fingerprints on EV and
  /// combustion models alike; BCM 0x7A0 and cluster 0x7C6 are polled by
  /// OVMS (EV) and listed in OBDb for combustion models. The airbag at
  /// 0x7D2 is the weakest: one open-source tool read SRS faults there on a
  /// 2012 Kia Rio, and no EV source uses it. Door locking is on the IGMP
  /// at 0x770, a different module from the body entry here.
  static const hyundaiKia = VehicleProfile(
    id: 'hyundai_kia',
    brands: ['hyundai', 'kia', 'genesis'],
    centralLocking: CentralLocking.hyundaiIgmp,
    modules: {
      VehicleModule.abs: ModuleAddress(0x7D1, 0x7D9),
      VehicleModule.airbag: ModuleAddress(0x7D2, 0x7DA),
      VehicleModule.steering: ModuleAddress(0x7D4, 0x7DC),
      VehicleModule.body: ModuleAddress(0x7A0, 0x7A8),
      VehicleModule.cluster: ModuleAddress(0x7C6, 0x7CE),
      VehicleModule.transmission: _gearbox,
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
      VehicleModule.transmission: _gearbox,
    },
  );

  /// Mazda (Skyactiv, ~2012+): the same module addresses as Ford, every
  /// answer on the request + 8, UDS throughout.
  ///
  /// ABS 0x760 and EPS 0x730 carry real firmware in openpilot's Mazda
  /// fingerprints (CX-5 2017–25, CX-9 2016–23, Mazda 3 2017–18, Mazda 6
  /// 2017–20) and answer wheel-speed and steering-torque reads in OBDb.
  /// The rest are inferred from what OBDb reads there, not from a label:
  /// body 0x726 (door, hood and trunk ajar, 12 V battery), cluster 0x720
  /// (odometer), and — weakest — the airbag at 0x737, seen only answering
  /// seat-belt buckle state on a Mazda 3. Not verified on a car.
  ///
  /// Scope, so it is not widened by accident: openpilot reads 0x760 and
  /// 0x730 on the car's own bus behind the camera, not through the OBD
  /// port. What shows they are reachable from the port is OBDb, which is
  /// built from port scans — wheel speeds at 760 on a CX-5, steering
  /// torque at 730 on a Mazda 3 — but each read is filtered to the model
  /// years it was seen on. So a silent 760 or 730 on some other Mazda
  /// may be a gateway, not a wrong address: it needs a port capture. The older Ford-platform Mazdas (Tribute,
  /// CD3 Mazda6, C1 Mazda3) are a capture-confirmed match for 720, 737
  /// and 760 — but their body module sits on MS-CAN and stays silent at
  /// 726, as on Fords of that era. Some newer Mazda modules use 29-bit
  /// IDs that nothing here covers. A silent module reads "no reply".
  static const mazda = VehicleProfile(
    id: 'mazda',
    brands: ['mazda'],
    modules: {
      VehicleModule.abs: ModuleAddress(0x760, 0x768),
      VehicleModule.airbag: ModuleAddress(0x737, 0x73F),
      VehicleModule.steering: ModuleAddress(0x730, 0x738),
      VehicleModule.body: ModuleAddress(0x726, 0x72E),
      VehicleModule.cluster: ModuleAddress(0x720, 0x728),
      VehicleModule.transmission: _gearbox,
    },
  );

  /// Nissan / Infiniti. The response ID is the request + 0x20, which looks
  /// like a typo for the usual +8 but is Nissan's real convention — it is
  /// a named constant in openpilot and holds across the fleet. It is not
  /// universal within the maker, though, so every response ID here is
  /// stored rather than computed.
  static const nissan = VehicleProfile(
    id: 'nissan',
    brands: ['nissan', 'infiniti'],
    // Nothing outside the powertrain answers until this is accepted.
    moduleSession: '10C0',
    modules: {
      VehicleModule.abs: ModuleAddress(0x740, 0x760),
      VehicleModule.airbag: ModuleAddress(0x752, 0x772),
      VehicleModule.steering: ModuleAddress(0x742, 0x762),
      VehicleModule.body: ModuleAddress(0x745, 0x765),
      VehicleModule.cluster: ModuleAddress(0x743, 0x763),
      VehicleModule.transmission: _gearbox,
    },
    centralLocking: CentralLocking.nissanBcm,
    actions: _nissanActions,
  );

  /// Nissan's body computer drives the lock motors; the IPDM-E/R drives the
  /// horn. Both take KWP `30 <lid> <function> <value>`, where function 0x00
  /// is a one-shot and 0x20 a five-second test that cancels itself.
  ///
  /// Documented by two independent reverse engineerings of real cars — a
  /// 2013 Qashqai J10 and a 370Z — with no SecurityAccess. The PID numbers
  /// were read off those two models, so treat them as a starting point on
  /// anything else: [CentralLocking.verified] stays false until this app
  /// has locked a Nissan itself.
  static const _nissanBody = ModuleAddress(0x745, 0x765);
  static const _nissanIpdm = ModuleAddress(0x74D, 0x76D);

  static const _nissanActions = {
    // Hazards for five seconds (self-cancelling), then a short horn.
    CarAction.findCar: [
      ModuleCommand.ioLocal(_nissanBody, 0x4C, [0x20, 0x01]),
      ModuleCommand.ioLocal(_nissanIpdm, 0x05, [0x00, 0x01]),
    ],
    CarAction.wipersFront: [
      ModuleCommand.ioLocal(_nissanBody, 0x45, [0x20, 0x01]),
    ],
    CarAction.interiorLight: [
      ModuleCommand.ioLocal(_nissanBody, 0x17, [0x20, 0x01]),
    ],
  };

  /// F / G series (2009+: D-CAN behind the central gateway), e.g. the
  /// 2014 640i (F06 / F12 / F13). DSC = stability control incl. ABS,
  /// ACSM = crash safety (airbags), EPS = steering, KOMBI = cluster,
  /// CAS = car access system (keys, central locking), EGS = the automatic
  /// gearbox (ZF 8HP on the 640i).
  ///
  /// EGS at 0x18 is the address BMW's tools use across F-series cars, but
  /// unlike ACSM it has not been read back on the test car yet: a silent
  /// 0x18 reads "no reply" and the transmission lamp stays on the
  /// standard scan alone.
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
      VehicleModule.transmission: ModuleAddress.bmw(0x18),
      // ICM (integrated chassis management), home of the F-series central
      // crash sensor: zgw_01.prg routes it at 0x1C like the rest. Not yet
      // read back on the test car.
      VehicleModule.crashSensor: ModuleAddress.bmw(0x1C),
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

    // `STEUERN_BATTERIETAUSCH_REGISTRIEREN` on the engine controller,
    // from BMW's own description of the N55's ME17.2.4: an argless
    // routine, `UDS $31 01 F030 Batterietausch registrieren`.
    //
    // Registering tells the car its battery is new, so the charging
    // strategy starts again from a full-capacity assumption. Running it
    // without having actually changed the battery is not harmless: the
    // car then charges an aged battery as though it were new.
    CarAction.registerBattery: [
      ModuleCommand.routine(ModuleAddress.bmw(0x12), 0xF030, []),
    ],
    CarAction.parkingHeaterOn: [ModuleCommand.routine(_ihka, 0xA880, [])],
    CarAction.parkingHeaterOff: [ModuleCommand.routine(_ihka, 0xA11A, [])],
  };

  /// Volkswagen group (2008+, the UDS era). Response = request + 0x6A for
  /// everything in the body/chassis range; engine and transmission use the
  /// standard OBD-II `0x7E0`/`0x7E1` pair instead.
  ///
  /// Addresses come from an extraction of VW's own ODIS database, each one
  /// cross-checked against live-car signal captures. **Do not compute these
  /// from the two-digit VCDS address.** The allocation is arbitrary: ABS is
  /// 03 but `0x713`, the cluster is 17 but `0x714`, and the comfort system
  /// is 46 while `0x746` is the air-conditioning module — so the obvious
  /// guess reaches the wrong ECU and gets an answer from it.
  ///
  /// Address 46 itself is pre-UDS: on every car this profile covers, the
  /// comfort system was folded into central electrics (09, `0x70E`).
  ///
  /// No commands: VW's factory actuator list for the body module runs to 51
  /// entries — horn, every indicator bulb, wipers, tailgate — and contains
  /// no door-lock, window or mirror entry at all. Unlike BMW, there is
  /// probably nothing here to find.
  static const vag = VehicleProfile(
    id: 'vag',
    brands: ['volkswagen', 'audi', 'skoda', 'škoda', 'seat', 'cupra'],
    modules: {
      VehicleModule.abs: ModuleAddress(0x713, 0x77D),
      VehicleModule.airbag: ModuleAddress(0x715, 0x77F),
      VehicleModule.steering: ModuleAddress(0x712, 0x77C),
      VehicleModule.body: ModuleAddress(0x70E, 0x778),
      VehicleModule.cluster: ModuleAddress(0x714, 0x77E),
      VehicleModule.transmission: _gearbox,
    },
    serviceData: ServiceData.vagCluster,
  );

  /// Mitsubishi (CAN, 2008+). Every module but the engine and gearbox is
  /// KWP inside the `10 92` session ([DtcFallback.mitsubishiKwp]), and
  /// answers off the standard +8 pairing — so the adapter sets the
  /// flow-control address itself, or a fault list longer than one frame
  /// would be lost.
  ///
  /// Addresses from MPS-Android's module table. ABS/ASC 784/785 is the
  /// same everywhere (also seen in an i-MiEV capture); the body and airbag
  /// moved with the generation, so the newer one is asked first and the
  /// older one only if that stays silent ([alternates]): ETACS 620/504 on
  /// the Pajero Sport KS (2015+), 7A0/7A1 on the KH; SRS 6E0/51C on the
  /// KS, 78C/78D on the Pajero IV. "Steering" is the steering-angle sensor
  /// (622/484): the Pajero Sport has hydraulic steering, and no source
  /// gives an EPS address for a Mitsubishi sold here. None of this has been
  /// checked on a car through this app.
  static const mitsubishi = VehicleProfile(
    id: 'mitsubishi',
    brands: ['mitsubishi'],
    moduleSession: '1092',
    dtcFallback: DtcFallback.mitsubishiKwp,
    modules: {
      VehicleModule.abs: ModuleAddress(0x784, 0x785),
      VehicleModule.airbag: ModuleAddress(0x6E0, 0x51C),
      VehicleModule.steering: ModuleAddress(0x622, 0x484),
      VehicleModule.body: ModuleAddress(0x620, 0x504),
      VehicleModule.cluster: ModuleAddress(0x6A0, 0x514),
    },
    alternates: {
      VehicleModule.airbag: [ModuleAddress(0x78C, 0x78D)],
      VehicleModule.body: [ModuleAddress(0x7A0, 0x7A1)],
    },
  );

  /// Honda / Acura (CAN, ~2008+): every module answers on 29-bit IDs
  /// only ([ModuleAddress.honda]) — often the OBD-II link itself is 29-bit
  /// too — and reads with UDS 19 02. Fault codes keep their failure-type
  /// byte ([failureTypeDtcs]).
  ///
  /// Targets from openpilot's Honda fingerprints, the same on Nidec and
  /// Bosch cars and read through the OBD port: VSA (ABS) 0x28, EPS 0x30,
  /// SRS 0x53; the meter 0x60 from its extra-ECU list. No body module:
  /// none is published, and the MICU likely keeps the body bus behind it.
  /// Not verified on a car through this app — and on one 2015 Accord the
  /// ABS and steering did not answer from the port at all
  /// (HondaDiagnosticSuite), so a silent module there is not a fault.
  static const honda = VehicleProfile(
    id: 'honda',
    brands: ['honda', 'acura'],
    failureTypeDtcs: true,
    modules: {
      VehicleModule.abs: ModuleAddress.honda(0x28),
      VehicleModule.airbag: ModuleAddress.honda(0x53),
      VehicleModule.steering: ModuleAddress.honda(0x30),
      VehicleModule.cluster: ModuleAddress.honda(0x60),
      // On 16 of the Honda platforms in openpilot's fingerprints.
      VehicleModule.transmission: ModuleAddress.honda(0x1E),
    },
  );

  /// MG / SAIC: 11-bit, every answer on the request + 8, reached through
  /// the gateway (0x710) from the OBD port. From OVMS's MG module and the
  /// module table decompiled from MG's own Thai app (mgevs.com), which
  /// agree: ABS 0x720, SRS 0x730, EPS 0x721 (also answering in openpilot
  /// on an MG 5 EV), instrument cluster 0x760 (also in OBDb on a petrol
  /// MG HS 2021). Almost all of it is from the ZS EV and MG 5 EV.
  ///
  /// The BCM (0x740) is left out on purpose: OVMS warns that polling it
  /// can set off the alarm on a locked UK/EU car — and this scan runs by
  /// itself once the VIN is read, so a module with a side effect cannot
  /// be guarded by a warning; it stays out. No source reports a side
  /// effect from reading the four modules here. Two related cautions from
  /// OVMS: an MG4 or MG5 that is locked and charging may sound its alarm
  /// when polled at all (live data included), and the cluster resets its
  /// trip on a 10 02 session — which nothing here ever sends. Thai-built cars lock
  /// their gateway behind SecurityAccess, so nothing answers there. No
  /// source shows how these modules report faults; 19 02 is assumed, and
  /// a refusal is shown as one. Not verified on a car.
  static const mg = VehicleProfile(
    id: 'mg',
    brands: ['saic mg', 'mg'],
    modules: {
      VehicleModule.abs: ModuleAddress(0x720, 0x728),
      VehicleModule.airbag: ModuleAddress(0x730, 0x738),
      VehicleModule.steering: ModuleAddress(0x721, 0x729),
      VehicleModule.cluster: ModuleAddress(0x760, 0x768),
    },
  );

  /// BYD: 11-bit, answers on the request + 8, reachable from the OBD port
  /// on its EVs. From OBDb's captures of an Atto 3 (2022 and 2025): wheel
  /// speeds at 0x782 (so the ABS/ESP, inferred) and the steering angle at
  /// 0x783 — which may be the EPS or a separate angle sensor; no source
  /// says. No airbag, body or cluster address is published. One
  /// unverified claim says EU firmware 2.x locks the port. 19 02 assumed.
  /// Not verified on a car.
  static const byd = VehicleProfile(
    id: 'byd',
    brands: ['byd'],
    modules: {
      VehicleModule.abs: ModuleAddress(0x782, 0x78A),
      VehicleModule.steering: ModuleAddress(0x783, 0x78B),
    },
  );

  /// Great Wall / Haval: answers on the request + 0x40, so the adapter
  /// aims flow control at the module itself (OBDb marks these reads
  /// "fcm1"; WiCAN's GWM profile does the same). Only the ABS/ESP is
  /// published — 0x782 → 0x7C2, inferred from the wheel speeds OBDb reads
  /// there on a Jolion 2024 and an H6 HEV 2025. Nothing for the airbag,
  /// steering, body or cluster; nothing at all for the H9, Poer/Cannon or
  /// Tank. 19 02 assumed. Not verified on a car.
  static const haval = VehicleProfile(
    id: 'haval',
    brands: ['great wall', 'haval', 'gwm'],
    modules: {VehicleModule.abs: ModuleAddress(0x782, 0x7C2)},
  );

  /// Chrysler / Dodge / Jeep / Ram (~2011+, CAN, UDS). The answer comes
  /// back on the request − 0x280 (openpilot: CHRYSLER_RX_OFFSET), so the
  /// adapter aims flow control itself. Addresses from openpilot's
  /// fingerprints on Pacifica, Grand Cherokee, Durango and Ram 1500 / HD:
  /// ABS 0x747, SRS 0x744, EPS 0x75A, cluster 0x742. The Cherokee keeps
  /// its modules on 29-bit IDs instead, hence [alternates].
  ///
  /// openpilot reads these behind the car's camera, not at the OBD port:
  /// 2018+ cars put a security gateway in between, known to block writes
  /// and routines but to let reads through. Not verified on a car.
  static const chrysler = VehicleProfile(
    id: 'chrysler',
    brands: ['chrysler', 'dodge', 'jeep', 'ram'],
    modules: {
      VehicleModule.abs: ModuleAddress(0x747, 0x4C7),
      VehicleModule.airbag: ModuleAddress(0x744, 0x4C4),
      VehicleModule.steering: ModuleAddress(0x75A, 0x4DA),
      VehicleModule.cluster: ModuleAddress(0x742, 0x4C2),
      VehicleModule.transmission: _gearbox,
    },
    alternates: {
      VehicleModule.airbag: [ModuleAddress.normalFixed(0xC0)],
      VehicleModule.steering: [ModuleAddress.normalFixed(0x30)],
      VehicleModule.cluster: [ModuleAddress.normalFixed(0x60)],
      VehicleModule.transmission: [ModuleAddress.normalFixed(0x18)],
    },
  );

  /// Subaru (~2015+, CAN, UDS): answers on the request + 8. ABS / VDC
  /// 0x7B0 and EPS 0x746 answer in openpilot's fingerprints through the
  /// OBD port on Impreza, Crosstrek, Forester, Outback, Legacy and Ascent.
  /// No airbag, body or cluster address is published. Older cars speak
  /// Subaru's own SSM and will refuse 19 02. Not verified on a car.
  static const subaru = VehicleProfile(
    id: 'subaru',
    brands: ['subaru'],
    modules: {
      VehicleModule.abs: ModuleAddress(0x7B0, 0x7B8),
      VehicleModule.steering: ModuleAddress(0x746, 0x74E),
      VehicleModule.transmission: _gearbox,
    },
  );

  static const all = [
    toyota,
    hyundaiKia,
    ford,
    nissan,
    bmw,
    vag,
    mitsubishi,
    honda,
    mazda,
    mg,
    byd,
    haval,
    chrysler,
    subaru,
  ];

  /// The profile for the car with this [vin], or null when the maker is
  /// unknown or has no profile yet.
  /// The makes this profile covers, as the driver would name them — for
  /// choosing a maker by hand when the car gives no VIN.
  String get label => switch (id) {
    'toyota' => 'Toyota / Lexus',
    'hyundai_kia' => 'Hyundai / Kia / Genesis',
    'ford' => 'Ford / Lincoln',
    'mazda' => 'Mazda',
    'nissan' => 'Nissan / Infiniti',
    'bmw' => 'BMW / MINI',
    'vag' => 'Volkswagen / Audi / Skoda / SEAT',
    'mitsubishi' => 'Mitsubishi',
    'honda' => 'Honda / Acura',
    'mg' => 'MG',
    'byd' => 'BYD',
    'haval' => 'Haval / GWM',
    'chrysler' => 'Chrysler / Dodge / Jeep / Ram',
    'subaru' => 'Subaru',
    _ => id,
  };

  /// A profile made from what a discovery sweep found on this very car:
  /// the modules that named themselves. Null when none did.
  static VehicleProfile? learned(Iterable<DiscoveredModule> found) {
    final modules = <VehicleModule, ModuleAddress>{};
    DtcFallback? fallback;
    for (final m in found) {
      final module = m.module;
      if (module == null || modules.containsKey(module)) continue;
      modules[module] = ModuleAddress(m.request, m.response);
      fallback ??= m.faultsVia;
    }
    if (modules.isEmpty) return null;
    return VehicleProfile(
      id: 'learned',
      brands: const [],
      modules: modules,
      dtcFallback: fallback,
    );
  }

  /// A [learned] profile as text for local storage, and back (null when
  /// [text] is not one).
  String encodeLearned() => jsonEncode({
    'fallback': dtcFallback?.name,
    'modules': {
      for (final e in modules.entries)
        e.key.name: [e.value.request, e.value.response],
    },
  });

  static VehicleProfile? decodeLearned(String? text) {
    if (text == null) return null;
    try {
      final json = jsonDecode(text) as Map<String, dynamic>;
      return VehicleProfile(
        id: 'learned',
        brands: const [],
        dtcFallback: DtcFallback.values.asNameMap()[json['fallback']],
        modules: {
          for (final e in (json['modules'] as Map<String, dynamic>).entries)
            VehicleModule.values.byName(e.key): ModuleAddress(
              (e.value as List)[0] as int,
              (e.value as List)[1] as int,
            ),
        },
      );
    } catch (_) {
      return null; // written by another version: sweep again
    }
  }

  /// The profile with this [id], or null.
  static VehicleProfile? byId(String? id) =>
      all.where((p) => p.id == id).firstOrNull;

  /// GM brands, as [VinDecoder] names their makers.
  static const gmBrands = [
    'chevrolet',
    'gmc',
    'cadillac',
    'buick',
    'pontiac',
    'hummer',
    'saturn',
    'oldsmobile',
  ];

  /// Whether [vin] is a GM car: no profile yet (no GM module address is
  /// confirmed), but the GM probe ([OBDAdapter.probeGmModules]) applies.
  static bool isGmVin(String? vin) {
    if (vin == null || vin.length != 17) return false;
    final maker = (VinDecoder.decode(vin)['manufacturer'] ?? '').toLowerCase();
    return gmBrands.any(maker.startsWith);
  }

  static VehicleProfile? forVin(String? vin) {
    if (vin == null || vin.length != 17) return null;
    final maker = (VinDecoder.decode(vin)['manufacturer'] ?? '').toLowerCase();
    for (final p in all) {
      if (p.brands.any(maker.startsWith)) return p;
    }
    return null;
  }
}

/// One fault record as a module reports it: the code and, for UDS
/// modules, its status byte (ISO 14229-1 DTCStatusMask). KWP modules give
/// no status, so [status] is null there and the code is simply stored.
class DtcRecord {
  const DtcRecord(this.code, [this.status, this.dtcHex]);

  /// The three DTC bytes as sent (UDS only): what a snapshot request names.
  final String? dtcHex;

  /// The third byte, SAE J2012's failure type (e.g. 0x13 circuit open).
  /// Null for a maker's own numbering (BMW's "930A12"): there all three
  /// bytes are one fault number, and reading the last as a failure type
  /// would invent one ("short to battery" for 0x12).
  int? get failureType => dtcHex == null || saeCode == null
      ? null
      : int.parse(dtcHex!.substring(4, 6), radix: 16);

  /// "B1183", "B1183-11" (Honda) or six hex digits (BMW) — the maker's form.
  final String code;
  final int? status;

  /// The five-character SAE code the description is looked up by, when
  /// [code] is one ("B1183-11" → "B1183"); null for raw maker numbering.
  String? get saeCode {
    final m = RegExp(r'^[PCBU][0-9A-F]{4}').firstMatch(code);
    return m?.group(0);
  }

  bool _bit(int b) => (status ?? 0) & b != 0;

  /// Failing right now (testFailed).
  bool get activeNow => _bit(0x01);

  /// Pending: failed in this or the last drive cycle, not yet confirmed.
  bool get pending => _bit(0x04);

  /// Confirmed and stored. A KWP record (no status) counts as stored.
  bool get confirmed => status == null || _bit(0x08);

  /// The module asks for its warning lamp because of this fault.
  bool get lampOn => _bit(0x80);

  /// The component's self-test has not run since the codes were cleared —
  /// "not checked yet", which is not the same as "fine".
  bool get notTestedSinceClear => _bit(0x10);

  /// It has failed at some point since the codes were last cleared.
  bool get failedSinceClear => _bit(0x20);

  /// Anything wrong with it at all, now or remembered.
  bool get faulty =>
      status == null || activeNow || pending || confirmed || failedSinceClear;
}

/// Everything one module would say about itself, read-only: who it is,
/// what it has stored, and — when it supports listing them — every fault it
/// is able to detect, which is the list of the parts it watches.
class ModuleReport {
  const ModuleReport({
    required this.module,
    required this.address,
    this.identity = const {},
    this.faults = const [],
    this.faultsRefusal,
    this.monitored,
    this.monitoredRefusal,
    this.snapshots = const {},
  });

  final VehicleModule module;

  /// Where it answered — the profile's address or one of its alternates.
  final ModuleAddress address;

  /// Identification data, by the UDS identifier it came from (0xF187 part
  /// number, 0xF197 system name…), as text when it is printable.
  final Map<int, String> identity;

  /// Its stored faults, with their status when the module gives one.
  final List<DtcRecord> faults;

  /// Why the fault list could not be read (one technical line), when not.
  final String? faultsRefusal;

  /// Every fault it can detect (UDS 19 0A), each with its current status.
  /// Null when the module does not support that request.
  final List<DtcRecord>? monitored;
  final String? monitoredRefusal;

  /// For each stored fault, the conditions recorded when it set (UDS 19 04),
  /// raw — the layout is the maker's.
  final Map<String, String> snapshots;

  /// The parts it watches, one entry per five-character code: a part can
  /// be reported failing in several ways (open, short, resistance…) and
  /// each is its own record in [monitored].
  Map<String, List<DtcRecord>> get components {
    final out = <String, List<DtcRecord>>{};
    for (final r in monitored ?? const <DtcRecord>[]) {
      out.putIfAbsent(r.saeCode ?? r.code, () => []).add(r);
    }
    return out;
  }

  /// Identity labels, in the order a technician reads them.
  static const identityLabels = <int, String>{
    0xF197: 'System',
    0xF187: 'Part number',
    0xF191: 'Hardware number',
    0xF189: 'Software version',
    0xF18A: 'Supplier',
    0xF18C: 'Serial number',
    0xF190: 'VIN stored in the module',
  };

  /// A plain-text copy for sharing.
  String toText() => [
    '${module.name} @ ${address.requestHex}',
    for (final e in identity.entries)
      '${identityLabels[e.key] ?? e.key.toRadixString(16)}: ${e.value}',
    'Faults: ${faultsRefusal ?? (faults.isEmpty ? 'none' : '')}',
    for (final f in faults)
      '  ${f.code}'
          '${f.status == null ? '' : ' status ${f.status!.toRadixString(16).padLeft(2, '0')}'}',
    if (monitored != null) 'Monitored: ${monitored!.length} fault types, '
        '${components.length} parts',
    if (monitored == null && monitoredRefusal != null)
      'Monitored: $monitoredRefusal',
    for (final e in snapshots.entries) 'Snapshot ${e.key}: ${e.value}',
  ].join('\n');
}

/// What one GM diagnostic node said to the GM probe, raw: the layout of
/// GM's fault answers (`A9 81`) is not published, so the frames are kept
/// as they came, header included, for a real car to show it.
class GmModuleProbe {
  const GmModuleProbe({
    required this.node,
    required this.presence,
    this.address = const [],
    this.faults = const [],
    this.faultsRaw = const [],
  });

  /// GMLAN node: requests go to `0x240 + node`.
  final int node;

  /// Its answer to `3E` (TesterPresent): `7E`, or a refusal `7F 3E …`.
  final List<String> presence;

  /// Its answer to `1A B0` (ECU diagnostic address).
  final List<String> address;

  /// Its answer to `A9 81 FF` (faults by status mask), through the
  /// adapter's ISO-TP formatting.
  final List<String> faults;

  /// The same request with that formatting off (`ATCAF0`): GM may send
  /// each fault as a bare frame, which the formatting would drop.
  final List<String> faultsRaw;

  String get requestHex =>
      (0x240 + node).toRadixString(16).toUpperCase().padLeft(3, '0');

  /// Whether a frame in [lines], from this node's reply IDs, is an answer
  /// to `3E`.
  static bool answers(List<String> lines, int node) => lines.any((l) {
    final id = l.length >= 3 ? l.substring(0, 3) : '';
    final ok = {
      0x540 + node,
      0x640 + node,
    }.map((i) => i.toRadixString(16).toUpperCase()).contains(id);
    // After the header: the ISO-TP length byte, then 7E or 7F 3E.
    final data = l.length > 5 ? l.substring(5) : '';
    return ok && (data.startsWith('7E') || data.startsWith('7F3E'));
  });

  /// One block for the log and the copy button.
  String get summary => [
    'node ${node.toRadixString(16).toUpperCase().padLeft(2, '0')} '
        '($requestHex): ${presence.join(' | ')}',
    '  1A B0: ${address.isEmpty ? 'no answer' : address.join(' | ')}',
    '  A9 81 FF: ${faults.isEmpty ? 'no answer' : faults.join(' | ')}',
    '  A9 81 FF raw: ${faultsRaw.isEmpty ? 'no answer' : faultsRaw.join(' | ')}',
  ].join('\n');
}

/// A module that answered the discovery sweep: where it was asked, where
/// it answered, and what it says about itself. For a maker with no
/// published addresses, this is how a profile is built — from a real car.
class DiscoveredModule {
  const DiscoveredModule({
    required this.request,
    required this.response,
    required this.reply,
    this.systemName,
    this.partNumber,
    this.dtcCountReply,
    this.faults,
    this.faultsVia,
  });

  final int request;
  final int response;

  /// Its answer to `3E 00`: `7E00`, or a refusal `7F3Exx` — either proves
  /// a module is there.
  final String reply;

  /// `22 F197` (systemNameOrEngineType) as text — often says "ABS", "SRS"
  /// or "EPS" outright. Null when not answered.
  final String? systemName;

  /// `22 F187` (spare part number) as text. Null when not answered.
  final String? partNumber;

  /// Its first answer to `19 01 FF` (number of faults), raw: `5901…` says
  /// it reads faults with UDS 19, `7F19xx` that it refuses it.
  final String? dtcCountReply;

  /// Its stored faults ('~' = not confirmed), or null when it would not
  /// say: null is "unknown", never "none".
  final List<String>? faults;

  /// The KWP read that got [faults], or null for UDS 19 02.
  final DtcFallback? faultsVia;

  /// Which module this is, going by the name it gives itself
  /// ([systemName]); null when it gives none we can place. The address
  /// says nothing: every maker allocates its own.
  VehicleModule? get module {
    final name = systemName?.toUpperCase();
    if (name == null) return null;
    for (final (pattern, module) in _names) {
      if (pattern.hasMatch(name)) return module;
    }
    return null;
  }

  // Whole words only, so "CABS" or "STEPS" does not read as ABS or EPS.
  static RegExp _word(String words) =>
      RegExp('(?:^|[^A-Z])(?:$words)(?:[^A-Z]|\$)');

  static final _names = [
    (_word('SRS|AIRBAG|ACU|ORC|RCM|SDM|ACSM'), VehicleModule.airbag),
    (_word('ABS|ESP|ESC|VSA|VDC|DSC|EBCM|BRAKES?'), VehicleModule.abs),
    (_word('EPS|MDPS|EPAS|STEERING'), VehicleModule.steering),
    (_word('TCM|TCU|CVT|EGS|TRANSMISSION'), VehicleModule.transmission),
    (_word('BCM|GEM|ETACS|BODY'), VehicleModule.body),
    (_word('IPC|IPK|ICM|KOMBI|CLUSTER|METER'), VehicleModule.cluster),
  ];

  bool get is29Bit => request > 0x7FF;

  String get requestHex => _hex(request);
  String get responseHex => _hex(response);

  static String _hex(int id) => id
      .toRadixString(16)
      .toUpperCase()
      .padLeft(id > 0x7FF ? 8 : 3, '0');

  DiscoveredModule identified({
    String? systemName,
    String? partNumber,
    String? dtcCountReply,
    List<String>? faults,
    DtcFallback? faultsVia,
  }) => DiscoveredModule(
    request: request,
    response: response,
    reply: reply,
    systemName: systemName,
    partNumber: partNumber,
    dtcCountReply: dtcCountReply,
    faults: faults,
    faultsVia: faultsVia,
  );

  /// One line for the log and the copy button.
  String get summary => [
    '$requestHex → $responseHex',
    reply,
    if (systemName != null) 'name "$systemName"',
    if (partNumber != null) 'part "$partNumber"',
    if (dtcCountReply != null) '19 01: $dtcCountReply',
    if (faults != null)
      faults!.isEmpty ? 'no faults' : 'faults ${faults!.join(' ')}',
  ].join(' · ');

  /// Printable ASCII of [bytes], trimmed; null when nothing printable.
  static String? text(List<int>? bytes) {
    if (bytes == null) return null;
    final t = String.fromCharCodes(
      bytes.where((b) => b >= 0x20 && b < 0x7F),
    ).trim();
    return t.isEmpty ? null : t;
  }

  /// Whether [payload] answers a `3E 00` probe — positively or with a
  /// refusal. Anything else seen in the listening window is ignored: on
  /// some cars ordinary traffic shares the 0x7xx range.
  static bool answersProbe(String payload) {
    final hex = payload.toUpperCase();
    return hex.startsWith('7E00') || hex.startsWith('7F3E');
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

  /// requestOutOfRange — e.g. no snapshot is stored for that fault. Not a
  /// refusal that another session would change.
  static const nrcRequestOutOfRange = 0x31;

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

  /// Parses a KWP `58 <count>` answer (Mitsubishi): three-byte records,
  /// two-byte code then status. A status with bit 6 set (MPS-Android's
  /// 0xE0, "current") is a fault present now; anything else (its 0x20) is
  /// stored but not present at the moment, reported as pending (`~`).
  /// Null when [payload] is not that response, or when it carries fewer
  /// records than it promised — a cut-off answer must never read as "no
  /// faults".
  static List<String>? parseKwpStatusDtcs(String payload) {
    final hex = payload.toUpperCase();
    if (!hex.startsWith('58') || hex.length < 4) return null;
    final count = int.parse(hex.substring(2, 4), radix: 16);
    final body = hex.substring(4);
    // Trailing padding beyond the promised records is ignored.
    if (body.length < count * 6) return null;
    final present = <String>{};
    final order = <String>[];
    for (var i = 0; i < count * 6; i += 6) {
      final b1 = int.parse(body.substring(i, i + 2), radix: 16);
      final b2 = int.parse(body.substring(i + 2, i + 4), radix: 16);
      final status = int.parse(body.substring(i + 4, i + 6), radix: 16);
      if (b1 == 0 && b2 == 0) continue;
      final code =
          '${'PCBU'[(b1 >> 6) & 3]}'
          '${(b1 & 0x3F).toRadixString(16).toUpperCase().padLeft(2, '0')}'
          '${b2.toRadixString(16).toUpperCase().padLeft(2, '0')}';
      if (!order.contains(code)) order.add(code);
      if (status & 0x40 != 0) present.add(code);
    }
    return [for (final c in order) present.contains(c) ? c : '~$c'];
  }

  /// Parses a ReadDTCInformation answer with status — "59 02" (by status
  /// mask) or "59 0A" (every supported DTC) — into records, keeping each
  /// record's own status byte rather than collapsing them. Null when
  /// [payload] is not that answer, or is cut short.
  static List<DtcRecord>? parseDtcRecords(
    String payload, {
    required int subFunction,
    bool raw = false,
    bool failureType = false,
  }) {
    final hex = payload.toUpperCase();
    final head = '59${_hex2(subFunction)}';
    if (!hex.startsWith(head) || hex.length < 6) return null;
    if ((hex.length - 6) % 8 != 0) return null;
    final out = <DtcRecord>[];
    for (var i = 6; i + 8 <= hex.length; i += 8) {
      final dtc = hex.substring(i, i + 6);
      if (dtc == '000000') continue;
      final b1 = int.parse(dtc.substring(0, 2), radix: 16);
      final sae =
          '${'PCBU'[(b1 >> 6) & 3]}'
          '${(b1 & 0x3F).toRadixString(16).toUpperCase().padLeft(2, '0')}'
          '${dtc.substring(2, 4)}';
      final code = raw
          ? dtc
          : failureType
          ? '$sae-${dtc.substring(4, 6)}'
          : sae;
      out.add(
        DtcRecord(
          code,
          int.parse(hex.substring(i + 6, i + 8), radix: 16),
          dtc,
        ),
      );
    }
    return out;
  }

  static const _confirmed = 0x08;

  /// Parses the positive response "59 02 + availability mask" followed by
  /// 4-byte records (3-byte DTC + status). The DTC's first two bytes are the
  /// same encoding as OBD-II (P/C/B/U + 4 hex digits); the third is a failure
  /// type the 5-character code doesn't carry, so records differing only in
  /// it collapse into one code (confirmed wins). Null when [payload] is not
  /// that response. With [raw] the 3 DTC bytes are kept as 6 hex digits
  /// (maker-specific numbering) and nothing is collapsed. With
  /// [failureType] the third byte is kept as a suffix ("B1183-11"), the
  /// way Honda numbers its faults: two records that differ only in it are
  /// two different faults there.
  static List<String>? parseDtcs(
    String payload, {
    bool raw = false,
    bool failureType = false,
  }) {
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
      final sae =
          '${'PCBU'[(b1 >> 6) & 3]}'
          '${(b1 & 0x3F).toRadixString(16).toUpperCase().padLeft(2, '0')}'
          '$rest';
      final code = raw
          ? hex.substring(i, i + 6)
          : failureType
          ? '$sae-${hex.substring(i + 4, i + 6)}'
          : sae;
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

// ── BMW: which modules this car has ────────────────────────────────────────

/// BMW F-series diagnostic addresses checked by [OBDAdapter.probeBmwModules],
/// with BMW's own module abbreviation. From the central gateway's routing
/// table (zgw_01.prg, TabDiagAdressen) — routable is not the same as
/// fitted, which is what the probe finds out on a given car.
const bmwDiagAddresses = <int, String>{
  0x00: 'JBBF',
  0x01: 'ACSM',
  0x02: 'SZL',
  0x10: 'ZGW',
  0x12: 'DME',
  0x18: 'EGS',
  0x1C: 'ICM',
  0x20: 'RDC',
  0x29: 'DSC',
  0x30: 'EPS',
  0x40: 'CAS',
  0x60: 'KOMBI',
  0x63: 'CIC',
  0x72: 'FRM',
  0x78: 'IHKA',
};

/// One address of a [bmwDiagAddresses] check: whether a module answered.
class ModuleProbe {
  const ModuleProbe(this.address, this.name, {required this.present});

  final int address;

  /// BMW's abbreviation (e.g. 'ACSM').
  final String name;

  /// It answered `3E 00` — positively or with a refusal, either of which
  /// proves a module is there. False: not fitted, or not reachable.
  final bool present;

  String get addressHex =>
      address.toRadixString(16).toUpperCase().padLeft(2, '0');
}
