import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'engine_checks.dart';
import 'obd_log.dart';
import 'obd_modules.dart';

// ── Data model ────────────────────────────────────────────────────────────────

/// One live value of [OBDLiveData], so callers can ask whether the connected
/// car provides it at all ([OBDLiveData.unsupported]).
enum OBDReading {
  rpm,
  speed,
  coolantTemp,
  throttle,
  fuelLevel,
  engineLoad,
  batteryVoltage,
  oilTemp,
  fuelTrimShortB1,
  fuelTrimLongB1,
  fuelTrimShortB2,
  fuelTrimLongB2,
  o2B1S1,
  o2B1S2,
  o2B2S1,
  intakeAirTemp,
  map,
  timingAdvance,
  lambdaB1S1,
  fuelRailPressure,
  acceleratorPedal,
}

class OBDLiveData {
  final double? rpm;
  final double? speedKmh;
  final double? coolantTempC;
  final double? throttlePct;
  final double? fuelLevelPct;
  final double? engineLoad;
  final double? batteryVoltage; // PID 0142 — control module voltage (V)
  final double? oilTempC; // PID 015C — engine oil temperature (°C)
  final double? fuelTrimShortPct; // PID 0106 — STFT bank 1 (%)
  final double? fuelTrimLongPct; // PID 0107 — LTFT bank 1 (%)
  final double? fuelTrimShortB2; // PID 0108 — STFT bank 2 (%)  — V6/V8 only
  final double? fuelTrimLongB2; // PID 0109 — LTFT bank 2 (%)  — V6/V8 only
  final double?
  o2B1S1Voltage; // PID 0114 — O2 sensor bank 1 sensor 1 upstream (V)
  final double?
  o2B1S2Voltage; // PID 0115 — O2 sensor bank 1 sensor 2 downstream (V)
  final double?
  o2B2S1Voltage; // PID 0118 — O2 sensor bank 2 sensor 1 (V) — V6/V8
  final double? intakeAirTempC; // PID 010F — intake air temperature (°C)
  final double? mapKpa; // PID 010B — manifold absolute pressure (kPa)
  final double? timingAdvanceDeg; // PID 010E — ignition timing advance (°)
  /// Wide-band upstream sensor (PID 0124, else 0134) — equivalence ratio λ.
  /// Only read when the narrow-band 0114 is not advertised.
  final double? lambdaB1S1;
  final double?
  fuelRailPressureKpa; // PID 0123 — fuel rail gauge pressure (kPa) — diesel / GDI
  final double?
  acceleratorPedalPct; // PID 0149 — accelerator pedal position D (%)

  /// Readings this car does not provide: its ECU does not advertise the PID,
  /// or it never produced a value over several polls in which other PIDs
  /// answered. Such a value stays null for the whole connection, so the UI
  /// can say "not available" instead of a "--" that looks like "waiting".
  /// Empty until the first poll (and in a default snapshot).
  final Set<OBDReading> unsupported;

  bool isUnsupported(OBDReading r) => unsupported.contains(r);

  /// The value of [r], or null when there is none (yet).
  double? valueOf(OBDReading r) => switch (r) {
    OBDReading.rpm => rpm,
    OBDReading.speed => speedKmh,
    OBDReading.coolantTemp => coolantTempC,
    OBDReading.throttle => throttlePct,
    OBDReading.fuelLevel => fuelLevelPct,
    OBDReading.engineLoad => engineLoad,
    OBDReading.batteryVoltage => batteryVoltage,
    OBDReading.oilTemp => oilTempC,
    OBDReading.fuelTrimShortB1 => fuelTrimShortPct,
    OBDReading.fuelTrimLongB1 => fuelTrimLongPct,
    OBDReading.fuelTrimShortB2 => fuelTrimShortB2,
    OBDReading.fuelTrimLongB2 => fuelTrimLongB2,
    OBDReading.o2B1S1 => o2B1S1Voltage,
    OBDReading.o2B1S2 => o2B1S2Voltage,
    OBDReading.o2B2S1 => o2B2S1Voltage,
    OBDReading.intakeAirTemp => intakeAirTempC,
    OBDReading.map => mapKpa,
    OBDReading.timingAdvance => timingAdvanceDeg,
    OBDReading.lambdaB1S1 => lambdaB1S1,
    OBDReading.fuelRailPressure => fuelRailPressureKpa,
    OBDReading.acceleratorPedal => acceleratorPedalPct,
  };

  const OBDLiveData({
    this.rpm,
    this.speedKmh,
    this.coolantTempC,
    this.throttlePct,
    this.fuelLevelPct,
    this.engineLoad,
    this.batteryVoltage,
    this.oilTempC,
    this.fuelTrimShortPct,
    this.fuelTrimLongPct,
    this.fuelTrimShortB2,
    this.fuelTrimLongB2,
    this.o2B1S1Voltage,
    this.o2B1S2Voltage,
    this.o2B2S1Voltage,
    this.intakeAirTempC,
    this.mapKpa,
    this.timingAdvanceDeg,
    this.lambdaB1S1,
    this.fuelRailPressureKpa,
    this.acceleratorPedalPct,
    this.unsupported = const {},
  });
}

// ── Readiness monitor result ──────────────────────────────────────────────────

enum MonitorStatus { ready, notReady, notApplicable }

class ReadinessMonitor {
  final String name;
  final MonitorStatus status;

  const ReadinessMonitor({required this.name, required this.status});

  bool get isReady => status == MonitorStatus.ready;
  bool get isNotReady => status == MonitorStatus.notReady;
  bool get isApplicable => status != MonitorStatus.notApplicable;
}

/// Summary returned by [OBDAdapter.getReadinessMonitors].
class ReadinessResult {
  final bool milOn; // MIL (check engine) lamp status
  final int dtcCount; // number of confirmed DTCs stored
  final List<ReadinessMonitor> monitors;

  /// True for diesel (compression ignition) engines: PID 0101 byte B bit 3.
  final bool compressionIgnition;

  const ReadinessResult({
    required this.milOn,
    required this.dtcCount,
    required this.monitors,
    this.compressionIgnition = false,
  });
}

// ── Connection state / failures ───────────────────────────────────────────────

enum OBDConnectionState {
  disconnected,
  connecting,
  connected,

  /// The last [OBDAdapter.connect] attempt failed (see [OBDConnectException]).
  failed,

  /// The BLE link dropped mid-session, without [OBDAdapter.disconnect].
  lost,
}

/// Why [OBDAdapter.connect] failed, so the UI can say what to do about it.
enum OBDFailureReason {
  /// The BLE link (connect / service discovery / notify) could not be set up.
  bleConnectFailed,

  /// The BLE connect attempt timed out (adapter unpowered, out of range, or
  /// held by another app).
  bleTimeout,

  /// The device has no writable + notifiable characteristic pair: not a BLE
  /// ELM327 (e.g. a Bluetooth Classic adapter, which this app can't use).
  noElmCharacteristic,

  /// The link is up but nothing answered the ELM327 AT commands.
  adapterNotResponding,

  /// The adapter works but no ECU answered 0100 on any protocol (ignition
  /// off, or a protocol the adapter can't speak).
  ecuNotResponding,

  /// No ECU answered 0100, but there is evidence the car is ON: the vehicle
  /// bus is awake (0100 got "NO DATA", not "CAN ERROR" / "BUS INIT: ERROR")
  /// and either the auto search also ended on NO DATA or the adapter reads a
  /// charging voltage. Typical of electric vehicles that only expose
  /// manufacturer (mode 22) data. A heuristic — see
  /// [ProductionOBDAdapter.classifySilentEcu].
  noStandardObdData,

  unknown,
}

/// Thrown by [OBDAdapter.connect]. Extends [StateError] (what connect threw
/// before failures were typed) and implements [Exception], so existing
/// `on StateError` / `on Exception` handlers keep matching.
class OBDConnectException extends StateError implements Exception {
  OBDConnectException(
    this.reason,
    super.message, {
    this.adapterVersion,
    this.cause,
  });

  final OBDFailureReason reason;

  /// `ATI` reply, when it could be read before giving up.
  final String? adapterVersion;

  /// Underlying error (e.g. the flutter_blue_plus exception).
  final Object? cause;

  /// Auto search failed on an adapter whose version is typical of clones,
  /// many of which lack the J1850 hardware pre-2008 Ford / GM cars need.
  bool get suggestsCloneAdapter =>
      reason == OBDFailureReason.ecuNotResponding &&
      OBDAdapterInfo.isCloneVersion(adapterVersion);

  @override
  String toString() => 'OBDConnectException(${reason.name}): $message';
}

/// What the adapter says about itself after a successful connect.
class OBDAdapterInfo {
  const OBDAdapterInfo({this.version, this.protocol});

  /// `ATI`, e.g. "ELM327 v1.5".
  final String? version;

  /// `ATDP`, e.g. "AUTO, ISO 15765-4 (CAN 11/500)".
  final String? protocol;

  bool get looksLikeClone => isCloneVersion(version);

  /// Elm Electronics never shipped a v1.5, and nearly every "v2.1" sold is
  /// a clone of it; genuine chips and STN-based adapters report other
  /// versions (v1.4b, v2.2, v2.3 …).
  static bool isCloneVersion(String? v) =>
      v != null &&
      RegExp(r'v\s*(1\.5|2\.1)(?![0-9])', caseSensitive: false).hasMatch(v);
}

// ── Abstract contract (testable) ──────────────────────────────────────────────

abstract class OBDAdapter {
  bool get isConnected;
  String? get connectedDeviceName;
  Stream<OBDLiveData> get liveDataStream;

  /// Current link state; [connectionStateStream] emits every change.
  OBDConnectionState get connectionState;
  Stream<OBDConnectionState> get connectionStateStream;

  /// Throws [OBDConnectException] on failure.
  Future<void> connect(BluetoothDevice device);
  Future<void> disconnect();

  /// Reads `ATI` / `ATDP` once connected. Fields the adapter doesn't answer
  /// are null.
  Future<OBDAdapterInfo> readAdapterInfo();

  void startLiveData();
  void stopLiveData();

  ///
  /// Throws when a car without modes 03 / 07 withheld its faults: an empty
  /// list must only ever mean "no faults".
  Future<List<String>> getDtcs();

  /// Whether the connected car answers standard OBD-II (J1979 mode 01, or
  /// its UDS successor J1979-2). False for a car reached only through its
  /// own modules — many EVs: no live readings, but its modules' faults and
  /// VIN can still be read.
  bool get sharesStandardObd;
  Future<bool> clearDtcs();

  /// Snapshot of sensor values captured by the ECU when a fault occurred.
  Future<Map<String, String>> getFreezeFrame();

  /// Emission-system readiness monitors from PID 0101.
  Future<ReadinessResult> getReadinessMonitors();

  /// Vehicle Identification Number from mode 09 PID 02. Returns null when
  /// unsupported or when the response cannot be parsed to 17 chars.
  Future<String?> getVin();

  /// One battery-voltage reading for the battery test: the adapter's own
  /// measurement of the OBD port's supply pin (ATRV) — which works with
  /// the engine off and while it cranks — else the engine computer's
  /// PID 0142. Null when neither answers.
  Future<double?> readBatteryVoltage();

  /// How long ago the codes were cleared (PIDs 0130, 0131, 014E, 0121);
  /// fields the engine does not report stay null.
  Future<ClearInfo> getClearInfo();

  /// Per-cylinder misfire counters from service 06 (OBDMIDs A2–AD, CAN
  /// cars). Empty when the engine reports none.
  Future<Map<int, MisfireCount>> getMisfireCounts();

  /// Asks every address in [bmwDiagAddresses] whether a module is there
  /// (`3E 00`, which changes nothing), and logs the central gateway's raw
  /// answer to `22 25 09` (its routing table, whose layout BMW does not
  /// publish) for decoding later. Null when the adapter cannot address
  /// single modules.
  Future<List<ModuleProbe>?> probeBmwModules();

  /// Reads the fault codes of [profile]'s modules (ABS, airbag…) one by one
  /// with UDS service 0x19 — the modules a standard scan ([getDtcs]) never
  /// reaches. A module that answers but refuses the request is asked again
  /// inside an extended diagnostic session. Empty when the link can't
  /// address single modules (not 11-bit CAN, or an adapter without
  /// ATSH / ATCRA).
  Future<List<ModuleScanResult>> scanModules(VehicleProfile profile);

  /// UDS ReadDataByIdentifier (service 0x22) of [did] on one module: the
  /// data bytes after "62 + DID", or null when it didn't answer / refused.
  Future<List<int>?> readModuleData(ModuleAddress address, int did);

  /// Locks or unlocks the doors with [profile]'s manufacturer command
  /// ([VehicleProfile.centralLocking]), if it has one.
  ///
  /// This drives a real actuator, so it reports exactly what the module
  /// said instead of assuming success: the caller must not show the car as
  /// locked on anything but [CommandStatus.done].
  Future<CommandResult> setCentralLocking(
    VehicleProfile profile, {
    required bool lock,
  });

  /// Reads the state of every door lock, where [profile] says how
  /// ([VehicleProfile.lockStatus]). Null when the maker has no such read,
  /// the module did not answer, or the answer was not usable — the caller
  /// must then say the state is unknown, not assume it.
  Future<Map<CarLock, DoorLock>?> readLockStatus(VehicleProfile profile);

  /// Looks for diagnostic modules on a car whose maker publishes no
  /// addresses: sends `3E 00` (TesterPresent — asks nothing, changes
  /// nothing) to every 11-bit ID 0x700–0x7FF and every 29-bit
  /// `18DA<target>F1`, then asks each module that answered for its name,
  /// part number and fault count. [onProgress] is told how far it got;
  /// [shouldStop] is checked before every probe, and stopping skips the
  /// second step. Read-only throughout, but it talks to hundreds of IDs:
  /// only ever started by the user, with the car parked.
  Future<List<DiscoveredModule>> discoverModules({
    void Function(int done, int total)? onProgress,
    bool Function()? shouldStop,
  });

  /// Asks GM's diagnostic nodes (0x241–0x25F) whether a module is there
  /// (`3E`, TesterPresent, which changes nothing), and asks each one that
  /// answered for its address (`1A B0`) and its faults (`A9 81 FF`), all
  /// kept raw: how GM's modules answer is learnt from the car. Read-only.
  /// Only for a car whose VIN says GM ([VehicleProfile.isGmVin]): on other
  /// makers these IDs carry live traffic. Null when the adapter cannot
  /// address single modules.
  Future<List<GmModuleProbe>?> probeGmModules({
    void Function(int done, int total)? onProgress,
    bool Function()? shouldStop,
  });

  /// Everything [module] of [profile] says about itself — identity, every
  /// stored fault with its status, every fault it can detect (the parts it
  /// watches) and the snapshot of each stored fault. Read-only. Null when
  /// the profile has no address for it or the adapter cannot reach modules.
  Future<ModuleReport?> inspectModule(
    VehicleProfile profile,
    VehicleModule module,
  );

  /// Clears every stored fault in one module of [profile].
  ///
  /// Standard OBD-II mode 04 ([clearDtcs]) only reaches the engine; this
  /// is how the airbag, ABS and body modules are cleared, and it works on
  /// any maker whose modules answer at all.
  Future<CommandResult> clearModuleDtcs(
    VehicleProfile profile,
    VehicleModule module,
  );

  /// Reads [profile]'s service identifiers ([VehicleProfile.serviceData])
  /// in one session: identifier to the bytes it answered with. An
  /// identifier the module does not implement is absent, so an empty map
  /// means nothing answered at all.
  ///
  /// Raw on purpose: BMW documents the fields inside its service record but
  /// not their order, so the bytes are reported as they came rather than
  /// decoded into service intervals that might be wrong.
  Future<Map<int, List<int>>> readServiceData(VehicleProfile profile);

  /// Runs [action] with [profile]'s commands for it
  /// ([VehicleProfile.actions]). Reports what the first command that
  /// failed said, or [CommandStatus.done] when every one was accepted.
  Future<CommandResult> runAction(VehicleProfile profile, CarAction action);
}

