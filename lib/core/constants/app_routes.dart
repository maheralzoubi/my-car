/// Application route path constants.
abstract final class AppRoutes {
  AppRoutes._();

  static const String splash = '/splash';
  static const String auth = '/auth';
  static const String home = '/home';
  static const String connectionscreen = '/connectionscreen';
  static const String dashboard = '/dashboard';
  static const String diagnosticCodes = '/diagnostic-codes';
  static const String codeDetail = '/code-detail';
  static const String solution = '/solution';
  static const String parentMode = '/parent-mode';
  static const String smartKey = '/smart-key';
  static const String history = '/history';
  static const String settings = '/settings';
  static const String videoTutorials = '/video-tutorials';
  static const String videoPlayer = '/video-player';
  static const String uploadVideo = '/upload-video';
  static const String profile = '/profile';
  static const String editProfile = '/edit-profile';
  static const String dtcLookup = '/dtc-lookup';

  // Mode selection hub
  static const String modeSelection = '/mode-selection';

  // Roadside assistance
  static const String roadside = '/roadside';

  // Dash cam settings
  static const String dashCamSettings = '/dash-cam-settings';

  // Maintenance tracker
  static const String maintenance = '/maintenance';

  // Live data graph
  static const String liveGraph = '/live-graph';

  // Battery & alternator test
  static const String batteryTest = '/battery-test';

  // Engine health (misfire counters, fuel-trim test)
  static const String engineHealth = '/engine-health';

  // Pre-purchase check
  static const String prePurchase = '/pre-purchase';
}
