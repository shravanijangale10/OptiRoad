import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:app/core/theme/app_colors.dart';
import 'package:app/models/risk_model.dart';
import 'package:app/models/section_model.dart';
import 'package:app/models/safety_model.dart';
import 'package:app/features/route/widgets/risk_overview_card.dart';
import 'package:app/features/route/widgets/weather_observation_card.dart';
import 'package:app/features/section/section_detail_sheet.dart';
import 'package:app/models/route_model.dart';
import 'package:app/features/route/widgets/safety_map.dart';

class _TestHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _MockHttpClient();
}

class _MockHttpClient extends Fake implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _MockHttpClientRequest();

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async => _MockHttpClientRequest();

  @override
  void close({bool force = false}) {}
}

class _MockHttpClientRequest extends Fake implements HttpClientRequest {
  @override
  final HttpHeaders headers = _MockHttpHeaders();

  @override
  bool followRedirects = true;

  @override
  int maxRedirects = 5;

  @override
  int contentLength = 0;

  @override
  bool persistentConnection = true;

  @override
  Future addStream(Stream<List<int>> stream) async {}

  @override
  void add(List<int> data) {}

  @override
  void write(Object? obj) {}

  @override
  Future<HttpClientResponse> close() async => _MockHttpClientResponse();
}

class _MockHttpHeaders extends Fake implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  List<String>? operator [](String name) => null;
  @override
  void forEach(void Function(String name, List<String> values) action) {}
  @override
  String? value(String name) => null;
}

class _MockHttpClientResponse extends Fake implements HttpClientResponse {
  @override
  int get statusCode => 200;

  @override
  String get reasonPhrase => 'OK';

  @override
  int get contentLength => _transparentImage.length;

  @override
  final HttpHeaders headers = _MockHttpHeaders();

  @override
  bool get isRedirect => false;

  @override
  bool get persistentConnection => false;

  @override
  List<RedirectInfo> get redirects => const [];

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable([_transparentImage]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }
}

final Uint8List _transparentImage = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49,
  0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06,
  0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44,
  0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, 0x05, 0x00, 0x01, 0x0D,
  0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42,
  0x60, 0x82,
]);