// ── Production implementation ─────────────────────────────────────────────────
//
// Implements the full BLE + ELM327 handshake directly so we can:
//   • Skip ATZ (which causes a brief BLE disconnect on many adapters and
//     makes the obd2 package's built-in onDisconnected handler tear down
//     the connection before init is complete).
//   • Ignore transient disconnects during the init phase.
// ─────────────────────────────────────────────────────────────────────────────

class ProductionOBDAdapter implements OBDAdapter {
  /// [identifyOnFailure]: when no ECU answers, send `ATI` before giving up
  /// so [OBDConnectException.adapterVersion] can flag clone adapters. Off by
  /// default to keep the failed handshake's command sequence minimal;
  /// [OBDService] turns it on.
  ProductionOBDAdapter({this.identifyOnFailure = false, OBDLog? log})
    : _log = log ?? OBDLog.instance;

  final bool identifyOnFailure;
  final OBDLog _log;

  // ── Connection state ───────────────────────────────────────────────────────

  final _stateController = StreamController<OBDConnectionState>.broadcast();
  OBDConnectionState _state = OBDConnectionState.disconnected;

  void _setState(OBDConnectionState s) {
    if (s == _state) return;
    _state = s;
    if (!_stateController.isClosed) _stateController.add(s);
  }

  // ── BLE objects ────────────────────────────────────────────────────────────

  BluetoothDevice? _device;
  BluetoothCharacteristic? _writeChar;
  BluetoothCharacteristic? _notifyChar;
  StreamSubscription<List<int>>? _notifySub;
  StreamSubscription<BluetoothConnectionState>? _connStateSub;

  // While true, transient disconnects (e.g. from adapter power-cycling during
  // protocol setup) do NOT trigger a full teardown.
  bool _initPhase = true;
  bool _connected = false;

  // ── AT response handling ───────────────────────────────────────────────────

  final _buf = StringBuffer();
  Completer<String>? _pending;

  // Tail of the command queue. The ELM327 handles one command at a time, so
  // callers (live-data poll, DTC / VIN / readiness screens) are serialised
  // instead of overwriting each other's [_pending] completer.
  Future<void> _queue = Future.value();

  // Set when a command timed out. The ELM327 still ends that command with a
  // '>' prompt later (its late answer, or "STOPPED" when the next command
  // interrupts it); that prompt must not be taken as the next command's reply.
  bool _stalePrompt = false;
  Completer<void>? _staleDone; // completed when that stale prompt arrives

  // ── Live data ──────────────────────────────────────────────────────────────

  final _dataController = StreamController<OBDLiveData>.broadcast();
  Timer? _pollingTimer;
  bool _polling = false; // guard against overlapping polls
  OBDLiveData _lastData = const OBDLiveData(); // last known good values

  // The 0100 reply that established the protocol — reused as the 0x01–0x20
  // support bitmap so the first poll doesn't have to ask for it again.
  String _protocolReply = '';

  // The car speaks OBDonUDS (SAE J1979-2, new cars from ~2023, required in
  // the US from model year 2027): PID xx is read as `22 F4xx`, and modes
  // 01–0A do not exist.
  bool _obdOnUds = false;

  // See [sharesStandardObd].
  bool _standardObd = true;

  @override
  bool get sharesStandardObd => _standardObd;

  // The computers that answered when standard OBD-II did not: asked for
  // their faults one by one ([_udsDtcs]).
  List<ModuleAddress> _udsEcus = const [];

  // Mode 01 support bitmaps by range base (0x00 / 0x20 / 0x40), merged over
  // every ECU that answered: bit 31 = PID base+1 … bit 0 = base+0x20. A null
  // value means the reply could not be parsed, so every PID of that range
  // is polled. null map = not read yet (done once, on the first poll).
  Map<int, int?>? _pidSupport;

  // ── OBDAdapter API ─────────────────────────────────────────────────────────

  @override
  bool get isConnected => _connected;

  @override
  String? get connectedDeviceName => _device?.platformName;

  @override
  Stream<OBDLiveData> get liveDataStream => _dataController.stream;

  @override
  OBDConnectionState get connectionState => _state;

  @override
  Stream<OBDConnectionState> get connectionStateStream =>
      _stateController.stream;

  @override
  Future<void> connect(BluetoothDevice device) async {
    _setState(OBDConnectionState.connecting);
    _log.event('Connecting to "${device.platformName}"');
    final clock = Stopwatch()..start();
    _device = device;
    _connected = false;
    _initPhase = true;
    _buf.clear();
    _stalePrompt = false;
    _protocolReply = '';
    _pidSupport = null;
    _obdOnUds = false;
    _standardObd = true;
    _udsEcus = const [];
    _pidTimeouts.clear();
    _answeredPolls = 0;
    // A different car may be on the other end now: never let the previous
    // car's values stand in for PIDs this one doesn't support.
    _lastData = const OBDLiveData();

    try {
      await _connectAndInit(device);
    } catch (e) {
      _log.error('Connect failed after ${clock.elapsedMilliseconds} ms: $e');
      // Leave no half-open BLE link behind, otherwise the next attempt on the
      // same adapter fails too.
      await _release(OBDConnectionState.failed);
      if (e is OBDConnectException) rethrow;
      throw OBDConnectException(OBDFailureReason.unknown, '$e', cause: e);
    }
    _log.event('Connected in ${clock.elapsedMilliseconds} ms');
    _setState(OBDConnectionState.connected);
  }

  Future<void> _connectAndInit(BluetoothDevice device) async {
    // ── 1. BLE connect ────────────────────────────────────────────────────
    try {
      await device.connect(
        license: License.free,
        autoConnect: false,
        timeout: const Duration(seconds: 15),
      );
    } catch (e) {
      final timedOut =
          e is TimeoutException ||
          (e is FlutterBluePlusException &&
              e.code == FbpErrorCode.timeout.index);
      throw OBDConnectException(
        timedOut
            ? OBDFailureReason.bleTimeout
            : OBDFailureReason.bleConnectFailed,
        'BLE connect failed: $e',
        cause: e,
      );
    }
    _connected = true;
    _log.event('BLE link up');

    // ── 2. Watch for disconnections (but ignore them during init) ─────────
    _connStateSub?.cancel();
    _connStateSub = device.connectionState.listen((state) {
      if (state == BluetoothConnectionState.disconnected && !_initPhase) {
        _onLinkLost();
      }
    });

    // ── 3. Discover GATT services ─────────────────────────────────────────
    try {
      final services = await device.discoverServices();
      _resolveCharacteristics(services);
    } catch (e) {
      throw OBDConnectException(
        OBDFailureReason.bleConnectFailed,
        'GATT service discovery failed: $e',
        cause: e,
      );
    }

    if (_writeChar == null || _notifyChar == null) {
      throw OBDConnectException(
        OBDFailureReason.noElmCharacteristic,
        'No writable + notifiable characteristic pair found on this device. '
        'Ensure it is a BLE ELM327 adapter.',
      );
    }
    _log.event(
      'Write ${_writeChar!.uuid.str}, notify ${_notifyChar!.uuid.str}',
    );

    // ── 4. Subscribe to incoming data ─────────────────────────────────────
    try {
      await _notifyChar!.setNotifyValue(true);
    } catch (e) {
      throw OBDConnectException(
        OBDFailureReason.bleConnectFailed,
        'Enabling notifications failed: $e',
        cause: e,
      );
    }
    _notifySub?.cancel();
    _notifySub = _notifyChar!.lastValueStream.listen(_onNotify);

    // ── 5. ELM327 init — we intentionally skip ATZ ────────────────────────
    //   ATZ resets the adapter which causes a brief BLE disconnect on many
    //   cheap ELM327 clones.  That disconnect fires the connection-state
    //   listener and tears down the session before we finish init.
    //   Skipping ATZ is safe: the adapter is already in a usable state the
    //   moment the BLE connection is established.
    await Future.delayed(const Duration(milliseconds: 500));
    final handshake = [
      await _sendAT('ATE0', timeout: 2000), // echo off
      await _sendAT('ATL0'), // linefeeds off
      await _sendAT('ATS0'), // spaces off
      await _sendAT('ATH0'), // headers off
    ];
    // Not one reply: whatever is on the other end of this characteristic
    // pair isn't an ELM327 (or it's wedged). Don't sit through 25 s of
    // protocol timeouts to then blame the car.
    if (handshake.every((r) => r.isEmpty)) {
      throw OBDConnectException(
        OBDFailureReason.adapterNotResponding,
        'The adapter did not answer any ELM327 AT command.',
      );
    }

    // ── 6. Establish the vehicle protocol before declaring success ────────
    //   ATSP0 alone only arms auto-detect; the actual search runs on the
    //   first OBD request and can take 5–10 s on clone adapters (they walk
    //   J1850 / ISO 9141 / KWP before reaching CAN). Sending live-data PIDs
    //   with short timeouts interrupts that search ("STOPPED") so it never
    //   completes. Try CAN 11-bit 500k first (every 2008+ car, incl. Ford),
    //   then fall back to a full auto search with a long timeout.
    final can = await _tryProtocol('6', timeout: 5000);
    _can11 = can.ok ? true : null;
    _canLinkProtocol = null;
    if (!can.ok) {
      final auto = await _tryProtocol('0', timeout: 20000);
      if (!auto.ok) await _connectWithoutMode01(can.reply, auto.reply);
    }

    _initPhase = false;
  }

  /// Neither protocol 6 nor the auto search got a 0100 answer. When the
  /// car is demonstrably awake ([classifySilentEcu]) or refused mode 01
  /// outright, it may still talk another way: OBDonUDS on a new car, or
  /// only its own modules on an EV. Throws when nothing answers either.
  Future<void> _connectWithoutMode01(String canReply, String autoReply) async {
    final reason = await classifySilentEcu(
      canReply,
      autoReply,
      readVoltage: _adapterVoltage,
    );
    // "7F 01 xx": a computer is there and has no mode 01.
    final refused = '$canReply\n$autoReply'
        .toUpperCase()
        .replaceAll(' ', '')
        .contains('7F01');
    if (refused || reason == OBDFailureReason.noStandardObdData) {
      if (await _tryObdOnUds() || await _tryModulesOnly()) return;
    }
    await _throwEcuSilent(reason);
  }

  /// `22 F400` is J1979-2's "which PIDs do you have", the same bitmap as
  /// 0100. Asked on both CAN widths.
  Future<bool> _tryObdOnUds() async {
    for (final p in const ['6', '7']) {
      await _sendAT('ATSP$p', timeout: 2000);
      _obdOnUds = true;
      final r = await _askPid('0100', timeout: 2000);
      if (_bytes(r, '4100').length >= 4) {
        _useCan(p);
        _protocolReply = r;
        _udsEcus = p == '6'
            ? const [ModuleAddress(0x7E0, 0x7E8), ModuleAddress(0x7E1, 0x7E9)]
            : const [
                ModuleAddress.normalFixed(0x10),
                ModuleAddress.normalFixed(0x18),
              ];
        _log.event('OBDonUDS car: PIDs read with 22 F4xx');
        return true;
      }
      _obdOnUds = false;
    }
    return false;
  }

  /// Looks for any computer at the standard powertrain addresses with a
  /// TesterPresent, which changes nothing. An EV's drive and battery
  /// computers usually sit there, silent to OBD-II but not to this.
  Future<bool> _tryModulesOnly() async {
    await _sendAT('ATSP6', timeout: 2000);
    _useCan('6');
    final found = <ModuleAddress>[];
    await _withModules((request) async {
      for (final probe in [
        for (var id = 0x7E0; id <= 0x7E7; id++) ModuleAddress.probe(id),
        for (final t in const [0x10, 0x18, 0x28, 0x60])
          ModuleAddress.probe29(t),
      ]) {
        final lines = await request(probe, '3E00');
        if (lines == null) return; // the adapter cannot address modules
        for (final (id, payload) in _probeReplies(lines, probe.is29Bit)) {
          if (!DiscoveredModule.answersProbe(payload)) continue;
          found.add(ModuleAddress(probe.request, id));
          break;
        }
      }
    }, capture: 'silent-car');
    if (found.isEmpty) {
      _can11 = null;
      return false;
    }
    _standardObd = false;
    _udsEcus = found;
    // No mode 01 at all: nothing to poll but the adapter's own voltage.
    _pidSupport = {0x00: 0, 0x20: 0, 0x40: 0};
    _log.event(
      'No standard OBD-II, but ${found.length} computer(s) answer: '
      '${found.map((a) => a.requestHex).join(', ')}',
    );
    return true;
  }

  void _useCan(String protocol) {
    _can11 = protocol == '6' ? true : null;
    _canLinkProtocol = protocol;
  }

  /// Nothing answered at all, for [reason]: throw it.
  Future<Never> _throwEcuSilent(OBDFailureReason reason) async {
    final version = identifyOnFailure
        ? _atReply('ATI', await _sendAT('ATI', timeout: 1500))
        : null;
    if (reason == OBDFailureReason.noStandardObdData) {
      throw OBDConnectException(
        reason,
        'The vehicle bus is awake but no ECU answered standard OBD-II '
        '(mode 01) requests. Common on electric vehicles, which only share '
        'manufacturer-specific data.',
        adapterVersion: version,
      );
    }
    throw OBDConnectException(
      OBDFailureReason.ecuNotResponding,
      'Adapter connected but the vehicle ECU did not respond. '
      'Make sure the ignition is ON (electric/hybrid: switch to READY).',
      adapterVersion: version,
    );
  }

  /// A 12 V battery being charged — by the alternator, or by an EV's DC-DC
  /// converter in READY — reads at least this much on OBD pin 16; a resting
  /// one (car off) reads ~12.0–12.8 V.
  static const chargingVolts = 13.0;

  /// Why no ECU answered 0100, neither on protocol 6 ([canReply]) nor in the
  /// auto search ([autoReply]). The ELM327 can't tell "car off" from "car on
  /// but silent on standard OBD-II" outright, so this is a heuristic:
  ///
  ///  1. A bus-level error on either attempt — "CAN ERROR" / "BUS ERROR"
  ///     (nothing acknowledged the CAN frame) or "BUS INIT: ...ERROR" (no
  ///     K-line ECU woke up) — means no bus activity: ignition off, or a
  ///     wiring / adapter problem → [OBDFailureReason.ecuNotResponding].
  ///  2. No "NO DATA" on either attempt (timeouts, "UNABLE TO CONNECT", "?")
  ///     is no evidence either way → ecuNotResponding.
  ///  3. "NO DATA" means the frame was acknowledged — something on the bus
  ///     is awake — but nothing answered mode 01. That alone is weak: some
  ///     gateways wake up and ACK with the ignition off, and the ELM327
  ///     reports NO DATA then too. So it needs confirmation: the auto search
  ///     also ended on NO DATA, or [readVoltage] (ATRV, only asked here)
  ///     reads ≥ [chargingVolts], i.e. the car is ON / READY.
  ///     Confirmed → [OBDFailureReason.noStandardObdData] (typical of EVs,
  ///     whose data is only on manufacturer mode 22); unconfirmed (resting
  ///     battery voltage, or a clone without ATRV) → ecuNotResponding.
  ///
  /// The noStandardObdData advice still tells petrol / diesel drivers to
  /// check the ignition, so a misclassified combustion car isn't misled.
  static Future<OBDFailureReason> classifySilentEcu(
    String canReply,
    String autoReply, {
    required Future<double?> Function() readVoltage,
  }) async {
    String flat(String r) => r.toUpperCase().replaceAll(RegExp(r'\s'), '');
    final can = flat(canReply);
    final auto = flat(autoReply);
    final busInitError = RegExp(r'BUSINIT:?\.*ERROR');
    bool busError(String r) =>
        r.contains('CANERROR') ||
        r.contains('BUSERROR') ||
        busInitError.hasMatch(r);

    if (busError(can) || busError(auto)) {
      return OBDFailureReason.ecuNotResponding;
    }
    final autoNoData = auto.contains('NODATA');
    if (!autoNoData && !can.contains('NODATA')) {
      return OBDFailureReason.ecuNotResponding;
    }
    if (autoNoData) return OBDFailureReason.noStandardObdData;
    final volts = await readVoltage();
    return volts != null && volts >= chargingVolts
        ? OBDFailureReason.noStandardObdData
        : OBDFailureReason.ecuNotResponding;
  }

