import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_routes.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/bmw_cbs.dart';
import '../../../../../core/services/obd_service.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';

// ── ELM327 / OBD device detection ────────────────────────────────────────────

/// Returns true if [name] matches a known OBD / ELM327 adapter pattern.
bool _isOBDDevice(String name) {
  final n = name.toLowerCase();
  const patterns = [
    'obd',
    'elm',
    'vlink',
    'v-link',
    'obdlink',
    'kiwi',
    'vgate',
    'icar',
    'carista',
    'veepeak',
    'bluedriver',
    'xtool',
    'launch',
    'autel',
    'odb',
    'scanmate',
  ];
  return patterns.any(n.contains);
}

// ── State machine ─────────────────────────────────────────────────────────────

enum _BtState {
  checkingPermission,
  permissionDenied,
  btOff,
  locationServicesOff, // Android < 12: GPS toggle must be ON for BLE to work
  scanning,
  connecting,
  initFailed,
  connected,
  connectionLost, // BLE link dropped mid-session
}

/// Localization key (title; subtitle = key + '_sub') per connect failure.
const _failureKeys = {
  OBDFailureReason.bleConnectFailed: 'obd_err_ble_failed',
  OBDFailureReason.bleTimeout: 'obd_err_ble_timeout',
  OBDFailureReason.noElmCharacteristic: 'obd_err_not_ble_elm',
  OBDFailureReason.adapterNotResponding: 'obd_err_adapter_silent',
  OBDFailureReason.ecuNotResponding: 'obd_err_ecu_silent',
  OBDFailureReason.noStandardObdData: 'obd_err_no_std_obd',
};

// ── Screen ────────────────────────────────────────────────────────────────────

class ConnectionScreen extends StatefulWidget {
  const ConnectionScreen({super.key});

  @override
  State<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends State<ConnectionScreen> {
  _BtState _btState = _BtState.checkingPermission;
  List<ScanResult> _scanResults = [];
  BluetoothDevice? _connectingDevice;
  BluetoothDevice? _connectedDevice;

  StreamSubscription<List<ScanResult>>? _scanSub;
  StreamSubscription<BluetoothAdapterState>? _adapterSub;
  StreamSubscription<OBDConnectionState>? _obdStateSub;

  @override
  void initState() {
    super.initState();
    _obdStateSub = OBDService.instance.connectionStateStream.listen(
      _onObdState,
    );
    _initialize();
  }

  /// Follows the OBD link while this screen is up: a failed connect (also
  /// one started elsewhere) and a mid-session BLE drop.
  void _onObdState(OBDConnectionState state) {
    if (!mounted) return;
    if (state == OBDConnectionState.lost) {
      setState(() {
        _btState = _BtState.connectionLost;
        _connectingDevice = null;
      });
    } else if (state == OBDConnectionState.failed) {
      setState(() {
        _btState = _BtState.initFailed;
        _connectingDevice = null;
      });
    }
  }

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  Future<void> _initialize() async {
    try {
      // Request permissions FIRST — the adapterState stream fires immediately
      // with the current BT state, so the listener must not call _startScan()
      // before permissions exist or it will get a SecurityException on Android 12+.
      final granted = await _requestPermissions();
      if (!mounted) return;

      if (!granted) {
        setState(() => _btState = _BtState.permissionDenied);
        return;
      }

      // Opened after a mid-session drop: offer RECONNECT, not a rescan.
      final obd = OBDService.instance;
      if (obd.connectionState == OBDConnectionState.lost &&
          obd.lastDevice != null) {
        setState(() => _btState = _BtState.connectionLost);
      } else if (obd.isInitialized && obd.lastDevice != null) {
        // Opened from the connected dashboard to disconnect / switch: show the
        // live adapter as connected instead of rescanning (tapping it in a
        // fresh scan list would reconnect rather than disconnect).
        setState(() {
          _connectedDevice = obd.lastDevice;
          _btState = _BtState.connected;
        });
      }

      // Set up adapter-state watcher only after permissions are confirmed.
      _adapterSub?.cancel();
      _adapterSub = FlutterBluePlus.adapterState.listen((state) {
        if (!mounted) return;
        if (state == BluetoothAdapterState.on) {
          if (_btState != _BtState.scanning &&
              _btState != _BtState.connecting &&
              _btState != _BtState.connected &&
              _btState != _BtState.connectionLost) {
            _startScan();
          }
        } else if (state == BluetoothAdapterState.off) {
          setState(() {
            _btState = _BtState.btOff;
            _scanResults.clear();
          });
        }
      }, onError: (_) {});
      // The listener fires immediately when BT is ON, which calls _startScan().
      // If BT is OFF the listener sets btOff; user must enable BT then retry.
    } on UnsupportedError {
      if (mounted) setState(() => _btState = _BtState.btOff);
    } catch (_) {
      if (mounted) setState(() => _btState = _BtState.btOff);
    }
  }

  Future<bool> _requestPermissions() async {
    if (Platform.isAndroid) {
      // Location is required for BLE scanning on ALL Android versions:
      // - Android < 12: OS enforces it directly.
      // - Android 12+: required unless neverForLocation is set in the manifest,
      //   but neverForLocation causes silent empty scans on strict OEMs (Samsung,
      //   Pixel), so we removed it and always require location for compatibility.
      final statuses = await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.location,
      ].request();
      return statuses.values.every((s) => s.isGranted || s.isLimited);
    }
    return true;
  }

