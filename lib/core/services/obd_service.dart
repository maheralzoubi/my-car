import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'engine_checks.dart';
import 'obd_adapter.dart';
import 'obd_log.dart';
import 'obd_modules.dart';

export 'obd_adapter.dart'
    show
        OBDLiveData,
        OBDReading,
        ReadinessMonitor,
        ReadinessResult,
        MonitorStatus,
        OBDConnectionState,
        OBDFailureReason,
        OBDConnectException,
        OBDAdapterInfo;
export 'obd_log.dart' show OBDLog;
export 'obd_modules.dart';

/// Singleton facade over [OBDAdapter].
///
/// Screens call [OBDService.instance] directly.
/// Tests replace the backing adapter via [OBDService.setTestAdapter].
class OBDService {
  OBDService._(this._adapter) {
    _adapter.connectionStateStream.listen(_onAdapterState);
  }

  // ── Singleton ──────────────────────────────────────────────────────────────

  static OBDService _instance =
      OBDService._(ProductionOBDAdapter(identifyOnFailure: true));

  static OBDService get instance => _instance;

  /// Replaces the singleton's adapter with a test double.
  ///
  /// Call this in [setUp] / [tearDown] when writing widget/unit tests so
  /// screens never touch real Bluetooth.
  @visibleForTesting
  static void setTestAdapter(OBDAdapter adapter) {
    _instance = OBDService._(adapter);
  }

  // ── Internal state ─────────────────────────────────────────────────────────

  final OBDAdapter _adapter;
  bool _initialized = false;

  // Whether a screen wants live polling (startPolling until stopPolling).
  // Diagnostic requests pause the adapter's timer and only resume it if this
  // is still true when they finish — so a request outliving the dashboard
  // (which calls stopPolling in dispose) can't restart polling.
  bool _pollingWanted = false;

  // Diagnostic requests currently holding polling paused. Polling resumes
  // only when the last one finishes, so overlapping requests (the dashboard
  // fetches DTCs and the VIN together) don't interleave with poll commands.
  int _pausedRequests = 0;

  final _stateController = StreamController<OBDConnectionState>.broadcast();
  OBDConnectionState _state = OBDConnectionState.disconnected;
  OBDConnectException? _lastError;
  OBDAdapterInfo? _adapterInfo;
  BluetoothDevice? _lastDevice;

  void _setState(OBDConnectionState s) {
    if (s == _state) return;
    _state = s;
    _stateController.add(s);
  }

  /// A mid-session BLE drop: stop polling and drop the now-stale snapshot
  /// so screens show "disconnected" rather than frozen values. Polling
  /// resumes on a successful [reconnect] if a screen still wants it.
  void _onAdapterState(OBDConnectionState s) {
    if (s != OBDConnectionState.lost || !_initialized) return;
    _initialized = false;
    _adapter.stopLiveData();
    _currentData = const OBDLiveData();
    _setState(OBDConnectionState.lost);
  }

  // ── Public API ─────────────────────────────────────────────────────────────

  bool get isInitialized => _initialized;

  /// Link state as the UI should show it; [connectionStateStream] emits
  /// every change (including [OBDConnectionState.lost] on a BLE drop).
  OBDConnectionState get connectionState => _state;
  Stream<OBDConnectionState> get connectionStateStream =>
      _stateController.stream;

  /// Why the last [initialize] failed (null after a success).
  OBDConnectException? get lastError => _lastError;

  /// `ATI` / `ATDP` of the connected adapter (null until connected).
  OBDAdapterInfo? get adapterInfo => _adapterInfo;

  /// Device of the last [initialize] call, for [reconnect].
  BluetoothDevice? get lastDevice => _lastDevice;

  String? get connectedDeviceName => _adapter.connectedDeviceName;

  /// Most-recent telemetry snapshot (used as StreamBuilder initialData).
  OBDLiveData _currentData = const OBDLiveData();
  OBDLiveData get currentData => _currentData;

  /// Live telemetry stream. Emits [OBDLiveData] each time the adapter polls.
  /// Also keeps [currentData] up to date.
  Stream<OBDLiveData> get liveDataStream => _adapter.liveDataStream.map((d) {
        _currentData = d;
        return d;
      });