  @override
  Future<OBDAdapterInfo> readAdapterInfo() async {
    if (!_connected) return const OBDAdapterInfo();
    final info = OBDAdapterInfo(
      version: _atReply('ATI', await _sendAT('ATI', timeout: 1500)),
      protocol: _atReply('ATDP', await _sendAT('ATDP', timeout: 1500)),
    );
    _log.event(
      'Adapter "${info.version ?? '?'}", '
      'protocol "${info.protocol ?? '?'}"',
    );
    return info;
  }

  /// Text of an informational AT reply ([cmd] echo and blank lines dropped),
  /// or null when the adapter didn't answer or rejected it ("?").
  static String? _atReply(String cmd, String response) {
    final lines = [
      for (final l in response.split(RegExp(r'[\r\n]+')))
        if (l.trim().isNotEmpty && l.trim().toUpperCase() != cmd) l.trim(),
    ];
    if (lines.isEmpty || lines.last == '?') return null;
    return lines.last;
  }

  /// Selects ELM327 protocol [p] and checks the ECU answers PID 0100. The
  /// raw [reply] is kept: on failure it is the evidence for
  /// [classifySilentEcu] ("NO DATA" vs "CAN ERROR" …).
  Future<({bool ok, String reply})> _tryProtocol(
    String p, {
    required int timeout,
  }) async {
    await _sendAT('ATSP$p', timeout: 2000);
    final r = await _sendAT('0100', timeout: timeout);
    if (_bytes(r, '4100').length < 4) return (ok: false, reply: r);
    _protocolReply = r;
    return (ok: true, reply: r);
  }

  // ── Characteristic resolution ──────────────────────────────────────────────
  //
  // Priority order (most specific → least):
  //   FFF0 service  →  FFF2 write  +  FFF1 notify   (most common ELM327 BLE)
  //   FFE0 service  →  FFE1 write+notify (single characteristic adapters)
  //   Any Notify UUID known from popular OBD adapters
  //   Fallback: first writable + first notifiable in any service
  // ──────────────────────────────────────────────────────────────────────────

  static const _knownSvcIds = ['fff0', 'ffe0', 'e7810a71', 'be781a71'];
  static const _knownWriteIds = ['fff2', 'ffe1', 'bef8d6c9'];
  static const _knownNotifyIds = ['fff1', 'ffe1', 'bef8d6c9'];

  void _resolveCharacteristics(List<BluetoothService> services) {
    _writeChar = null;
    _notifyChar = null;

    for (final svc in services) {
      final sId = svc.uuid.str.toLowerCase();
      final knownSvc = _knownSvcIds.any(sId.contains);

      for (final c in svc.characteristics) {
        final cId = c.uuid.str.toLowerCase();
        final knownWrite = _knownWriteIds.any(cId.contains);
        final knownNotify = _knownNotifyIds.any(cId.contains);

        if (_writeChar == null &&
            (knownSvc || knownWrite) &&
            (c.properties.write || c.properties.writeWithoutResponse)) {
          _writeChar = c;
        }
        if (_notifyChar == null &&
            (knownSvc || knownNotify) &&
            (c.properties.notify || c.properties.indicate)) {
          _notifyChar = c;
        }
      }
    }

    // Fallback: any writable + any notifiable pair
    if (_writeChar == null || _notifyChar == null) {
      for (final svc in services) {
        for (final c in svc.characteristics) {
          if (_writeChar == null &&
              (c.properties.write || c.properties.writeWithoutResponse)) {
            _writeChar = c;
          }
          if (_notifyChar == null &&
              (c.properties.notify || c.properties.indicate)) {
            _notifyChar = c;
          }
        }
      }
    }
  }

  // ── BLE I/O ────────────────────────────────────────────────────────────────

  void _onNotify(List<int> data) {
    if (data.isEmpty) return;
    _buf.write(utf8.decode(data, allowMalformed: true));
    // One packet may carry more than one prompt (e.g. "STOPPED >" followed
    // by the next reply): handle each '>'-terminated response on its own.
    var text = _buf.toString();
    var end = text.indexOf('>');
    if (end == -1) return;
    while (end != -1) {
      _onResponse(text.substring(0, end).trim());
      text = text.substring(end + 1);
      end = text.indexOf('>');
    }
    _buf
      ..clear()
      ..write(text);
  }

  void _onResponse(String response) {
    if (_stalePrompt) {
      _log.rx('$response  [late reply, discarded]');
      _stalePrompt = false; // reply to a command we already gave up on
      _staleDone?.complete();
      _staleDone = null;
      return;
    }
    // A bare "STOPPED" is never the answer to the command now pending: it
    // is the ELM327 ending a command we already gave up on, interrupted by
    // our write (see [_resync]). The real answer follows with its own '>'.
    if (response == 'STOPPED') {
      _log.rx('STOPPED  [discarded]');
      return;
    }
    if (!(_pending?.isCompleted ?? true)) {
      _pending!.complete(response);
      _pending = null;
    } else {
      _log.rx('$response  [unsolicited]');
    }
  }

  Future<String> _sendAT(String cmd, {int timeout = 1500}) {
    final reply = _queue.then((_) => _sendNow(cmd, timeout));
    _queue = reply; // _sendNow never throws
    return reply;
  }

  Future<String> _sendNow(String cmd, int timeout) async {
    if (_writeChar == null) return '';
    if (_stalePrompt) await _resync();
    _buf.clear();
    // Keep a local reference: the reply notification can arrive (and clear
    // [_pending]) before a write-with-response future resolves.
    final pending = _pending = Completer<String>();

    final clock = Stopwatch()..start();
    _log.tx(cmd);
    try {
      await _write('$cmd\r');
      final r = await pending.future.timeout(Duration(milliseconds: timeout));
      _log.rx(r, took: clock.elapsed);
      return r;
    } on TimeoutException {
      _log.error('$cmd: no reply within $timeout ms');
      _stalePrompt = true;
      return '';
    } catch (e) {
      _log.error('$cmd: $e');
      return '';
    } finally {
      if (identical(_pending, pending)) _pending = null;
    }
  }

  Future<void> _write(String text) async {
    final bytes = utf8.encode(text);
    if (_writeChar!.properties.writeWithoutResponse) {
      await _writeChar!.write(bytes, withoutResponse: true);
    } else {
      await _writeChar!.write(bytes);
    }
  }

  /// The previous command timed out, so the ELM327 may still be busy with it.
  /// Interrupt it with a bare CR and wait for its prompt before sending the
  /// next real command: some clones swallow the character that interrupts a
  /// busy command, turning e.g. "ATSP0" into "TSP0" ("?").
  ///
  /// If the CR gets no prompt within its window the ELM327 is idle: the
  /// timed-out command ended without ever printing '>' (hanging clones do
  /// this for PIDs the ECU ignores), and on an idle ELM a bare CR just
  /// repeats that command, which hangs again. Recovery ends there — keeping
  /// [_stalePrompt] set would throw away the next command's real answer.
  /// Should the repeated command still be running, the next write interrupts
  /// it and its "STOPPED" prompt is skipped in [_onNotify].
  Future<void> _resync() async {
    final done = _staleDone = Completer<void>();
    _log.tx(r'\r  [resync after timeout]');
    try {
      await _write('\r');
      await done.future.timeout(const Duration(milliseconds: 1000));
    } catch (_) {
      _stalePrompt = false; // idle: nothing stale left to wait for
    } finally {
      if (identical(_staleDone, done)) _staleDone = null;
    }
  }

  // ── OBD PIDs ───────────────────────────────────────────────────────────────

  /// Sends mode 01 request [pid] ('010C') in whatever form this car takes
  /// it, and returns the reply in mode 01 form ('410C…'). An OBDonUDS car
  /// is asked `22 F40C`: J1979-2 keeps each PID's number and scaling and
  /// only changes the envelope around it.
  Future<String> _askPid(String pid, {required int timeout}) async {
    if (!_obdOnUds) return _sendAT(pid, timeout: timeout);
    final r = await _sendAT('22F4${pid.substring(2)}', timeout: timeout);
    return _lines(r)
        .map((l) => l.replaceFirst('62F4', '41').replaceFirst('7F22', '7F01'))
        .join('\r');
  }

  /// Live-data request; PIDs the support bitmaps rule out are not sent at
  /// all (each would cost a full NO DATA timeout, ~0.2–0.3 s on K-line).
  Future<String> _query(String pid, {int timeout = 2000}) async {
    if (!_pidSupported(int.parse(pid.substring(2), radix: 16))) return '';
    // Some clones never answer certain PIDs at all (no NO DATA, no prompt).
    // Each attempt costs the timeout plus a resync, so after two misses in
    // a row stop asking for the rest of this connection.
    if ((_pidTimeouts[pid] ?? 0) >= 2) return '';
    final r = await _askPid(pid, timeout: timeout);
    _pidTimeouts[pid] = r.isEmpty ? (_pidTimeouts[pid] ?? 0) + 1 : 0;
    return r;
  }

  /// Consecutive timeouts per live-data PID (reset on any reply).
  final _pidTimeouts = <String, int>{};

  // ── PID support bitmaps (0100 / 0120 / 0140) ──────────────────────────────

  bool _pidSupported(int pid) {
    final support = _pidSupport;
    if (support == null) return true; // not read yet → poll everything
    final base = (pid - 1) ~/ 0x20 * 0x20;
    if (!support.containsKey(base)) return true;
    final mask = support[base];
    if (mask == null) return true; // range unparseable → poll it anyway
    return (mask >> (0x1F - (pid - 1 - base))) & 1 == 1;
  }

  /// Stricter than [_pidSupported]: true only when a parsed bitmap sets the
  /// PID's bit. Used for the optional extras (wide-band O2, diesel PIDs) so
  /// an unreadable bitmap doesn't add four more requests to every poll.
  bool _pidAdvertised(int pid) {
    final base = (pid - 1) ~/ 0x20 * 0x20;
    final mask = _pidSupport?[base];
    return mask != null && (mask >> (0x1F - (pid - 1 - base))) & 1 == 1;
  }

  /// Reads the support bitmaps once per connection. 0100 comes from the
  /// protocol handshake; 0120 / 0140 are only requested when the previous
  /// bitmap's last bit (PID 0x20 / 0x40) says that range exists, as J1979
  /// requires. Bitmaps of every answering ECU are ORed together.
  Future<Map<int, int?>> _readPidSupport() async {
    final support = <int, int?>{0x00: _bitmapOf(_protocolReply, 0x00)};
    for (final base in const [0x20, 0x40]) {
      final prev = support[base - 0x20];
      if (prev == null) {
        support[base] = null; // previous range unknown → can't rule it out
      } else if (prev & 1 == 0) {
        support[base] = 0; // range not advertised → nothing there
      } else {
        final hdr = base.toRadixString(16).padLeft(2, '0').toUpperCase();
        support[base] = _bitmapOf(await _askPid('01$hdr', timeout: 2000), base);
      }
    }
    // Newer cars moved some readings to two-sensor PIDs in higher ranges
    // ([_alternatePids]). Only worth asking about when the usual PID is
    // missing, so most cars are not asked anything extra.
    bool lacks(int pid) =>
        support[0x00] != null &&
        support[0x00]! >> (0x20 - pid) & 1 == 0;
    var prev = support[0x40];
    for (final (base, wanted) in [
      (0x60, lacks(0x05) || lacks(0x0F) || lacks(0x0B)),
      (0x80, lacks(0x0B)),
    ]) {
      if (!wanted || prev == null || prev & 1 == 0) break;
      final hdr = base.toRadixString(16).toUpperCase();
      prev = support[base] = _bitmapOf(
        await _askPid('01$hdr', timeout: 2000),
        base,
      );
    }
    return support;
  }

  /// "41 BB AA BB CC DD" lines for range [base] ORed into one 32-bit mask,
  /// or null when no line could be parsed.
  int? _bitmapOf(String response, int base) {
    int? mask;
    final hdr = '41${base.toRadixString(16).padLeft(2, '0').toUpperCase()}';
    for (final b in _replyLines(response, hdr, 4)) {
      mask = (mask ?? 0) | (b[0] << 24) | (b[1] << 16) | (b[2] << 8) | b[3];
    }
    // A negative response ("7F 01 xx") is the ECU explicitly saying it has
    // nothing in this range — not an unreadable reply. Polling the range
    // anyway costs a request per PID every cycle (enough to push K-line
    // cars past the 3 s refresh).
    if (mask == null &&
        response.replaceAll(' ', '').toUpperCase().contains('7F01')) {
      return 0;
    }
    return mask;
  }

  Future<double?> _rpm() async {
    final b = _bytes(await _query('010C'), '410C');
    return b.length >= 2 ? ((b[0] * 256) + b[1]) / 4.0 : null;
  }

  Future<double?> _speed() async {
    final b = _bytes(await _query('010D'), '410D');
    return b.isNotEmpty ? b[0].toDouble() : null;
  }

  Future<double?> _coolant() async {
    if (_useAlternate(0x05, 0x67)) return _sensorPairTemp('67');
    final b = _bytes(await _query('0105'), '4105');
    return b.isNotEmpty ? (b[0] - 40).toDouble() : null;
  }

  /// [pid] is not on this car but [alternate], a newer PID for the same
  /// reading, is.
  bool _useAlternate(int pid, int alternate) =>
      !_pidSupported(pid) && _pidAdvertised(alternate);

  /// PIDs 67 (coolant) and 68 (intake air): byte A says which sensors are
  /// fitted, bit 0 being the first, whose value is byte B − 40 (°C).
  Future<double?> _sensorPairTemp(String pid) async {
    final b = _bytes(await _query('01$pid', timeout: 1000), '41$pid');
    return b.length >= 2 && b[0] & 1 == 1 ? (b[1] - 40).toDouble() : null;
  }

  Future<double?> _throttle() async {
    // PID 0147 = absolute throttle position B, same scaling as 0111.
    if (_useAlternate(0x11, 0x47)) {
      final b = _bytes(await _query('0147', timeout: 1000), '4147');
      return b.isNotEmpty ? b[0] * 100 / 255 : null;
    }
    final b = _bytes(await _query('0111', timeout: 1000), '4111');
    return b.isNotEmpty ? b[0] * 100 / 255 : null;
  }

  Future<double?> _fuel() async {
    // PID 012F is optional on many vehicles — use a short timeout to fail fast.
    final b = _bytes(await _query('012F', timeout: 1000), '412F');
    return b.isNotEmpty ? b[0] * 100 / 255 : null;
  }

  Future<double?> _load() async {
    final b = _bytes(await _query('0104', timeout: 1500), '4104');
    return b.isNotEmpty ? b[0] * 100 / 255 : null;
  }

  Future<double?> _batteryVoltage() async {
    // Older (mostly K-line) ECUs have no 0142: fall back to the adapter's own
    // reading of OBD pin 16 (ATRV), i.e. battery voltage minus wiring drop.
    if (!_pidSupported(0x42) || (_pidTimeouts['0142'] ?? 0) >= 2) {
      return _adapterVoltage();
    }
    // PID 0142 = Control module voltage. Formula: (A*256 + B) / 1000 → volts.
    final b = _bytes(await _query('0142', timeout: 1000), '4142');
    return b.length >= 2 ? (b[0] * 256 + b[1]) / 1000.0 : null;
  }

  @override
  Future<double?> readBatteryVoltage() async {
    if (!_connected) return null;
    return await _adapterVoltage() ?? await _batteryVoltage();
  }

  @override
  Future<ClearInfo> getClearInfo() async {
    if (!_connected) return const ClearInfo();
    // PIDs the support bitmaps rule out are not asked (each would cost a
    // NO DATA); the first answering ECU wins, as for any engine PID.
    Future<List<int>> read(String pid) async {
      if (!_pidSupported(int.parse(pid.substring(2), radix: 16))) {
        return const [];
      }
      return _bytes(await _askPid(pid, timeout: 1500), '41${pid.substring(2)}');
    }

    int? one(List<int> b) => b.isNotEmpty ? b[0] : null;
    int? two(List<int> b) => b.length >= 2 ? b[0] << 8 | b[1] : null;
    return ClearInfo(
      warmUps: one(await read('0130')),
      distanceKm: two(await read('0131')),
      milDistanceKm: two(await read('0121')),
      minutes: two(await read('014E')),
    );
  }

