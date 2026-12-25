import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/features/home/home_controller.dart';
import 'package:app/features/home/home_screen.dart';
import 'package:app/features/explore/explore_screen.dart';
import 'package:app/features/profile/profile_screen.dart';
import 'package:app/features/reporting/reports_screen.dart';
import 'package:app/features/navigation/main_navigation_shell.dart';
import 'package:app/features/route/route_controller.dart';
import 'package:app/features/route/widgets/weather_observation_card.dart';
import 'package:app/features/section/section_detail_sheet.dart';
import 'package:app/features/reporting/hazard_report_sheet.dart';
import 'package:app/models/route_model.dart';
import 'package:app/models/section_model.dart';
import 'package:app/models/risk_model.dart';
import 'package:app/models/safety_model.dart';

void main() {
  group('Narrow Layout & Overflow Regression Tests (320px, 360px, 400px logical width)', () {
    testWidgets('HomeScreen active route assessment card does not overflow on 320px screen with long route names', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final routeCtrl = RouteController();
      routeCtrl.currentRoute = RouteModel(
        id: 'test-route-1',
        originLat: 18.5204,
        originLng: 73.8567,
        destLat: 18.9894,
        destLng: 73.1276,
        originName: 'Pune Swargate Bus Station, Maharashtra, India',
        destName: 'Chhatrapati Shivaji Maharaj Terminus, Mumbai, Maharashtra, India',
        distanceMeters: 148500.0,
        durationSeconds: 10800.0,
        coordinates: const [
          LatLng(18.5204, 73.8567),
          LatLng(18.9894, 73.1276),
        ],
        createdAt: DateTime.now(),
      );

      routeCtrl.currentSafety = SafetyModel(
        routeId: 'test-route-1',
        analysisId: 'test-analysis-1',
        status: 'COMPLETED',
        overallRiskLevel: RiskLevel.unassessed,
        overallRiskScore: null,
        totalDistanceMeters: 148500.0,
        totalDurationSeconds: 10800.0,
        totalSections: 1,
        highRiskSections: 0,
        mediumRiskSections: 0,
        lowRiskSections: 0,
        unassessedSections: 1,
        sections: [],
        alerts: [],
        hotspots: [],
        roadConditions: [],
        weather: [],
        dataFreshnessStatus: 'FRESH',
        fetchedAt: DateTime.now(),
        isCached: false,
        legalDisclaimer: 'Disclaimer',
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => HomeController()),
            ChangeNotifierProvider.value(value: routeCtrl),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(body: HomeScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('UNASSESSED'), findsWidgets);
    });

    testWidgets('ExploreScreen does not overflow on 320px, 360px, and 400px screens', (WidgetTester tester) async {
      for (final width in [320.0, 360.0, 400.0]) {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => HomeController()),
              ChangeNotifierProvider(create: (_) => RouteController()),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const Scaffold(body: ExploreScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Explore Routes'), findsOneWidget);
        expect(find.text('Route Discovery & Inspection'), findsOneWidget);
      }
      tester.view.resetPhysicalSize();
    });

    testWidgets('ReportsScreen does not overflow on 320px, 360px, and 400px screens', (WidgetTester tester) async {
      for (final width in [320.0, 360.0, 400.0]) {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(body: ReportsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Community Reports'), findsOneWidget);
        expect(find.text('Road Condition Reporting'), findsOneWidget);
      }
      tester.view.resetPhysicalSize();
    });

    testWidgets('WeatherObservationCard with cached badge does not overflow on 320px screen', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final weatherData = [
        {
          'latitude': 18.75,
          'longitude': 73.40,
          'temperature_c': 24.5,
          'condition': 'Heavy Rain & Fog',
          'visibility_meters': 800.0,
          'precipitation_mm': 12.5,
          'wind_speed_kmh': 28.0,
          'recorded_at': DateTime.now().toIso8601String(),
        }
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: WeatherObservationCard(
                weather: weatherData,
                isOfflineCache: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Historical Weather Observation'), findsOneWidget);
      expect(find.text('Cached Open-Meteo'), findsOneWidget);
    });

    testWidgets('ProfileScreen with cache stats does not overflow on 320px screen', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const ProfileScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('System & Profile'), findsOneWidget);
    });

    testWidgets('SectionDetailSheet with multiple hazards does not overflow on 320px screen', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final section = SectionModel(
        id: 'sec-123',
        sectionIndex: 0,
        coordinates: const [
          LatLng(18.5204, 73.8567),
          LatLng(18.5300, 73.8600),
        ],
        roadName: 'Mumbai-Pune Expressway Western Ghats Mountain Section 1',
        lengthMeters: 1850.0,
        riskLevel: RiskLevel.high,
        riskScore: 0.85,
        riskFactors: [
          RiskFactorItem(type: 'SLOPE_STEEP', value: 14.2, weight: 0.35),
          RiskFactorItem(type: 'BLACKSPOT_INTERSECTION', value: 1.0, weight: 0.45),
          RiskFactorItem(type: 'ACCIDENT_CLUSTER_HIGH', value: 3.0, weight: 0.50),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: SectionDetailSheet(section: section),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Section 1 Detail'), findsOneWidget);
      expect(find.text('Risk Factors & Features'), findsOneWidget);
    });

    testWidgets('HazardReportSheet with keyboard-open constrained height (450px) does not overflow', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 450);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: HazardReportSheet(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Report Road Hazard'), findsOneWidget);
    });

    testWidgets('NavigationShell displays all 5 tabs without overflow on 320px screen', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => HomeController()),
            ChangeNotifierProvider(create: (_) => RouteController()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const MainNavigationShell(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      for (int i = 0; i < 5; i++) {
        expect(find.byKey(Key('bottom_nav_tab_$i')), findsOneWidget);
      }
    });
  });
}