  /// Connects to [device] and runs the ELM327 handshake.
  ///
  /// Returns `true` on success, `false` on any failure (no throw); the
  /// reason is then in [lastError].
  Future<bool> initialize(BluetoothDevice device) async {
    _initialized = false;
    _lastDevice = device;
    _lastVin = null; // possibly another car
    _dtcsUnread = false;
    _learned = null;
    _learnedKey = null;
    _lastError = null;
    _adapterInfo = null;
    _currentData = const OBDLiveData();
    _setState(OBDConnectionState.connecting);
    try {
      await _adapter.connect(device);
    } catch (e) {
      _lastError = e is OBDConnectException
          ? e
          : OBDConnectException(OBDFailureReason.unknown, '$e', cause: e);
      _setState(OBDConnectionState.failed);
      return false;
    }
    try {
      _adapterInfo = await _adapter.readAdapterInfo();
    } catch (_) {
      _adapterInfo = const OBDAdapterInfo();
    }
    _initialized = true;
    _setState(OBDConnectionState.connected);
    // Back after a drop with a screen still showing live data.
    if (_pollingWanted && _pausedRequests == 0) _adapter.startLiveData();
    return true;
  }

  /// Retries [initialize] on [lastDevice] (e.g. after a mid-session drop).
  Future<bool> reconnect() async {
    final device = _lastDevice;
    if (device == null) return false;
    return initialize(device);
  }

  /// Plain-text report for support: link state, adapter info, last error
  /// and the raw ELM327 traffic from [OBDLog.instance].
  String diagnosticReport() {
    final info = _adapterInfo;
    String? device;
    try {
      device = _lastDevice?.platformName;
    } catch (_) {} // test doubles may not implement it
    return OBDLog.instance.dump(header: [
      'Miqdam Car OBD diagnostic log — ${DateTime.now().toIso8601String()}',
      'State: ${_state.name}',
      if (device != null) 'Device: "$device"',
      if (info?.version != null) 'Adapter: ${info!.version}',
      if (info?.protocol != null) 'Protocol: ${info!.protocol}',
      if (_lastError != null) 'Last error: $_lastError',
      if (_lastError?.adapterVersion != null)
        'Adapter (at failure): ${_lastError!.adapterVersion}',
    ]);
  }

  /// Starts background telemetry polling.
  ///
  /// If a diagnostic request is in flight, polling starts once it finishes.
  void startPolling() {
    if (!_initialized) return;
    _pollingWanted = true;
    if (_pausedRequests == 0) _adapter.startLiveData();
  }

  /// Stops background telemetry polling. In-flight diagnostic requests will
  /// not restart it.
  void stopPolling() {
    _pollingWanted = false;
    _adapter.stopLiveData();
  }

  /// Runs [request] with live polling paused, returning [fallback] on error.
  /// Polling resumes afterwards only if it is still wanted.
  Future<T> _withPollingPaused<T>(
    Future<T> Function() request,
    T fallback,
  ) async {
    _pausedRequests++;
    // Stop the live-data timer so its pending _sendAT calls don't
    // overwrite the Completer that the request is about to create.
    _adapter.stopLiveData();
    try {
      // Brief pause to let any in-flight poll command fully complete.
      await Future.delayed(const Duration(milliseconds: 300));
      return await request();
    } catch (_) {
      return fallback;
    } finally {
      _pausedRequests--;
      if (_pausedRequests == 0 && _pollingWanted && _initialized) {
        _adapter.startLiveData();
      }
    }
  }

  /// Returns stored DTC codes (e.g. `["P0420", "P0171"]`).
  ///
  /// Returns `[]` when not connected or on error; after an error
  /// [dtcsUnread] is true.
  Future<List<String>> getDtcs() async {
    if (!_initialized) return [];
    final codes = await _withPollingPaused<List<String>?>(
      _adapter.getDtcs,
      null,
    );
    _dtcsUnread = codes == null;
    return codes ?? <String>[];
  }

  bool _dtcsUnread = false;

  /// The last [getDtcs] could not read the car's faults at all, so its
  /// empty list says nothing about the car: never show it as "no faults".
  bool get dtcsUnread => _initialized && _dtcsUnread;

