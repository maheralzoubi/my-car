import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:mockito/mockito.dart';
import 'package:mycar/core/services/dtc_repository.dart';
import 'package:mycar/core/services/engine_checks.dart';
import 'package:mycar/core/services/obd_adapter.dart';
import 'package:mycar/core/services/obd_modules.dart';

/// Reusable mock for [BluetoothDevice].
/// [FakeOBDAdapter] ignores the device object, so this only needs to satisfy
/// the type system.
class MockBluetoothDevice extends Mock implements BluetoothDevice {}

/// A fully controllable in-memory [OBDAdapter] for use in tests.
///
/// Usage:
/// ```dart
/// final fake = FakeOBDAdapter();
/// OBDService.setTestAdapter(fake);
/// ```
class FakeOBDAdapter implements OBDAdapter {
  // ── Configuration knobs (set before the test) ────────────────────────────

  /// When true, [connect] throws so the service reports init failure.
  bool shouldFailConnect = false;

  /// When set, [connect] throws an [OBDConnectException] with this reason
  /// (takes precedence over [shouldFailConnect]).
  OBDFailureReason? failReason;

  /// `ATI` reply attached to a [failReason] failure.
  String? failAdapterVersion;

  /// Returned by [readAdapterInfo].
  OBDAdapterInfo adapterInfo = const OBDAdapterInfo();

  /// DTCs returned by [getDtcs].
  List<String> dtcsToReturn = [];

  /// When true, [clearDtcs] returns false.
  bool clearShouldFail = false;

  /// Returned by [getVin].
  String? vinToReturn;

  /// Returned by [scanModules].
  List<ModuleScanResult> moduleResults = [];

  /// Profile of the last [scanModules] call.
  VehicleProfile? scannedProfile;

  /// Returned by [setCentralLocking]; 'unreachable' by default so a test
  /// has to opt in to a lock that works.
  CommandResult lockResult = const CommandResult(
    CommandStatus.unreachable,
  );

  /// Every [setCentralLocking] call, as its `lock` argument.
  final List<bool> lockCommands = [];

  // ── Observation flags (check after the test) ─────────────────────────────

  bool connectCalled = false;
  bool disconnectCalled = false;
  bool startLiveDataCalled = false;
  bool stopLiveDataCalled = false;
  bool getDtcsCalled = false;
  bool clearDtcsCalled = false;

  // ── Internal state ────────────────────────────────────────────────────────

  bool _connected = false;
  final StreamController<OBDLiveData> _dataController =
      StreamController<OBDLiveData>.broadcast();
  final StreamController<OBDConnectionState> _stateController =
      StreamController<OBDConnectionState>.broadcast();
  OBDConnectionState _state = OBDConnectionState.disconnected;

  void _setState(OBDConnectionState s) {
    _state = s;
    if (!_stateController.isClosed) _stateController.add(s);
  }

  // ── OBDAdapter contract ───────────────────────────────────────────────────

  @override
  bool get isConnected => _connected;

  @override
  String? get connectedDeviceName => _connected ? 'FakeAdapter' : null;

  @override
  Stream<OBDLiveData> get liveDataStream => _dataController.stream;

  @override
  OBDConnectionState get connectionState => _state;

  @override
  Stream<OBDConnectionState> get connectionStateStream =>
      _stateController.stream;

  @override
  Future<void> connect(BluetoothDevice device) async {
    connectCalled = true;
    _setState(OBDConnectionState.connecting);
    if (failReason != null) {
      _setState(OBDConnectionState.failed);
      throw OBDConnectException(
        failReason!,
        'FakeOBDAdapter: simulated ${failReason!.name}',
        adapterVersion: failAdapterVersion,
      );
    }
    if (shouldFailConnect) {
      _setState(OBDConnectionState.failed);
      throw Exception('FakeOBDAdapter: simulated connection failure');
    }
    _connected = true;
    _setState(OBDConnectionState.connected);
  }

  @override
  Future<void> disconnect() async {
    disconnectCalled = true;
    _connected = false;
    _setState(OBDConnectionState.disconnected);
  }

  @override
  Future<OBDAdapterInfo> readAdapterInfo() async => adapterInfo;

  @override
  void startLiveData() {
    startLiveDataCalled = true;
  }

  @override
  void stopLiveData() {
    stopLiveDataCalled = true;
  }

  @override
  bool sharesStandardObd = true;

  /// When true, [getDtcs] throws: no computer gave its faults.
  bool dtcsUnreadable = false;

  @override
  Future<List<String>> getDtcs() async {
    getDtcsCalled = true;
    if (dtcsUnreadable) throw StateError('FakeOBDAdapter: faults unreadable');
    return List<String>.from(dtcsToReturn);
  }

  @override
  Future<bool> clearDtcs() async {
    clearDtcsCalled = true;
    if (clearShouldFail) return false;
    // Like a real ECU, a successful clear erases the stored codes, so the
    // next getDtcs() returns none.
    dtcsToReturn = [];
    return true;
  }

  @override
  Future<String?> getVin() async => vinToReturn;

  /// How many times [scanModules] ran — a re-read after clearing shows up
  /// here rather than having to be inferred from the results.
  int scanModulesCalls = 0;

  @override
  Future<List<ModuleScanResult>> scanModules(VehicleProfile profile) async {
    scanModulesCalls++;
    scannedProfile = profile;
    return List.of(moduleResults);
  }

  @override
  Future<List<int>?> readModuleData(ModuleAddress address, int did) async =>
      null;

  /// Returned by [readLockStatus]; null = unknown, as on a car that does
  /// not answer.
  Map<CarLock, DoorLock>? lockStatusToReturn;