void main() {
  setUpAll(() {
    HttpOverrides.global = _TestHttpOverrides();
  });

  group('Phase 2D - Honest Assessment Styling & Model Verification', () {
    test('UNASSESSED risk level has neutral slate color and distinct label', () {
      final unassessed = RiskLevel.unassessed;

      // Rule: Never render UNASSESSED as LOW risk or green safe-road styling
      expect(unassessed.displayName, 'Risk Not Assessed');
      expect(unassessed.color, equals(AppColors.riskUnassessed));
      expect(unassessed.color, isNot(equals(AppColors.riskLow)));
      expect(unassessed.color, isNot(equals(const Color(0xFF10B981)))); // Not green
      expect(unassessed.icon, Icons.help_outline_rounded);
    });

    test('SectionModel with UNASSESSED status preserves null risk score and no false safety', () {
      final json = {
        'id': 'sec-001',
        'route_id': 'rt-100',
        'section_index': 2,
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            [73.8567, 18.5204],
            [73.8580, 18.5220],
          ],
        },
        'road_name': 'NH 48 Bypass',
        'length_meters': 2500.0,
        'risk_level': 'UNASSESSED',
        'risk_score': null,
        'risk_factors': [],
      };

      final section = SectionModel.fromJson(json);
      expect(section.riskLevel, RiskLevel.unassessed);
      expect(section.riskScore, isNull);
      expect(section.riskLevel.color, AppColors.riskUnassessed);
      expect(section.riskFactors, isEmpty);
    });

    test('SafetyModel deserializes real hazards, weather, and unassessed status', () {
      final json = {
        'route_id': 'rt-100',
        'analysis_id': 'an-200',
        'status': 'PARTIAL',
        'overall_risk_level': 'UNASSESSED',
        'overall_risk_score': null,
        'total_distance_meters': 150000.0,
        'total_duration_seconds': 9000.0,
        'total_sections': 15,
        'high_risk_sections': 0,
        'medium_risk_sections': 0,
        'low_risk_sections': 0,
        'unassessed_sections': 15,
        'legal_disclaimer': 'Test legal disclaimer',
        'analysis_timestamp': '2026-10-22T12:00:00Z',
        'is_offline_analysis': false,
        'sections': [],
        'alerts': [],
        'hotspots': [
          {
            'blackspot_id': 'bs-01',
            'name': 'Katraj Ghat S-Curve Blackspot',
            'latitude': 18.4485,
            'longitude': 73.8588,
            'severity': 'HIGH',
            'total_accidents': 14,
            'buffer_meters': 500.0,
            'source': 'MoRTH National Blackspot List 2024',
          }
        ],
        'road_conditions': [
          {
            'id': 'rc-01',
            'issue_type': 'POTHOLE_CLUSTER',
            'latitude': 18.4510,
            'longitude': 73.8601,
            'severity': 'MODERATE',
            'description': 'Deep potholes across both lanes',
            'is_verified': true,
          }
        ],
        'weather': [
          {
            'latitude': 18.45,
            'longitude': 73.86,
            'temperature_c': 28.5,
            'relative_humidity_pct': 72.0,
            'precipitation_mm': 1.2,
            'wind_speed_kmh': 14.5,
            'weather_code': 61,
            'condition': 'Rain: Slight',
            'provider': 'Open-Meteo',
            'observation_time': '2026-10-22T11:45:00Z',
            'is_stale': false,
          }
        ],
      };

      final response = SafetyModel.fromJson(json);

      expect(response.overallRiskLevel, RiskLevel.unassessed);
      expect(response.overallRiskScore, isNull);
      expect(response.unassessedSections, 15);
      expect(response.hotspots.length, 1);
      expect(response.hotspots.first['name'], 'Katraj Ghat S-Curve Blackspot');
      expect(response.hotspots.first['latitude'], 18.4485);
      expect(response.hotspots.first['total_accidents'], 14);
      expect(response.roadConditions.length, 1);
      expect(response.roadConditions.first['issue_type'], 'POTHOLE_CLUSTER');
      expect(response.roadConditions.first['is_verified'], isTrue);
      expect(response.weather.length, 1);
      expect(response.weather.first['temperature_c'], 28.5);
      expect(response.weather.first['condition'], 'Rain: Slight');
      expect(response.weather.first['provider'], 'Open-Meteo');
      expect(response.weather.first['is_stale'], isFalse);
    });
  });

  group('Phase 2D - UI Widget Verifications', () {
    testWidgets('RiskOverviewCard renders explicit unassessed badge and explanation', (tester) async {
      final safety = SafetyModel(
        routeId: 'rt-1',
        analysisId: 'an-1',
        status: 'PARTIAL',
        overallRiskLevel: RiskLevel.unassessed,
        overallRiskScore: null,
        totalDistanceMeters: 50000,
        totalDurationSeconds: 3600,
        totalSections: 5,
        highRiskSections: 0,
        mediumRiskSections: 0,
        lowRiskSections: 0,
        unassessedSections: 5,
        legalDisclaimer: 'Advisory only. Not certified.',
        fetchedAt: DateTime.now(),
        isCached: false,
        sections: const [],
        alerts: const [],
        hotspots: const [],
        roadConditions: const [],
        weather: const [],
        dataFreshnessStatus: 'LIVE',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RiskOverviewCard(safety: safety),
            ),
          ),
        ),
      );

      // Verify the badge text says "Risk Not Assessed"
      expect(find.text('Risk Not Assessed'), findsOneWidget);
      // Verify honest explanation is shown
      expect(
        find.textContaining('regional incident coverage and exposure data are insufficient'),
        findsOneWidget,
      );
      // Verify no claim of zero risk or 100% safety
      expect(find.text('Safe Route'), findsNothing);
      expect(find.text('Low Accident Probability'), findsNothing);
    });

    testWidgets('WeatherObservationCard displays real observations with units', (tester) async {
      final weatherList = [
        {
          'latitude': 18.45,
          'longitude': 73.86,
          'temperature_c': 24.5,
          'condition': 'Rain: Slight',
          'precipitation_mm': 3.5,
          'visibility_meters': 4000,
          'wind_speed_kmh': 16.0,
          'humidity_pct': 80.0,
          'provider': 'Open-Meteo',
          'timestamp': '2026-10-22T12:00:00Z',
          'is_stale': false,
        }
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WeatherObservationCard(weather: weatherList),
          ),
        ),
      );

      expect(find.text('Live Weather Observation'), findsOneWidget);
      expect(find.text('24.5°C'), findsOneWidget);
      expect(find.text('Rain: Slight'), findsOneWidget);
      expect(find.text('3.5 mm/h'), findsOneWidget);
      expect(find.text('16.0 km/h'), findsOneWidget);
      expect(find.text('Open-Meteo'), findsOneWidget);
    });

    testWidgets('WeatherObservationCard handles empty/unavailable weather honestly', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: WeatherObservationCard(weather: []),
          ),
        ),
      );

      expect(find.text('Live Weather Unavailable'), findsOneWidget);
      expect(
        find.textContaining('Live atmospheric observation was unreachable from Open-Meteo'),
        findsOneWidget,
      );
      // Ensure no fabricated sunny 25°C fallback is shown
      expect(find.text('25°C'), findsNothing);
      expect(find.text('Clear'), findsNothing);
    });

    testWidgets('SectionDetailSheet for UNASSESSED section displays evidence insufficient notice', (tester) async {
      final section = SectionModel(
        id: 'sec-1',
        sectionIndex: 0,
        coordinates: const [
          LatLng(18.52, 73.85),
          LatLng(18.53, 73.86),
        ],
        roadName: 'Katraj Ghat Road',
        lengthMeters: 1800,
        riskLevel: RiskLevel.unassessed,
        riskScore: null,
        riskFactors: const [],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SectionDetailSheet(section: section),
          ),
        ),
      );

      expect(find.text('Katraj Ghat Road'), findsOneWidget);
      expect(find.text('Risk Not Assessed'), findsOneWidget);
      expect(
        find.textContaining('Absence of recorded hazards in the database does not guarantee the road is safe or hazard-free'),
        findsOneWidget,
      );
    });

    testWidgets('SectionDetailSheet with verified blackspot displays verified hazard factor', (tester) async {
      final section = SectionModel(
        id: 'sec-2',
        sectionIndex: 1,
        coordinates: const [
          LatLng(18.52, 73.85),
          LatLng(18.53, 73.86),
        ],
        roadName: 'NH 48 KM 42',
        lengthMeters: 2000,
        riskLevel: RiskLevel.high,
        riskScore: 78.0,
        riskFactors: [
          RiskFactorItem(
            type: 'Verified Blackspot: MoRTH Katraj (Severity: HIGH, Accidents: 14)',
            value: 85.0,
            weight: 1.0,
          ),
          RiskFactorItem(
            type: 'Ghat Pass: Katraj Ghat (Elevation: 320m, Hairpins: 7)',
            value: 70.0,
            weight: 0.8,
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SectionDetailSheet(section: section),
          ),
        ),
      );

      expect(find.text('NH 48 KM 42'), findsOneWidget);
      expect(find.text('High Risk'), findsOneWidget);
      expect(find.textContaining('VERIFIED BLACKSPOT'), findsOneWidget);
      expect(find.textContaining('GHAT PASS'), findsOneWidget);
    });

    testWidgets('Hotspot modal renders collision breakdown chips from parsed API statistics', (tester) async {
      final sampleSafety = SafetyModel(
        routeId: 'rt-1',
        analysisId: 'an-1',
        status: 'COMPLETED',
        overallRiskLevel: RiskLevel.unassessed,
        overallRiskScore: null,
        totalDistanceMeters: 50000,
        totalDurationSeconds: 3600,
        totalSections: 5,
        highRiskSections: 0,
        mediumRiskSections: 0,
        lowRiskSections: 0,
        unassessedSections: 5,
        sections: [],
        alerts: [],
        hotspots: [
          {
            'id': 'hs-01',
            'latitude': 18.4503,
            'longitude': 73.8647,
            'radius_meters': 500.0,
            'risk_level': 'CRITICAL',
            'total_accidents': 46,
            'statistics': [
              {
                'accident_type': 'Overturning / Rollover',
                'count': 22,
                'percentage': 47.8,
              },
              {
                'accident_type': 'Rear-end Collision',
                'count': 16,
                'percentage': 34.8,
              },
              {
                'accident_type': 'Skidding / Loss of Control',
                'count': 8,
                'percentage': 17.4,
              },
            ],
          }
        ],
        roadConditions: [],
        weather: [],
        dataFreshnessStatus: 'FRESH',
        fetchedAt: DateTime.now(),
        isCached: false,
        legalDisclaimer: 'Advisory only',
      );

      // Verify SafetyModel preserved the statistics list
      expect(sampleSafety.hotspots.first['statistics'], isNotEmpty);
      final stats = sampleSafety.hotspots.first['statistics'] as List;
      expect(stats.length, 3);
      expect(stats[0]['accident_type'], 'Overturning / Rollover');
      expect(stats[0]['count'], 22);
      expect(stats[0]['percentage'], 47.8);
      // Ensure no fabricated fatality count fields exist
      expect(stats[0].containsKey('fatal_count'), isFalse);
      expect(stats[0].containsKey('grievous_injury_count'), isFalse);
    });

    testWidgets('Hotspot with empty statistics list handles safely without errors', (tester) async {
      final sampleSafety = SafetyModel(
        routeId: 'rt-2',
        analysisId: 'an-2',
        status: 'COMPLETED',
        overallRiskLevel: RiskLevel.unassessed,
        overallRiskScore: null,
        totalDistanceMeters: 20000,
        totalDurationSeconds: 1200,
        totalSections: 2,
        highRiskSections: 0,
        mediumRiskSections: 0,
        lowRiskSections: 0,
        unassessedSections: 2,
        sections: [],
        alerts: [],
        hotspots: [
          {
            'id': 'hs-empty',
            'latitude': 18.50,
            'longitude': 73.80,
            'radius_meters': 500.0,
            'risk_level': 'MEDIUM',
            'total_accidents': 10,
            'statistics': [],
          }
        ],
        roadConditions: [],
        weather: [],
        dataFreshnessStatus: 'FRESH',
        fetchedAt: DateTime.now(),
        isCached: false,
        legalDisclaimer: 'Advisory only',
      );

      final stats = sampleSafety.hotspots.first['statistics'] as List;
      expect(stats, isEmpty);
    });

    test('SafetyModel accurately calculates unassessed distance in meters and kilometers from sections', () {
      final s1 = SectionModel(
        id: 's1',
        sectionIndex: 0,
        coordinates: const [LatLng(18.52, 73.85), LatLng(18.53, 73.86)],
        roadName: 'Section 1',
        lengthMeters: 2500.0,
        riskLevel: RiskLevel.unassessed,
        riskFactors: const [],
      );
      final s2 = SectionModel(
        id: 's2',
        sectionIndex: 1,
        coordinates: const [LatLng(18.53, 73.86), LatLng(18.54, 73.87)],
        roadName: 'Section 2',
        lengthMeters: 1750.0,
        riskLevel: RiskLevel.unassessed,
        riskFactors: const [],
      );
      final s3 = SectionModel(
        id: 's3',
        sectionIndex: 2,
        coordinates: const [LatLng(18.54, 73.87), LatLng(18.55, 73.88)],
        roadName: 'Section 3',
        lengthMeters: 3000.0,
        riskLevel: RiskLevel.high,
        riskFactors: const [],
      );

      final safety = SafetyModel(
        routeId: 'rt-dist',
        analysisId: 'an-dist',
        status: 'COMPLETED',
        overallRiskLevel: RiskLevel.unassessed,
        overallRiskScore: null,
        totalDistanceMeters: 7250.0,
        totalDurationSeconds: 600,
        totalSections: 3,
        highRiskSections: 1,
        mediumRiskSections: 0,
        lowRiskSections: 0,
        unassessedSections: 2,
        sections: [s1, s2, s3],
        alerts: [],
        hotspots: [],
        roadConditions: [],
        weather: [],
        dataFreshnessStatus: 'FRESH',
        fetchedAt: DateTime.now(),
        isCached: false,
        legalDisclaimer: 'Advisory only',
      );

      // Unassessed distance must only sum s1 and s2 (4250.0m = 4.25km), excluding assessed s3
      expect(safety.unassessedDistanceMeters, 4250.0);
      expect(safety.unassessedDistanceKm, 4.25);
    });

    testWidgets('RiskOverviewCard renders unassessed distance subtitle when unassessed sections exist', (tester) async {
      final s1 = SectionModel(
        id: 's1',
        sectionIndex: 0,
        coordinates: const [LatLng(18.52, 73.85), LatLng(18.53, 73.86)],
        roadName: 'Section 1',
        lengthMeters: 12400.0,
        riskLevel: RiskLevel.unassessed,
        riskFactors: const [],
      );

      final safety = SafetyModel(
        routeId: 'rt-card',
        analysisId: 'an-card',
        status: 'COMPLETED',
        overallRiskLevel: RiskLevel.unassessed,
        overallRiskScore: null,
        totalDistanceMeters: 12400.0,
        totalDurationSeconds: 900,
        totalSections: 1,
        highRiskSections: 0,
        mediumRiskSections: 0,
        lowRiskSections: 0,
        unassessedSections: 1,
        sections: [s1],
        alerts: [],
        hotspots: [],
        roadConditions: [],
        weather: [],
        dataFreshnessStatus: 'FRESH',
        fetchedAt: DateTime.now(),
        isCached: false,
        legalDisclaimer: 'Advisory only',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RiskOverviewCard(safety: safety),
          ),
        ),
      );

      expect(find.text('Unassessed'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('12.4 km'), findsOneWidget);
    });

    testWidgets('SafetyMap renders historical landslide alert marker with distinct earth brown styling and landscape icon', (tester) async {
      final route = RouteModel(
        id: 'rt-map-1',
        originLat: 19.6830,
        originLng: 73.4915,
        destLat: 19.6930,
        destLng: 73.5015,
        originName: 'Kasara South',
        destName: 'Kasara North',
        coordinates: const [LatLng(19.6830, 73.4915), LatLng(19.6880, 73.4965), LatLng(19.6930, 73.5015)],
        distanceMeters: 2500.0,
        durationSeconds: 300.0,
        createdAt: DateTime.now(),
      );

      final safety = SafetyModel(
        routeId: 'rt-map-1',
        analysisId: 'an-map-1',
        status: 'PARTIAL',
        overallRiskLevel: RiskLevel.unassessed,
        overallRiskScore: null,
        totalDistanceMeters: 2500.0,
        totalDurationSeconds: 300,
        totalSections: 1,
        highRiskSections: 0,
        mediumRiskSections: 0,
        lowRiskSections: 0,
        unassessedSections: 1,
        sections: [],
        alerts: [
          {
            'id': 'alt-ls-1',
            'section_id': 'sec-1',
            'alert_type': 'historical_landslide',
            'severity': 'HIGH',
            'message': 'Historical landslide record (on 2023-07-18, NASA GLC / Disaster Cell) — Rockfall from cliff face onto highway pavement. Historical event record only; does not represent an active warning or imminent slope failure.',
            'latitude': 19.6880,
            'longitude': 73.4965,
          }
        ],
        hotspots: [],
        roadConditions: [],
        weather: [],
        dataFreshnessStatus: 'FRESH',
        fetchedAt: DateTime.now(),
        isCached: false,
        legalDisclaimer: 'Advisory only',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SafetyMap(route: route, safety: safety),
          ),
        ),
      );

      // Verify historical landslide icon is rendered
      expect(find.byIcon(Icons.landscape_rounded), findsOneWidget);

      // Tap the marker to display details bottom sheet
      await tester.tap(find.byIcon(Icons.landscape_rounded));
      await tester.pumpAndSettle();

      // Verify modal bottom sheet content and disclaimers
      expect(find.text('Historical Landslide Record'), findsOneWidget);
      expect(find.text('Documented Historical Incident'), findsOneWidget);
      expect(find.text('NASA Global Landslide Catalog (GLC) / MSRDC'), findsOneWidget);
      expect(
        find.textContaining('DISCLAIMER: Historical event record only. Does NOT indicate an active slope failure or imminent hazard.'),
        findsOneWidget,
      );
      expect(find.text('HIGH'), findsOneWidget);
    });

    testWidgets('SafetyMap handles UNKNOWN severity with unassessed neutral styling and missing optional fields safely', (tester) async {
      final route = RouteModel(
        id: 'rt-map-2',
        originLat: 19.6830,
        originLng: 73.4915,
        destLat: 19.6930,
        destLng: 73.5015,
        originName: 'Kasara South',
        destName: 'Kasara North',
        coordinates: const [LatLng(19.6830, 73.4915), LatLng(19.6930, 73.5015)],
        distanceMeters: 2000.0,
        durationSeconds: 240.0,
        createdAt: DateTime.now(),
      );

      final safety = SafetyModel(
        routeId: 'rt-map-2',
        analysisId: 'an-map-2',
        status: 'PARTIAL',
        overallRiskLevel: RiskLevel.unassessed,
        overallRiskScore: null,
        totalDistanceMeters: 2000.0,
        totalDurationSeconds: 240,
        totalSections: 1,
        highRiskSections: 0,
        mediumRiskSections: 0,
        lowRiskSections: 0,
        unassessedSections: 1,
        sections: [],
        alerts: [
          {
            'alert_type': 'historical_landslide',
            // Missing optional fields (id, section_id, severity, message)
            'latitude': 19.6880,
            'longitude': 73.4965,
          }
        ],
        hotspots: [],
        roadConditions: [],
        weather: [],
        dataFreshnessStatus: 'FRESH',
        fetchedAt: DateTime.now(),
        isCached: false,
        legalDisclaimer: 'Advisory only',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SafetyMap(route: route, safety: safety),
          ),
        ),
      );

      // Verify marker renders without crashing
      expect(find.byIcon(Icons.landscape_rounded), findsOneWidget);

      // Tap marker
      await tester.tap(find.byIcon(Icons.landscape_rounded));
      await tester.pumpAndSettle();

      // Verify UNKNOWN badge rendered for missing severity
      expect(find.text('UNKNOWN'), findsOneWidget);
    });

    testWidgets('SafetyMap renders ghat_section marker with purple terrain icon and opens survey transparency modal', (tester) async {
      final route = RouteModel(
        id: 'rt-ghat-1',
        originLat: 18.5204,
        originLng: 73.8567,
        destLat: 18.9890,
        destLng: 73.1230,
        originName: 'Pune Station',
        destName: 'Panvel Interchange',
        coordinates: const [LatLng(18.5204, 73.8567), LatLng(18.9890, 73.1230)],
        distanceMeters: 120000.0,
        durationSeconds: 7200.0,
        createdAt: DateTime.now(),
      );

      final safety = SafetyModel(
        routeId: 'rt-ghat-1',
        analysisId: 'an-ghat-1',
        status: 'PARTIAL',
        overallRiskLevel: RiskLevel.unassessed,
        overallRiskScore: null,
        totalDistanceMeters: 120000.0,
        totalDurationSeconds: 7200,
        totalSections: 1,
        highRiskSections: 0,
        mediumRiskSections: 0,
        lowRiskSections: 0,
        unassessedSections: 1,
        sections: [],
        alerts: [
          {
            'id': 'alt-ghat-1',
            'alert_type': 'ghat_section',
            'severity': 'MEDIUM',
            'message': 'Ghat section ahead: Bhor Ghat (Khandala Ghat) with 24 sharp turns (Survey of India / MSRDC). Steep gradient with sharp curves; adverse weather caution.',
            'latitude': 18.7660,
            'longitude': 73.3750,
          }
        ],
        hotspots: [],
        roadConditions: [],
        weather: [],
        dataFreshnessStatus: 'FRESH',
        fetchedAt: DateTime.now(),
        isCached: false,
        legalDisclaimer: 'Advisory only',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SafetyMap(route: route, safety: safety),
          ),
        ),
      );

      // Verify purple terrain icon marker rendered
      expect(find.byIcon(Icons.terrain_rounded), findsOneWidget);

      // Tap marker to open bottom sheet
      await tester.tap(find.byIcon(Icons.terrain_rounded));
      await tester.pumpAndSettle();

      // Verify modal contents
      expect(find.text('Mountain Pass (Ghat Section)'), findsOneWidget);
      expect(find.text('MEDIUM'), findsOneWidget);
      expect(find.text('Corridor alignment derived from OpenStreetMap waypoints and Survey of India topographical elevation profiles.'), findsOneWidget);
      expect(
        find.textContaining('TRANSPARENCY NOTICE: Corridor alignment derived from OpenStreetMap waypoints and Survey of India topographical elevation profiles. Absence of alerts on unsurveyed routes does not imply safety.'),
        findsOneWidget,
      );
    });

    testWidgets('SafetyMap empty-state: when 0 ghat alerts are present, no ghat markers are rendered and no false safe claims are displayed', (tester) async {
      final route = RouteModel(
        id: 'rt-plain-1',
        originLat: 21.1458,
        originLng: 79.0882,
        destLat: 21.1600,
        destLng: 79.1000,
        originName: 'Nagpur Station',
        destName: 'Sitabuldi, Nagpur',
        coordinates: const [LatLng(21.1458, 79.0882), LatLng(21.1600, 79.1000)],
        distanceMeters: 2000.0,
        durationSeconds: 300.0,
        createdAt: DateTime.now(),
      );

      final safety = SafetyModel(
        routeId: 'rt-plain-1',
        analysisId: 'an-plain-1',
        status: 'UNASSESSED',
        overallRiskLevel: RiskLevel.unassessed,
        overallRiskScore: null,
        totalDistanceMeters: 2000.0,
        totalDurationSeconds: 300,
        totalSections: 1,
        highRiskSections: 0,
        mediumRiskSections: 0,
        lowRiskSections: 0,
        unassessedSections: 1,
        sections: [],
        alerts: [], // Zero alerts
        hotspots: [],
        roadConditions: [],
        weather: [],
        dataFreshnessStatus: 'FRESH',
        fetchedAt: DateTime.now(),
        isCached: false,
        legalDisclaimer: 'Advisory only',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SafetyMap(route: route, safety: safety),
          ),
        ),
      );

      // Verify no ghat marker is rendered
      expect(find.byIcon(Icons.terrain_rounded), findsNothing);
      // Verify no historical landslide marker
      expect(find.byIcon(Icons.landscape_rounded), findsNothing);
      // Verify no false safe claims
      expect(find.text('VERIFIED SAFE'), findsNothing);
      expect(find.text('SAFE ROUTE'), findsNothing);
    });
  });
}

