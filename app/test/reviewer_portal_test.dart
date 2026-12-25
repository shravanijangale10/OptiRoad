import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:app/data/datasources/api_remote_datasource.dart';
import 'package:app/features/profile/reviewer_portal_screen.dart';

class _FakeHttpClient extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest request) handler;

  _FakeHttpClient(this.handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    return handler(request);
  }
}

void main() {
  group('ReviewerPortalScreen Widget & Access Control Tests', () {
    testWidgets('Renders restricted area authentication form initially', (tester) async {
      final fakeClient = _FakeHttpClient((req) async {
        return http.StreamedResponse(
          Stream.value(utf8.encode('{}')),
          200,
        );
      });
      final api = ApiRemoteDataSource(client: fakeClient);

      await tester.pumpWidget(
        MaterialApp(
          home: ReviewerPortalScreen(apiDataSource: api),
        ),
      );

      expect(find.text('Reviewer & Admin Portal'), findsOneWidget);
      expect(find.text('Restricted Area'), findsOneWidget);
      expect(find.text('Reviewer Secret Key *'), findsOneWidget);
      expect(find.byKey(const Key('reviewer_key_field')), findsOneWidget);
      expect(find.byKey(const Key('reviewer_auth_submit_btn')), findsOneWidget);
    });

    testWidgets('Shows validation error if reviewer key is submitted empty', (tester) async {
      final fakeClient = _FakeHttpClient((req) async {
        return http.StreamedResponse(
          Stream.value(utf8.encode('{}')),
          200,
        );
      });
      final api = ApiRemoteDataSource(client: fakeClient);

      await tester.pumpWidget(
        MaterialApp(
          home: ReviewerPortalScreen(apiDataSource: api),
        ),
      );

      await tester.tap(find.byKey(const Key('reviewer_auth_submit_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Reviewer key cannot be empty'), findsOneWidget);
    });

    testWidgets('Shows server-enforced access denied when server returns 401 Unauthorized', (tester) async {
      final fakeClient = _FakeHttpClient((req) async {
        expect(req.headers['X-Reviewer-Key'], equals('wrong_key'));
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode({'detail': 'Invalid or missing reviewer authorization key.'}))),
          401,
          headers: {'content-type': 'application/json'},
        );
      });
      final api = ApiRemoteDataSource(client: fakeClient);

      await tester.pumpWidget(
        MaterialApp(
          home: ReviewerPortalScreen(apiDataSource: api),
        ),
      );

      await tester.enterText(find.byKey(const Key('reviewer_key_field')), 'wrong_key');
      await tester.tap(find.byKey(const Key('reviewer_auth_submit_btn')));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Access Denied: Invalid reviewer key.'),
        findsOneWidget,
      );
    });

    testWidgets('Successfully authenticates with valid key, renders real metrics and moderation items', (tester) async {
      String? lastModeratedStatus;
      String? lastModeratedReportId;

      final fakeClient = _FakeHttpClient((req) async {
        expect(req.headers['X-Reviewer-Key'], equals('valid_secret_key_123'));

        if (req.url.path.contains('/admin/risk-summary')) {
          final summaryJson = jsonEncode({
            'total_routes_analyzed': 142,
            'monitored_ghats_count': 5,
            'high_risk_cluster_count': 18,
            'verified_reports_count': 9,
            'average_risk_score': null,
          });
          return http.StreamedResponse(
            Stream.value(utf8.encode(summaryJson)),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else if (req.url.path.contains('/admin/reports') && req.method == 'GET') {
          final reportsJson = jsonEncode([
            {
              'id': 'rpt-uuid-001',
              'hazard_type': 'Pothole',
              'severity': 'HIGH',
              'description': 'Deep crater on westbound lane',
              'reported_at': '2026-10-24T03:00:00Z',
              'status': 'PENDING',
            }
          ]);
          return http.StreamedResponse(
            Stream.value(utf8.encode(reportsJson)),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else if (req.url.path.contains('/admin/reports/rpt-uuid-001/verification') && req.method == 'PATCH') {
          final bodyBytes = await req.finalize().toBytes();
          final bodyJson = jsonDecode(utf8.decode(bodyBytes));
          lastModeratedStatus = bodyJson['status_update'];
          lastModeratedReportId = 'rpt-uuid-001';
          return http.StreamedResponse(
            Stream.value(utf8.encode(jsonEncode({'status': 'success'}))),
            200,
            headers: {'content-type': 'application/json'},
          );
        }

        return http.StreamedResponse(
          Stream.value(utf8.encode('{}')),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final api = ApiRemoteDataSource(client: fakeClient);

      await tester.pumpWidget(
        MaterialApp(
          home: ReviewerPortalScreen(apiDataSource: api),
        ),
      );

      // Authenticate
      await tester.enterText(find.byKey(const Key('reviewer_key_field')), 'valid_secret_key_123');
      await tester.tap(find.byKey(const Key('reviewer_auth_submit_btn')));
      await tester.pumpAndSettle();

      // Check session banner
      expect(find.textContaining('Session Authenticated'), findsOneWidget);

      // Check database-backed metrics
      expect(find.text('142'), findsOneWidget); // Routes Analyzed
      expect(find.text('5'), findsOneWidget);   // Ghat Passes
      expect(find.text('18'), findsOneWidget);  // High-Risk Hotspots
      expect(find.text('9'), findsOneWidget);   // Verified Hazards

      // Check Candidate C Invariant Note
      expect(find.textContaining('Average Risk Score: null'), findsOneWidget);

      // Check Pending Hazard Report in queue
      expect(find.text('Pothole'), findsOneWidget);
      expect(find.text('Deep crater on westbound lane'), findsOneWidget);
      expect(find.text('Verify'), findsOneWidget);
      expect(find.text('Reject'), findsOneWidget);

      // Scroll Verify into view and tap
      await tester.ensureVisible(find.text('Verify'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Verify'));
      await tester.pumpAndSettle();

      expect(lastModeratedReportId, equals('rpt-uuid-001'));
      expect(lastModeratedStatus, equals('VERIFIED'));
    });

    testWidgets('ReviewerPortal renders without overflow at 320px narrow width', (tester) async {
      tester.binding.window.physicalSizeTestValue = const Size(320, 700);
      tester.binding.window.devicePixelRatioTestValue = 1.0;
      addTearDown(() {
        tester.binding.window.clearPhysicalSizeTestValue();
        tester.binding.window.clearDevicePixelRatioTestValue();
      });

      final fakeClient = _FakeHttpClient((req) async {
        final summaryJson = jsonEncode({
          'total_routes_analyzed': 99999,
          'monitored_ghats_count': 12,
          'high_risk_cluster_count': 45,
          'verified_reports_count': 88,
          'average_risk_score': null,
        });
        return http.StreamedResponse(
          Stream.value(utf8.encode(summaryJson)),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final api = ApiRemoteDataSource(client: fakeClient);

      await tester.pumpWidget(
        MaterialApp(
          home: ReviewerPortalScreen(apiDataSource: api),
        ),
      );

      // Authenticate
      await tester.enterText(find.byKey(const Key('reviewer_key_field')), 'valid_key');
      await tester.tap(find.byKey(const Key('reviewer_auth_submit_btn')));
      await tester.pumpAndSettle();

      // Zero exceptions / RenderFlex overflows expected
      expect(tester.takeException(), isNull);
    });

    testWidgets('Secret-key screen displays visible back button with accessible tooltip and arrow icon', (tester) async {
      final fakeClient = _FakeHttpClient((req) async {
        return http.StreamedResponse(Stream.value(utf8.encode('{}')), 200);
      });
      final api = ApiRemoteDataSource(client: fakeClient);

      await tester.pumpWidget(
        MaterialApp(
          home: ReviewerPortalScreen(apiDataSource: api),
        ),
      );

      final backBtn = find.byKey(const Key('reviewer_portal_back_btn'));
      expect(backBtn, findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);

      final iconBtn = tester.widget<IconButton>(backBtn);
      expect(iconBtn.tooltip, equals('Go back'));
    });

    testWidgets('Tapping back button navigates to actual previous route when one exists', (tester) async {
      final fakeClient = _FakeHttpClient((req) async {
        return http.StreamedResponse(Stream.value(utf8.encode('{}')), 200);
      });
      final api = ApiRemoteDataSource(client: fakeClient);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              return Scaffold(
                body: ElevatedButton(
                  key: const Key('open_portal_btn'),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ReviewerPortalScreen(apiDataSource: api),
                      ),
                    );
                  },
                  child: const Text('Open Portal'),
                ),
              );
            },
          ),
        ),
      );

      // Open portal from initial screen
      await tester.tap(find.byKey(const Key('open_portal_btn')));
      await tester.pumpAndSettle();

      expect(find.byType(ReviewerPortalScreen), findsOneWidget);
      expect(find.byKey(const Key('reviewer_portal_back_btn')), findsOneWidget);

      // Tap back button
      await tester.tap(find.byKey(const Key('reviewer_portal_back_btn')));
      await tester.pumpAndSettle();

      // Successfully returned to previous screen
      expect(find.byType(ReviewerPortalScreen), findsNothing);
      expect(find.byKey(const Key('open_portal_btn')), findsOneWidget);
    });

    testWidgets('PopScope and system back gesture safely pops when previous route exists', (tester) async {
      final fakeClient = _FakeHttpClient((req) async {
        return http.StreamedResponse(Stream.value(utf8.encode('{}')), 200);
      });
      final api = ApiRemoteDataSource(client: fakeClient);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              return Scaffold(
                body: ElevatedButton(
                  key: const Key('open_portal_btn'),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ReviewerPortalScreen(apiDataSource: api),
                      ),
                    );
                  },
                  child: const Text('Open Portal'),
                ),
              );
            },
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('open_portal_btn')));
      await tester.pumpAndSettle();
      expect(find.byType(ReviewerPortalScreen), findsOneWidget);

      // Simulate system back button / gesture via Navigator pop route
      final didPop = await tester.binding.handlePopRoute();
      expect(didPop, isTrue);
      await tester.pumpAndSettle();

      // Confirms popped back to previous screen
      expect(find.byType(ReviewerPortalScreen), findsNothing);
      expect(find.byKey(const Key('open_portal_btn')), findsOneWidget);
    });
  });
}