  @override
  Future<List<ModuleProbe>?> probeBmwModules() async {
    if (!_connected) return null;
    List<ModuleProbe>? out;
    await _withModules((request) async {
      final found = <ModuleProbe>[];
      for (final e in bmwDiagAddresses.entries) {
        final replies = await request(ModuleAddress.bmw(e.key), '3E00');
        if (replies == null) return; // the adapter cannot address modules
        found.add(
          ModuleProbe(
            e.key,
            e.value,
            present: replies.any(DiscoveredModule.answersProbe),
          ),
        );
      }
      // Captured raw: the layout is only known once a real car shows it.
      final table = await request(
        ModuleAddress.bmw(0x10),
        Uds.readDidRequest(0x2509),
      );
      _log.event(
        'ZGW 22 2509 (routing table): '
        '${table == null || table.isEmpty ? 'no answer' : table.join(' | ')}',
      );
      out = found;
    });
    return out;
  }

  @override
  Future<List<GmModuleProbe>?> probeGmModules({
    void Function(int done, int total)? onProgress,
    bool Function()? shouldStop,
  }) async {
    if (!_connected) return null;
    const last = 0x1F;
    List<GmModuleProbe>? out;
    await _withModules((request) async {
      final found = <GmModuleProbe>[];
      // This node's frames only (0x54n / 0x64n): the filter lets a few
      // other IDs through.
      List<String> mine(List<String> lines, int node) {
        final ids = {
          0x540 + node,
          0x640 + node,
        }.map((i) => i.toRadixString(16).toUpperCase());
        return [
          for (final l in lines)
            if (l.length > 3 && ids.contains(l.substring(0, 3))) l,
        ];
      }

      for (var node = 1; node <= last; node++) {
        if (shouldStop?.call() ?? false) break;
        final a = ModuleAddress.gm(node);
        final presence = await request(a, '3E');
        if (presence == null) return; // the adapter cannot address modules
        onProgress?.call(node, last);
        final own = mine(presence, node);
        if (!GmModuleProbe.answers(own, node)) continue;

        final address = mine(await request(a, '1AB0') ?? const [], node);
        final faults = mine(await request(a, 'A981FF') ?? const [], node);
        // Again with the ELM's ISO-TP formatting off: a fault sent as a
        // bare frame (no length byte) is only seen this way. The length
        // byte (03) is then ours to send.
        var faultsRaw = const <String>[];
        if (_isOk(await _sendNow('ATCAF0', 1500))) {
          try {
            faultsRaw = mine(await request(a, '03A981FF') ?? const [], node);
          } finally {
            await _sendNow('ATCAF1', 1500);
          }
        }
        found.add(
          GmModuleProbe(
            node: node,
            presence: own,
            address: address,
            faults: faults,
            faultsRaw: faultsRaw,
          ),
        );
      }
      out = found;
    }, capture: 'gm-probe');
    _log.event('GM probe: ${out?.length ?? 0} node(s) answered');
    return out;
  }

  @override
  Future<Map<int, MisfireCount>> getMisfireCounts() async {
    if (!_connected) return const {};
    // Which misfire monitors exist: "46 A0" + a bitmap over A1–C0.
    final mids = <int>{};
    for (final (hex, _) in _messages(await _sendAT('06A0', timeout: 2000))) {
      if (!hex.startsWith('46A0')) continue;
      final b = _hexBytes(hex.substring(4));
      if (b.length >= 4) mids.addAll(Mode06.supported(0xA0, b.sublist(0, 4)));
    }
    final records = <Mode06Record>[];
    for (
      var mid = Mode06.firstCylinderMid;
      mid <= Mode06.lastCylinderMid;
      mid++
    ) {
      if (!mids.contains(mid)) continue;
      final id = mid.toRadixString(16).toUpperCase();
      final reply = await _sendAT('06$id', timeout: 2000);
      for (final (hex, _) in _messages(reply)) {
        // Data after the 0x46: 9-byte records, each led by the OBDMID.
        if (hex.startsWith('46$id')) {
          records.addAll(Mode06.parse(_hexBytes(hex.substring(2))));
        }
      }
    }
    return Mode06.misfires(records);
  }

  /// ELM327 "ATRV" → "12.4V". Clones that don't implement it answer "?";
  /// after two such replies (or timeouts) it is not asked again this
  /// connection ([_pidTimeouts] is cleared on connect).
  Future<double?> _adapterVoltage() async {
    if ((_pidTimeouts['ATRV'] ?? 0) >= 2) return null;
    final r = await _sendAT('ATRV', timeout: 1000);
    final m = RegExp(
      r'(\d{1,2}(?:[.,]\d+)?)\s*V\b',
      caseSensitive: false,
    ).firstMatch(r);
    final v = m == null ? null : double.tryParse(m[1]!.replaceAll(',', '.'));
    final ok = v != null && v > 0 && v < 30;
    _pidTimeouts['ATRV'] = ok ? 0 : (_pidTimeouts['ATRV'] ?? 0) + 1;
    return ok ? v : null;
  }

  Future<double?> _oilTemp() async {
    // PID 015C = Engine oil temperature. Formula: A - 40 (°C). Optional on many vehicles.
    final b = _bytes(await _query('015C', timeout: 1000), '415C');
    return b.isNotEmpty ? (b[0] - 40).toDouble() : null;
  }

  Future<double?> _fuelTrimShort() async {
    // PID 0106 = Short-term fuel trim bank 1. Formula: (A/1.28) - 100 (%).
    // Negative = lean (ECU adding fuel), positive = rich (ECU removing fuel).
    final b = _bytes(await _query('0106', timeout: 1000), '4106');
    return b.isNotEmpty ? (b[0] / 1.28) - 100 : null;
  }

  Future<double?> _fuelTrimLong() async {
    final b = _bytes(await _query('0107', timeout: 1000), '4107');
    return b.isNotEmpty ? (b[0] / 1.28) - 100 : null;
  }

  Future<double?> _fuelTrimShortB2() async {
    // PID 0108 = Short-term fuel trim bank 2 (V6/V8 engines only).
    final b = _bytes(await _query('0108', timeout: 800), '4108');
    return b.isNotEmpty ? (b[0] / 1.28) - 100 : null;
  }

  Future<double?> _fuelTrimLongB2() async {
    // PID 0109 = Long-term fuel trim bank 2 (V6/V8 engines only).
    final b = _bytes(await _query('0109', timeout: 800), '4109');
    return b.isNotEmpty ? (b[0] / 1.28) - 100 : null;
  }

  Future<double?> _o2B1S1() async {
    // PID 0114 = O2 sensor bank 1 sensor 1 (upstream before catalyst).
    // Byte A = voltage: A/200 → 0–1.275 V.  Healthy sensor cycles 0.1–0.9 V.
    // Stuck near 0.45 V = dead/lazy sensor.
    final b = _bytes(await _query('0114', timeout: 800), '4114');
    return b.isNotEmpty ? b[0] / 200.0 : null;
  }

  Future<double?> _o2B1S2() async {
    // PID 0115 = O2 sensor bank 1 sensor 2 (downstream after catalyst).
    // Should be relatively stable ~0.6–0.8 V when catalyst is healthy.
    final b = _bytes(await _query('0115', timeout: 800), '4115');
    return b.isNotEmpty ? b[0] / 200.0 : null;
  }

  Future<double?> _o2B2S1() async {
    // PID 0118 = O2 sensor bank 2 sensor 1 (V6/V8 engines only).
    // Cars that describe their sensors with PID 1D rather than 13 (up to
    // four banks of two) have bank 2 sensor 1 on 0116 instead.
    final pid = _pidAdvertised(0x1D) && !_pidAdvertised(0x13) ? '16' : '18';
    final b = _bytes(await _query('01$pid', timeout: 800), '41$pid');
    return b.isNotEmpty ? b[0] / 200.0 : null;
  }

  Future<double?> _intakeAirTemp() async {
    // PID 010F = Intake air temperature. Formula: A - 40 (°C).
    if (_useAlternate(0x0F, 0x68)) return _sensorPairTemp('68');
    final b = _bytes(await _query('010F', timeout: 800), '410F');
    return b.isNotEmpty ? (b[0] - 40).toDouble() : null;
  }

  Future<double?> _map() async {
    // PID 010B = Manifold Absolute Pressure. Formula: A (kPa), range 0–255.
    // At idle on naturally-aspirated engine: ~30–45 kPa (vacuum).
    // At wide-open throttle: close to barometric (~100 kPa).
    // On turbocharged engines: can exceed 100 kPa (boost).
    if (_useAlternate(0x0B, 0x87)) {
      // PID 0187: byte A = fitted sensors, bytes B,C = sensor 1 / 32 kPa.
      final b = _bytes(await _query('0187', timeout: 800), '4187');
      return b.length >= 3 && b[0] & 1 == 1
          ? (b[1] * 256 + b[2]) / 32.0
          : null;
    }
    final b = _bytes(await _query('010B', timeout: 800), '410B');
    return b.isNotEmpty ? b[0].toDouble() : null;
  }

  Future<double?> _timingAdvance() async {
    // PID 010E = Timing advance. Formula: (A - 128) / 2 (degrees BTDC).
    // Negative = retarded (ECU pulling timing due to knock detection).
    // Healthy idle: typically +5 to +15°. Knock retard pulls it toward 0 or negative.
    final b = _bytes(await _query('010E', timeout: 800), '410E');
    return b.isNotEmpty ? (b[0] - 128) / 2.0 : null;
  }

  Future<double?> _lambdaB1S1() async {
    // Modern turbo / GDI engines use a wide-band (air-fuel ratio) upstream
    // sensor and report B1S1 on PID 0124 (ratio + voltage) or 0134 (ratio +
    // current) instead of 0114. Bytes A,B = equivalence ratio:
    // (A*256 + B) / 32768 → λ 0–2 (1.00 = stoichiometric, < 1 rich, > 1 lean).
    if (_pidAdvertised(0x14)) return null; // narrow-band sensor covers it
    final pid = _pidAdvertised(0x24)
        ? '0124'
        : _pidAdvertised(0x34)
        ? '0134'
        : null;
    if (pid == null) return null;
    final b = _bytes(await _query(pid, timeout: 800), '41${pid.substring(2)}');
    return b.length >= 2 ? (b[0] * 256 + b[1]) / 32768.0 : null;
  }

  Future<double?> _fuelRailPressure() async {
    // PID 0123 = Fuel rail gauge pressure (diesel common rail / GDI).
    // Formula: (A*256 + B) * 10 → kPa. Diesel idle ~25–35 MPa.
    // PID 0159 = the same as an absolute pressure, same scaling.
    final pid = _pidAdvertised(0x23)
        ? '23'
        : _pidAdvertised(0x59)
        ? '59'
        : null;
    if (pid == null) return null;
    final b = _bytes(await _query('01$pid', timeout: 800), '41$pid');
    return b.length >= 2 ? (b[0] * 256 + b[1]) * 10.0 : null;
  }

  Future<double?> _acceleratorPedal() async {
    // PID 0149 = Accelerator pedal position D. Formula: A*100/255 (%).
    // Diesels often have no throttle plate (no 0111), so this is their
    // driver-demand signal. Raw sensor value: rarely reads 0 % at rest.
    // PID 015A = relative pedal position, on cars without 0149.
    final pid = _pidAdvertised(0x49)
        ? '49'
        : _pidAdvertised(0x5A)
        ? '5A'
        : null;
    if (pid == null) return null;
    final b = _bytes(await _query('01$pid', timeout: 800), '41$pid');
    return b.isNotEmpty ? b[0] * 100 / 255 : null;
  }

  // ── Which readings the car has ─────────────────────────────────────────────

  /// Polls in which at least one PID answered, this connection.
  int _answeredPolls = 0;

  /// A reading still without a value after this many answered polls is
  /// reported as [OBDLiveData.unsupported] (it flips back if a value ever
  /// arrives). Covers what the bitmaps can't: a PID that is advertised but
  /// always answers NO DATA, a range whose bitmap was unreadable, or a PID
  /// the adapter gave up on after repeated timeouts.
  static const _pollsBeforeUnsupported = 3;

  static const _readingPids = <OBDReading, int>{
    OBDReading.rpm: 0x0C,
    OBDReading.speed: 0x0D,
    OBDReading.coolantTemp: 0x05,
    OBDReading.throttle: 0x11,
    OBDReading.fuelLevel: 0x2F,
    OBDReading.engineLoad: 0x04,
    OBDReading.oilTemp: 0x5C,
    OBDReading.fuelTrimShortB1: 0x06,
    OBDReading.fuelTrimLongB1: 0x07,
    OBDReading.fuelTrimShortB2: 0x08,
    OBDReading.fuelTrimLongB2: 0x09,
    OBDReading.o2B1S1: 0x14,
    OBDReading.o2B1S2: 0x15,
    OBDReading.o2B2S1: 0x18,
    OBDReading.intakeAirTemp: 0x0F,
    OBDReading.map: 0x0B,
    OBDReading.timingAdvance: 0x0E,
  };

  /// Newer PIDs that stand in for a reading's usual one when the car
  /// lacks it.
  static const _alternatePids = <OBDReading, int>{
    OBDReading.coolantTemp: 0x67,
    OBDReading.intakeAirTemp: 0x68,
    OBDReading.map: 0x87,
    OBDReading.throttle: 0x47,
  };

  /// The support bitmaps already say the car has no such PID, so [r] is
  /// never requested. Battery voltage is never ruled out here: without PID
  /// 0142 it comes from the adapter (ATRV).
  bool _ruledOut(OBDReading r) => switch (r) {
    OBDReading.batteryVoltage => false,
    OBDReading.lambdaB1S1 =>
      _pidAdvertised(0x14) || !(_pidAdvertised(0x24) || _pidAdvertised(0x34)),
    OBDReading.fuelRailPressure =>
      !_pidAdvertised(0x23) && !_pidAdvertised(0x59),
    OBDReading.acceleratorPedal =>
      !_pidAdvertised(0x49) && !_pidAdvertised(0x5A),
    OBDReading.o2B2S1 when _pidAdvertised(0x1D) && !_pidAdvertised(0x13) =>
      !_pidSupported(0x16),
    _ =>
      !_pidSupported(_readingPids[r]!) &&
          !(_alternatePids.containsKey(r) &&
              _pidAdvertised(_alternatePids[r]!)),
  };

  // ── Live data ──────────────────────────────────────────────────────────────

  @override
  void startLiveData() {
    _pollingTimer?.cancel();
    // A poll reads up to 21 PIDs (+ ATRV when 0142 is missing) — only those
    // the ECU advertises (see [_readPidSupport]; the wide-band O2 / diesel
    // extras need an explicit bit): ~1 s on CAN, ~2–3 s on K-line, but up
    // to ~20 s if every PID times out. Ticks that fire while a poll is still
    // running are skipped (see [_polling]).
    _pollingTimer = Timer.periodic(const Duration(seconds: 3), (_) => _poll());
  }

  @override
  void stopLiveData() {
    _pollingTimer?.cancel();
    _pollingTimer = null;
  }

