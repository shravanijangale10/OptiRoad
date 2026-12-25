import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:sqflite/sqflite.dart';
import 'package:app/core/services/alert_sound_service.dart';
import 'package:app/core/theme/app_colors.dart';
import 'package:app/data/cache/database_helper.dart';
import 'package:app/data/cache/offline_tile_provider.dart';
import 'package:app/features/route/widgets/risk_overview_card.dart';
import 'package:app/features/route/widgets/section_list.dart';
import 'package:app/features/route/widgets/weather_observation_card.dart';
import 'package:app/models/risk_model.dart';
import 'package:app/models/safety_model.dart';
import 'package:app/models/section_model.dart';

class _InMemorySessionDb extends Fake implements Database {
  final Map<String, String> session = {};
  final Map<String, Map<String, dynamic>> tiles = {};
  final Map<String, Map<String, dynamic>> downloaded = {};

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) async {}

  @override
  Future<int> insert(
    String table,
    Map<String, Object?> values, {
    String? nullColumnHack,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    if (table == 'app_session') {
      session[values['key'] as String] = values['value'] as String;
    } else if (table == 'cached_map_tiles') {
      tiles[values['tile_key'] as String] = Map<String, dynamic>.from(values);
    } else if (table == 'downloaded_routes') {
      downloaded[values['route_id'] as String] = Map<String, dynamic>.from(values);
    }
    return 1;
  }

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async {
    if (table == 'app_session' && whereArgs != null && whereArgs.isNotEmpty) {
      final k = whereArgs.first as String;
      if (session.containsKey(k)) {
        return [{'key': k, 'value': session[k]}];
      }
    } else if (table == 'cached_map_tiles' && whereArgs != null && whereArgs.isNotEmpty) {
      final k = whereArgs.first as String;
      if (tiles.containsKey(k)) {
        return [tiles[k]!];
      }
    } else if (table == 'downloaded_routes') {
      if (whereArgs != null && whereArgs.isNotEmpty) {
        final k = whereArgs.first as String;
        return downloaded.containsKey(k) ? [downloaded[k]!] : [];
      }
      return downloaded.values.toList();
    }
    return [];
  }
}

SafetyModel _buildSafety({
  String analysisId = 'analysis-1',
  RiskLevel overall = RiskLevel.low,
  double? overallScore = 0.2,
  List<SectionModel>? sections,
  List<Map<String, dynamic>>? weather,
  List<Map<String, dynamic>>? alerts,
}) {
  return SafetyModel(
    routeId: 'route-1',
    analysisId: analysisId,
    status: 'COMPLETED',
    overallRiskLevel: overall,
    overallRiskScore: overallScore,
    totalDistanceMeters: 15000,
    totalDurationSeconds: 1200,
    totalSections: sections?.length ?? 3,
    highRiskSections: sections?.where((s) => s.riskLevel == RiskLevel.high).length ?? 0,
    mediumRiskSections: sections?.where((s) => s.riskLevel == RiskLevel.medium).length ?? 0,
    lowRiskSections: sections?.where((s) => s.riskLevel == RiskLevel.low).length ?? 3,
    unassessedSections: 0,
    sections: sections ??
        [
          SectionModel(
            id: 's1',
            sectionIndex: 0,
            coordinates: const [LatLng(18.5, 73.8), LatLng(18.51, 73.81)],
            roadName: 'Section 1',
            lengthMeters: 5000,
            riskLevel: RiskLevel.low,
            riskScore: 0.15,
            riskFactors: [],
          ),
          SectionModel(
            id: 's2',
            sectionIndex: 1,
            coordinates: const [LatLng(18.51, 73.81), LatLng(18.52, 73.82)],
            roadName: 'Section 2',
            lengthMeters: 5000,
            riskLevel: RiskLevel.medium,
            riskScore: 0.52,
            riskFactors: [],
          ),
          SectionModel(
            id: 's3',
            sectionIndex: 2,
            coordinates: const [LatLng(18.52, 73.82), LatLng(18.53, 73.83)],
            roadName: 'Section 3',
            lengthMeters: 5000,
            riskLevel: RiskLevel.high,
            riskScore: 0.88,
            riskFactors: [],
          ),
        ],
    alerts: alerts ?? [],
    hotspots: [],
    roadConditions: [],
    weather: weather ?? [],
    dataFreshnessStatus: 'FRESH',
    fetchedAt: DateTime.now().toUtc(),
    isCached: false,
    legalDisclaimer: 'Advisory only.',
  );
}