  /// Returned by [runAction], and every action run recorded.
  CommandResult actionResult = const CommandResult(
    CommandStatus.unreachable,
  );
  final List<CarAction> actionsRun = [];

  @override
  Future<Map<CarLock, DoorLock>?> readLockStatus(VehicleProfile profile) async =>
      lockStatusToReturn;

  /// Returned by [readServiceData].
  Map<int, List<int>> serviceDataToReturn = const {};

  /// Returned by [probeGmModules]; how many times it ran.
  List<GmModuleProbe>? gmProbesToReturn = const [];
  int gmProbeRuns = 0;

  @override
  Future<List<GmModuleProbe>?> probeGmModules({
    void Function(int done, int total)? onProgress,
    bool Function()? shouldStop,
  }) async {
    gmProbeRuns++;
    onProgress?.call(1, 1);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    return gmProbesToReturn;
  }

  /// Returned by [inspectModule], unless [reportsByModule] has the module;
  /// every module inspected is recorded.
  ModuleReport? reportToReturn;
  Map<VehicleModule, ModuleReport> reportsByModule = const {};
  final List<VehicleModule> inspected = [];

  @override
  Future<ModuleReport?> inspectModule(
    VehicleProfile profile,
    VehicleModule module,
  ) async {
    inspected.add(module);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    return reportsByModule[module] ?? reportToReturn;
  }

  /// Returned by [discoverModules], after reporting progress in
  /// [discoveryTotal] steps (stopping early when asked to).
  List<DiscoveredModule> discoveredToReturn = const [];
  int discoveryTotal = 4;
  int discoveryRuns = 0;

  @override
  Future<List<DiscoveredModule>> discoverModules({
    void Function(int done, int total)? onProgress,
    bool Function()? shouldStop,
  }) async {
    discoveryRuns++;
    for (var i = 1; i <= discoveryTotal; i++) {
      if (shouldStop?.call() ?? false) return const [];
      await Future<void>.delayed(const Duration(milliseconds: 100));
      onProgress?.call(i, discoveryTotal);
    }
    return discoveredToReturn;
  }

  /// Returned by [clearModuleDtcs]; every module cleared is recorded.
  CommandResult clearModuleResult = const CommandResult(
    CommandStatus.unreachable,
  );
  final List<VehicleModule> clearedModules = [];

  @override
  Future<CommandResult> clearModuleDtcs(
    VehicleProfile profile,
    VehicleModule module,
  ) async {
    clearedModules.add(module);
    return clearModuleResult;
  }

  @override
  Future<Map<int, List<int>>> readServiceData(VehicleProfile profile) async =>
      serviceDataToReturn;

  @override
  Future<CommandResult> runAction(
    VehicleProfile profile,
    CarAction action,
  ) async {
    actionsRun.add(action);
    return actionResult;
  }

  @override
  Future<CommandResult> setCentralLocking(
    VehicleProfile profile, {
    required bool lock,
  }) async {
    lockCommands.add(lock);
    return lockResult;
  }

  @override
  Future<Map<String, String>> getFreezeFrame() async =>
      Map<String, String>.from(freezeFrameToReturn);

  /// Readings [readBatteryVoltage] hands out in order; the last one
  /// repeats. Empty: no voltage (null).
  List<double> voltagesToReturn = [];
  int voltageReads = 0;

  @override
  Future<double?> readBatteryVoltage() async {
    if (voltagesToReturn.isEmpty) return null;
    final i = voltageReads < voltagesToReturn.length
        ? voltageReads
        : voltagesToReturn.length - 1;
    voltageReads++;
    return voltagesToReturn[i];
  }

  /// What [getClearInfo] returns.
  ClearInfo clearInfoToReturn = const ClearInfo();

  @override
  Future<ClearInfo> getClearInfo() async => clearInfoToReturn;

  /// What [probeBmwModules] returns.
  List<ModuleProbe>? bmwProbeToReturn;

  @override
  Future<List<ModuleProbe>?> probeBmwModules() async => bmwProbeToReturn;

  /// What [getMisfireCounts] returns.
  Map<int, MisfireCount> misfiresToReturn = const {};

  @override
  Future<Map<int, MisfireCount>> getMisfireCounts() async => misfiresToReturn;

  /// What [getFreezeFrame] returns (adapter format: English keys, values
  /// with units — "Coolant": "45°C").
  Map<String, String> freezeFrameToReturn = {};

  @override
  Future<ReadinessResult> getReadinessMonitors() async => readinessToReturn;

  /// What [getReadinessMonitors] returns.
  ReadinessResult readinessToReturn =
      const ReadinessResult(milOn: false, dtcCount: 0, monitors: []);

  // ── Test helpers ──────────────────────────────────────────────────────────

  /// Push a [OBDLiveData] snapshot to listeners of [liveDataStream].
  void emitLiveData(OBDLiveData data) => _dataController.add(data);

  /// Simulates the BLE link dropping mid-session (adapter unplugged, out of
  /// range…), like [ProductionOBDAdapter] reporting [OBDConnectionState.lost].
  void simulateDrop() {
    _connected = false;
    _setState(OBDConnectionState.lost);
  }

  /// Dispose the internal stream controllers (call in tearDown).
  void dispose() {
    _dataController.close();
    _stateController.close();
  }
}

// ── FakeDtcRepository ─────────────────────────────────────────────────────────

/// A [DtcRepository] subclass that returns descriptions synchronously,
/// avoiding any rootBundle / network I/O that would hang widget tests.
class FakeDtcRepository extends DtcRepository {
  @override
  Future<String?> getDtcDescription(
    String code, {
    String languageCode = 'en',
  }) async =>
      'Description for $code';
}