  /// See [OBDAdapter.sharesStandardObd]. True while not connected.
  bool get sharesStandardObd => !_initialized || _adapter.sharesStandardObd;

  /// Clears stored DTCs and resets the MIL. Returns `false` on error.
  Future<bool> clearDtcs() async {
    if (!_initialized) return false;
    return _withPollingPaused(_adapter.clearDtcs, false);
  }

  /// Sensor values captured by the ECU at the moment a fault occurred.
  Future<Map<String, String>> getFreezeFrame() async {
    if (!_initialized) return {};
    return _withPollingPaused(_adapter.getFreezeFrame, <String, String>{});
  }

  /// Emission-system readiness monitors.
  Future<ReadinessResult> getReadinessMonitors() async {
    const empty = ReadinessResult(milOn: false, dtcCount: 0, monitors: []);
    if (!_initialized) return empty;
    return _withPollingPaused(_adapter.getReadinessMonitors, empty);
  }

  /// Vehicle Identification Number (mode 09 PID 02).
  Future<String?> getVin() async {
    if (!_initialized) return null;
    final vin = await _withPollingPaused<String?>(_adapter.getVin, null);
    if (vin != null) {
      _lastVin = vin;
      await _loadLearned(vin);
    }
    return vin;
  }

  String? _lastVin;

  /// One battery-voltage reading (see [OBDAdapter.readBatteryVoltage]).
  Future<double?> readBatteryVoltage() async {
    if (!_initialized) return null;
    return _withPollingPaused<double?>(_adapter.readBatteryVoltage, null);
  }

  /// How long ago the codes were cleared (see [ClearInfo]).
  Future<ClearInfo> getClearInfo() async {
    if (!_initialized) return const ClearInfo();
    return _withPollingPaused(_adapter.getClearInfo, const ClearInfo());
  }

  /// Which BMW modules this car has ([OBDAdapter.probeBmwModules]); null
  /// when the adapter cannot address single modules.
  Future<List<ModuleProbe>?> probeBmwModules() async {
    if (!_initialized) return null;
    final found = await _withPollingPaused<List<ModuleProbe>?>(
      _adapter.probeBmwModules,
      null,
    );
    OBDLog.instance.pin('BMW modules', [
      if (found == null) 'the adapter cannot address single modules',
      for (final m in found ?? const <ModuleProbe>[])
        '${m.addressHex} ${m.name}: ${m.present ? 'answers' : 'no answer'}',
    ]);
    return found;
  }

  /// What GM's diagnostic nodes answer ([OBDAdapter.probeGmModules]),
  /// pinned raw in the log; null when the adapter cannot address modules.
  Future<List<GmModuleProbe>?> probeGmModules({
    void Function(int done, int total)? onProgress,
    bool Function()? shouldStop,
  }) async {
    if (!_initialized) return null;
    final found = await _withPollingPaused<List<GmModuleProbe>?>(
      () => _adapter.probeGmModules(
        onProgress: onProgress,
        shouldStop: shouldStop,
      ),
      null,
    );
    OBDLog.instance.pin('GM modules', [
      if (found == null) 'the adapter cannot address single modules',
      if (found != null && found.isEmpty) 'no node answered 3E at 0x241–0x25F',
      for (final m in found ?? const <GmModuleProbe>[]) m.summary,
    ]);
    return found;
  }

  /// Per-cylinder misfire counters (service 06); empty when unsupported.
  Future<Map<int, MisfireCount>> getMisfireCounts() async {
    if (!_initialized) return const {};
    return _withPollingPaused(
      _adapter.getMisfireCounts,
      const <int, MisfireCount>{},
    );
  }

  /// [count] battery readings, one every [interval], with live polling
  /// held off throughout — for catching the dip while the engine cranks,
  /// or averaging a steady value. Stops early if the link drops (a weak
  /// battery can brown out the adapter while cranking).
  Future<List<double>> sampleBatteryVoltage({
    required int count,
    Duration interval = const Duration(milliseconds: 100),
  }) async {
    if (!_initialized) return const [];
    return _withPollingPaused<List<double>>(() async {
      final out = <double>[];
      for (var i = 0; i < count && _initialized; i++) {
        final v = await _adapter.readBatteryVoltage();
        if (v != null) out.add(v);
        await Future<void>.delayed(interval);
      }
      return out;
    }, const <double>[]);
  }

