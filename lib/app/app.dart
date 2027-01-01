import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../core/bloc/locale/locale_bloc.dart';
import '../core/bloc/locale/locale_state.dart';
import '../core/constants/app_routes.dart';
import '../core/constants/app_strings.dart';
import '../core/localization/app_localizations.dart';
import '../core/theme/app_theme.dart';
import '../modules/home/home_module.dart';
import '../modules/home/presentation/pages/aiMechanicScreen/ai_bubble.dart';
import '../modules/home/presentation/pages/diagnosticCodesScreen/code_detail_screen.dart';
import '../modules/home/presentation/pages/diagnosticCodesScreen/solution_screen.dart';
import '../modules/home/presentation/pages/dtc_lookup_page.dart';
import '../modules/home/presentation/pages/profileScreen/edit_profile_screen.dart';
import '../modules/home/presentation/pages/videoTutorialsScreen/upload_video_screen.dart';
import '../modules/home/presentation/pages/videoTutorialsScreen/video_player_screen.dart';
import '../modules/home/presentation/pages/modeSelectionScreen/mode_selection_screen.dart';
import '../modules/home/presentation/pages/liveGraphScreen/live_graph_screen.dart';
import '../modules/home/presentation/pages/maintenanceScreen/maintenance_screen.dart';
import '../modules/home/presentation/pages/batteryTestScreen/battery_test_screen.dart';
import '../modules/home/presentation/pages/engineHealthScreen/engine_health_screen.dart';
import '../modules/home/presentation/pages/prePurchaseScreen/pre_purchase_screen.dart';
import '../modules/home/presentation/pages/settingsScreen/dash_cam_settings_screen.dart';
import '../core/app_services.dart';
import '../modules/roadside/presentation/bloc/roadside_bloc.dart';
import '../modules/roadside/presentation/pages/roadside_home_screen.dart';

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return ScreenUtilInit(
      designSize: const Size(390, 844),
      minTextAdapt: true,
      splitScreenMode: true,
      child: BlocProvider<LocaleBloc>(
        create: (_) => LocaleBloc(),
        child: BlocBuilder<LocaleBloc, LocaleState>(
          builder: (context, localeState) {
            return MultiBlocProvider(
              providers: [
                ...HomeModule.providers,
                BlocProvider<RoadsideBloc>(
                  create: (_) => RoadsideBloc(AppServices.instance.roadsideRepository),
                ),
              ],
              child: MaterialApp(
                title: AppStrings.appName,
                debugShowCheckedModeBanner: false,
                // The AI mechanic bubble floats over every screen.
                navigatorKey: AiBubble.navigatorKey,
                navigatorObservers: [AiBubble.observer],
                builder: (context, child) =>
                    AiBubble(child: child ?? const SizedBox.shrink()),
                theme: AppTheme.dark,
                themeMode: ThemeMode.dark,
                locale: localeState.locale,
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                initialRoute: AppRoutes.splash,
                routes: {
                  AppRoutes.splash: (_) => HomeModule.splashPage,
                  AppRoutes.auth: (_) => HomeModule.authPage,
                  AppRoutes.home: (_) => HomeModule.homePage,
                  AppRoutes.connectionscreen: (_) => HomeModule.connectionPage,
                  AppRoutes.dashboard: (_) => HomeModule.dashboardPage,
                  AppRoutes.diagnosticCodes: (_) =>
                      HomeModule.diagnosticCodesPage,
                  AppRoutes.parentMode: (_) => HomeModule.parentModePage,
                  AppRoutes.smartKey: (_) => HomeModule.smartKeyPage,
                  AppRoutes.history: (_) => HomeModule.historyPage,
                  AppRoutes.settings: (_) => HomeModule.settingsPage,
                  AppRoutes.videoTutorials: (_) =>
                      HomeModule.videoTutorialsPage,
                  AppRoutes.videoPlayer: (context) =>
                      VideoPlayerScreen.fromContext(context),
                  AppRoutes.uploadVideo: (_) => const UploadVideoScreen(),
                  AppRoutes.profile: (_) => HomeModule.profilePage,
                  AppRoutes.editProfile: (_) => const EditProfileScreen(),
                  AppRoutes.dtcLookup: (_) => const DtcLookupPage(),
                  AppRoutes.modeSelection: (_) => const ModeSelectionScreen(),
                  AppRoutes.roadside: (_) => const RoadsideHomeScreen(),
                  AppRoutes.dashCamSettings: (_) => const DashCamSettingsScreen(),
                  AppRoutes.maintenance: (_) => const MaintenanceScreen(),
                  AppRoutes.liveGraph:   (_) => const LiveGraphScreen(),
                  AppRoutes.batteryTest: (_) => const BatteryTestScreen(),
                  AppRoutes.engineHealth: (_) => const EngineHealthScreen(),
                  AppRoutes.prePurchase: (_) => const PrePurchaseScreen(),
                  AppRoutes.codeDetail: (context) {
                    final args = ModalRoute.of(context)?.settings.arguments
                        as Map<String, dynamic>?;
                    return CodeDetailScreen(
                      code: args ?? <String, dynamic>{},
                    );
                  },
                  AppRoutes.solution: (context) {
                    final args = ModalRoute.of(context)?.settings.arguments
                        as Map<String, dynamic>?;
                    return SolutionScreen(code: args ?? <String, dynamic>{});
                  },
                },
              ),
            );
          },
        ),
      ),
    );
  }
}