  Future<void> _startScan() async {
    if (!mounted) return;
    try {
      // Location Services (GPS toggle) must be ON for BLE scans to return
      // results on Android — even if the permission is granted.
      if (Platform.isAndroid) {
        final svc = await Permission.location.serviceStatus;
        if (svc == ServiceStatus.disabled) {
          if (mounted) setState(() => _btState = _BtState.locationServicesOff);
          return;
        }
      }

      await FlutterBluePlus.stopScan();
      _scanSub?.cancel();

      setState(() {
        _btState = _BtState.scanning;
        _scanResults.clear();
        _connectingDevice = null;
      });

      _scanSub = FlutterBluePlus.onScanResults.listen((results) {
        if (!mounted) return;
        setState(() => _scanResults = results);
      }, onError: (_) {});

      await FlutterBluePlus.startScan(
        timeout: const Duration(seconds: 15),
        androidUsesFineLocation: true,
      );
    } on UnsupportedError {
      if (mounted) setState(() => _btState = _BtState.btOff);
    } catch (_) {
      if (mounted) setState(() => _btState = _BtState.btOff);
    }
  }

  /// Passes the unconnected [device] straight to the obd2 adapter.
  /// [BluetoothAdapterOBD2.connect] handles BLE connect + ELM327 init.
  Future<void> _connectToDevice(BluetoothDevice device) async {
    try {
      await FlutterBluePlus.stopScan();
    } catch (_) {} // not scanning / BT unavailable: connect anyway
    if (!mounted) return;
    setState(() {
      _btState = _BtState.connecting;
      _connectingDevice = device;
    });

    final ok = await OBDService.instance.initialize(device);
    if (!mounted) return;

    if (ok) {
      setState(() {
        _btState = _BtState.connected;
        _connectedDevice = device;
      });
    } else {
      setState(() {
        _btState = _BtState.initFailed;
        _connectingDevice = null;
      });
    }
  }

  /// RETRY after a failed connect: the same adapter again (e.g. once the
  /// ignition is on), unless it can never work — then rescan.
  void _retry() {
    final obd = OBDService.instance;
    final device = obd.lastDevice;
    if (device != null &&
        obd.lastError?.reason != OBDFailureReason.noElmCharacteristic) {
      _connectToDevice(device);
    } else {
      _startScan();
    }
  }

  void _reconnect() {
    final device = OBDService.instance.lastDevice;
    device != null ? _connectToDevice(device) : _startScan();
  }

  /// A service-data read is in flight.
  bool _readingService = false;

