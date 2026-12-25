import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

enum BackendEnvironment {
  local,
  production,
  custom,
}

/// Centralized Backend Configuration and Availability Resolver for OptiRoad.
///
/// Supports platform-aware local development (Android emulator 10.0.2.2,
/// iOS simulator / desktop localhost) and production fallback on Render.
class BackendConfig {
  static final BackendConfig _instance = BackendConfig._internal();
  static BackendConfig get instance => _instance;

  // Confirmed starting endpoints
  static const String localRootUrl = 'http://localhost:8000';
  static const String androidEmulatorRootUrl = 'http://10.0.2.2:8000';
  static const String productionRootUrl = 'https://prismas-deployment-1.onrender.com';
  static const String confirmedHealthEndpoint = '/health';
  static const String apiPrefix = '/api/v1';

  // Dart environment variable override
  static const String _envCustomBaseUrl = String.fromEnvironment('API_BASE_URL');

  String? _runtimeCustomOverride;
  String _activeRootUrl;
  BackendEnvironment _currentEnvironment;
  bool _isHealthy = false;
  DateTime? _lastResolved;

  BackendConfig._internal()
      : _activeRootUrl = _computeInitialRoot(),
        _currentEnvironment = _computeInitialEnvironment();

  static String _computeInitialRoot() {
    if (_envCustomBaseUrl.isNotEmpty) {
      return _normalizeRootUrl(_envCustomBaseUrl);
    }
    if (kReleaseMode) {
      return productionRootUrl;
    }
    return defaultLocalRootUrl;
  }

  static BackendEnvironment _computeInitialEnvironment() {
    if (_envCustomBaseUrl.isNotEmpty) {
      return BackendEnvironment.custom;
    }
    if (kReleaseMode) {
      return BackendEnvironment.production;
    }
    return BackendEnvironment.local;
  }

