import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/features/home/home_controller.dart';
import 'package:app/features/route/route_controller.dart';
import 'package:app/features/navigation/main_navigation_shell.dart';

Widget _createTestApp({int initialIndex = 0}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => HomeController()),
      ChangeNotifierProvider(create: (_) => RouteController()),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      home: MainNavigationShell(initialIndex: initialIndex),
    ),
  );
}

void main() {
  testWidgets('renders all 5 bottom navigation destinations with consistent labels and icons', (WidgetTester tester) async {
    await tester.pumpWidget(_createTestApp());
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsWidgets);
    expect(find.text('Explore'), findsOneWidget);
    expect(find.text('Safety'), findsOneWidget);
    expect(find.text('Reports'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);
  });

  testWidgets('Home tab displays reference mockup layout (Plan a route, Route assessment, Awaiting route selection)', (WidgetTester tester) async {
    await tester.pumpWidget(_createTestApp());
    await tester.pumpAndSettle();

    // Verify header branding
    expect(find.text('OPT IROAD'), findsOneWidget);
    expect(find.text('Your road safety companion'), findsOneWidget);

    // Verify Card 1: Plan a route
    expect(find.text('Plan a route'), findsOneWidget);
    expect(find.text('Choose your destination to inspect available road-safety evidence.'), findsOneWidget);
    expect(find.byKey(const Key('home_explore_routes_btn')), findsOneWidget);

    // Verify Card 2: Route assessment
    expect(find.text('Route assessment'), findsOneWidget);
    expect(find.text('Your assessment will appear here when a route is analyzed. Missing evidence is not proof of safety.'), findsOneWidget);
    expect(find.text('Awaiting route selection'), findsOneWidget);
  });

  testWidgets('tapping Explore routes CTA button on Home switches to Explore tab', (WidgetTester tester) async {
    await tester.pumpWidget(_createTestApp());
    await tester.pumpAndSettle();

    // Tap the 'Explore routes' button on Home tab
    await tester.tap(find.byKey(const Key('home_explore_routes_btn')));
    await tester.pumpAndSettle();

    // Verify Explore tab is now displayed
    expect(find.text('Route Discovery & Inspection'), findsOneWidget);
    expect(find.text('Choose starting point'), findsOneWidget);
    expect(find.text('Choose destination'), findsOneWidget);
    expect(find.text('Popular Regional Corridors'), findsOneWidget);
  });

  testWidgets('switching between all 5 bottom navigation tabs displays genuine activities', (WidgetTester tester) async {
    await tester.pumpWidget(_createTestApp());
    await tester.pumpAndSettle();

    // 1. Switch to Tab 1 (Explore)
    await tester.tap(find.byKey(const Key('bottom_nav_tab_1')));
    await tester.pumpAndSettle();
    expect(find.text('Route Discovery & Inspection'), findsOneWidget);

    // 2. Switch to Tab 2 (Safety)
    await tester.tap(find.byKey(const Key('bottom_nav_tab_2')));
    await tester.pumpAndSettle();
    expect(find.text('Safety Assessment'), findsOneWidget);
    expect(find.text('Awaiting Route Selection'), findsOneWidget);
    expect(find.text('Candidate C: Missing evidence is not proof of road safety.'), findsOneWidget);

    // 3. Switch to Tab 3 (Reports)
    await tester.tap(find.byKey(const Key('bottom_nav_tab_3')));
    await tester.pumpAndSettle();
    expect(find.text('Community Reports'), findsOneWidget);
    expect(find.text('Road Condition Reporting'), findsOneWidget);
    expect(find.text('Supported Hazard Types'), findsOneWidget);
    expect(find.byKey(const Key('reports_open_form_btn')), findsOneWidget);

    // 4. Switch to Tab 4 (Profile)
    await tester.tap(find.byKey(const Key('bottom_nav_tab_4')));
    await tester.pumpAndSettle();
    expect(find.text('System & Profile'), findsOneWidget);
    expect(find.text('Candidate C Safety Invariants'), findsOneWidget);
    expect(find.text('Local Offline SQLite Cache'), findsOneWidget);
    expect(find.text('Backend Diagnostics & PostGIS Health'), findsOneWidget);
    expect(find.byKey(const Key('profile_check_health_btn')), findsOneWidget);

    // 5. Switch back to Tab 0 (Home)
    await tester.tap(find.byKey(const Key('bottom_nav_tab_0')));
    await tester.pumpAndSettle();
    expect(find.text('Your road safety companion'), findsOneWidget);
  });

  testWidgets('state is preserved across tab switching (IndexedStack persistence)', (WidgetTester tester) async {
    final homeController = HomeController();
    final routeController = RouteController();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: homeController),
          ChangeNotifierProvider.value(value: routeController),
        ],
        child: const MaterialApp(
          home: MainNavigationShell(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Navigate to Explore tab
    await tester.tap(find.byKey(const Key('bottom_nav_tab_1')));
    await tester.pumpAndSettle();

    // Set origin in Explore tab
    homeController.setOrigin(18.5204, 73.8567, 'Pune Junction Central');
    await tester.pumpAndSettle();
    expect(find.text('Pune Junction Central'), findsOneWidget);

    // Switch to Home tab
    await tester.tap(find.byKey(const Key('bottom_nav_tab_0')));
    await tester.pumpAndSettle();
    expect(find.text('Your road safety companion'), findsOneWidget);

    // Switch to Reports tab
    await tester.tap(find.byKey(const Key('bottom_nav_tab_3')));
    await tester.pumpAndSettle();
    expect(find.text('Community Reports'), findsOneWidget);

    // Switch back to Explore tab
    await tester.tap(find.byKey(const Key('bottom_nav_tab_1')));
    await tester.pumpAndSettle();

    // Origin must be preserved!
    expect(find.text('Pune Junction Central'), findsOneWidget);
  });
}
