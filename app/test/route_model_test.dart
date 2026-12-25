import 'package:flutter_test/flutter_test.dart';
import 'package:app/models/route_model.dart';
import 'package:app/models/section_model.dart';
import 'package:app/models/safety_model.dart';
import 'package:app/models/risk_model.dart';

void main() {
  group('RouteModel Tests', () {
    test('parses GeoJSON coordinate order correctly (lng,lat -> lat,lng)', () {
      final json = {
        'id': '11111111-1111-1111-1111-111111111111',
        'origin_lat': 18.5204,
        'origin_lng': 73.8567,
        'dest_lat': 18.9220,
        'dest_lng': 72.8347,
        'origin_name': 'Pune',
        'dest_name': 'Mumbai',
        'route_geometry': {
          'type': 'LineString',
          'coordinates': [
            [73.8567, 18.5204], // [lng, lat]
            [72.8347, 18.9220],
          ],
        },
        'distance_meters': 148500.0,
        'duration_seconds': 7200.0,
        'created_at': '2026-10-22T10:00:00Z',
      };

      final route = RouteModel.fromJson(json);

      expect(route.id, '11111111-1111-1111-1111-111111111111');
      expect(route.formattedDistance, '148.5 km');
      expect(route.formattedDuration, '2 hr 0 min');

      // Verify coordinate transformation
      expect(route.coordinates.length, 2);
      expect(route.coordinates[0].latitude, 18.5204);
      expect(route.coordinates[0].longitude, 73.8567);
      expect(route.coordinates[1].latitude, 18.9220);
      expect(route.coordinates[1].longitude, 72.8347);
    });
  });

  group('SectionModel & RiskModel Tests', () {
    test('maps UNASSESSED risk level properly without inventing scores', () {
      final json = {
        'id': 'sec-1',
        'section_index': 0,
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            [73.8567, 18.5204],
            [73.8600, 18.5250],
          ],
        },
        'road_name': 'Expressway Km 1',
        'length_meters': 1520.5,
        'risk_level': 'UNASSESSED',
        'risk_score': null,
        'risk_factors': [],
      };

      final section = SectionModel.fromJson(json);
      expect(section.sectionIndex, 0);
      expect(section.formattedLength, '1.52 km');
      expect(section.riskLevel, RiskLevel.unassessed);
      expect(section.riskLevel.displayName, 'Risk Not Assessed');
      expect(section.riskScore, isNull);
    });
  });

  group('SafetyModel Tests', () {
    test('parses ConsolidatedSafetyResponse with legal disclaimer and offline flag', () {
      final json = {
        'route_id': 'route-1',
        'analysis_id': 'analysis-1',
        'status': 'PARTIAL',
        'overall_risk_level': 'UNASSESSED',
        'overall_risk_score': null,
        'total_distance_meters': 148500.0,
        'total_duration_seconds': 7200.0,
        'total_sections': 1,
        'high_risk_sections': 0,
        'medium_risk_sections': 0,
        'low_risk_sections': 0,
        'unassessed_sections': 1,
        'sections': [
          {
            'id': 'sec-1',
            'section_index': 0,
            'geometry': {
              'type': 'LineString',
              'coordinates': [
                [73.8567, 18.5204],
                [73.8600, 18.5250],
              ],
            },
            'road_name': 'Expressway',
            'length_meters': 1500.0,
            'risk_level': 'UNASSESSED',
            'risk_score': null,
            'risk_factors': [],
          }
        ],
        'alerts': [],
        'data_freshness': {
          'status': 'FRESH',
          'fetched_at': '2026-10-22T10:00:00Z',
          'is_cached': false,
        },
        'legal_disclaimer': 'Advisory estimates only',
      };

      final safety = SafetyModel.fromJson(json, isOfflineCache: true);
      expect(safety.routeId, 'route-1');
      expect(safety.isCached, isTrue);
      expect(safety.isModelPending, isTrue);
      expect(safety.overallRiskLevel, RiskLevel.unassessed);
      expect(safety.sections.length, 1);
      expect(safety.legalDisclaimer, 'Advisory estimates only');
    });
  });
}