  Future<void> _poll() async {
    if (!_connected || _initPhase || _moduleSession) return;
    // Skip this tick if a previous poll is still in progress.
    if (_polling) return;
    _polling = true;
    try {
      _pidSupport ??= await _readPidSupport();
      // Same request order every poll.
      final fresh = <OBDReading, double?>{
        OBDReading.rpm: await _rpm(),
        OBDReading.speed: await _speed(),
        OBDReading.coolantTemp: await _coolant(),
        OBDReading.throttle: await _throttle(),
        OBDReading.fuelLevel: await _fuel(),
        OBDReading.engineLoad: await _load(),
        OBDReading.batteryVoltage: await _batteryVoltage(),
        OBDReading.oilTemp: await _oilTemp(),
        OBDReading.fuelTrimShortB1: await _fuelTrimShort(),
        OBDReading.fuelTrimLongB1: await _fuelTrimLong(),
        OBDReading.fuelTrimShortB2: await _fuelTrimShortB2(),
        OBDReading.fuelTrimLongB2: await _fuelTrimLongB2(),
        OBDReading.o2B1S1: await _o2B1S1(),
        OBDReading.o2B1S2: await _o2B1S2(),
        OBDReading.o2B2S1: await _o2B2S1(),
        OBDReading.intakeAirTemp: await _intakeAirTemp(),
        OBDReading.map: await _map(),
        OBDReading.timingAdvance: await _timingAdvance(),
        OBDReading.lambdaB1S1: await _lambdaB1S1(),
        OBDReading.fuelRailPressure: await _fuelRailPressure(),
        OBDReading.acceleratorPedal: await _acceleratorPedal(),
      };
      // Fall back to the last known good value when a PID returns null
      // (unsupported sensor, transient timeout, etc.) so the UI never
      // flickers back to '--' after a value has been established.
      double? v(OBDReading r) => fresh[r] ?? _lastData.valueOf(r);
      // A poll in which nothing answered (link trouble) says nothing about
      // which PIDs the car has.
      if (fresh.values.any((x) => x != null)) _answeredPolls++;
      _lastData = OBDLiveData(
        rpm: v(OBDReading.rpm),
        speedKmh: v(OBDReading.speed),
        coolantTempC: v(OBDReading.coolantTemp),
        throttlePct: v(OBDReading.throttle),
        fuelLevelPct: v(OBDReading.fuelLevel),
        engineLoad: v(OBDReading.engineLoad),
        batteryVoltage: v(OBDReading.batteryVoltage),
        oilTempC: v(OBDReading.oilTemp),
        fuelTrimShortPct: v(OBDReading.fuelTrimShortB1),
        fuelTrimLongPct: v(OBDReading.fuelTrimLongB1),
        fuelTrimShortB2: v(OBDReading.fuelTrimShortB2),
        fuelTrimLongB2: v(OBDReading.fuelTrimLongB2),
        o2B1S1Voltage: v(OBDReading.o2B1S1),
        o2B1S2Voltage: v(OBDReading.o2B1S2),
        o2B2S1Voltage: v(OBDReading.o2B2S1),
        intakeAirTempC: v(OBDReading.intakeAirTemp),
        mapKpa: v(OBDReading.map),
        timingAdvanceDeg: v(OBDReading.timingAdvance),
        lambdaB1S1: v(OBDReading.lambdaB1S1),
        fuelRailPressureKpa: v(OBDReading.fuelRailPressure),
        acceleratorPedalPct: v(OBDReading.acceleratorPedal),
        unsupported: {
          for (final r in OBDReading.values)
            if (v(r) == null &&
                (_ruledOut(r) || _answeredPolls >= _pollsBeforeUnsupported))
              r,
        },
      );
      if (!_dataController.isClosed) _dataController.add(_lastData);
    } finally {
      _polling = false;
    }
  }

  // ── DTCs ───────────────────────────────────────────────────────────────────

  @override
  Future<List<String>> getDtcs() async {
    if (!_connected) return [];
    if (_obdOnUds || !_standardObd) return _udsDtcs();

    // Mode 03 — confirmed stored codes (MIL is ON for these).
    final r03 = await _sendAT('03', timeout: 10000);
    final confirmed = _parseDtcs(r03, header: '43');

    // Mode 07 — pending codes: detected this drive cycle but not yet confirmed.
    // Real faults (airbag, sensor failures, etc.) often appear here before they
    // become "confirmed". Prefix with '~' so the UI can label them "Pending".
    final r07 = await _sendAT('07', timeout: 5000);
    final pending = _parseDtcs(r07, header: '47').map((c) => '~$c').toList();

    // Merge: confirmed first, then pending codes not already in confirmed list.
    final confirmedSet = confirmed.toSet();
    final uniquePending = pending
        .where((p) => !confirmedSet.contains(p.substring(1)))
        .toList();
    return [...confirmed, ...uniquePending];
  }

  /// Faults of a car without modes 03 / 07, asked of each computer that
  /// answered ([_udsEcus]) with UDS 19 02. Throws when none would say, or
  /// when the ones that did are clean but another kept its faults to
  /// itself: that car is not known to be fault-free.
  Future<List<String>> _udsDtcs() async {
    final codes = <String>[];
    var read = false;
    var withheld = false;
    await _withModules((request) async {
      for (final a in _udsEcus) {
        final payloads = await request(a, Uds.readDtcsRequest);
        if (payloads == null) return;
        final lists = payloads.map(Uds.parseDtcs).nonNulls.toList();
        if (lists.isEmpty) {
          // An OBDonUDS car's ECUs are the standard pair, not ones seen to
          // answer: silence there only means the car has no second one.
          if (payloads.isNotEmpty || !_standardObd) withheld = true;
          continue;
        }
        read = true;
        lists.forEach(codes.addAll);
      }
    });
    if (!read || (withheld && codes.isEmpty)) {
      throw StateError('Not every computer gave its fault codes');
    }
    final confirmed = {
      for (final c in codes)
        if (!c.startsWith('~')) c,
    };
    return {
      ...confirmed,
      for (final c in codes)
        if (c.startsWith('~') && !confirmed.contains(c.substring(1))) c,
    }.toList();
  }

  @override
  Future<bool> clearDtcs() async {
    if (!_connected) return false;
    if (!_standardObd) return false; // no standard way to ask this car
    if (_obdOnUds) {
      // J1979-2: ClearDiagnosticInformation, group FFFF33 = emissions.
      final lines = _lines(await _sendAT('14FFFF33', timeout: 5000));
      final refused = lines.any(
        (l) => l.startsWith('7F14') && !l.startsWith('7F1478'),
      );
      return !refused && lines.any((l) => l.startsWith('54'));
    }
    final r = await _sendAT('04', timeout: 5000);
    return _clearAccepted(r);
  }

  /// Mode 04 succeeded only if an ECU answered "44" and none refused with a
  /// negative response "7F 04 NN" (typically NN = 22 conditionsNotCorrect:
  /// engine running). NO DATA / empty / timeout → false. NN = 78
  /// (responsePending) is not a refusal: the final answer follows it.
  bool _clearAccepted(String response) {
    var accepted = false;
    for (final line in _lines(response)) {
      if (RegExp(r'^7F04[0-9A-F]{2}').hasMatch(line) &&
          !line.startsWith('7F0478')) {
        return false;
      }
      if (line.startsWith('44')) accepted = true;
    }
    return accepted;
  }

  // ── VIN (mode 09 PID 02) ─────────────────────────────────────────────────

  @override
  Future<String?> getVin() async {
    if (!_connected) return null;
    if (_standardObd && !_obdOnUds) {
      final vin = _parseVin(await _sendAT('0902', timeout: 6000));
      if (vin != null) return vin;
    }
    // Mode 09 is an emissions-market requirement (US, EU): many cars sold
    // in the Gulf never implement it, and without a VIN the maker is
    // unknown, so every module scan and command quietly stays off. The
    // engine computer usually still knows its VIN as a data identifier:
    // UDS 22 F190, or KWP 1A 90 on older ones. Read-only, both of them.
    return _vinFromEngine();
  }

  Future<String?> _vinFromEngine() async {
    String? vin;
    await _withModules((request) async {
      // A Honda-style 29-bit car has its engine there, not at 7E0.
      final engines = [
        if (_udsEcus.isNotEmpty)
          ..._udsEcus
        else if (_can11 != true && _canLinkProtocol == '7')
          const ModuleAddress.normalFixed(0x10)
        else
          const ModuleAddress(0x7E0, 0x7E8),
      ];
      for (final (engine, ask, head) in [
        for (final e in engines) ...[
          (e, '22F190', '62F190'),
          (e, '1A90', '5A90'),
        ],
      ]) {
        final payloads = await request(engine, ask);
        if (payloads == null) return; // the adapter cannot address it
        for (final p in payloads) {
          final hex = p.toUpperCase();
          if (!hex.startsWith(head)) continue;
          final b = _hexBytes(hex.substring(head.length));
          final start = b.indexWhere((x) => x != 0);
          if (start < 0 || b.length - start < 17) continue;
          final candidate = String.fromCharCodes(b.sublist(start, start + 17));
          if (_isValidVin(candidate)) {
            vin = candidate;
            _log.event(
              'VIN read from the engine with $ask (mode 09 gave none)',
            );
            return;
          }
        }
      }
    });
    return vin;
  }

  /// Several ECUs may answer 0902 (e.g. GM ECM + TCM), and with headers off
  /// their replies can interleave. Each ECU's reply is reassembled on its
  /// own and the first one that decodes to a valid VIN wins:
  ///   • CAN: one ISO-TP message "014 / 0: / 1: / 2:" = 49 02 01 + 17 chars
  ///     (grouped by [_messages]);
  ///   • ISO 9141 / KWP / J1850: five messages "49 02 0N" + 4 bytes, the
  ///     first padded with 00 00 00. Each message N joins the first group
  ///     still missing N.
  /// Returns null rather than a garbled VIN.
  String? _parseVin(String response) {
    final candidates = <List<int>>[];
    final kLine = <Map<int, List<int>>>[];
    for (final (hex, multiFrame) in _messages(response)) {
      if (!hex.startsWith('4902')) continue;
      final b = _hexBytes(hex.substring(4));
      if (b.isEmpty) continue;
      if (!multiFrame && b.length == 5 && b[0] >= 1 && b[0] <= 5) {
        final n = b[0];
        var group = kLine.where((g) => !g.containsKey(n)).firstOrNull;
        if (group == null) kLine.add(group = {});
        group[n] = b.sublist(1);
        continue;
      }
      // CAN: drop the item-count byte (01) that precedes the 17 chars.
      candidates.add(b[0] == 0x01 && b.length > 17 ? b.sublist(1) : b);
    }
    for (final g in kLine) {
      candidates.add([for (var n = 1; n <= 5; n++) ...?g[n]]);
    }

    for (final c in candidates) {
      var start = 0;
      while (start < c.length && c[start] == 0) {
        start++; // leading 00 padding
      }
      if (c.length - start < 17) continue;
      final vin = String.fromCharCodes(c.sublist(start, start + 17));
      if (_isValidVin(vin)) return vin;
    }
    return null;
  }

  static final _vinAlphabet = RegExp(r'^[A-HJ-NPR-Z0-9]{17}$');
  static const _vinValues = {
    'A': 1,
    'B': 2,
    'C': 3,
    'D': 4,
    'E': 5,
    'F': 6,
    'G': 7,
    'H': 8,
    'J': 1,
    'K': 2,
    'L': 3,
    'M': 4,
    'N': 5,
    'P': 7,
    'R': 9,
    'S': 2,
    'T': 3,
    'U': 4,
    'V': 5,
    'W': 6,
    'X': 7,
    'Y': 8,
    'Z': 9,
  };
  static const _vinWeights = [
    8,
    7,
    6,
    5,
    4,
    3,
    2,
    10,
    0,
    9,
    8,
    7,
    6,
    5,
    4,
    3,
    2,
  ];

  /// 17 characters of the VIN alphabet (no I, O, Q). Where the position-9
  /// check digit is mandatory, it must also be correct:
  ///  * North America (WMI starting 1–5): 49 CFR 565.15.
  ///  * China (ISO 3780 rows L and H): GB 16735 makes position 9 a check
  ///    digit computed exactly as in 49 CFR 565.
  /// Elsewhere it is optional and not checked: Europe (ECE) leaves it free,
  /// and Korean domestic-market VINs use position 9 for a market / drive-side
  /// letter (D, P, R) rather than a check digit, so 'K' is not checked.
  static bool _isValidVin(String vin) {
    if (!_vinAlphabet.hasMatch(vin)) return false;
    // Region '0' is unassigned in ISO 3780, and a VIN of one repeated
    // character is ECU filler (e.g. all '0'), not a real VIN.
    if (vin[0] == '0' || vin.split('').toSet().length == 1) return false;
    if (!'12345LH'.contains(vin[0])) return true;
    var sum = 0;
    for (var i = 0; i < 17; i++) {
      sum += (int.tryParse(vin[i]) ?? _vinValues[vin[i]]!) * _vinWeights[i];
    }
    final r = sum % 11;
    return vin[8] == (r == 10 ? 'X' : '$r');
  }

  // ── Single modules (UDS on 11-bit CAN) ───────────────────────────────────
  //
  // OBD-II requests go out on the functional ID 7DF and the ELM327 only
  // listens to the emission ECUs (7E8–7EF). To talk to one other module:
  // ATSH sets the ID to send to (also used for ISO-TP flow control) and
  // ATCRA the one ID to listen to. Both are undone afterwards, or every
  // later OBD request would go to that module.

  // Whether the link is ISO 15765-4 CAN 11-bit / 500k (ELM protocol 6):
  // true when protocol 6 was selected directly, null after an auto search
  // until ATDPN is asked.
  bool? _can11;

  // After an auto search: the CAN protocol ATDPN reported ('6' or '7'), ''
  // for any other, null until asked.
  String? _canLinkProtocol;

  // A module session is running: live polls are skipped meanwhile.
  bool _moduleSession = false;

  @override
  Future<List<ModuleScanResult>> scanModules(VehicleProfile profile) async {
    final results = <ModuleScanResult>[];
    final fb = profile.dtcFallback;
    await _withModules((request) async {
      // The maker's own fault read on one module: the codes, a refusal, or
      // null when it is not that answer at all.
      ModuleScanResult? fallbackResult(
        VehicleModule module,
        ModuleAddress address,
        List<String> kwp,
      ) {
        if (kwp.any((p) => fb!.parse(p) != null)) {
          final codes = kwp.map(fb!.parse).nonNulls.expand((c) => c);
          return ModuleScanResult(
            module,
            ModuleScanStatus.read,
            codes.toSet().toList(),
          );
        }
        final kwpNrc = kwp
            .map((p) => Uds.negativeCode(p, fb!.service))
            .nonNulls
            .firstOrNull;
        if (kwpNrc == null) return null;
        return ModuleScanResult(
          module,
          ModuleScanStatus.refused,
          const [],
          _moduleDetail(address, kwp, kwpNrc, fb!.service),
        );
      }

      // One module at one address; null when the adapter cannot address
      // modules at all.
      Future<ModuleScanResult?> scanOne(
        VehicleModule module,
        ModuleAddress address,
      ) async {
        // A maker whose modules are all KWP: ask its way straight away.
        if (fb != null && fb.primary) {
          final kwp = await request(address, fb.read);
          if (kwp == null) return null;
          return fallbackResult(module, address, kwp) ??
              ModuleScanResult(
                module,
                ModuleScanStatus.noReply,
                const [],
                _moduleDetail(address, kwp, null, fb.service),
              );
        }

        final payloads = await request(address, Uds.readDtcsRequest);
        if (payloads == null) return null; // adapter can't address modules
        var result = _moduleDtcs(
          module,
          address,
          payloads,
          raw: profile.rawDtcs,
          failureType: profile.failureTypeDtcs,
        );

        // A refusal means the address is right and the module is simply
        // not answering 0x19. Which retry is worth making depends on why.
        // Only retry a refusal: a module that said nothing at all is
        // absent or on another address, and asking it twice just costs a
        // second timeout on every scan.
        final nrc = payloads
            .map((p) => Uds.negativeCode(p, 0x19))
            .nonNulls
            .firstOrNull;
        final noSuchService =
            nrc == Uds.nrcServiceNotSupported ||
            nrc == Uds.nrcSubFunctionNotSupported;

        // The module does not have service 0x19 at all — a session will
        // not conjure one up. Ask the way this maker's older modules do.
        if (noSuchService && fb != null) {
          final kwp = await request(address, fb.read);
          if (kwp == null) return null;
          // If it refused this way too, the second answer is the more
          // specific one. If it said nothing at all, keep the first — the
          // module is demonstrably there and refusing, and calling that
          // "no reply" would point at the wrong problem.
          result = fallbackResult(module, address, kwp) ?? result;
        } else if (result.status == ModuleScanStatus.refused) {
          final opened = await request(address, Uds.extendedSessionRequest);
          if (opened == null) return null;
          if (opened.any(Uds.openedExtendedSession)) {
            final retry = await request(address, Uds.readDtcsRequest);
            if (retry == null) return null;
            final second = _moduleDtcs(
              module,
              address,
              retry,
              raw: profile.rawDtcs,
              failureType: profile.failureTypeDtcs,
            );
            // Keep the first result when the retry refused too, so the
            // reported status stays 'refused' rather than flapping.
            if (second.wasRead) result = second;
            // The session also lapses on its own (no TesterPresent keeps
            // it alive), but don't rely on the S3 timer; a failure here
            // surfaces on the next module's request.
            await request(address, Uds.defaultSessionRequest);
          } else {
            _log.event('${module.name}: extended session refused');
          }
        }
        return result;
      }

      for (final e in profile.modules.entries) {
        // A module some generations keep elsewhere: the next address is
        // only worth its timeout when this one said nothing at all.
        ModuleScanResult? result;
        for (final address in [e.value, ...?profile.alternates[e.key]]) {
          result = await scanOne(e.key, address);
          if (result == null) return; // adapter can't address modules
          if (result.status != ModuleScanStatus.noReply) break;
        }
        results.add(result!);
      }
    }, openSession: profile.moduleSession);
    return results;
  }

