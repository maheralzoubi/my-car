import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/obd_service.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';
import '../findCarScreen/find_car_screen.dart';

/// Smart key: lock / unlock, engine and quick actions.
///
/// Lock and unlock are real where the car's maker has a diagnostic locking
/// command ([VehicleProfile.centralLocking]) and the adapter is connected:
/// the command goes to the module that drives the lock motors, and the
/// screen only moves to the new state once that module confirms it. Engine
/// start and the quick actions have no such command and stay a demo.
class SmartKeyScreen extends StatefulWidget {
  const SmartKeyScreen({super.key});

  @override
  State<SmartKeyScreen> createState() => _SmartKeyScreenState();
}

class _SmartKeyScreenState extends State<SmartKeyScreen>
    with SingleTickerProviderStateMixin {
  bool isLocked = true;
  bool engineRunning = false;
  late AnimationController _pulseController;

  /// VIN of the connected car; the maker's locking command is looked up
  /// from it. Null until read (or when no adapter is connected).
  String? _vin;

  /// This car's maker has a locking command we know how to send.
  bool _canActuate = false;

  /// That command has locked a real car of this maker through the app.
  /// When it has not, the driver is asked once before the first command
  /// and told to check the doors after each one.
  bool _lockVerified = false;

  /// The driver accepted an unverified locking command on this visit.
  bool _unverifiedAccepted = false;

  /// The manufacturer actions this car can actually be asked to do. Empty
  /// without a link, so the screen never offers a button that does
  /// nothing.
  Set<CarAction> _actions = const {};

  /// A command is in flight: the buttons must not queue a second one.
  bool _busy = false;

  /// What the car says each lock is doing, when it can be read. Null means
  /// unknown — shown as such, never guessed.
  Map<CarLock, DoorLock>? _locks;

  /// All locks shut, per [_locks]; null while unknown.
  bool? get _allShut {
    final locks = _locks;
    if (locks == null || locks.isEmpty) return null;
    // The rear screen is not a door and some cars never report it.
    return locks.entries
        .where((e) => e.key != CarLock.rearScreen)
        .every((e) => e.value.isShut);
  }

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      duration: const Duration(seconds: 2),
      vsync: this,
    )..repeat();
    _loadVin();
  }

  /// Reads the VIN once, to decide whether the buttons are real on this
  /// car. A failure just leaves the screen in demo mode.
  Future<void> _loadVin() async {
    if (!OBDService.instance.isInitialized) return;
    final vin = await OBDService.instance.getVin();
    if (!mounted) return;
    setState(() {
      _vin = vin;
      final locking = OBDService.instance.profileFor(vin)?.centralLocking;
      _canActuate = locking != null;
      _lockVerified = locking?.verified ?? false;
      _actions = OBDService.instance.availableActions(vin);
    });
    await _refreshLocks();
  }

  /// Asks the car what its locks are actually doing. The screen follows
  /// this rather than the last button pressed, so a door that did not lock
  /// shows up.
  Future<void> _refreshLocks() async {
    final locks = await OBDService.instance.readLockStatus(_vin);
    if (!mounted) return;
    setState(() {
      _locks = locks;
      final shut = _allShut;
      if (shut != null) isLocked = shut;
    });
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  void _lock() => _setLocked(true);

  void _unlock() => _setLocked(false);

  /// Sends the maker's lock / unlock command and moves the screen only if
  /// the car confirms it — the doors are the truth here, not the button
  /// that was pressed. Without a connected adapter or a known command the
  /// screen says so instead of animating a lock that did not happen.
  Future<void> _setLocked(bool lock) async {
    if (_busy) return;
    // Demo mode — no adapter, or a maker with no known locking command.
    // The controls still animate, as this screen has always done and as
    // the "Demo" chip in the header promises, but say once why nothing
    // reached the car rather than let the animation imply it did.
    final connected = OBDService.instance.isInitialized;
    if (!connected || !_canActuate) {
      setState(() {
        isLocked = lock;
        if (lock) engineRunning = false;
      });
      _say(
        context.tr(
          connected ? 'smart_key_unsupported_car' : 'smart_key_need_adapter',
        ),
      );
      return;
    }
    // A command that comes from published sources only may be refused —
    // or do something else — on this model: say so before the first one.
    if (!_lockVerified && !_unverifiedAccepted) {
      if (!await _confirm('lock_unverified_title', 'lock_unverified_body')) {
        return;
      }
      if (!mounted) return;
      _unverifiedAccepted = true;
    }
    setState(() => _busy = true);
    final result = await OBDService.instance.setCentralLocking(
      _vin,
      lock: lock,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result.ok) {
        isLocked = lock;
        if (lock) engineRunning = false;
      }
    });
    _say(
      result.ok
          ? [
              context.tr(lock ? 'smart_key_done_lock' : 'smart_key_done_unlock'),
              if (!_lockVerified) context.tr('lock_unverified_check'),
            ].join('\n\n')
          : [
              context.tr('smart_key_rejected'),
              ?result.detail,
            ].join('\n\n'),
    );
    // The module confirmed the command; the locks themselves are the
    // truth, so read them back — a door that did not actually lock then
    // corrects the screen.
    if (result.ok) await _refreshLocks();
  }

  /// Runs one manufacturer action and reports exactly what came back.
  Future<void> _runAction(CarAction action) async {
    if (_busy) return;
    if (!OBDService.instance.isInitialized) {
      _say(context.tr('smart_key_need_adapter'));
      return;
    }
    // Closing the windows moves glass that can trap a hand: it is the one
    // action here worth stopping for, so ask first.
    if (action == CarAction.windowsClose &&
        !await _confirm('windows_close_title', 'windows_close_body')) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    _say(context.tr('action_running'));
    final result = await OBDService.instance.runAction(_vin, action);
    if (!mounted) return;
    setState(() => _busy = false);
    _say(
      switch (result.status) {
        CommandStatus.done => context.tr('action_done'),
        CommandStatus.unsupported => context.tr('smart_key_unsupported_car'),
        _ => [
          context.tr('smart_key_rejected'),
          ?result.detail,
        ].join('\n\n'),
      },
    );
  }

  /// Find Car opens the map, whatever the car: where it is comes from the
  /// phone, not the car. Flashing and honking is offered there when this
  /// car can be asked to.
  void _openFindCar() {
    final canSignal =
        OBDService.instance.isInitialized &&
        _actions.contains(CarAction.findCar);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FindCarScreen(
          onSignal: canSignal ? () => _runAction(CarAction.findCar) : null,
        ),
      ),
    );
  }

  Future<bool> _confirm(String titleKey, String bodyKey) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: KitColors.card,
          title: Text(
            dialogContext.tr(titleKey),
            style: AppTextStyles.title,
          ),
          content: Text(
            dialogContext.tr(bodyKey),
            style: AppTextStyles.caption,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(dialogContext.tr('cancel')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(dialogContext.tr('send_it')),
            ),
          ],
        ),
      ) ??
      false;

  static const _actionIcons = {
    CarAction.findCar: Icons.location_searching_rounded,
    CarAction.windowsOpen: Icons.keyboard_double_arrow_down_rounded,
    CarAction.windowsClose: Icons.keyboard_double_arrow_up_rounded,
    CarAction.wipersFront: Icons.water_drop_outlined,
    CarAction.steeringWheelHeater: Icons.trip_origin_rounded,
    CarAction.seatHeaterPassenger: Icons.airline_seat_recline_normal_rounded,
    CarAction.interiorLight: Icons.lightbulb_outline_rounded,
    CarAction.wipersRear: Icons.water_drop_rounded,
    CarAction.washerRear: Icons.shower_outlined,
    CarAction.mirrorSelfTest: Icons.flip_rounded,
    CarAction.parkingHeaterOn: Icons.local_fire_department_outlined,
    CarAction.parkingHeaterOff: Icons.fireplace_outlined,
  };

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 8),
        ),
      );
  }

  void _toggleEngine() {
    if (!isLocked) setState(() => engineRunning = !engineRunning);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: KitBackground(
        navy: true,
        child: SafeArea(
          child: Column(
            children: [
              _buildHeader(),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 24.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildCarImage(),
                      SizedBox(height: 16.h),
                      _buildLockControls(),
                      SizedBox(height: 12.h),
                      _buildEngineButton(),
                      SizedBox(height: 24.h),
                      _buildQuickActions(),
                      SizedBox(height: 16.h),
                      _buildDemoNotice(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(4.w, 8.h, 16.w, 8.h),
      child: Row(
        children: [
          IconButton(
            tooltip: context.tr('back'),
            icon: const Icon(Icons.arrow_back, color: AppColors.accentCyan),
            onPressed: () => Navigator.pop(context),
          ),
          // "Live" only when lock / unlock really reach the car: a
          // connected adapter and a maker whose locking command we know.
          // Otherwise say "Demo" rather than imply the buttons do
          // something — engine start never does.
          Expanded(
            child: KitHeader(
              context.tr('smart_key_title'),
              trailing: KitChip(
                context.tr(_canActuate ? 'smart_key_live' : 'smart_key_demo'),
                tone: _canActuate ? KitTone.ok : KitTone.warn,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Car hero: glow follows the state (locked = green, unlocked = yellow),
  /// lock overlay while locked, power badge while the engine runs.
  Widget _buildCarImage() {
    final tone = isLocked ? KitTone.ok : KitTone.warn;
    return KitCard(
      padding: EdgeInsets.fromLTRB(16.w, 18.h, 16.w, 16.h),
      child: Column(
        children: [
          SizedBox(
            height: 150.h,
            child: AnimatedBuilder(
              animation: _pulseController,
              builder: (context, child) {
                final t = _pulseController.value;
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: 150.r,
                      height: 150.r,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            tone.solid.withValues(alpha: 0.10 + t * 0.08),
                            tone.solid.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                    child!,
                  ],
                );
              },
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Icon(
                    Icons.directions_car_rounded,
                    size: 120.r,
                    color: AppColors.accentCyan.withValues(alpha: 0.45),
                  ),
                  if (isLocked)
                    Container(
                      padding: EdgeInsets.all(10.r),
                      decoration: BoxDecoration(
                        color: KitColors.card,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: KitTone.ok.solid.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Icon(
                        Icons.lock,
                        size: 30.r,
                        color: KitTone.ok.color,
                      ),
                    ),
                  if (engineRunning)
                    PositionedDirectional(
                      top: 0,
                      end: 0,
                      child: Container(
                        padding: EdgeInsets.all(8.r),
                        decoration: BoxDecoration(
                          color: KitTone.cyan.soft,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.accentCyan),
                        ),
                        child: Icon(
                          Icons.power_settings_new,
                          color: AppColors.accentCyan,
                          size: 20.r,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SizedBox(height: 12.h),
          Semantics(
            liveRegion: true,
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 8.w,
              runSpacing: 6.h,
              children: [
                KitChip(
                  context.tr(isLocked ? 'locked' : 'unlocked'),
                  tone: tone,
                ),
                KitChip(
                  context.tr(engineRunning ? 'engine_on' : 'engine_off'),
                  tone: engineRunning ? KitTone.cyan : KitTone.neutral,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Lock and unlock side by side; the current state is highlighted.
  Widget _buildLockControls() {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _buildLockTile(
              icon: Icons.lock,
              label: context.tr('lock'),
              tone: KitTone.ok,
              active: isLocked,
              onTap: _lock,
            ),
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: _buildLockTile(
              icon: Icons.lock_open,
              label: context.tr('unlock'),
              tone: KitTone.warn,
              active: !isLocked,
              onTap: _unlock,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLockTile({
    required IconData icon,
    required String label,
    required KitTone tone,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      selected: active,
      label: label,
      excludeSemantics: true,
      child: KitCard(
        onTap: onTap,
        accent: active ? tone.solid : null,
        color: active ? Color.alphaBlend(tone.soft, KitColors.card) : null,
        padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 16.h),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            KitIconBadge(icon, tone: active ? tone : KitTone.neutral, size: 46),
            SizedBox(height: 10.h),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.body.copyWith(
                fontWeight: FontWeight.w700,
                color: active ? tone.color : AppColors.textLight,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Start (cyan) / stop (raised). Disabled while locked, with the reason.
  Widget _buildEngineButton() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isLocked)
          _DisabledEngineButton(label: context.tr('start_engine'))
        else
          KitButton(
            label: engineRunning
                ? context.tr('stop_engine')
                : context.tr('start_engine'),
            icon: Icons.power_settings_new,
            variant: engineRunning
                ? KitButtonVariant.raised
                : KitButtonVariant.cyan,
            onPressed: _toggleEngine,
          ),
        if (isLocked) ...[
          SizedBox(height: 8.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 14.r,
                color: AppColors.textSecondary,
              ),
              SizedBox(width: 6.w),
              Flexible(
                child: Text(
                  context.tr('smart_key_unlock_first'),
                  textAlign: TextAlign.center,
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 12.sp,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildQuickActions() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            context.tr('quick_actions'),
            style: AppTextStyles.title.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        SizedBox(height: 10.h),
        // Two per row, in the enum's order, and only what this car can
        // actually do. Climate is always a demo tile: no maker exposes a
        // "switch the air conditioning on" command over diagnostics.
        ..._actionRows(),
      ],
    );
  }

  /// The action tiles, two to a row: this car's own actions first, then
  /// the climate tile, which never reaches a car.
  List<Widget> _actionRows() {
    // Connected, the tiles are exactly what this car can be asked to do.
    // With no adapter there is nothing to ask, so the screen shows them
    // all as a demo — the same way the lock controls still move — and a
    // tap says to connect one.
    final offered = (OBDService.instance.isInitialized
            ? _actions
            : CarAction.values.toSet())
        // Service jobs (registering a new battery) live with maintenance,
        // not among the comfort controls.
        .where((a) => a.isComfort)
        .toSet()
      // Find Car is a map first, so every car gets it.
      ..add(CarAction.findCar);
    final tiles = <Widget>[
      for (final action in CarAction.values)
        if (offered.contains(action))
          _buildQuickAction(
            _actionIcons[action]!,
            context.tr('action_${action.name}'),
            action == CarAction.findCar
                ? _openFindCar
                : () => _runAction(action),
          ),
      _buildQuickAction(
        Icons.ac_unit_rounded,
        context.tr('climate'),
        _showUnavailable,
      ),
    ];
    return [
      for (var i = 0; i < tiles.length; i += 2) ...[
        if (i > 0) SizedBox(height: 10.h),
        Row(
          children: [
            tiles[i],
            SizedBox(width: 10.w),
            // Keep the last odd tile half width rather than stretched.
            if (i + 1 < tiles.length) tiles[i + 1] else const Spacer(),
          ],
        ),
      ],
    ];
  }

  Widget _buildDemoNotice() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.info_outline_rounded,
          size: 16.r,
          color: AppColors.textSecondary,
        ),
        SizedBox(width: 8.w),
        Expanded(
          child: Text(
            // Once lock and unlock really reach the car, "demo only" is
            // no longer true of the whole screen — name what is still
            // a demo instead.
            context.tr(
              _canActuate
                  ? 'smart_key_live_notice'
                  : 'smart_key_action_unavailable',
            ),
            style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
          ),
        ),
      ],
    );
  }

  /// The screen is a demo with no link to a vehicle, so these actions say so
  /// instead of doing nothing.
  void _showUnavailable() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(context.tr('smart_key_action_unavailable'))),
      );
  }

  Widget _buildQuickAction(IconData icon, String label, VoidCallback onTap) {
    return Expanded(
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: KitCard(
          onTap: onTap,
          padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 14.h),
          child: Row(
            children: [
              KitIconBadge(icon, size: 38),
              SizedBox(width: 10.w),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The engine button while the car is locked: clearly off (neutral fill,
/// hairline outline, grey content) but readable: grey #9AA0A6 on #2D2D30 is
/// about 5.3:1, unlike the old 45%-opacity cyan button.
/// Same size as [KitButton]; announced as a disabled button.
class _DisabledEngineButton extends StatelessWidget {
  const _DisabledEngineButton({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: false,
      label: label,
      excludeSemantics: true,
      child: Container(
        height: math.max(52.h, 44),
        padding: EdgeInsets.symmetric(horizontal: 16.w),
        decoration: BoxDecoration(
          color: KitColors.raised,
          borderRadius: BorderRadius.circular(18.r),
          border: Border.all(color: KitColors.line),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.power_settings_new,
              size: 20.r,
              color: AppColors.textSecondary,
            ),
            SizedBox(width: 8.w),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.body.copyWith(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
