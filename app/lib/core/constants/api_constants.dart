import 'package:app/core/config/backend_config.dart';

class ApiConstants {
  // Live Render production backend base URL (without /api/v1 suffix)
  static const String productionBaseUrl = 'https://prismas-deployment-1.onrender.com';

  // Local development backend base URLs
  static const String localBaseUrl = 'http://localhost:8000';
  static const String androidEmulatorBaseUrl = 'http://10.0.2.2:8000';

  /// Centralized active backend base URL (e.g. http://localhost:8000 or https://prismas-deployment-1.onrender.com)
  static String get baseUrl => BackendConfig.instance.baseUrl;

  /// Root host URL (synonym for baseUrl)
  static String get rootUrl => BackendConfig.instance.activeRootUrl;

  /// Confirmed server health endpoint (e.g. http://localhost:8000/health)
  static String get healthUrl => BackendConfig.instance.healthUrl;

  /// Underlying BackendConfig instance
  static BackendConfig get config => BackendConfig.instance;

  // Root-level Endpoints
  static const String health = '/health';

  // API v1 Endpoints (relative to baseUrl)
  static const String apiV1 = '/api/v1';
  static const String routes = '/api/v1/routes';
  static const String geocodingSearch = '/api/v1/locations/search';
  static const String hotspots = '/api/v1/hotspots';
  static const String weather = '/api/v1/weather';
  static const String roadConditions = '/api/v1/road-conditions';
  static const String authRegister = '/api/v1/auth/register';
  static const String authLogin = '/api/v1/auth/login';
  static const String authLogout = '/api/v1/auth/logout';
  static const String authMe = '/api/v1/auth/me';
  static const String adminRiskSummary = '/api/v1/admin/risk-summary';
  static const String adminReports = '/api/v1/admin/reports';

  // Tile Server
  static const String osmTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const String userAgentPackage = 'com.optiroad.app';
}