  @override
  Future<List<DiscoveredModule>> discoverModules({
    void Function(int done, int total)? onProgress,
    bool Function()? shouldStop,
  }) async {
    if (!_connected) return const [];
    // 0x700–0x7FF is where diagnostics live by convention; lower IDs carry
    // live vehicle data, and a frame sent there is injected traffic, not a
    // question. Never 7DF (OBD-II functional) nor 7E8–7EF (the engine's own
    // answers), and never an ID a module was just seen answering on.
    final ids = [
      for (var id = 0x700; id <= 0x7FF; id++)
        if (id != 0x7DF && (id < 0x7E8 || id > 0x7EF)) id,
    ];
    // 29-bit normal fixed addressing; F1 is the tester itself.
    final targets = [
      for (var t = 0; t <= 0xFF; t++)
        if (t != 0xF1) t,
    ];
    final total = ids.length + targets.length;
    final found = <DiscoveredModule>[];
    var stopped = false;

    await _withModules((request) async {
      final answeredOn = <int>{};
      var done = 0;
      Future<bool> probe(ModuleAddress a) async {
        if (shouldStop?.call() ?? false) {
          stopped = true;
          return false;
        }
        if (!answeredOn.contains(a.request)) {
          final lines = await request(a, '3E00');
          if (lines == null) return false; // the adapter cannot do it
          for (final (id, payload) in _probeReplies(lines, a.is29Bit)) {
            if (!DiscoveredModule.answersProbe(payload)) continue;
            if (!answeredOn.add(id)) continue;
            found.add(
              DiscoveredModule(
                request: a.request,
                response: id,
                reply: payload,
              ),
            );
          }
        }
        onProgress?.call(++done, total);
        return true;
      }

      for (final id in ids) {
        if (!await probe(ModuleAddress.probe(id))) return;
      }
      for (final t in targets) {
        if (!await probe(ModuleAddress.probe29(t))) return;
      }
    });
    _log.event(
      'Discovery: ${found.length} module(s) answered'
      '${stopped ? ' (stopped early)' : ''}',
    );
    if (stopped || found.isEmpty) return found;

    // Second pass, each module at its own pair with the full answer window:
    // what it calls itself, its part number, and whether it counts faults
    // with UDS 19.
    final identified = <DiscoveredModule>[];
    await _withModules((request) async {
      for (final m in found) {
        final a = ModuleAddress(m.request, m.response);
        final name = await request(a, Uds.readDidRequest(0xF197));
        if (name == null) return;
        final part = await request(a, Uds.readDidRequest(0xF187)) ?? [];
        final count = await request(a, '1901FF') ?? [];
        final (faults, via) = await _discoverFaults(request, a);
        identified.add(
          m.identified(
            systemName: DiscoveredModule.text(
              name.map((p) => Uds.didData(p, 0xF197)).nonNulls.firstOrNull,
            ),
            partNumber: DiscoveredModule.text(
              part.map((p) => Uds.didData(p, 0xF187)).nonNulls.firstOrNull,
            ),
            dtcCountReply: count.firstOrNull,
            faults: faults,
            faultsVia: via,
          ),
        );
      }
    });
    // A module the second pass never reached keeps what the sweep found.
    return [...identified, ...found.skip(identified.length)];
  }

  /// The faults of a module of unknown make, tried in the three ways
  /// modules are known to give them: UDS 19 02 (in the extended session
  /// when the default one refuses), then the two KWP reads. A module that
  /// says nothing at all to the first is not asked the rest. Null = it
  /// would not say. Every request here is a read.
  Future<(List<String>?, DtcFallback?)> _discoverFaults(
    Future<List<String>?> Function(ModuleAddress, String) request,
    ModuleAddress a,
  ) async {
    final first = await _askOrExtended(request, a, Uds.readDtcsRequest);
    if (first == null || first.isEmpty) return (null, null);
    final uds = first.map(Uds.parseDtcs).nonNulls.firstOrNull;
    if (uds != null) return (uds, null);
    for (final fb in const [DtcFallback.toyotaKwp, DtcFallback.kwpByStatus]) {
      final kwp = await request(a, fb.read) ?? const <String>[];
      final codes = kwp.map(fb.parse).nonNulls.firstOrNull;
      if (codes != null) return (codes, fb);
    }
    return (null, null);
  }

  /// The frames in a headers-on probe answer: CAN ID and single-frame
  /// payload ("7A8 02 7E 00" → (0x7A8, "7E00")). Anything that is not a
  /// whole single frame is skipped.
  static Iterable<(int, String)> _probeReplies(
    List<String> lines,
    bool bits29,
  ) sync* {
    final idLength = bits29 ? 8 : 3;
    for (final raw in lines) {
      final line = raw.replaceAll(' ', '').toUpperCase();
      if (line.length < idLength + 4) continue;
      if (!RegExp(r'^[0-9A-F]+$').hasMatch(line)) continue;
      final id = int.parse(line.substring(0, idLength), radix: 16);
      final pci = int.parse(line.substring(idLength, idLength + 2), radix: 16);
      final n = pci & 0x0F;
      if (pci >> 4 != 0 || n == 0) continue;
      final data = line.substring(idLength + 2);
      if (data.length < n * 2) continue;
      yield (id, data.substring(0, n * 2));
    }
  }

  @override
  Future<ModuleReport?> inspectModule(
    VehicleProfile profile,
    VehicleModule module,
  ) async {
    final primary = profile.modules[module];
    if (primary == null || !_connected) return null;
    final fb = profile.dtcFallback;
    ModuleReport? report;

    await _withModules(
      (request) async {
        // Its faults first: whatever answers that is the module, and an
        // address that stays silent hands over to the next known one.
        List<DtcRecord>? faults;
        String? refusal;
        ModuleAddress? at;
        for (final a in [primary, ...?profile.alternates[module]]) {
          final ask = fb != null && fb.primary ? fb.read : '1902FF';
          final payloads = await request(a, ask);
          if (payloads == null) return; // the adapter cannot address modules
          if (payloads.isEmpty) continue;
          at = a;
          (faults, refusal) = await _readFaults(request, profile, a, payloads);
          break;
        }
        if (at == null) {
          report = ModuleReport(
            module: module,
            address: primary,
            faultsRefusal: _moduleDetail(primary, const [], null, 0x19),
          );
          return;
        }
        final address = at;

        final identity = <int, String>{};
        for (final did in ModuleReport.identityLabels.keys) {
          final payloads = await request(address, Uds.readDidRequest(did));
          if (payloads == null) return;
          final data = payloads.map((p) => Uds.didData(p, did)).nonNulls;
          if (data.isEmpty) continue;
          identity[did] =
              DiscoveredModule.text(data.first) ??
              data.first
                  .map((b) => b.toRadixString(16).toUpperCase().padLeft(2, '0'))
                  .join(' ');
        }

        // Every fault it is able to set: the list of the parts it watches.
        List<DtcRecord>? monitored;
        String? monitoredRefusal;
        if (fb == null || !fb.primary) {
          final payloads =
              await _askOrExtended(request, address, '190A') ??
              const <String>[];
          monitored = payloads
              .map(
                (p) => Uds.parseDtcRecords(
                  p,
                  subFunction: 0x0A,
                  raw: profile.rawDtcs,
                  failureType: profile.failureTypeDtcs,
                ),
              )
              .nonNulls
              .firstOrNull;
          if (monitored == null) {
            final nrc = payloads
                .map((p) => Uds.negativeCode(p, 0x19))
                .nonNulls
                .firstOrNull;
            monitoredRefusal = _moduleDetail(address, payloads, nrc, 0x19);
          }
        }

        // The conditions each stored fault was recorded under, raw.
        final snapshots = <String, String>{};
        for (final f in (faults ?? const <DtcRecord>[]).take(5)) {
          final dtc = f.dtcHex;
          if (dtc == null) continue;
          final payloads = await _askOrExtended(
            request,
            address,
            '1904${dtc}FF',
          );
          if (payloads == null) return;
          final hit = payloads.where((p) => p.toUpperCase().startsWith('5904'));
          if (hit.isNotEmpty) snapshots[f.code] = hit.first;
        }

        report = ModuleReport(
          module: module,
          address: address,
          identity: identity,
          faults: faults ?? const [],
          faultsRefusal: refusal,
          monitored: monitored,
          monitoredRefusal: monitoredRefusal,
          snapshots: snapshots,
        );
      },
      openSession: profile.moduleSession,
      capture: module.name,
    );
    return report;
  }

  /// Asks [address] a ReadDTCInformation [hex]; when the module refuses it
  /// for now (any NRC but "not supported" / "out of range"), asks again
  /// inside the extended session and closes that session afterwards.
  ///
  /// The deep check needs this beyond the fault list itself: a module that
  /// keeps its faults behind the extended session usually keeps the parts
  /// it watches and its snapshots there too, and asked in the default
  /// session would read as not listing them at all.
  Future<List<String>?> _askOrExtended(
    Future<List<String>?> Function(ModuleAddress, String) request,
    ModuleAddress address,
    String hex,
  ) async {
    final first = await request(address, hex);
    if (first == null) return null;
    final nrc = first
        .map((p) => Uds.negativeCode(p, 0x19))
        .nonNulls
        .firstOrNull;
    if (nrc == null ||
        nrc == Uds.nrcServiceNotSupported ||
        nrc == Uds.nrcSubFunctionNotSupported ||
        nrc == Uds.nrcRequestOutOfRange) {
      return first;
    }
    final opened = await request(address, Uds.extendedSessionRequest) ?? [];
    if (!opened.any(Uds.openedExtendedSession)) return first;
    final again = await request(address, hex);
    await request(address, Uds.defaultSessionRequest);
    return again == null || again.isEmpty ? first : again;
  }

  /// Reads [address]'s faults from its first answer [payloads]: UDS
  /// 19 02 FF with each record's status, or the maker's KWP read — with
  /// the same fallbacks a module scan uses (another service, then an
  /// extended session). Returns the records, or null and why.
  Future<(List<DtcRecord>?, String?)> _readFaults(
    Future<List<String>?> Function(ModuleAddress, String) request,
    VehicleProfile profile,
    ModuleAddress address,
    List<String> payloads,
  ) async {
    final fb = profile.dtcFallback;
    List<DtcRecord>? uds(List<String> ps) => ps
        .map(
          (p) => Uds.parseDtcRecords(
            p,
            subFunction: 0x02,
            raw: profile.rawDtcs,
            failureType: profile.failureTypeDtcs,
          ),
        )
        .nonNulls
        // Asked with mask FF, a module also lists parts whose self-test
        // simply has not run yet: those are not faults.
        .map(
          (records) => [
            for (final r in records)
              if (r.faulty) r,
          ],
        )
        .firstOrNull;
    List<DtcRecord>? kwp(List<String> ps) {
      final codes = ps.map(fb!.parse).nonNulls.firstOrNull;
      if (codes == null) return null;
      return [
        for (final c in codes)
          // KWP pending codes carry the scan's '~'; status 0x04 says so.
          c.startsWith('~') ? DtcRecord(c.substring(1), 0x04) : DtcRecord(c),
      ];
    }

    if (fb != null && fb.primary) {
      final got = kwp(payloads);
      if (got != null) return (got, null);
      final nrc = payloads
          .map((p) => Uds.negativeCode(p, fb.service))
          .nonNulls
          .firstOrNull;
      return (null, _moduleDetail(address, payloads, nrc, fb.service));
    }

    final first = uds(payloads);
    if (first != null) return (first, null);
    final nrc = payloads
        .map((p) => Uds.negativeCode(p, 0x19))
        .nonNulls
        .firstOrNull;
    if ((nrc == Uds.nrcServiceNotSupported ||
            nrc == Uds.nrcSubFunctionNotSupported) &&
        fb != null) {
      final again = await request(address, fb.read) ?? const [];
      final got = kwp(again);
      if (got != null) return (got, null);
    } else if (nrc != null) {
      final opened = await request(address, Uds.extendedSessionRequest) ?? [];
      if (opened.any(Uds.openedExtendedSession)) {
        final again = await request(address, '1902FF') ?? const [];
        await request(address, Uds.defaultSessionRequest);
        final got = uds(again);
        if (got != null) return (got, null);
      }
    }
    return (null, _moduleDetail(address, payloads, nrc, 0x19));
  }

  @override
  Future<List<int>?> readModuleData(ModuleAddress address, int did) async {
    List<int>? data;
    await _withModules((request) async {
      final payloads = await request(address, Uds.readDidRequest(did));
      for (final hex in payloads ?? const <String>[]) {
        data ??= Uds.didData(hex, did);
      }
    });
    return data;
  }

  /// Runs [body] as one uninterrupted block of the command queue, giving it
  /// a `request(address, hex)` that returns the complete UDS payloads the
  /// module answered with (none = no usable answer) — or null once the
  /// adapter turned out unable to address modules (or the link dropped).
  /// OBD addressing is restored when [body] ends.
  Future<void> _withModules(
    Future<void> Function(
      Future<List<String>?> Function(ModuleAddress address, String hex) request,
    )
    body, {

    /// A DiagnosticSessionControl request to open before each one, for
    /// makers whose modules stay silent without it.
    String? openSession,

    /// Names this session's raw capture in the log, so a deep check of one
    /// module does not replace the scan's capture or another module's.
    String? capture,
  }) async {
    if (!_connected) return;
    _moduleSession = true;
    try {
      // The poll in flight sends its remaining PIDs one by one; they must
      // not land in the middle of a module session.
      while (_polling) {
        await Future.delayed(const Duration(milliseconds: 50));
      }
      final session = _queue.then((_) async {
        if (!_connected) return;
        // Kept apart in the log: polling would push it out within a minute.
        _log.startCapture();
        try {
          await _runModules(body, openSession);
        } finally {
          _log.pinCapture(
            capture == null
                ? 'Module session (raw)'
                : 'Module session (raw): $capture',
          );
        }
      });
      _queue = session.then((_) {}, onError: (_) {});
      await session;
    } finally {
      _moduleSession = false;
    }
  }

