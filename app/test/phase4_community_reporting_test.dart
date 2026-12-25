import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:app/data/datasources/api_remote_datasource.dart';
import 'package:app/features/reporting/hazard_report_sheet.dart';

class _FakeHttpClient extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest request) handler;

  _FakeHttpClient(this.handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    return handler(request);
  }
}

void main() {
  group('Phase 4 - Community Road-Hazard Reporting Widget Tests', () {
    testWidgets('HazardReportSheet renders all input elements and transparency notice', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: HazardReportSheet(),
          ),
        ),
      );

      // Verify Title
      expect(find.text('Report Road Hazard'), findsOneWidget);

      // Verify Trust & Safety Transparency Notice
      expect(
        find.textContaining('COMMUNITY REPORT NOTICE: Community submissions are unverified user evidence.'),
        findsOneWidget,
      );

      // Verify form fields
      expect(find.text('Hazard Type *'), findsOneWidget);
      expect(find.text('Pothole'), findsOneWidget); // Default hazard type
      expect(find.text('Location Coordinates *'), findsOneWidget);
      expect(find.text('Latitude'), findsOneWidget);
      expect(find.text('Longitude'), findsOneWidget);
      expect(find.text('Description *'), findsOneWidget);
      expect(find.text('Submit Hazard Report'), findsOneWidget);
    });

    testWidgets('HazardReportSheet client-side validation catches missing and invalid fields', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: HazardReportSheet(),
          ),
        ),
      );

      // Tap submit immediately
      await tester.tap(find.text('Submit Hazard Report'));
      await tester.pumpAndSettle();

      // Verify validation errors
      expect(find.text('Required'), findsNWidgets(2)); // lat and lng required
      expect(find.text('Please describe the hazard'), findsOneWidget);

      // Enter invalid latitude > 90
      await tester.enterText(find.byKey(const Key('hazard_lat_field')), '105.0');
      await tester.enterText(find.byKey(const Key('hazard_lng_field')), '73.4000');
      await tester.enterText(find.byKey(const Key('hazard_desc_field')), 'abc'); // < 5 chars

      await tester.tap(find.byKey(const Key('hazard_submit_button')));
      await tester.pumpAndSettle();

      expect(find.text('[-90, 90]'), findsOneWidget);
      expect(find.text('Description must be at least 5 characters'), findsOneWidget);
    });

    testWidgets('HazardReportSheet successful submission renders PENDING confirmation view', (tester) async {
      final fakeClient = _FakeHttpClient((request) async {
        final resBody = jsonEncode({
          'id': 'rep-1234-abcd',
          'latitude': 18.7750,
          'longitude': 73.3660,
          'hazard_type': 'WATERLOGGING',
          'severity': 'MEDIUM',
          'description': 'Water pooling in outer lane',
          'photo_url': null,
          'status': 'PENDING',
          'reported_at': '2026-10-23T11:45:00Z',
          'verified_at': null,
        });
        return http.StreamedResponse(
          Stream.value(utf8.encode(resBody)),
          201,
          headers: {'content-type': 'application/json'},
        );
      });

      final testApi = ApiRemoteDataSource(client: fakeClient);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HazardReportSheet(
              initialLat: 18.7750,
              initialLng: 73.3660,
              apiDataSource: testApi,
            ),
          ),
        ),
      );

      // Verify initial coordinates populated
      expect(find.text('18.775000'), findsOneWidget);
      expect(find.text('73.366000'), findsOneWidget);

      // Enter valid description
      await tester.enterText(
        find.byKey(const Key('hazard_desc_field')),
        'Water pooling in outer lane after heavy rains.',
      );

      // Submit
      await tester.tap(find.byKey(const Key('hazard_submit_button')));
      await tester.pumpAndSettle();

      // Verify success confirmation view
      expect(find.text('Hazard Report Submitted'), findsOneWidget);
      expect(find.text('STATUS: PENDING VERIFICATION'), findsOneWidget);
      expect(find.textContaining('It will be inspected by an authorized reviewer before inclusion on safety maps.'), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);
    });

    testWidgets('HazardReportSheet handles server error banner safely (e.g. rate limit 429)', (tester) async {
      final fakeClient = _FakeHttpClient((request) async {
        final resBody = jsonEncode({
          'detail': 'Rate limit exceeded: maximum 5 submissions per 10 minutes.',
        });
        return http.StreamedResponse(
          Stream.value(utf8.encode(resBody)),
          429,
          headers: {'content-type': 'application/json'},
        );
      });

      final testApi = ApiRemoteDataSource(client: fakeClient);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HazardReportSheet(
              initialLat: 18.7750,
              initialLng: 73.3660,
              apiDataSource: testApi,
            ),
          ),
        ),
      );

      await tester.enterText(
        find.byKey(const Key('hazard_desc_field')),
        'Excessive reporting attempt trigger.',
      );

      await tester.tap(find.byKey(const Key('hazard_submit_button')));
      await tester.pumpAndSettle();

      // Verify error banner is displayed
      expect(find.textContaining('Rate limit exceeded: maximum 5 submissions per 10 minutes.'), findsOneWidget);
    });
  });
}