  /// Platform-aware local development host URL.
  /// - Android emulator uses 10.0.2.2
  /// - iOS Simulator, Desktop, Web use localhost
  static String get defaultLocalRootUrl {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return androidEmulatorRootUrl;
    }
    return localRootUrl;
  }

  /// Active backend base host URL (e.g. http://localhost:8000 or https://prismas-deployment-1.onrender.com)
  String get activeRootUrl => _activeRootUrl;

  /// Active backend base URL (e.g. http://localhost:8000 or https://prismas-deployment-1.onrender.com)
  String get baseUrl => _activeRootUrl;

  /// Active API v1 URL (e.g. http://localhost:8000/api/v1)
  String get apiBaseUrl => '$_activeRootUrl$apiPrefix';

  /// Confirmed health endpoint URL (e.g. http://localhost:8000/health)
  String get healthUrl => '$_activeRootUrl$confirmedHealthEndpoint';

  /// Current environment mode
  BackendEnvironment get currentEnvironment => _currentEnvironment;

  /// Health state from the most recent resolution/probe
  bool get isHealthy => _isHealthy;

  /// Timestamp of the last backend resolution
  DateTime? get lastResolved => _lastResolved;

  /// Allows runtime programmatic override (e.g. for physical device LAN testing)
  void setCustomBaseUrl(String? customUrl) {
    if (customUrl != null && customUrl.trim().isNotEmpty) {
      _runtimeCustomOverride = _normalizeRootUrl(customUrl);
      _activeRootUrl = _runtimeCustomOverride!;
      _currentEnvironment = BackendEnvironment.custom;
    } else {
      _runtimeCustomOverride = null;
      _activeRootUrl = _computeInitialRoot();
      _currentEnvironment = _computeInitialEnvironment();
    }
    _lastResolved = null;
  }

  /// Resets configuration to defaults (useful in tests)
  void resetToDefault() {
    _runtimeCustomOverride = null;
    _activeRootUrl = _computeInitialRoot();
    _currentEnvironment = _computeInitialEnvironment();
    _isHealthy = false;
    _lastResolved = null;
  }

  /// When a connection exception occurs against the local backend,
  /// immediately switch active URL to production so operations succeed.
  void switchToProduction() {
    _activeRootUrl = productionRootUrl;
    _currentEnvironment = BackendEnvironment.production;
    _isHealthy = true;
    _lastResolved = DateTime.now();
  }

  /// Whether the current active URL is a local URL (localhost, 127.0.0.1, or 10.0.2.2)
  bool get isLocalActive {
    return _activeRootUrl.contains('localhost') ||
        _activeRootUrl.contains('127.0.0.1') ||
        _activeRootUrl.contains('10.0.2.2');
  }

  /// Tests if an error is a transport/connection failure rather than an HTTP business response.
  static bool isConnectionFailure(dynamic error) {
    if (error is http.ClientException) return true;
    final errStr = error.toString().toLowerCase();
    return errStr.contains('connection closed') ||
        errStr.contains('connection refused') ||
        errStr.contains('socketexception') ||
        errStr.contains('timeoutexception') ||
        errStr.contains('network is unreachable') ||
        errStr.contains('failed host lookup') ||
        errStr.contains('clientconnection') ||
        errStr.contains('client exception') ||
        errStr.contains('handshake');
  }

  /// Executes an HTTP operation with automatic fallback from local to production
  /// if a connection failure occurs against the local backend.
  Future<http.Response> executeWithFallback(
    Future<http.Response> Function(String baseUrl) requestFn,
  ) async {
    final currentBase = baseUrl;
    try {
      return await requestFn(currentBase);
    } catch (e) {
      // If the active backend is local and connection failed, fall back to production immediately
      if (isLocalActive && isConnectionFailure(e)) {
        switchToProduction();
        return await requestFn(baseUrl);
      }
      rethrow;
    }
  }

  /// Normalizes any input URL to its root host (stripping trailing slashes and /api/v1)
  static String _normalizeRootUrl(String url) {
    var clean = url.trim();
    while (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    if (clean.endsWith('/api/v1')) {
      clean = clean.substring(0, clean.length - '/api/v1'.length);
    }
    return clean;
  }

  /// Performs a safe, lightweight GET request to the health endpoint.
  /// Returns true only if the server returns HTTP 200 with valid health JSON.
  Future<bool> probeHealth(
    String rootUrl, {
    http.Client? client,
    Duration timeout = const Duration(milliseconds: 2500),
  }) async {
    final httpClient = client ?? http.Client();
    try {
      final healthUri = Uri.parse('$rootUrl$confirmedHealthEndpoint');
      final response = await httpClient.get(healthUri).timeout(timeout);

      if (response.statusCode == 200) {
        try {
          final decoded = jsonDecode(response.body);
          if (decoded is Map<String, dynamic>) {
            final status = decoded['status']?.toString().toLowerCase();
            return status == 'healthy' || status == 'online' || status == 'ok';
          }
        } catch (_) {
          return false;
        }
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      if (client == null) {
        httpClient.close();
      }
    }
  }

  /// Resolves the optimal backend according to the local-first fallback strategy:
  /// 1. If explicit custom URL is provided, use it.
  /// 2. In release mode, enforce production URL (block cleartext loopbacks).
  /// 3. In debug mode:
  ///    a. Probe local backend (with bounded timeout). If healthy, use local.
  ///    b. If local fails, probe production backend. If healthy, use production.
  ///    c. If neither is healthy, preserve local/last selection and set isHealthy = false.
  /// 4. Centralized results are cached for [cacheTtl] to prevent probing before each request.
  Future<String> resolveAndSelectBackend({
    bool forceRefresh = false,
    http.Client? client,
    Duration cacheTtl = const Duration(seconds: 60),
    Duration localTimeout = const Duration(milliseconds: 2000),
    Duration productionTimeout = const Duration(milliseconds: 3500),
  }) async {
    // 1. Explicit override
    if (_runtimeCustomOverride != null && _runtimeCustomOverride!.isNotEmpty) {
      _activeRootUrl = _runtimeCustomOverride!;
      _currentEnvironment = BackendEnvironment.custom;
      _isHealthy = true;
      _lastResolved = DateTime.now();
      return baseUrl;
    }

    if (_envCustomBaseUrl.isNotEmpty) {
      if (kReleaseMode &&
          (_envCustomBaseUrl.contains('localhost') ||
              _envCustomBaseUrl.contains('127.0.0.1') ||
              _envCustomBaseUrl.contains('10.0.2.2'))) {
        throw StateError(
          'Invalid production API configuration: API_BASE_URL cannot point to localhost or loopback in release mode: $_envCustomBaseUrl',
        );
      }
      _activeRootUrl = _normalizeRootUrl(_envCustomBaseUrl);
      _currentEnvironment = BackendEnvironment.custom;
      _isHealthy = true;
      _lastResolved = DateTime.now();
      return baseUrl;
    }

    // 2. Release mode enforces production HTTPS
    if (kReleaseMode) {
      _activeRootUrl = productionRootUrl;
      _currentEnvironment = BackendEnvironment.production;
      _isHealthy = true;
      _lastResolved = DateTime.now();
      return baseUrl;
    }

    // 3. Check short-lived cache to avoid redundant probes
    final now = DateTime.now();
    if (!forceRefresh && _lastResolved != null && now.difference(_lastResolved!) < cacheTtl) {
      return baseUrl;
    }

    // 4. Probe local backend first
    final candidateLocal = defaultLocalRootUrl;
    final localHealthy = await probeHealth(
      candidateLocal,
      client: client,
      timeout: localTimeout,
    );

    if (localHealthy) {
      _activeRootUrl = candidateLocal;
      _currentEnvironment = BackendEnvironment.local;
      _isHealthy = true;
      _lastResolved = now;
      return baseUrl;
    }

    // 5. Local failed -> Fallback to production
    final prodHealthy = await probeHealth(
      productionRootUrl,
      client: client,
      timeout: productionTimeout,
    );

    if (prodHealthy) {
      _activeRootUrl = productionRootUrl;
      _currentEnvironment = BackendEnvironment.production;
      _isHealthy = true;
      _lastResolved = now;
      return baseUrl;
    }

    // 6. Neither backend is healthy: retain platform local URL, flag as unhealthy
    _activeRootUrl = candidateLocal;
    _currentEnvironment = BackendEnvironment.local;
    _isHealthy = false;
    _lastResolved = now;
    return baseUrl;
  }
}