  /// The VIN [getVin] last read on this connection, without asking the car
  /// again; null before that or when the car gives none.
  String? get lastVin => _lastVin;

  // ── Which maker ─────────────────────────────────────────────────────────

  static const _chosenKey = 'obd_chosen_profile';

  VehicleProfile? _chosenProfile;
  bool _chosenLoaded = false;

  /// The maker the driver picked, for a car whose VIN cannot be read —
  /// many Gulf-market cars never implement mode 09. Null when none.
  VehicleProfile? get chosenProfile => _chosenProfile;

  /// The maker profile for this car: from its [vin] when it decodes to
  /// one, else what a discovery sweep found on this model, else the one
  /// the driver chose. A VIN always wins.
  VehicleProfile? profileFor(String? vin) =>
      VehicleProfile.forVin(vin) ??
      (_learnedKey == _modelKey(vin) ? _learned : null) ??
      _chosenProfile;

  // What [discoverModules] found on a car whose maker has no profile,
  // kept per model so the sweep is needed once.
  VehicleProfile? _learned;
  String? _learnedKey;

  /// Maker and model part of the VIN (its first 8 characters): cars that
  /// share it share their module addresses, and it names no single car.
  static String? _modelKey(String? vin) => vin == null || vin.length != 17
      ? null
      : 'obd_learned_${vin.substring(0, 8)}';

  Future<void> _loadLearned(String vin) async {
    final key = _modelKey(vin);
    if (key == null || key == _learnedKey) return;
    if (VehicleProfile.forVin(vin) != null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = VehicleProfile.decodeLearned(prefs.getString(key));
      if (saved == null) return;
      _learned = saved;
      _learnedKey = key;
    } catch (_) {} // no storage: the car can be swept again
  }

