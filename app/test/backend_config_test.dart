import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:app/core/config/backend_config.dart';
import 'package:app/core/constants/api_constants.dart';

class _MockHttpClient extends http.BaseClient {
  final Future<http.Response> Function(http.Request request) handler;

  _MockHttpClient(this.handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await handler(request as http.Request);
    return http.StreamedResponse(
      Stream.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
    );
  }
}

void main() {
  setUp(() {
    BackendConfig.instance.resetToDefault();
  });

  tearDown(() {
    BackendConfig.instance.resetToDefault();
  });

  group('BackendConfig Centralized URL Configuration', () {
    test('Configures exact production root base URL without /api/v1', () {
      expect(BackendConfig.productionRootUrl, equals('https://prismas-deployment-1.onrender.com'));
      expect(ApiConstants.productionBaseUrl, equals('https://prismas-deployment-1.onrender.com'));
    });

    test('Configures local development base URL and Android emulator base URL', () {
      expect(BackendConfig.localRootUrl, equals('http://localhost:8000'));
      expect(BackendConfig.androidEmulatorRootUrl, equals('http://10.0.2.2:8000'));
      expect(ApiConstants.localBaseUrl, equals('http://localhost:8000'));
      expect(ApiConstants.androidEmulatorBaseUrl, equals('http://10.0.2.2:8000'));
    });

    test('Health endpoint is /health on the root base URL', () {
      expect(BackendConfig.confirmedHealthEndpoint, equals('/health'));
      expect(ApiConstants.health, equals('/health'));
      expect(BackendConfig.instance.healthUrl.endsWith('/health'), isTrue);
    });

    test('All functional API routes are prefixed with /api/v1 relative to baseUrl', () {
      expect(ApiConstants.apiV1, equals('/api/v1'));
      expect(ApiConstants.routes, equals('/api/v1/routes'));
      expect(ApiConstants.authLogin, equals('/api/v1/auth/login'));
      expect(ApiConstants.authRegister, equals('/api/v1/auth/register'));
      expect(ApiConstants.authLogout, equals('/api/v1/auth/logout'));
      expect(ApiConstants.authMe, equals('/api/v1/auth/me'));
      expect(ApiConstants.adminRiskSummary, equals('/api/v1/admin/risk-summary'));
      expect(ApiConstants.adminReports, equals('/api/v1/admin/reports'));
      expect(ApiConstants.geocodingSearch, equals('/api/v1/locations/search'));
      expect(ApiConstants.roadConditions, equals('/api/v1/road-conditions'));
      expect(ApiConstants.hotspots, equals('/api/v1/hotspots'));
      expect(ApiConstants.weather, equals('/api/v1/weather'));
    });
  });

  group('Backend Health Check & Fallback Logic', () {
    test('probeHealth returns true for 200 with healthy JSON status', () async {
      final mockClient = _MockHttpClient((request) async {
        expect(request.url.path, equals('/health'));
        return http.Response(
          jsonEncode({
            'status': 'healthy',
            'service': 'safe-route-backend',
            'version': '0.1.0',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final healthy = await BackendConfig.instance.probeHealth(
        'http://localhost:8000',
        client: mockClient,
      );
      expect(healthy, isTrue);
    });

    test('probeHealth returns false for non-200 or invalid status', () async {
      final mock404Client = _MockHttpClient((request) async {
        return http.Response('{"detail":"Not Found"}', 404);
      });

      final healthy = await BackendConfig.instance.probeHealth(
        'http://localhost:8000',
        client: mock404Client,
      );
      expect(healthy, isFalse);
    });

    test('probeHealth returns false for HTML error response with 200 code', () async {
      final mockHtmlClient = _MockHttpClient((request) async {
        return http.Response('<html><body>Cloudflare Error</body></html>', 200);
      });

      final healthy = await BackendConfig.instance.probeHealth(
        'https://prismas-deployment-1.onrender.com',
        client: mockHtmlClient,
      );
      expect(healthy, isFalse);
    });

    test('resolveAndSelectBackend prefers local backend when local is healthy', () async {
      final mockClient = _MockHttpClient((request) async {
        if (request.url.host == 'localhost' || request.url.host == '10.0.2.2') {
          return http.Response(
            jsonEncode({'status': 'healthy', 'service': 'optiroad-local'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('Not reachable', 500);
      });

      final selectedUrl = await BackendConfig.instance.resolveAndSelectBackend(
        forceRefresh: true,
        client: mockClient,
      );

      expect(BackendConfig.instance.currentEnvironment, equals(BackendEnvironment.local));
      expect(BackendConfig.instance.isHealthy, isTrue);
      expect(selectedUrl, equals(BackendConfig.instance.baseUrl));
    });

    test('resolveAndSelectBackend falls back to production when local backend fails', () async {
      final mockClient = _MockHttpClient((request) async {
        // Local fails
        if (request.url.host == 'localhost' || request.url.host == '10.0.2.2') {
          throw http.ClientException('Connection refused');
        }
        // Production succeeds
        if (request.url.host == 'prismas-deployment-1.onrender.com') {
          return http.Response(
            jsonEncode({'status': 'healthy', 'service': 'optiroad-prod'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('Not found', 404);
      });

      final selectedUrl = await BackendConfig.instance.resolveAndSelectBackend(
        forceRefresh: true,
        client: mockClient,
      );

      expect(BackendConfig.instance.currentEnvironment, equals(BackendEnvironment.production));
      expect(BackendConfig.instance.isHealthy, isTrue);
      expect(selectedUrl, equals('https://prismas-deployment-1.onrender.com'));
    });

    test('Custom runtime URL override takes priority and is cleanly normalized', () {
      BackendConfig.instance.setCustomBaseUrl('http://192.168.1.100:8000/api/v1/');
      expect(BackendConfig.instance.currentEnvironment, equals(BackendEnvironment.custom));
      expect(BackendConfig.instance.baseUrl, equals('http://192.168.1.100:8000'));
      expect(BackendConfig.instance.healthUrl, equals('http://192.168.1.100:8000/health'));
      expect(BackendConfig.instance.apiBaseUrl, equals('http://192.168.1.100:8000/api/v1'));
    });

    test('executeWithFallback catches connection closed error on local and retries against production', () async {
      // Set initially to local
      BackendConfig.instance.setCustomBaseUrl('http://127.0.0.1:8000');
      expect(BackendConfig.instance.baseUrl, equals('http://127.0.0.1:8000'));

      int attempts = 0;
      final result = await BackendConfig.instance.executeWithFallback((baseUrl) async {
        attempts++;
        if (baseUrl.contains('127.0.0.1')) {
          throw http.ClientException('Connection closed before full header was received uri=http://127.0.0.1:8000/api/v1/auth/login');
        }
        return http.Response('{"status":"ok"}', 200);
      });

      expect(attempts, equals(2));
      expect(result.statusCode, equals(200));
      expect(BackendConfig.instance.baseUrl, equals('https://prismas-deployment-1.onrender.com'));
      expect(BackendConfig.instance.currentEnvironment, equals(BackendEnvironment.production));
    });
  });
}