  Future<void> _runModules(
    Future<void> Function(
      Future<List<String>?> Function(ModuleAddress address, String hex) request,
    )
    body,
    String? session,
  ) async {
    {
      {
        // Modules are reached on the same 500k CAN bus as OBD-II, with
        // 11-bit IDs (ELM protocol 6) or 29-bit ones (7). Many Hondas
        // negotiate OBD-II itself on 29-bit; skipping them would leave
        // every lamp at N/A with no hint why.
        final link = await _canLink();
        if (link == null) {
          _log.event(
            'Module session skipped: link is not ISO 15765-4 CAN 500k '
            '(protocol 6 or 7)',
          );
          return;
        }
        // The protocol the ELM is on now; switched only for a module whose
        // IDs are the other width, and put back afterwards.
        var on = link;

        // The ELM's *own* receive timer, which our 4 s request timeout has
        // no say over: with adaptive timing it gives up after ~200 ms and
        // answers NO DATA. That is plenty for a module on the diagnostic
        // bus (BMW's DSC answers at once) but not for one the central
        // gateway has to route to — an airbag module is the usual
        // casualty, and it looks exactly like a wrong address. Hold the
        // timer wide open (ATAT0 + ATSTFF ≈ 1 s) for the session only, so
        // live polling keeps its quick adaptive timing afterwards.
        // ATAL lets messages longer than 7 data bytes through.
        var timingHeld = false;
        for (final cmd in const ['ATAL', 'ATAT0', 'ATSTFF']) {
          if (_isOk(await _sendNow(cmd, 1500))) {
            timingHeld = true;
          } else {
            _log.event('$cmd rejected; a slow module may read as no reply');
          }
        }

        var redirected = false;
        var extended = false; // the ELM is in extended addressing now
        var extendedTried = false;
        // User flow control is on for a normally-addressed module.
        var customFc = false;
        // Discovery probes: the receive filter/mask the ELM holds now (null
        // = not probing), and whether headers were ever turned on for one.
        String? probeFilter;
        var probed = false;
        var usable = true;
        Future<List<String>?> request(ModuleAddress a, String hex) async {
          if (!usable || !_connected) return null;
          final ext = a.extendedHex;
          if (ext != null) extendedTried = true;
          // A 29-bit module on an 11-bit link (or the reverse): the bus is
          // the same, only the ELM's framing changes. ATSP with a fixed
          // protocol starts no search.
          final want = a.is29Bit ? '7' : '6';
          if (want != on) {
            if (!_isOk(await _sendNow('ATSP$want', 1500))) {
              _log.error('ATSP$want rejected: cannot reach ${a.requestHex}');
              return const [];
            }
            on = want;
            redirected = true; // whatever follows, the protocol goes back
          }
          final setup = [
            // 29-bit: the top byte (priority, 18) is its own command, the
            // other three are the header proper.
            if (a.is29Bit) ...[
              'ATCP${a.requestHex.substring(0, 2)}',
              'ATSH${a.requestHex.substring(2)}',
            ] else
              'ATSH${a.requestHex}',
            // A probe listens to a whole range, headers on to tell who
            // answered; a module to its one reply ID.
            if (a.isProbe) ...[
              if (probeFilter != '${a.responseHex}/${a.receiveMaskHex}') ...[
                'ATCF${a.responseHex}',
                'ATCM${a.receiveMaskHex}',
                'ATH1',
              ],
            ] else ...[
              'ATCRA${a.responseHex}',
              if (probeFilter != null && ext == null) 'ATH0',
            ],
            // Extended addressing (BMW): the target address leads every
            // frame, flow control included — the ELM327 has to be told the
            // whole flow-control frame (address, 30 = continue, no limits).
            // Headers on: the answer is then printed as raw CAN frames,
            // which [_extendedPayloads] reassembles itself.
            if (ext != null) ...[
              'ATCEA$ext',
              'ATFCSH${a.requestHex}',
              'ATFCSD${ext}300000',
              'ATFCSM1',
              'ATH1',
            ] else if (extended) ...[
              'ATH0',
              'ATCEA',
              'ATFCSM0',
            ],
          ];
          for (final cmd in setup) {
            // Clones that lack a command answer "?": give up on modules.
            final ok = _isOk(await _sendNow(cmd, 1500));
            if (cmd.startsWith('ATSH') && ok) redirected = true;
            if (!ok) {
              _log.error('$cmd rejected: adapter cannot address modules');
              usable = false;
              return null;
            }
          }
          extended = ext != null;
          if (extended) customFc = false; // the setup above set its own

          // Probes wait ~200 ms for an answer rather than the ~1 s a
          // gateway-routed module may need: hundreds of IDs are asked and
          // most say nothing. A real module is asked again afterwards with
          // the full window.
          if (a.isProbe && probeFilter == null) {
            await _sendNow('ATST32', 1500);
          } else if (!a.isProbe && probeFilter != null && timingHeld) {
            await _sendNow('ATSTFF', 1500);
          }
          if (a.isProbe) {
            probeFilter = '${a.responseHex}/${a.receiveMaskHex}';
            probed = true;
            return _lines(await _sendNow(hex, 4000));
          }
          probeFilter = null;

          // The ELM327's automatic flow control only knows the standard
          // pairing (reply on request + 8, e.g. 7E0/7E8). A module that
          // answers anywhere else — Mitsubishi's 784/785, Nissan's +0x20,
          // VW's +0x6A — would send its first frame and then wait forever
          // for a flow-control frame addressed to it: a fault list longer
          // than one frame is lost. Tell the ELM where to send it. Not
          // fatal when a clone lacks the commands: single-frame answers
          // still get through, which is better than giving up on modules.
          if (!extended) {
            final needed = a.response != a.request + 8;
            if (needed) {
              for (final cmd in [
                'ATFCSH${a.requestHex}',
                'ATFCSD300000',
                'ATFCSM1',
              ]) {
                if (!_isOk(await _sendNow(cmd, 1500))) {
                  _log.event(
                    '$cmd rejected: a long answer from ${a.requestHex} '
                    'may be cut short',
                  );
                  break;
                }
              }
              customFc = true;
            } else if (customFc) {
              await _sendNow('ATFCSM0', 1500);
              customFc = false;
            }
          }
          // Some makers' modules answer nothing until a session is open
          // (Nissan's `10 C0`). Open it for every request rather than once:
          // it is a single frame, and the session lapses on its own if the
          // scan pauses between modules.
          if (session != null && hex != session) {
            final opened = await _sendNow(session, 2000);
            if (!_lines(opened).any((l) => l.startsWith('5'))) {
              _log.event('$session not accepted by ${a.requestHex}');
            }
          }
          final reply = await _sendNow(hex, 4000);
          return ext != null
              ? _extendedPayloads(reply, a.responseHex, a.replyHex!)
              : [for (final (m, _) in _messages(reply, completeOnly: true)) m];
        }

        try {
          await body(request);
        } finally {
          if (redirected && _connected) {
            // Sent whenever an extended-address module was tried, even if
            // its setup stopped half-way.
            if (extendedTried) {
              await _sendNow('ATH0', 1500);
              await _sendNow('ATFCSM0', 1500);
              await _sendNow('ATCEA', 1500);
            } else if (customFc) {
              await _sendNow('ATFCSM0', 1500);
            }
            if (probed && !extendedTried) await _sendNow('ATH0', 1500);
            // Also drops a probe's filter and mask.
            await _sendNow('ATAR', 1500);
            if (on != link) await _sendNow('ATSP$link', 1500);
            // OBD-II's functional address, in the link's own width.
            final restore = link == '7'
                ? ['ATCP18', 'ATSHDB33F1']
                : ['ATSH7DF'];
            var restored = true;
            for (final cmd in restore) {
              restored = _isOk(await _sendNow(cmd, 1500)) && restored;
            }
            if (!restored) _log.error('Could not restore the OBD header');
          }
          // Back to the quick adaptive timing live polling wants.
          if (timingHeld && _connected) {
            await _sendNow('ATAT1', 1500);
            await _sendNow('ATST00', 1500);
          }
        }
      }
    }
  }

  /// '6' (CAN 11-bit / 500k) or '7' (29-bit / 500k) — the two links
  /// modules can be reached on — else null.
  Future<String?> _canLink() async {
    if (_can11 == true) return '6';
    if (_canLinkProtocol != null) {
      return _canLinkProtocol!.isEmpty ? null : _canLinkProtocol;
    }
    // "6", or "A6" when it was found by the auto search.
    final r = _atReply('ATDPN', await _sendNow('ATDPN', 1500)) ?? '';
    final m = RegExp(r'^A?([67])$').firstMatch(r.toUpperCase());
    _canLinkProtocol = m?.group(1) ?? '';
    return m?.group(1);
  }

  static bool _isOk(String response) =>
      _lines(response).isNotEmpty && _lines(response).last == 'OK';

  /// Reassembles a headers-on, extended-addressing reply: every line is one
  /// raw CAN frame "ID + address byte + ISO-TP PCI + data", e.g. on a BMW
  /// (address byte = the tester, F1):
  ///   629 F1 10 0B 59 02 FF 48 0A      first frame, 0x00B bytes in all
  ///   629 F1 21 12 2F D3 5B FF 04      consecutive frame 1
  ///   601 F1 03 59 02 FF               single frame, 3 bytes
  /// and on a Toyota body ECU (address byte = the module itself, 40):
  ///   758 40 02 70 11
  /// Only frames from [responseId] leading with [replyAddress] count, and
  /// only messages whose declared length was received in full are returned.
  static List<String> _extendedPayloads(
    String reply,
    String responseId,
    String replyAddress,
  ) {
    final out = <String>[];
    final head = '${responseId.toUpperCase()}${replyAddress.toUpperCase()}';
    StringBuffer? long;
    var longLength = 0;
    var next = 1;
    for (final line in _lines(reply)) {
      if (!line.startsWith(head)) continue;
      final b = _hexBytes(line.substring(head.length));
      if (b.isEmpty) continue;
      String hex(Iterable<int> bytes) => [
        for (final x in bytes)
          x.toRadixString(16).toUpperCase().padLeft(2, '0'),
      ].join();
      switch (b[0] >> 4) {
        case 0: // single frame
          final n = b[0] & 0x0F;
          if (n > 0 && b.length > n) out.add(hex(b.sublist(1, 1 + n)));
        case 1: // first frame
          if (b.length < 2) continue;
          longLength = ((b[0] & 0x0F) << 8) | b[1];
          long = StringBuffer(hex(b.skip(2)));
          next = 1;
        case 2: // consecutive frame
          if (long == null || (b[0] & 0x0F) != next) {
            long = null; // out of sequence: drop the message
            continue;
          }
          long.write(hex(b.skip(1)));
          next = (next + 1) & 0x0F;
          if (long.length >= longLength * 2) {
            out.add(long.toString().substring(0, longLength * 2));
            long = null;
          }
      }
    }
    return out;
  }

  ModuleScanResult _moduleDtcs(
    VehicleModule module,
    ModuleAddress address,
    List<String> messages, {
    bool raw = false,
    bool failureType = false,
  }) {
    for (final hex in messages) {
      final dtcs = Uds.parseDtcs(hex, raw: raw, failureType: failureType);
      if (dtcs != null) {
        return ModuleScanResult(module, ModuleScanStatus.read, dtcs);
      }
    }
    final nrc = messages
        .map((m) => Uds.negativeCode(m, 0x19))
        .nonNulls
        .firstOrNull;
    return ModuleScanResult(
      module,
      nrc != null ? ModuleScanStatus.refused : ModuleScanStatus.noReply,
      const [],
      _moduleDetail(address, messages, nrc, 0x19),
    );
  }

  /// The one line the dashboard shows when a module could not be read:
  /// where we asked and what came back. Without it a failed module is just
  /// "N/A" and nobody — user or developer — can tell a wrong address from
  /// a module that is there and refusing.
  static String _moduleDetail(
    ModuleAddress address,
    List<String> messages,
    int? nrc,
    int service,
  ) {
    final ext = address.extendedHex;
    final where = ext == null
        ? address.requestHex
        : '${address.requestHex}/$ext';
    if (nrc != null) {
      String hex2(int b) => b.toRadixString(16).toUpperCase().padLeft(2, '0');
      return '$where → 7F ${hex2(service)} ${hex2(nrc)} '
          '${Uds.nrcName(nrc)}';
    }
    if (messages.isEmpty) return '$where → no reply';
    // Answered with something we could not parse: show it verbatim.
    return '$where → ${messages.first}';
  }

  // ── Central locking (manufacturer actuator command) ────────────────

  @override
  Future<CommandResult> setCentralLocking(
    VehicleProfile profile, {
    required bool lock,
  }) async {
    final cl = profile.centralLocking;
    if (cl == null) {
      return const CommandResult(CommandStatus.unsupported);
    }
    if (!_connected) {
      return const CommandResult(CommandStatus.unreachable);
    }

    // Stays 'unreachable' unless the module actually answers something:
    // never report a lock that was not confirmed.
    var result = const CommandResult(CommandStatus.unreachable);
    // The same path every other manufacturer command takes, so locking
    // gets the wrong-length retry and the extended-session escalation
    // too — a real car refused a one-byte action with 7F 2E 13 while
    // this method had neither.
    await _withModules((request) async {
      final outcome = await _writeModule(request, cl.write(lock: lock));
      if (outcome != null) result = outcome;
    }, openSession: profile.moduleSession);
    return result;
  }

  @override
  Future<Map<CarLock, DoorLock>?> readLockStatus(VehicleProfile profile) async {
    final status = profile.lockStatus;
    if (status == null) return null;
    return LockStatus.decode(await readModuleData(status.address, status.did));
  }

  @override
  Future<CommandResult> clearModuleDtcs(
    VehicleProfile profile,
    VehicleModule module,
  ) async {
    final address = profile.modules[module];
    if (address == null) {
      return const CommandResult(CommandStatus.unsupported);
    }
    if (!_connected) {
      return const CommandResult(CommandStatus.unreachable);
    }

    // A maker whose modules are KWP clears with its own group format.
    final clear = profile.dtcFallback?.clear ?? Uds.clearDtcsRequest;
    var result = const CommandResult(CommandStatus.unreachable);
    await _withModules((request) async {
      // Wherever the scan found it: a silent address moves on to the
      // module's other known addresses, as [scanModules] does.
      for (final at in [address, ...?profile.alternates[module]]) {
        final payloads = await request(at, clear);
        if (payloads == null) return;
        if (payloads.any(Uds.clearedDtcs)) {
          result = const CommandResult(CommandStatus.done);
          return;
        }
        final nrc = payloads
            .map((p) => Uds.negativeCode(p, 0x14))
            .nonNulls
            .firstOrNull;
        result = CommandResult(
          nrc != null ? CommandStatus.refused : CommandStatus.noReply,
          _moduleDetail(at, payloads, nrc, 0x14),
        );
        if (nrc != null) return;
      }
    }, openSession: profile.moduleSession);
    return result;
  }

  @override
  Future<Map<int, List<int>>> readServiceData(VehicleProfile profile) async {
    final service = profile.serviceData;
    if (service == null || !_connected) return const {};
    final out = <int, List<int>>{};
    await _withModules((request) async {
      for (final did in service.dids) {
        final payloads = await request(
          service.address,
          Uds.readDidRequest(did),
        );
        if (payloads == null) return; // adapter can't address modules
        for (final hex in payloads) {
          final data = Uds.didData(hex, did);
          if (data != null && data.isNotEmpty) {
            out[did] = data;
            break;
          }
        }
      }
    }, openSession: profile.moduleSession);
    return out;
  }

  @override
  Future<CommandResult> runAction(
    VehicleProfile profile,
    CarAction action,
  ) async {
    final commands = profile.actions[action];
    if (commands == null || commands.isEmpty) {
      return const CommandResult(CommandStatus.unsupported);
    }
    if (!_connected) {
      return const CommandResult(CommandStatus.unreachable);
    }

    var result = const CommandResult(CommandStatus.unreachable);
    await _withModules((request) async {
      for (final command in commands) {
        final outcome = await _writeModule(request, command);
        if (outcome == null) return; // adapter can't address modules
        // Every command has to land: hazards without the horn is not what
        // was asked for.
        result = outcome;
        if (!outcome.ok) return;
      }
    }, openSession: profile.moduleSession);
    return result;
  }

  /// Sends one [ModuleCommand], retrying at the other field width when the
  /// module says the length was wrong, and escalating to an extended
  /// session when it refuses outright. Null once the adapter cannot
  /// address modules.
  Future<CommandResult?> _writeModule(
    Future<List<String>?> Function(ModuleAddress address, String hex) request,
    ModuleCommand write,
  ) async {
    Future<(List<String>, int?)?> send(List<int> data) async {
      final payloads = await request(write.address, write.request(data));
      if (payloads == null) return null;
      if (payloads.any(write.accepted)) return (payloads, null);
      return (
        payloads,
        payloads
            .map((p) => Uds.negativeCode(p, write.service))
            .nonNulls
            .firstOrNull,
      );
    }

    var sent = await send(write.data);
    if (sent == null) return null;
    var (payloads, nrc) = sent;

    // The module counted different bytes than we sent: try the other width.
    if (nrc == Uds.nrcWrongLength && write.alternate != null) {
      _log.event('ID ${write.id.toRadixString(16)}: retrying the other width');
      sent = await send(write.alternate!);
      if (sent == null) return null;
      (payloads, nrc) = sent;
    }

    // Refused for another reason: it may want an extended session.
    if (nrc != null && nrc != Uds.nrcWrongLength) {
      final opened = await request(write.address, Uds.extendedSessionRequest);
      if (opened == null) return null;
      if (opened.any(Uds.openedExtendedSession)) {
        sent = await send(write.data);
        if (sent == null) return null;
        (payloads, nrc) = sent;
        await request(write.address, Uds.defaultSessionRequest);
      }
    }

    if (nrc == null && payloads.any(write.accepted)) {
      return const CommandResult(CommandStatus.done);
    }
    return CommandResult(
      nrc != null ? CommandStatus.refused : CommandStatus.noReply,
      _moduleDetail(write.address, payloads, nrc, write.service),
    );
  }