  Future<void> _copyLog() async {
    await Clipboard.setData(
      ClipboardData(text: OBDService.instance.diagnosticReport()),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.tr('diagnostic_log_copied'))),
    );
  }

  /// Reads the car's service data and shows it verbatim, with a Copy
  /// button. Raw because BMW documents the fields of its service record
  /// but not their order: the bytes have to be read off a real car before
  /// they can be turned into service intervals, and a guessed decoding
  /// would show a wrong one.
  Future<void> _readServiceData() async {
    if (_readingService) return;
    setState(() => _readingService = true);
    final vin = await OBDService.instance.getVin();
    final data = await OBDService.instance.readServiceData(vin);
    if (!mounted) return;
    setState(() => _readingService = false);

    // 0x1001 is the service block; everything else read alongside it is
    // context (odometer, on-board date) that needs no framing.
    final cbs = CbsRecords.parse(data[0x1001]);
    final text = data.isEmpty
        ? ''
        : [
            for (final e in data.entries)
              '${e.key.toRadixString(16).toUpperCase().padLeft(4, '0')}: '
                  '${OBDService.hexBytes(e.value)}',
          ].join('\n');

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: KitColors.card,
        title: Text(
          dialogContext.tr('service_data_title'),
          style: AppTextStyles.title,
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                dialogContext.tr(
                  data.isEmpty ? 'service_data_none' : 'service_data_hint',
                ),
                style: AppTextStyles.caption,
              ),
              // What the service block could be read as, which is as far
              // as the published descriptions go: how many records, how
              // long each is, and which service item each belongs to.
              // The values inside a record still need a layout read off a
              // real car, so they are not shown rather than guessed.
              if (data.isNotEmpty) ...[
                SizedBox(height: 10.h),
                if (cbs == null)
                  Text(
                    dialogContext.tr('cbs_unframed'),
                    style: AppTextStyles.caption.copyWith(
                      color: KitTone.warn.color,
                    ),
                  )
                else ...[
                  Text(
                    dialogContext.tr('cbs_items_found'),
                    style: AppTextStyles.caption,
                  ),
                  SizedBox(height: 4.h),
                  for (final item in cbs.items)
                    Text(
                      '• ${item.name}',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.accentCyan,
                      ),
                    ),
                ],
              ],
              if (text.isNotEmpty) ...[
                SizedBox(height: 12.h),
                SelectableText(
                  text,
                  textDirection: TextDirection.ltr,
                  style: AppTextStyles.caption.copyWith(
                    fontFamily: 'monospace',
                    color: AppColors.accentCyan,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (text.isNotEmpty)
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: text));
                if (!dialogContext.mounted) return;
                Navigator.pop(dialogContext);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(context.tr('service_data_copied'))),
                );
              },
              child: Text(dialogContext.tr('copy')),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(dialogContext.tr('close')),
          ),
        ],
      ),
    );
  }

  /// A discovery sweep is in flight.
  bool _discovering = false;

  /// Sweeps the car for modules (for makers with no published addresses)
  /// and shows what answered, with a Copy button: the car is the only
  /// source for these makers, so the result is meant to be sent to us.
  Future<void> _discoverModules() async {
    if (_discovering) return;
    // A BMW's module addresses are known: a 15-address check answers in
    // seconds what the 3-minute sweep cannot (BMW addresses its modules
    // through the gateway, which the sweep does not do).
    final obd = OBDService.instance;
    await obd.loadChosenProfile();
    final vin = obd.lastVin ?? await obd.getVin();
    if (!mounted) return;
    if (obd.profileFor(vin)?.id == 'bmw') return _probeBmwModules();
    // GM's modules sit at 0x241–0x25F, below the range the sweep covers
    // (and which it must not touch on other makers): their own probe.
    if (VehicleProfile.isGmVin(vin)) return _probeGmModules();
    final go = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: KitColors.card,
        title: Text(
          dialogContext.tr('discover_title'),
          style: AppTextStyles.title,
        ),
        content: Text(
          dialogContext.tr('discover_body'),
          style: AppTextStyles.caption,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.tr('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.tr('discover_start')),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;

    setState(() => _discovering = true);
    final progress = ValueNotifier<(int, int)>((0, 1));
    var stop = false;
    // Progress with a Stop that really stops: the sweep checks it before
    // every probe, so the car is not left being talked at.
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: KitColors.card,
          title: Text(
            dialogContext.tr('discover_running'),
            style: AppTextStyles.title,
          ),
          content: ValueListenableBuilder<(int, int)>(
            valueListenable: progress,
            builder: (_, p, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(value: p.$1 / p.$2),
                SizedBox(height: 8.h),
                Text('${p.$1} / ${p.$2}', style: AppTextStyles.caption),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => stop = true,
              child: Text(dialogContext.tr('discover_stop')),
            ),
          ],
        ),
      ),
    );
    final found = await OBDService.instance.discoverModules(
      onProgress: (done, total) => progress.value = (done, total),
      shouldStop: () => stop,
    );
    if (!mounted) return;
    Navigator.of(context).pop(); // the progress dialog
    progress.dispose();
    setState(() => _discovering = false);

    final text = found.map((m) => m.summary).join('\n');
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: KitColors.card,
        title: Text(
          dialogContext.tr('discover_results_title'),
          style: AppTextStyles.title,
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                dialogContext.tr(
                  found.isEmpty ? 'discover_none' : 'discover_hint',
                ),
                style: AppTextStyles.caption,
              ),
              if (text.isNotEmpty) ...[
                SizedBox(height: 12.h),
                SelectableText(
                  text,
                  textDirection: TextDirection.ltr,
                  style: AppTextStyles.caption.copyWith(
                    fontFamily: 'monospace',
                    color: AppColors.accentCyan,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (text.isNotEmpty)
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: text));
                if (!dialogContext.mounted) return;
                Navigator.pop(dialogContext);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(context.tr('discover_copied'))),
                );
              },
              child: Text(dialogContext.tr('copy')),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(dialogContext.tr('close')),
          ),
        ],
      ),
    );
  }

  /// Asks a GM car's diagnostic nodes what they are and what faults they
  /// hold, raw, with a Copy button: GM publishes none of it, so the car's
  /// answers are what the GM support will be built from.
  Future<void> _probeGmModules() async {
    setState(() => _discovering = true);
    final progress = ValueNotifier<(int, int)>((0, 31));
    var stop = false;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: KitColors.card,
          title: Text(
            dialogContext.tr('gm_probe_running'),
            style: AppTextStyles.title,
          ),
          content: ValueListenableBuilder<(int, int)>(
            valueListenable: progress,
            builder: (_, p, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(value: p.$1 / p.$2),
                SizedBox(height: 8.h),
                Text('${p.$1} / ${p.$2}', style: AppTextStyles.caption),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => stop = true,
              child: Text(dialogContext.tr('discover_stop')),
            ),
          ],
        ),
      ),
    );
    final found = await OBDService.instance.probeGmModules(
      onProgress: (done, total) => progress.value = (done, total),
      shouldStop: () => stop,
    );
    if (!mounted) return;
    Navigator.of(context).pop(); // the progress dialog
    progress.dispose();
    setState(() => _discovering = false);

    final text = (found ?? const <GmModuleProbe>[])
        .map((m) => m.summary)
        .join('\n\n');
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: KitColors.card,
        title: Text(
          dialogContext.tr('gm_probe_title'),
          style: AppTextStyles.title,
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                dialogContext.tr(
                  found == null
                      ? 'bmw_probe_unsupported'
                      : found.isEmpty
                      ? 'gm_probe_none'
                      : 'gm_probe_hint',
                ),
                style: AppTextStyles.caption,
              ),
              if (text.isNotEmpty) ...[
                SizedBox(height: 12.h),
                SelectableText(
                  text,
                  textDirection: TextDirection.ltr,
                  style: AppTextStyles.caption.copyWith(
                    fontFamily: 'monospace',
                    color: AppColors.accentCyan,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (text.isNotEmpty)
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: text));
                if (!dialogContext.mounted) return;
                Navigator.pop(dialogContext);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(context.tr('discover_copied'))),
                );
              },
              child: Text(dialogContext.tr('copy')),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(dialogContext.tr('close')),
          ),
        ],
      ),
    );
  }

  /// Which of a BMW's known modules answer, with a Copy button.
  Future<void> _probeBmwModules() async {
    setState(() => _discovering = true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: KitColors.card,
          title: Text(
            dialogContext.tr('bmw_probe_running'),
            style: AppTextStyles.title,
          ),
          content: const LinearProgressIndicator(),
        ),
      ),
    );
    final found = await OBDService.instance.probeBmwModules();
    if (!mounted) return;
    Navigator.of(context).pop(); // the progress dialog
    setState(() => _discovering = false);

    final text = [
      for (final m in found ?? const <ModuleProbe>[])
        '${m.addressHex} ${m.name}: ${m.present ? 'answers' : 'no answer'}',
    ].join('\n');
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: KitColors.card,
        title: Text(
          dialogContext.tr('bmw_probe_title'),
          style: AppTextStyles.title,
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                dialogContext.tr(
                  found == null ? 'bmw_probe_unsupported' : 'bmw_probe_hint',
                ),
                style: AppTextStyles.caption,
              ),
              for (final m in found ?? const <ModuleProbe>[]) ...[
                SizedBox(height: 8.h),
                Row(
                  children: [
                    Icon(
                      m.present
                          ? Icons.check_circle_outline_rounded
                          : Icons.remove_circle_outline_rounded,
                      size: 18.r,
                      color: m.present
                          ? KitTone.ok.color
                          : AppColors.textSecondary,
                    ),
                    SizedBox(width: 8.w),
                    Expanded(
                      child: Text(
                        '${m.name} — ${dialogContext.tr('bmw_mod_${m.addressHex}')}',
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.textLight,
                        ),
                      ),
                    ),
                    Text(
                      dialogContext.tr(
                        m.present ? 'bmw_probe_present' : 'bmw_probe_absent',
                      ),
                      style: AppTextStyles.caption.copyWith(
                        color: m.present
                            ? KitTone.ok.color
                            : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (text.isNotEmpty)
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: text));
                if (!dialogContext.mounted) return;
                Navigator.pop(dialogContext);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(context.tr('discover_copied'))),
                );
              },
              child: Text(dialogContext.tr('copy')),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(dialogContext.tr('close')),
          ),
        ],
      ),
    );
  }

  Future<void> _shareLog() async {
    try {
      await Share.share(
        OBDService.instance.diagnosticReport(),
        subject: 'Miqdam Car OBD diagnostic log',
      );
    } catch (_) {} // no share sheet available: Copy still works
  }

  Future<void> _disconnect() async {
    await OBDService.instance.disconnect();
    if (!mounted) return;
    setState(() {
      _connectedDevice = null;
      _connectingDevice = null;
    });
    _startScan();
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    _adapterSub?.cancel();
    _obdStateSub?.cancel();
    FlutterBluePlus.stopScan();
    super.dispose();
  }

  // ── Status helpers ────────────────────────────────────────────────────────

  String _statusMessage(BuildContext ctx) {
    switch (_btState) {
      case _BtState.checkingPermission:
        return ctx.tr('checking_permissions');
      case _BtState.permissionDenied:
        return ctx.tr('bt_permission_required');
      case _BtState.btOff:
        return ctx.tr('please_turn_on_bt');
      case _BtState.locationServicesOff:
        return ctx.tr('location_services_required');
      case _BtState.scanning:
        return ctx.tr('searching_devices');
      case _BtState.connecting:
        final n = _connectingDevice?.platformName;
        final name = (n != null && n.isNotEmpty) ? n : ctx.tr('unknown_device');
        return '${ctx.tr('connecting_to')} $name...';
      case _BtState.initFailed:
        return ctx.tr(_failureKey);
      case _BtState.connectionLost:
        return ctx.tr('obd_connection_lost');
      case _BtState.connected:
        final n = _connectedDevice?.platformName;
        final name = (n != null && n.isNotEmpty)
            ? n
            : _connectedDevice?.remoteId.str ?? ctx.tr('unknown_device');
        return '${ctx.tr('connected_to')} $name';
    }
  }

  String _statusSubtitle(BuildContext ctx) {
    switch (_btState) {
      case _BtState.checkingPermission:
      case _BtState.connecting:
        return ctx.tr('please_wait');
      case _BtState.permissionDenied:
        return ctx.tr('go_to_settings_bt');
      case _BtState.btOff:
        return ctx.tr('enable_bluetooth');
      case _BtState.locationServicesOff:
        return ctx.tr('location_services_required_sub');
      case _BtState.scanning:
        return '${_scanResults.length} ${ctx.tr('devices_found_nearby')}';
      case _BtState.initFailed:
        return ctx.tr('${_failureKey}_sub');
      case _BtState.connectionLost:
        return ctx.tr('obd_connection_lost_sub');
      case _BtState.connected:
        return ctx.tr('tap_scan_vehicle');
    }
  }

  String get _failureKey =>
      _failureKeys[OBDService.instance.lastError?.reason] ?? 'obd_init_failed';

  // ── Look per state ────────────────────────────────────────────────────────

  /// Waiting on the OS / the BLE stack: the radar rings pulse.
  bool get _isBusy =>
      _btState == _BtState.checkingPermission ||
      _btState == _BtState.scanning ||
      _btState == _BtState.connecting;

  /// Yellow when the user must act on the phone (permission, Bluetooth,
  /// location), red when the adapter / car failed; cyan otherwise.
  KitTone get _tone => switch (_btState) {
    _BtState.permissionDenied ||
    _BtState.btOff ||
    _BtState.locationServicesOff => KitTone.warn,
    _BtState.initFailed || _BtState.connectionLost => KitTone.crit,
    _ => KitTone.cyan,
  };

  bool get _isProblem => _tone != KitTone.cyan;

  IconData get _statusIcon => switch (_btState) {
    _BtState.checkingPermission => Icons.bluetooth_rounded,
    _BtState.scanning => Icons.bluetooth_searching_rounded,
    _BtState.connecting => Icons.bluetooth_rounded,
    _BtState.connected => Icons.bluetooth_connected_rounded,
    _BtState.permissionDenied => Icons.lock_outline_rounded,
    _BtState.btOff => Icons.bluetooth_disabled_rounded,
    _BtState.locationServicesOff => Icons.location_off_rounded,
    // The adapter answered — it's the car that stayed silent (an EV that
    // is on but shares no standard OBD-II data gets an EV icon).
    _BtState.initFailed => switch (OBDService.instance.lastError?.reason) {
      OBDFailureReason.ecuNotResponding => Icons.directions_car,
      OBDFailureReason.noStandardObdData => Icons.electric_car,
      _ => Icons.bluetooth_disabled_rounded,
    },
    _BtState.connectionLost => Icons.link_off_rounded,
  };

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final showDevices =
        _btState == _BtState.scanning ||
        _btState == _BtState.connecting ||
        _btState == _BtState.initFailed ||
        _btState == _BtState.connectionLost ||
        _btState == _BtState.connected;
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: KitBackground(
        navy: true,
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20.w, 8.h, 20.w, 12.h),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildTopBar(context),
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.only(top: 4.h, bottom: 16.h),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildTitle(context),
                        SizedBox(height: 12.h),
                        Center(
                          child: _Radar(
                            icon: _statusIcon,
                            tone: _tone,
                            animate: _isBusy,
                            busy: _btState == _BtState.connecting,
                            // Smaller on problem states: the explanation
                            // card below matters more than the radar.
                            compact: _isProblem,
                          ),
                        ),
                        SizedBox(height: 12.h),
                        _buildStatus(context),
                        if (showDevices) ...[
                          SizedBox(height: 20.h),
                          _buildDeviceList(context),
                        ],
                      ],
                    ),
                  ),
                ),
                SizedBox(height: 8.h),
                _buildActionButton(context),
                SizedBox(height: 6.h),
                _buildBottomText(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── Top bar ───────────────────────────────────────────────────────────────

  Widget _buildTopBar(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: MiqdamInlineLogo(
              label: context.tr('app_name'),
              size: 18.sp,
            ),
          ),
        ),
        IconButton(
          tooltip: context.tr('settings'),
          onPressed: () => Navigator.pushNamed(context, AppRoutes.settings),
          style: IconButton.styleFrom(
            minimumSize: const Size(44, 44),
            backgroundColor: AppColors.surfaceGlass,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12.r),
              side: const BorderSide(color: KitColors.line),
            ),
          ),
          icon: Icon(Icons.settings, color: AppColors.accentCyan, size: 20.r),
        ),
      ],
    );
  }

  // ── Title ─────────────────────────────────────────────────────────────────

  Widget _buildTitle(BuildContext context) {
    return Column(
      children: [
        Semantics(
          header: true,
          child: Text(
            context.tr('connect_to_vehicle'),
            textAlign: TextAlign.center,
            style: AppTextStyles.headline.copyWith(fontSize: 22.sp),
          ),
        ),
        SizedBox(height: 4.h),
        Text(
          context.tr('select_obd_adapter'),
          textAlign: TextAlign.center,
          style: AppTextStyles.label.copyWith(
            fontWeight: FontWeight.w400,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }

  // ── Status ────────────────────────────────────────────────────────────────

  /// Status line under the radar. Problems get a tinted card so the longer
  /// explanation, the clone hint and the log actions read as one block.
  Widget _buildStatus(BuildContext context) {
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _statusMessage(context),
          textAlign: TextAlign.center,
          style: AppTextStyles.title.copyWith(
            fontSize: 16.sp,
            fontWeight: FontWeight.w700,
            color: _isProblem ? _tone.color : AppColors.textLight,
          ),
        ),
        SizedBox(height: 6.h),
        Text(
          _statusSubtitle(context),
          textAlign: TextAlign.center,
          style: AppTextStyles.label.copyWith(
            fontWeight: FontWeight.w400,
            height: 1.55,
            color: AppColors.textSecondary,
          ),
        ),
        ..._buildStatusExtras(context),
      ],
    );
    if (!_isProblem) {
      return Semantics(
        liveRegion: true,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 8.w),
          child: content,
        ),
      );
    }
    return Semantics(
      liveRegion: true,
      child: KitCard(
        accent: _tone.solid,
        padding: EdgeInsets.fromLTRB(16.w, 16.h, 16.w, 14.h),
        child: content,
      ),
    );
  }

  /// Adapter details once connected; clone hint and diagnostic-log actions
  /// when connecting failed or the link dropped.
  List<Widget> _buildStatusExtras(BuildContext context) {
    final obd = OBDService.instance;
    if (_btState == _BtState.connected) {
      final info = obd.adapterInfo;
      final parts = [
        if (info?.version != null) info!.version!,
        if (info?.protocol != null) info!.protocol!,
      ];
      return [
        if (parts.isNotEmpty) SizedBox(height: 10.h),
        if (parts.isNotEmpty)
          Center(
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 5.h),
            decoration: BoxDecoration(
              color: KitTone.cyan.soft,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              parts.join(' · '),
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
              style: AppTextStyles.caption.copyWith(
                fontSize: 12.sp,
                fontWeight: FontWeight.w600,
                color: AppColors.accentCyan,
              ),
            ),
          ),
        ),
        ..._logActions(context),
      ];
    }
    if (_btState != _BtState.initFailed &&
        _btState != _BtState.connectionLost) {
      return const [];
    }
    final error = obd.lastError;
    return [
      if (_btState == _BtState.initFailed &&
          (error?.suggestsCloneAdapter ?? false)) ...[
        SizedBox(height: 12.h),
        Container(
          padding: EdgeInsets.all(12.r),
          decoration: BoxDecoration(
            color: KitTone.warn.soft,
            borderRadius: BorderRadius.circular(14.r),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 18.r,
                color: KitTone.warn.color,
              ),
              SizedBox(width: 8.w),
              Expanded(
                child: Text(
                  context
                      .tr('obd_clone_hint')
                      .replaceAll('{version}', error!.adapterVersion!),
                  style: AppTextStyles.label.copyWith(
                    fontWeight: FontWeight.w400,
                    height: 1.5,
                    color: KitTone.warn.color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
      ..._logActions(context),
    ];
  }

  /// Copy / share the raw adapter traffic ([OBDService.diagnosticReport]).
  /// Shown once connected too, not only after a failure: a module that
  /// never answers (airbag, body…) leaves a healthy-looking link, and the
  /// raw exchange is the only way to tell a wrong address from a refusal.
  List<Widget> _logActions(BuildContext context) => [
    SizedBox(height: 14.h),
    Wrap(
      alignment: WrapAlignment.center,
      spacing: 8.w,
      runSpacing: 8.h,
      children: [
        KitButton(
          label: context.tr('copy_diagnostic_log'),
          onPressed: _copyLog,
          icon: Icons.copy_rounded,
          variant: KitButtonVariant.ghost,
          compact: true,
          expand: false,
        ),
        KitButton(
          label: context.tr('share_diagnostic_log'),
          onPressed: _shareLog,
          icon: Icons.share_rounded,
          variant: KitButtonVariant.ghost,
          compact: true,
          expand: false,
        ),
        // Only worth offering on a live link: it asks the car.
        if (_btState == _BtState.connected)
          KitButton(
            label: context.tr('read_service_data'),
            onPressed: _readingService ? null : _readServiceData,
            icon: Icons.build_rounded,
            variant: KitButtonVariant.ghost,
            compact: true,
            expand: false,
          ),
        if (_btState == _BtState.connected)
          KitButton(
            label: context.tr('discover_modules'),
            onPressed: _discovering ? null : _discoverModules,
            icon: Icons.radar_rounded,
            variant: KitButtonVariant.ghost,
            compact: true,
            expand: false,
          ),
      ],
    ),
  ];

  // ── Device list ───────────────────────────────────────────────────────────

  Widget _buildDeviceList(BuildContext context) {
    final List<Widget> rows;
    var obdCount = 0;
    final connected = _connectedDevice;

    if (_scanResults.isEmpty && _btState == _BtState.scanning) {
      rows = [_buildNoDevices(context)];
    } else if (connected != null &&
        !_scanResults.any((r) => r.device.remoteId == connected.remoteId)) {
      // Connected without a scan in this screen (opened from the dashboard):
      // list the live adapter on its own so it can be tapped to disconnect.
      rows = [_buildDeviceItem(context, connected)];
    } else if (_scanResults.isEmpty) {
      return const SizedBox.shrink();
    } else {
      // OBD/ELM327 devices float to the top of the list.
      final sorted = [..._scanResults]
        ..sort((a, b) {
          final aObd = _isOBDDevice(a.device.platformName) ? 0 : 1;
          final bObd = _isOBDDevice(b.device.platformName) ? 0 : 1;
          return aObd.compareTo(bObd);
        });
      obdCount = sorted
          .where((r) => _isOBDDevice(r.device.platformName))
          .length;
      rows = [
        for (final r in sorted)
          _buildDeviceItem(context, r.device, rssi: r.rssi),
      ];
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Flexible(
              child: Semantics(
                header: true,
                child: KitCaption(context.tr('available_devices')),
              ),
            ),
            if (obdCount > 0) ...[
              SizedBox(width: 8.w),
              // "2 OBD" must not flip to "OBD 2" in Arabic.
              Directionality(
                textDirection: TextDirection.ltr,
                child: KitChip('$obdCount OBD', tone: KitTone.cyan),
              ),
            ],
          ],
        ),
        SizedBox(height: 10.h),
        ...rows,
      ],
    );
  }

  /// Empty list while the scan is still running.
  Widget _buildNoDevices(BuildContext context) {
    return KitCard(
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 14.h),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 16.r,
            child: const CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.accentCyan,
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Text(
              context.tr('no_devices_found'),
              style: AppTextStyles.label.copyWith(
                fontWeight: FontWeight.w400,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDeviceItem(
    BuildContext context,
    BluetoothDevice device, {
    int? rssi,
  }) {
    final hasName = device.platformName.isNotEmpty;
    final name = hasName ? device.platformName : context.tr('unknown_device');
    final isObd = _isOBDDevice(device.platformName);
    final isConnecting = _connectingDevice?.remoteId == device.remoteId;
    final isConnected = _connectedDevice?.remoteId == device.remoteId;
    final isActive = isConnecting || isConnected;

    final subtitle = isConnected
        ? context.tr('conn_tap_disconnect')
        : isConnecting
        ? context.tr('please_wait')
        : isObd
        ? context.tr('conn_likely_obd')
        : context.tr('conn_bt_device');

    final Widget? trailing = isConnected
        ? KitChip(context.tr('connected'), tone: KitTone.cyan)
        : isConnecting
        ? SizedBox.square(
            dimension: 18.r,
            child: const CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.accentCyan,
            ),
          )
        : rssi != null
        ? _buildSignal(rssi)
        : null;

    return Padding(
      padding: EdgeInsets.only(bottom: 10.h),
      child: KitCard(
        accent: isActive ? AppColors.accentCyan : null,
        color: isActive
            ? Color.alphaBlend(
                AppColors.accentCyan.withValues(alpha: 0.06),
                KitColors.card,
              )
            : null,
        onTap:
            (_btState == _BtState.connecting || _btState == _BtState.connected)
            ? (isConnected ? _disconnect : null)
            : () => _connectToDevice(device),
        padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 12.h),
        child: Row(
          children: [
            KitIconBadge(
              isConnected
                  ? Icons.bluetooth_connected_rounded
                  : Icons.bluetooth_rounded,
              tone: isObd || isActive ? KitTone.cyan : KitTone.neutral,
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Adapter names are Latin: keep them left-to-right, but
                  // aligned to the reading start (right in Arabic).
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: hasName ? TextDirection.ltr : null,
                    style: AppTextStyles.title.copyWith(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: 2.h),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
                  ),
                ],
              ),
            ),
            if (trailing != null) ...[SizedBox(width: 8.w), trailing],
          ],
        ),
      ),
    );
  }

  /// Signal strength: three bars (always growing left-to-right) + dBm.
  Widget _buildSignal(int rssi) {
    final strength = rssi >= -60
        ? 3
        : rssi >= -75
        ? 2
        : 1;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          textDirection: TextDirection.ltr,
          children: List.generate(3, (i) {
            return Container(
              width: 4.r,
              height: (7 + i * 4).r,
              margin: EdgeInsets.symmetric(horizontal: 1.5.r),
              decoration: BoxDecoration(
                color: i < strength ? AppColors.accentCyan : KitColors.track,
                borderRadius: BorderRadius.circular(2.r),
              ),
            );
          }),
        ),
        SizedBox(height: 4.h),
        Text(
          '$rssi dBm',
          textDirection: TextDirection.ltr,
          style: AppTextStyles.caption.copyWith(fontSize: 10.sp),
        ),
      ],
    );
  }

  // ── Action button ─────────────────────────────────────────────────────────

  Widget _buildActionButton(BuildContext context) {
    final String label;
    final VoidCallback? onPressed;
    IconData? icon;

    switch (_btState) {
      case _BtState.connected:
        label = context.tr('scan_vehicle');
        onPressed = () => Navigator.pop(context);
        break;
      case _BtState.permissionDenied:
        label = context.tr('open_settings_btn');
        onPressed = openAppSettings;
        icon = Icons.open_in_new_rounded;
        break;
      case _BtState.btOff:
      case _BtState.locationServicesOff:
        label = context.tr('btn_retry');
        onPressed = _startScan;
        icon = Icons.refresh_rounded;
        break;
      case _BtState.initFailed:
        label = context.tr('btn_retry');
        onPressed = _retry;
        icon = Icons.refresh_rounded;
        break;
      case _BtState.connectionLost:
        label = context.tr('btn_reconnect');
        onPressed = _reconnect;
        icon = Icons.sync_rounded;
        break;
      case _BtState.scanning:
        label = context.tr('btn_scanning');
        onPressed = null;
        break;
      case _BtState.connecting:
        label = context.tr('btn_connecting');
        onPressed = null;
        break;
      case _BtState.checkingPermission:
        label = context.tr('btn_please_wait');
        onPressed = null;
        break;
    }

    return KitButton(label: label, onPressed: onPressed, icon: icon);
  }

  // ── Bottom hint ───────────────────────────────────────────────────────────

  Widget _buildBottomText(BuildContext context) {
    if (_btState == _BtState.scanning) {
      return Center(
        child: TextButton.icon(
          onPressed: _startScan,
          style: TextButton.styleFrom(
            minimumSize: const Size(44, 44),
            foregroundColor: AppColors.accentCyan,
          ),
          icon: Icon(Icons.refresh_rounded, size: 16.r),
          label: Text(
            context.tr('tap_to_rescan'),
            style: AppTextStyles.label.copyWith(color: AppColors.accentCyan),
          ),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 6.h, horizontal: 8.w),
      child: Text(
        context.tr('trouble_connecting'),
        textAlign: TextAlign.center,
        style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
      ),
    );
  }
}