void main() {
  group('Requirement 1: Risk Classification & Indicators', () {
    testWidgets('RiskOverviewCard displays Green/Yellow/Red indicators and overall score', (tester) async {
      final safety = _buildSafety(overall: RiskLevel.high, overallScore: 0.72);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: RiskOverviewCard(safety: safety)),
        ),
      );

      expect(find.text('High Risk'), findsOneWidget);
      expect(find.text('Overall Route Risk Index'), findsOneWidget);
      expect(find.text('72%'), findsOneWidget);
      expect(find.text('Low (Green)'), findsOneWidget);
      expect(find.text('Medium (Yellow)'), findsOneWidget);
      expect(find.text('High (Red)'), findsOneWidget);
      expect(RiskLevel.low.color, AppColors.riskLow);
      expect(RiskLevel.medium.color, AppColors.riskMedium);
      expect(RiskLevel.high.color, AppColors.riskHigh);
    });

    testWidgets('SectionList displays Low, Medium, and High badges per section', (tester) async {
      final safety = _buildSafety(overall: RiskLevel.high);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SectionList(
              sections: safety.sections,
              onSectionSelected: (_) {},
            ),
          ),
        ),
      );

      expect(find.text('Low Risk'), findsOneWidget);
      expect(find.text('Medium Risk'), findsOneWidget);
      expect(find.text('High Risk'), findsOneWidget);
    });
  });

  group('Requirement 2: Visibility Warnings', () {
    testWidgets('WeatherObservationCard displays Low Visibility Warning (<1000m)', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: WeatherObservationCard(
              weather: [
                {
                  'temperature_c': 21.0,
                  'condition': 'Fog',
                  'precipitation_mm': 1.2,
                  'visibility_meters': 650.0,
                  'wind_speed_kmh': 14.0,
                }
              ],
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('low_visibility_banner')), findsOneWidget);
      expect(find.textContaining('LOW VISIBILITY WARNING (650m)'), findsOneWidget);
    });

    testWidgets('WeatherObservationCard displays Severe Visibility Alert (<200m)', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: WeatherObservationCard(
              weather: [
                {
                  'temperature_c': 19.0,
                  'condition': 'Dense Fog',
                  'precipitation_mm': 12.0,
                  'visibility_meters': 120.0,
                  'wind_speed_kmh': 25.0,
                }
              ],
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('severe_visibility_banner')), findsOneWidget);
      expect(find.textContaining('SEVERE VISIBILITY ALERT (120m)'), findsOneWidget);
    });
  });

  group('Requirement 3: Offline Navigation SQLite Caching', () {
    test('DatabaseHelper caches map tiles and downloaded route metadata', () async {
      final fakeDb = _InMemorySessionDb();
      DatabaseHelper.setDatabaseForTesting(fakeDb);

      final tileBytes = Uint8List.fromList([1, 2, 3, 4]);
      await DatabaseHelper.instance.saveMapTile(12, 2880, 1830, tileBytes);
      final loaded = await DatabaseHelper.instance.getMapTile(12, 2880, 1830);
      expect(loaded, equals(tileBytes));

      await DatabaseHelper.instance.saveDownloadedRouteMetadata(
        routeId: 'r-123',
        originName: 'Mumbai',
        destName: 'Pune',
        overallRiskLevel: 'MEDIUM',
        totalDistanceMeters: 148000,
        tileCount: 24,
      );
      expect(await DatabaseHelper.instance.isRouteDownloaded('r-123'), isTrue);
      final rows = await DatabaseHelper.instance.getDownloadedRoutes();
      expect(rows.length, 1);
      expect(rows.first['origin_name'], 'Mumbai');

      DatabaseHelper.setDatabaseForTesting(null);
    });

    test('OfflineCachedTileProvider collects valid OSM tile coordinates along route', () {
      final tiles = OfflineCachedTileProvider.collectRouteTileCoordinates(
        const [LatLng(19.0760, 72.8777), LatLng(18.5204, 73.8567)],
        minZoom: 10,
        maxZoom: 12,
      );
      expect(tiles, isNotEmpty);
      expect(tiles.any((t) => t.z == 10), isTrue);
    });
  });

  group('Requirement 5: Beeping Alerts with Duplicate Prevention & Mute', () {
    test('Beeps on High Risk and Severe Visibility, prevents duplicates, and respects mute', () async {
      final fakeDb = _InMemorySessionDb();
      DatabaseHelper.setDatabaseForTesting(fakeDb);

      int beepCount = 0;
      final service = AlertSoundService(
        databaseHelper: DatabaseHelper.instance,
        customBeepPlayer: () async {
          beepCount++;
        },
        cooldown: const Duration(seconds: 30),
      );

      final lowSafety = _buildSafety(
        analysisId: 'a-low',
        overall: RiskLevel.low,
        sections: [
          SectionModel(
            id: 's1',
            sectionIndex: 0,
            coordinates: const [LatLng(18.5, 73.8)],
            roadName: 'S1',
            lengthMeters: 1000,
            riskLevel: RiskLevel.low,
            riskFactors: [],
          ),
        ],
        weather: [
          {'visibility_meters': 8000.0}
        ],
      );
      expect(await service.evaluateAndBeep(lowSafety), isFalse);
      expect(beepCount, 0);

      final highSafety = _buildSafety(analysisId: 'a-high', overall: RiskLevel.high);
      final t0 = DateTime.utc(2026, 12, 7, 10, 0, 0);
      expect(await service.evaluateAndBeep(highSafety, now: t0), isTrue);
      expect(beepCount, 1);

      // Duplicate within cooldown -> suppressed
      expect(await service.evaluateAndBeep(highSafety, now: t0.add(const Duration(seconds: 5))), isFalse);
      expect(beepCount, 1);

      // Mute option suppresses beep even for new analysis with severe visibility
      await service.setMuted(true);
      final severeVisSafety = _buildSafety(
        analysisId: 'a-vis',
        overall: RiskLevel.medium,
        sections: [],
        weather: [
          {'visibility_meters': 100.0}
        ],
      );
      expect(await service.evaluateAndBeep(severeVisSafety, now: t0.add(const Duration(seconds: 10))), isFalse);
      expect(beepCount, 1);

      // Unmute allows beep for severe visibility
      await service.setMuted(false);
      expect(await service.evaluateAndBeep(severeVisSafety, now: t0.add(const Duration(seconds: 11))), isTrue);
      expect(beepCount, 2);

      DatabaseHelper.setDatabaseForTesting(null);
    });
  });
}