  // ── Freeze frame (mode 02) ────────────────────────────────────────────────

  @override
  Future<Map<String, String>> getFreezeFrame() async {
    if (!_connected) return {};
    final data = <String, String>{};

    // (request, response header, label, expected data bytes, converter).
    // J1979 mode 02 requests carry a frame number after the PID ("00" = the
    // frame stored with the first confirmed DTC); strict CAN ECUs answer a
    // bare "020C" with NO DATA.
    final queries = <(String, String, String, int, String Function(List<int>))>[
      (
        '020C00',
        '420C',
        'RPM',
        2,
        (b) => '${((b[0] * 256 + b[1]) / 4).toStringAsFixed(0)} rpm',
      ),
      ('020D00', '420D', 'Speed', 1, (b) => '${b[0]} km/h'),
      ('020500', '4205', 'Coolant', 1, (b) => '${b[0] - 40}°C'),
      (
        '020400',
        '4204',
        'Engine Load',
        1,
        (b) => '${(b[0] * 100 / 255).toStringAsFixed(1)}%',
      ),
      ('020F00', '420F', 'Air Temp', 1, (b) => '${b[0] - 40}°C'),
      (
        '021100',
        '4211',
        'Throttle',
        1,
        (b) => '${(b[0] * 100 / 255).toStringAsFixed(1)}%',
      ),
      (
        '020600',
        '4206',
        'Fuel Trim',
        1,
        (b) => '${((b[0] / 1.28) - 100).toStringAsFixed(1)}%',
      ),
      ('020B00', '420B', 'MAP', 1, (b) => '${b[0]} kPa'),
    ];

    for (final q in queries) {
      final r = await _sendAT(q.$1, timeout: 1200);
      final raw = _bytes(r, q.$2);
      // Reply is "42 PID FRAME data…": always drop the echoed frame byte
      // (some ECUs pad the data, so the length alone can't tell).
      if (raw.isEmpty) continue;
      final b = raw.sublist(1);
      if (b.length >= q.$4) {
        data[q.$3] = q.$5(b);
      }
    }
    return data;
  }

  // ── Readiness monitors (PID 0101) ─────────────────────────────────────────

  @override
  Future<ReadinessResult> getReadinessMonitors() async {
    if (!_connected) {
      return const ReadinessResult(milOn: false, dtcCount: 0, monitors: []);
    }
    final r = await _sendAT('0101', timeout: 3000);
    // With headers off every ECU that answers (ECM, TCM, …) prints its own
    // "41 01 A B C D" line, in no guaranteed order.
    final ecus = _replyLines(r, '4101', 4);
    if (ecus.isEmpty) {
      return const ReadinessResult(milOn: false, dtcCount: 0, monitors: []);
    }

    // SAE J1979 PID 01 layout:
    //   A: bit 7 = MIL on, bits 6-0 = confirmed DTC count
    //   B: bits 0-2 = continuous monitor supported, bits 4-6 = incomplete,
    //      bit 3 = compression ignition (diesel)
    //   C: non-continuous monitor supported (bit per monitor)
    //   D: non-continuous monitor incomplete (same bit order as C)
    //
    // Merged across ECUs per J1979: MIL = OR, DTC count = sum, a monitor is
    // supported if any ECU supports it and incomplete if any ECU supporting
    // it reports it incomplete.
    //
    // Spark vs compression ignition comes from the engine ECU, taken to be
    // the one reporting the most supported monitors (B bits 0-2 + C; the
    // first line wins a tie): a TCM typically reports "components" only and
    // its bit 3 says nothing about the engine. Because C/D bits name
    // different monitors on spark and diesel engines, only ECUs of the same
    // ignition type are merged into C/D.
    int supportedCount(List<int> e) => _popCount(e[1] & 0x07) + _popCount(e[2]);
    var engine = ecus.first;
    for (final e in ecus) {
      if (supportedCount(e) > supportedCount(engine)) engine = e;
    }
    final diesel = (engine[1] >> 3) & 1 == 1;

    var milOn = false;
    var dtcCount = 0;
    var contSup = 0, contInc = 0, ncSup = 0, ncInc = 0;
    for (final e in ecus) {
      milOn |= (e[0] >> 7) & 1 == 1;
      dtcCount += e[0] & 0x7F;
      contSup |= e[1] & 0x07;
      contInc |= e[1] & 0x07 & (e[1] >> 4); // incomplete only if supported
      if (((e[1] >> 3) & 1 == 1) == diesel) {
        ncSup |= e[2];
        ncInc |= e[2] & e[3];
      }
    }

    final monitors = <ReadinessMonitor>[];

    void add(String name, int supByte, int supBit, int incByte, int incBit) {
      final sup = (supByte >> supBit) & 1 == 1;
      monitors.add(
        ReadinessMonitor(
          name: name,
          status: !sup
              ? MonitorStatus.notApplicable
              : (incByte >> incBit) & 1 == 1
              ? MonitorStatus.notReady
              : MonitorStatus.ready,
        ),
      );
    }

    // Continuous monitors — byte B.
    add('Misfire', contSup, 0, contInc, 0);
    add('Fuel System', contSup, 1, contInc, 1);
    add('Components', contSup, 2, contInc, 2);
    // Non-continuous monitors — bytes C / D. The bits mean different
    // monitors on spark- and compression-ignition engines; null = reserved.
    const spark = [
      'Catalyst',
      'Heated Catalyst',
      'Evap System',
      'Secondary Air',
      'A/C System',
      'O2 Sensor',
      'O2 Sensor Heater',
      'EGR / VVT',
    ];
    const compression = [
      'NMHC Catalyst',
      'NOx / SCR',
      null,
      'Boost Pressure',
      null,
      'Exhaust Gas Sensor',
      'PM Filter',
      'EGR / VVT',
    ];
    final names = diesel ? compression : spark;
    for (var bit = 0; bit < 8; bit++) {
      final name = names[bit];
      if (name != null) add(name, ncSup, bit, ncInc, bit);
    }

    return ReadinessResult(
      milOn: milOn,
      dtcCount: dtcCount,
      monitors: monitors,
      compressionIgnition: diesel,
    );
  }

  // ── Cleanup ────────────────────────────────────────────────────────────────

  @override
  Future<void> disconnect() async {
    if (_device != null) _log.event('Disconnect requested');
    await _release(OBDConnectionState.disconnected);
  }

  /// Unexpected BLE drop after init: stop polling, fail the command in
  /// flight fast instead of letting it time out, and report [lost]. BLE
  /// objects stay until the next [connect] / [disconnect] releases them.
  void _onLinkLost() {
    if (!_connected) return;
    _log.error('BLE link lost');
    _connected = false;
    stopLiveData();
    _stalePrompt = false;
    if (!(_pending?.isCompleted ?? true)) _pending!.complete('');
    _pending = null;
    _setState(OBDConnectionState.lost);
  }

  /// Tears the session down and ends in state [end].
  Future<void> _release(OBDConnectionState end) async {
    stopLiveData();
    _notifySub?.cancel();
    _notifySub = null;
    _connStateSub?.cancel();
    _connStateSub = null;
    _initPhase = false;
    _connected = false;
    _buf.clear();
    _stalePrompt = false;
    _staleDone = null;
    _pidSupport = null;
    _pidTimeouts.clear();
    _answeredPolls = 0;
    _lastData = const OBDLiveData();
    try {
      _pending?.completeError('Disconnected');
    } catch (_) {}
    _pending = null;
    try {
      await _device?.disconnect();
    } catch (e) {
      _log.error('BLE disconnect failed: $e');
    }
    _device = null;
    _writeChar = null;
    _notifyChar = null;
    _setState(end);
  }

  // ── Parsing helpers ────────────────────────────────────────────────────────

  List<int> _bytes(String response, String header) {
    final clean = response
        .replaceAll(' ', '')
        .replaceAll('\r', '')
        .replaceAll('\n', '')
        .toUpperCase();
    final idx = clean.indexOf(header.toUpperCase());
    if (idx == -1) return [];
    final hex = clean.substring(idx + header.length);
    final result = <int>[];
    for (var i = 0; i + 1 < hex.length; i += 2) {
      final n = int.tryParse(hex.substring(i, i + 2), radix: 16);
      if (n == null) break;
      result.add(n);
    }
    return result;
  }

  /// [response] split into lines, spaces removed, upper-cased, empty lines
  /// dropped.
  static List<String> _lines(String response) => [
    for (final l in response.toUpperCase().split(RegExp(r'[\r\n]+')))
      if (l.replaceAll(' ', '').isNotEmpty) l.replaceAll(' ', ''),
  ];

  /// Data bytes after [header] on every line that carries at least [n] of
  /// them — one entry per answering ECU (headers off, single-frame replies
  /// such as "41 01 …"). The header must start the line or follow non-hex
  /// text ("BUS INIT: ...OK", "SEARCHING...") so it is never matched inside
  /// another reply's data.
  static List<List<int>> _replyLines(String response, String header, int n) {
    final re = RegExp('(?:^|[^0-9A-F])$header((?:[0-9A-F]{2}){$n})');
    return [
      for (final line in _lines(response))
        if (re.firstMatch(line) case final m?) _hexBytes(m.group(1)!),
    ];
  }

  static List<int> _hexBytes(String hex) {
    final out = <int>[];
    for (var i = 0; i + 1 < hex.length; i += 2) {
      final n = int.tryParse(hex.substring(i, i + 2), radix: 16);
      if (n == null) break;
      out.add(n);
    }
    return out;
  }

  static int _popCount(int x) {
    var n = 0;
    for (var v = x; v != 0; v &= v - 1) {
      n++;
    }
    return n;
  }

  /// Splits a headers-off reply into one hex string per ECU message, in the
  /// order the messages started. Each line is a message, except CAN ISO-TP
  /// multi-frame replies, which the ELM327 prints as a byte-count line
  /// followed by "0:", "1:", … frames that belong together:
  ///   00A
  ///   0: 43 04 01 33 03 00
  ///   1: 04 20 01 71 00 00 00
  /// Other ECUs' lines can arrive between those frames — a single frame, or
  /// a second ECU's whole ISO-TP message frame by frame. So a group stays
  /// open until its declared byte count is collected; each byte-count line
  /// opens a new group, each "N:" frame joins the oldest open group whose
  /// next frame index is N (indices wrap after F), and every other hex line
  /// is a message of its own.
  ///
  /// With [completeOnly], ISO-TP messages that did not arrive in full (or
  /// whose length is unknown) are left out.
  static List<(String, bool)> _messages(
    String response, {
    bool completeOnly = false,
  }) {
    final entries = <Object>[]; // String (single line) or _IsoTpGroup
    final open = <_IsoTpGroup>[];
    final frameRe = RegExp(r'^([0-9A-F]):([0-9A-F]*)$');
    for (final line in _lines(response)) {
      final frame = frameRe.firstMatch(line);
      if (frame != null) {
        final index = int.parse(frame.group(1)!, radix: 16);
        final data = frame.group(2)!;
        // Two ECUs' frames with the same index can overtake each other.
        // Prefer the oldest group the frame fits (anything past that group's
        // declared length is only padding); a shorter group would otherwise
        // swallow and truncate another ECU's codes.
        final candidates = open.where((g) => g.frames % 16 == index);
        var group =
            candidates.where((g) => g.fits(data)).firstOrNull ??
            candidates.firstOrNull;
        if (group == null) {
          if (index != 0) continue; // orphan consecutive frame
          // First frame without a byte-count line: length unknown.
          group = _IsoTpGroup(0);
          open.add(group);
          entries.add(group);
        }
        group.add(data);
        if (group.complete) open.remove(group);
      } else if (RegExp(r'^[0-9A-F]{3}$').hasMatch(line)) {
        final group = _IsoTpGroup(int.parse(line, radix: 16));
        open.add(group);
        entries.add(group);
      } else if (RegExp(r'^(?:[0-9A-F]{2})+$').hasMatch(line)) {
        entries.add(line);
      }
    }
    return [
      for (final e in entries)
        if (e is! _IsoTpGroup)
          (e as String, false)
        else if (!completeOnly || e.complete)
          (e.hex, true),
    ];
  }

  List<String> _parseDtcs(String response, {String header = '43'}) {
    // Ignore ELM327 error responses.
    final flat = response.replaceAll(RegExp(r'\s'), '').toUpperCase();
    const errorTokens = [
      'NODATA',
      'UNABLETOCONNECT',
      'CANERROR',
      'STOPPED',
      'ERROR',
    ];
    if (errorTokens.any(flat.contains)) return [];

    final hdr = header.toUpperCase();
    final messages = _messages(response);

    final dtcs = <String>[];
    for (final (hex, multiFrame) in messages) {
      if (!hex.startsWith(hdr)) continue;
      var data = hex.substring(hdr.length);
      if (data.length < 2) continue; // e.g. "43" with nothing after it

      // CAN (ISO 15765-4) puts a DTC-count byte after the mode byte:
      //   43 02 01 33 03 00   → 2 codes
      // ISO 9141 / KWP / J1850 don't; they send fixed 6-byte payloads padded
      // with 00:
      //   43 01 33 00 00 00 00
      // A CAN payload is 1 + 2n bytes (odd), a legacy one 2n bytes (even),
      // so the length tells the two apart without knowing the protocol.
      if (multiFrame || (data.length ~/ 2).isOdd) {
        final count = int.tryParse(data.substring(0, 2), radix: 16) ?? 0;
        final end = (2 + count * 4).clamp(2, data.length);
        data = data.substring(2, end);
      }

      for (var i = 0; i + 4 <= data.length; i += 4) {
        final b1 = int.tryParse(data.substring(i, i + 2), radix: 16) ?? 0;
        final b2 = int.tryParse(data.substring(i + 2, i + 4), radix: 16) ?? 0;
        if (b1 == 0 && b2 == 0) continue;

        final prefix = ['P', 'C', 'B', 'U'][(b1 >> 6) & 3];
        // Use hex formatting: P0300 → "0300", not decimal 768 → "0768".
        final num =
            (b1 & 0x3F).toRadixString(16).padLeft(2, '0').toUpperCase() +
            b2.toRadixString(16).padLeft(2, '0').toUpperCase();
        final code = '$prefix$num';
        if (!dtcs.contains(code)) dtcs.add(code);
      }
    }
    return dtcs;
  }
}

/// One CAN ISO-TP message being reassembled by [ProductionOBDAdapter._messages].
class _IsoTpGroup {
  _IsoTpGroup(this.length);

  /// Declared byte count (0 = unknown: no byte-count line was printed).
  final int length;
  final _buf = StringBuffer();
  int frames = 0;

  void add(String hex) {
    _buf.write(hex);
    frames++;
  }

  bool get complete => length > 0 && _buf.length >= length * 2;

  static final _padding = RegExp(r'^(?:(?:00)+|(?:AA)+|(?:55)+|(?:CC)+)$');

  /// Whether [hex] can be this message's next frame: everything beyond the
  /// bytes still missing must be ISO-TP filler.
  bool fits(String hex) {
    if (length == 0) return true;
    final remaining = length * 2 - _buf.length;
    if (hex.length <= remaining) return true;
    return _padding.hasMatch(hex.substring(remaining < 0 ? 0 : remaining));
  }

  /// Collected bytes, last-frame padding dropped when the length is known.
  String get hex {
    final h = _buf.toString();
    return length > 0 && h.length > length * 2 ? h.substring(0, length * 2) : h;
  }
}

// ── Visible-for-testing factory typedef ───────────────────────────────────────

@visibleForTesting
typedef OBDAdapterFactory = OBDAdapter Function();