// ── Radar ─────────────────────────────────────────────────────────────────────

/// The design's radar: two faint rings around a tinted core holding the
/// state icon. While [animate], ripples travel outwards (skipped when the
/// OS asks for reduced motion); [busy] adds a spinner around the core.
class _Radar extends StatefulWidget {
  const _Radar({
    required this.icon,
    required this.tone,
    required this.animate,
    required this.busy,
    this.compact = false,
  });

  final IconData icon;
  final KitTone tone;
  final bool animate;
  final bool busy;
  final bool compact;

  @override
  State<_Radar> createState() => _RadarState();
}

class _RadarState extends State<_Radar> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  void _sync() {
    final run =
        widget.animate &&
        !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (run && !_pulse.isAnimating) {
      _pulse.repeat();
    } else if (!run && _pulse.isAnimating) {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Radar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = (widget.compact ? 124 : 160).r;
    final core = size * 0.48;
    final color = widget.tone.solid;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _RadarPainter(
            pulse: _pulse,
            color: color,
            core: core / 2,
            ripples: widget.animate,
          ),
          child: Center(
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: core,
                  height: core,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color.withValues(alpha: 0.14),
                    border: Border.all(color: color, width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: color.withValues(alpha: 0.18),
                        blurRadius: 24.r,
                      ),
                    ],
                  ),
                  child: Icon(widget.icon, size: core * 0.44, color: color),
                ),
                if (widget.busy)
                  SizedBox.square(
                    dimension: core + 10.r,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: color,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter({
    required this.pulse,
    required this.color,
    required this.core,
    required this.ripples,
  }) : super(repaint: pulse);

  final Animation<double> pulse;
  final Color color;

  /// Core radius.
  final double core;
  final bool ripples;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final outer = size.shortestSide / 2 - 1;
    Paint ring(double alpha) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = color.withValues(alpha: alpha);

    // Static rings (radii 54 / 40 / 26 in the mockup).
    canvas.drawCircle(center, outer, ring(0.12));
    canvas.drawCircle(center, outer * 0.74, ring(0.28));

    if (!ripples) return;
    for (var i = 0; i < 2; i++) {
      final t = (pulse.value + i * 0.5) % 1.0;
      canvas.drawCircle(
        center,
        core + (outer - core) * t,
        ring(0.55 * (1 - t)),
      );
    }
  }

  @override
  bool shouldRepaint(_RadarPainter old) =>
      old.color != color || old.core != core || old.ripples != ripples;
}