  Future<void> _learnFrom(List<DiscoveredModule> found) async {
    final profile = VehicleProfile.learned(found);
    if (profile == null || VehicleProfile.forVin(_lastVin) != null) return;
    _learned = profile;
    _learnedKey = _modelKey(_lastVin);
    final key = _learnedKey;
    if (key == null) return; // no VIN: for this connection only
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, profile.encodeLearned());
    } catch (_) {}
  }

  /// Reads the driver's earlier choice once; safe to call repeatedly.
  Future<void> loadChosenProfile() async {
    if (_chosenLoaded) return;
    _chosenLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _chosenProfile ??= VehicleProfile.byId(prefs.getString(_chosenKey));
    } catch (_) {} // no storage: the choice lasts this session only
  }

  /// Remembers [profile] as this car's maker (null forgets it).
  Future<void> chooseProfile(VehicleProfile? profile) async {
    _chosenProfile = profile;
    _chosenLoaded = true;
    OBDLog.instance.pin('Maker', [
      profile == null
          ? 'choice cleared'
          : 'chosen by the driver: ${profile.id} (no readable VIN)',
    ]);
    try {
      final prefs = await SharedPreferences.getInstance();
      profile == null
          ? await prefs.remove(_chosenKey)
          : await prefs.setString(_chosenKey, profile.id);
    } catch (_) {}
  }

  /// Fault codes of the modules a standard scan never reaches (ABS, airbag,
  /// steering…), read one module at a time with the addresses of the maker
  /// decoded from [vin]. Empty when the maker has no [VehicleProfile], or
  /// the link / adapter can't address single modules; a module missing from
  /// the result is simply unknown.
  Future<List<ModuleScanResult>> scanModules(String? vin) async {
    const title = 'Module scan';
    final profile = profileFor(vin);
    if (!_initialized) return const [];
    // Only the maker part of the VIN goes into the shareable log.
    final wmi = vin == null || vin.length < 3 ? null : vin.substring(0, 3);
    if (profile == null) {
      OBDLog.instance.pin(title, [
        wmi == null
            ? 'skipped: the car gave no VIN (09 02, 22 F190, 1A 90) and no '
                  'maker was chosen'
            : 'skipped: no module addresses for maker "$wmi"',
      ]);
      return const [];
    }
    final results = await _withPollingPaused(
      () => _adapter.scanModules(profile),
      const <ModuleScanResult>[],
    );
    OBDLog.instance.pin(title, [
      profile.id == 'learned'
          ? 'maker "${wmi ?? '?'}" → addresses found by a sweep of this model'
          : wmi == null || VehicleProfile.forVin(vin) == null
          ? 'profile ${profile.id}, chosen by the driver'
          : 'maker "$wmi" → profile ${profile.id}',
      if (results.isEmpty) 'no module could be addressed',
      for (final r in results)
        '${r.module.name}: ${r.status.name}'
            '${r.wasRead ? ' (${r.dtcs.length} codes)' : ''}',
    ]);
    return results;
  }

  /// Everything one module says about itself ([OBDAdapter.inspectModule]),
  /// for the car with this [vin] (or the maker the driver chose). Pins a
  /// summary in the log. Null when the maker has no address for [module].
  Future<ModuleReport?> inspectModule(
    String? vin,
    VehicleModule module,
  ) async {
    // One entry per module: the airbag's check on BMW also reads the
    // crash sensor, and that must not overwrite the airbag's entry.
    final title = 'Module deep check: ${module.name}';
    if (!_initialized) return null;
    final profile = profileFor(vin);
    if (profile == null || !profile.modules.containsKey(module)) {
      OBDLog.instance.pin(title, [
        'skipped: no ${module.name} address for this maker',
      ]);
      return null;
    }
    final report = await _withPollingPaused<ModuleReport?>(
      () => _adapter.inspectModule(profile, module),
      null,
    );
    OBDLog.instance.pin(title, [
      'profile ${profile.id}, ${module.name}',
      if (report == null)
        'the adapter could not address modules'
      else
        ...report.toText().split('\n'),
    ]);
    return report;
  }

  /// Sweeps the car for diagnostic modules ([OBDAdapter.discoverModules])
  /// and pins what answered in the shareable log — for a maker with no
  /// published addresses, the car is the only source. Started only by the
  /// user; [shouldStop] ends it between two probes.
  Future<List<DiscoveredModule>> discoverModules({
    void Function(int done, int total)? onProgress,
    bool Function()? shouldStop,
  }) async {
    const title = 'Module discovery';
    if (!_initialized) return const [];
    final found = await _withPollingPaused(
      () => _adapter.discoverModules(
        onProgress: onProgress,
        shouldStop: shouldStop,
      ),
      const <DiscoveredModule>[],
    );
    OBDLog.instance.pin(title, [
      if (found.isEmpty) 'no module answered 3E 00 at 0x700–0x7FF or 18DAxxF1',
      for (final m in found) m.summary,
    ]);
    await _learnFrom(found);
    return found;
  }

  /// Locks or unlocks the doors of the car with this [vin], when its maker
  /// has a known diagnostic locking command.
  ///
  /// This moves a real actuator on a real car, so the result is reported as
  /// the module gave it: only [CommandResult.ok] means the car acted.
  Future<CommandResult> setCentralLocking(
    String? vin, {
    required bool lock,
  }) async {
    const title = 'Central locking';
    if (!_initialized) {
      return const CommandResult(CommandStatus.unreachable);
    }
    final profile = profileFor(vin);
    if (profile?.centralLocking == null) {
      OBDLog.instance.pin(title, [
        profile == null
            ? 'skipped: no profile for this car'
            : 'skipped: no locking command known for ${profile.id}',
      ]);
      return const CommandResult(CommandStatus.unsupported);
    }
    final result = await _withPollingPaused(
      () => _adapter.setCentralLocking(profile!, lock: lock),
      const CommandResult(CommandStatus.unreachable),
    );
    OBDLog.instance.pin(title, [
      '${lock ? 'lock' : 'unlock'} → ${result.status.name}',
      ?result.detail,
    ]);
    return result;
  }

  /// State of every door lock of the car with this [vin]; null when it
  /// cannot be read, which the caller must show as unknown rather than
  /// assume either way.
  Future<Map<CarLock, DoorLock>?> readLockStatus(String? vin) async {
    if (!_initialized) return null;
    final profile = profileFor(vin);
    if (profile?.lockStatus == null) return null;
    return _withPollingPaused<Map<CarLock, DoorLock>?>(
      () => _adapter.readLockStatus(profile!),
      null,
    );
  }

  /// Clears every stored fault in one module of the car with this [vin].
  ///
  /// Unlike [clearDtcs], which only reaches the engine, this clears the
  /// module the user is actually looking at — the airbag, ABS or body.
  Future<CommandResult> clearModuleDtcs(
    String? vin,
    VehicleModule module,
  ) async {
    if (!_initialized) {
      return const CommandResult(CommandStatus.unreachable);
    }
    final profile = profileFor(vin);
    if (profile == null || !profile.modules.containsKey(module)) {
      return const CommandResult(CommandStatus.unsupported);
    }
    final result = await _withPollingPaused(
      () => _adapter.clearModuleDtcs(profile, module),
      const CommandResult(CommandStatus.unreachable),
    );
    OBDLog.instance.pin('Clear: ${module.name}', [
      result.status.name,
      ?result.detail,
    ]);
    return result;
  }

  /// Reads the car's service data as raw bytes, and pins it to the
  /// diagnostic log. Empty when this maker has no known service read or
  /// nothing answered.
  Future<Map<int, List<int>>> readServiceData(String? vin) async {
    const title = 'Service data (raw)';
    if (!_initialized) return const {};
    final profile = profileFor(vin);
    if (profile?.serviceData == null) return const {};
    final data = await _withPollingPaused<Map<int, List<int>>>(
      () => _adapter.readServiceData(profile!),
      const {},
    );
    OBDLog.instance.pin(title, [
      if (data.isEmpty) 'nothing answered',
      for (final e in data.entries) '${_hex4(e.key)}: ${_hexBytes(e.value)}',
    ]);
    return data;
  }

  static String _hex4(int v) =>
      v.toRadixString(16).toUpperCase().padLeft(4, '0');

  /// Bytes as spaced hex, the form they can be read back or pasted in.
  static String hexBytes(List<int> bytes) => _hexBytes(bytes);

  static String _hexBytes(List<int> bytes) => [
    for (final b in bytes) b.toRadixString(16).toUpperCase().padLeft(2, '0'),
  ].join(' ');

  /// Which [CarAction]s this car's maker can actually be asked to do.
  /// Empty without a link or a profile, so the UI offers nothing it
  /// cannot deliver.
  Set<CarAction> availableActions(String? vin) {
    if (!_initialized) return const {};
    return profileFor(vin)?.actions.keys.toSet() ?? const {};
  }

  /// Runs one manufacturer action — hazards and horn, the windows, the
  /// wipers, a heater — on the car with this [vin].
  Future<CommandResult> runAction(String? vin, CarAction action) async {
    if (!_initialized) {
      return const CommandResult(CommandStatus.unreachable);
    }
    final profile = profileFor(vin);
    if (profile == null || !profile.actions.containsKey(action)) {
      return const CommandResult(CommandStatus.unsupported);
    }
    final result = await _withPollingPaused(
      () => _adapter.runAction(profile, action),
      const CommandResult(CommandStatus.unreachable),
    );
    OBDLog.instance.pin('Action: ${action.name}', [
      result.status.name,
      ?result.detail,
    ]);
    return result;
  }

  /// One manufacturer data identifier (UDS service 0x22) of one module; null
  /// when it didn't answer.
  Future<List<int>?> readModuleData(ModuleAddress address, int did) async {
    if (!_initialized) return null;
    return _withPollingPaused<List<int>?>(
      () => _adapter.readModuleData(address, did),
      null,
    );
  }

  /// Disconnects from the adapter and resets state. Like a mid-session drop,
  /// the last snapshot is dropped so screens show "no data" (`--`) rather
  /// than frozen readings, and [connectionStateStream] reports the change.
  Future<void> disconnect() async {
    _pollingWanted = false;
    _adapter.stopLiveData();
    await _adapter.disconnect();
    _initialized = false;
    _adapterInfo = null;
    _currentData = const OBDLiveData();
    _setState(OBDConnectionState.disconnected);
  }
}
