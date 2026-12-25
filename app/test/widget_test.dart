import 'package:flutter_test/flutter_test.dart';
import 'package:app/main.dart';
import 'package:app/features/navigation/main_navigation_shell.dart';

void main() {
  testWidgets('OptiRoadApp smoke test with MainNavigationShell', (WidgetTester tester) async {
    // Build our app and trigger a frame.
    await tester.pumpWidget(const OptiRoadApp(home: MainNavigationShell()));
    await tester.pumpAndSettle();

    // Verify that the title and main UI components are present.
    expect(find.text('OptiRoad'), findsOneWidget);
    expect(find.text('Route Planning & Safety'), findsOneWidget);
    expect(find.text('Find Route'), findsOneWidget);
  });
}
