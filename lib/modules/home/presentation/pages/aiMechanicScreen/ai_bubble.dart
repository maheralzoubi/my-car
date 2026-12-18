import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_routes.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/ai_mechanic_service.dart';
import '../../../../../core/services/obd_service.dart';
import 'ai_mechanic_screen.dart';

/// Which route is on top, so the bubble can stay out of the way.
class AiBubbleObserver extends NavigatorObserver {
  final top = ValueNotifier<Route<dynamic>?>(null);

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      top.value = route;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      top.value = previousRoute;

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (top.value == route) top.value = previousRoute;
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (top.value == oldRoute) top.value = newRoute;
  }
}

/// The AI mechanic as a bubble that floats over every screen.
///
/// Sits above the app's navigator (wire it through `MaterialApp.builder`,
/// with [navigatorKey] and [observer] on the same `MaterialApp`). Tapping
/// opens the chat about the last scan, or a general chat before any scan.
/// It can be dragged anywhere and settles against the nearest side.
///
/// It steps aside where it would be in the way or make no sense: before
/// sign-in, over a dialog or sheet, while the keyboard is up, and in the
/// chat itself.
class AiBubble extends StatefulWidget {
  const AiBubble({super.key, required this.child});

  final Widget child;

  static final navigatorKey = GlobalKey<NavigatorState>();
  static final observer = AiBubbleObserver();

  /// Forgets where the driver dragged it (tests start from the default).
  @visibleForTesting
  static void resetPosition() => _AiBubbleState._position = null;

  static const _hiddenOn = {
    AppRoutes.splash,
    AppRoutes.auth,
    AiMechanicScreen.routeName,
  };

  /// Whether the bubble shows over [route].
  static bool showsOver(Route<dynamic>? route) =>
      route != null &&
      route is! PopupRoute &&
      !_hiddenOn.contains(route.settings.name);

  @override
  State<AiBubble> createState() => _AiBubbleState();
}

class _AiBubbleState extends State<AiBubble> {
  static const _size = 58.0;
  static const _margin = 12.0;

  /// Top-left corner; null until first laid out (then bottom, end side).
  /// Static: the spot the driver chose survives rebuilds.
  static Offset? _position;
  bool _dragging = false;

  void _open() {
    final scan = AiScanStore.latest.value;
    AiBubble.navigatorKey.currentState?.push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: AiMechanicScreen.routeName),
        builder: (_) => scan == null
            ? AiMechanicScreen(
                vehicle: AiVehicle.of(OBDService.instance.lastVin),
                codes: const [],
                scanned: false,
              )
            : AiMechanicScreen(vehicle: scan.vehicle, codes: scan.codes),
      ),
    );
  }

  /// Keeps the bubble on screen, clear of the status bar and home
  /// indicator.
  Offset _clamp(Offset p, Size screen, EdgeInsets safe) {
    double fit(double v, double lo, double hi) => hi < lo ? lo : v.clamp(lo, hi);
    return Offset(
      fit(p.dx, _margin, screen.width - _size - _margin),
      fit(
        p.dy,
        safe.top + _margin,
        screen.height - safe.bottom - _size - _margin,
      ),
    );
  }

  /// Settles against whichever side is nearer.
  Offset _snap(Offset p, Size screen) => Offset(
    p.dx + _size / 2 < screen.width / 2
        ? _margin
        : screen.width - _size - _margin,
    p.dy,
  );

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final screen = media.size;
    final safe = media.padding;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // Bottom corner on the end side, above a bottom navigation bar.
    final start = Offset(
      rtl ? _margin : screen.width - _size - _margin,
      screen.height - safe.bottom - _size - 96,
    );
    final at = _clamp(_position ?? start, screen, safe);
    final keyboardUp = media.viewInsets.bottom > 0;

    return Stack(
      children: [
        widget.child,
        ValueListenableBuilder<Route<dynamic>?>(
          valueListenable: AiBubble.observer.top,
          builder: (context, top, _) {
            if (keyboardUp || !AiBubble.showsOver(top)) {
              return const SizedBox.shrink();
            }
            return AnimatedPositioned(
              duration: _dragging
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              left: at.dx,
              top: at.dy,
              child: GestureDetector(
                // Moves accumulate on the field, not on this build's
                // [at]: several can arrive before the next frame.
                onPanStart: (_) => setState(() {
                  _dragging = true;
                  _position = at;
                }),
                onPanUpdate: (d) => setState(
                  () => _position = _clamp(
                    (_position ?? at) + d.delta,
                    screen,
                    safe,
                  ),
                ),
                onPanEnd: (_) => setState(() {
                  _dragging = false;
                  _position = _snap(_position ?? at, screen);
                }),
                child: _BubbleFace(onTap: _open, size: _size),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _BubbleFace extends StatelessWidget {
  const _BubbleFace({required this.onTap, required this.size});

  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AiScan?>(
      valueListenable: AiScanStore.latest,
      builder: (context, scan, _) {
        final count = scan?.codes.length ?? 0;
        return Semantics(
          button: true,
          label: count > 0
              ? '${context.tr('ai_title')}, ${context.tr('ai_bubble_codes').replaceAll('{n}', '$count')}'
              : context.tr('ai_title'),
          excludeSemantics: true,
          child: SizedBox.square(
            dimension: size + 8,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Material(
                  key: const ValueKey('ai-bubble'),
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  elevation: 8,
                  shadowColor: AppColors.accentCyan.withValues(alpha: 0.5),
                  color: AppColors.accentCyan,
                  child: InkWell(
                    onTap: onTap,
                    child: SizedBox.square(
                      dimension: size,
                      child: const Icon(
                        Icons.auto_awesome_rounded,
                        color: AppColors.onAccent,
                        size: 28,
                      ),
                    ),
                  ),
                ),
                if (count > 0)
                  PositionedDirectional(
                    top: 0,
                    end: 0,
                    child: Container(
                      constraints: const BoxConstraints(
                        minWidth: 22,
                        minHeight: 22,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.statusCritical,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: AppColors.backgroundDark,
                          width: 2,
                        ),
                      ),
                      child: Text(
                        count > 99 ? '99+' : '$count',
                        style: TextStyle(
                          color: AppColors.white,
                          fontSize: 11.sp.clamp(10, 13),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
