import 'package:app/models/risk_model.dart';
import 'package:app/models/section_model.dart';

class SafetyModel {
  final String routeId;
  final String analysisId;
  final String status; // PENDING, RUNNING, COMPLETED, PARTIAL, FAILED
  final RiskLevel overallRiskLevel;
  final double? overallRiskScore;
  final double totalDistanceMeters;
  final double totalDurationSeconds;
  final int totalSections;
  final int highRiskSections;
  final int mediumRiskSections;
  final int lowRiskSections;
  final int unassessedSections;
  final List<SectionModel> sections;
  final List<Map<String, dynamic>> alerts;
  final List<Map<String, dynamic>> hotspots;
  final List<Map<String, dynamic>> roadConditions;
  final List<Map<String, dynamic>> weather;
  final String dataFreshnessStatus;
  final DateTime fetchedAt;
  final bool isCached;
  final String legalDisclaimer;

  SafetyModel({
    required this.routeId,
    required this.analysisId,
    required this.status,
    required this.overallRiskLevel,
    this.overallRiskScore,
    required this.totalDistanceMeters,
    required this.totalDurationSeconds,
    required this.totalSections,
    required this.highRiskSections,
    required this.mediumRiskSections,
    required this.lowRiskSections,
    required this.unassessedSections,
    required this.sections,
    required this.alerts,
    required this.hotspots,
    required this.roadConditions,
    required this.weather,
    required this.dataFreshnessStatus,
    required this.fetchedAt,
    required this.isCached,
    required this.legalDisclaimer,
  });

  bool get isModelPending => overallRiskLevel == RiskLevel.unassessed;

  /// Returns the total length in meters of all sections with UNASSESSED risk level.
  double get unassessedDistanceMeters {
    double total = 0.0;
    for (final s in sections) {
      if (s.riskLevel == RiskLevel.unassessed) {
        total += s.lengthMeters;
      }
    }
    return total;
  }

  /// Returns unassessed distance formatted in kilometers.
  double get unassessedDistanceKm => unassessedDistanceMeters / 1000.0;

  factory SafetyModel.fromJson(Map<String, dynamic> json, {bool isOfflineCache = false}) {
    final rawSections = (json['sections'] as List<dynamic>?) ?? [];
    final seenIndices = <int>{};
    final seenIds = <String>{};
    final sections = <SectionModel>[];
    for (final s in rawSections) {
      if (s is Map<String, dynamic>) {
        final sec = SectionModel.fromJson(s);
        if (seenIds.contains(sec.id) || seenIndices.contains(sec.sectionIndex)) {
          continue;
        }
        seenIds.add(sec.id);
        seenIndices.add(sec.sectionIndex);
        sections.add(sec);
      }
    }

    final rawAlerts = (json['alerts'] as List<dynamic>?) ?? [];
    final alerts = rawAlerts.map((a) => a as Map<String, dynamic>).toList();

    final rawHotspots = (json['hotspots'] as List<dynamic>?) ?? [];
    final hotspots = rawHotspots.map((h) => h as Map<String, dynamic>).toList();

    final rawRoadConditions = (json['road_conditions'] as List<dynamic>?) ?? [];
    final roadConditions = rawRoadConditions.map((r) => r as Map<String, dynamic>).toList();

    final rawWeather = (json['weather'] as List<dynamic>?) ?? [];
    final weather = rawWeather.map((w) => w as Map<String, dynamic>).toList();

    final freshness = json['data_freshness'] as Map<String, dynamic>? ?? {};

    return SafetyModel(
      routeId: json['route_id'] as String? ?? '',
      analysisId: json['analysis_id'] as String? ?? '',
      status: json['status'] as String? ?? 'COMPLETED',
      overallRiskLevel: RiskLevel.fromString(json['overall_risk_level'] as String?),
      overallRiskScore: (json['overall_risk_score'] as num?)?.toDouble(),
      totalDistanceMeters: (json['total_distance_meters'] as num?)?.toDouble() ?? 0.0,
      totalDurationSeconds: (json['total_duration_seconds'] as num?)?.toDouble() ?? 0.0,
      totalSections: json['total_sections'] as int? ?? sections.length,
      highRiskSections: json['high_risk_sections'] as int? ?? 0,
      mediumRiskSections: json['medium_risk_sections'] as int? ?? 0,
      lowRiskSections: json['low_risk_sections'] as int? ?? 0,
      unassessedSections: json['unassessed_sections'] as int? ?? 0,
      sections: sections,
      alerts: alerts,
      hotspots: hotspots,
      roadConditions: roadConditions,
      weather: weather,
      dataFreshnessStatus: isOfflineCache ? 'OFFLINE' : (freshness['status'] as String? ?? 'FRESH'),
      fetchedAt: freshness['fetched_at'] != null
          ? DateTime.parse(freshness['fetched_at'] as String)
          : DateTime.now(),
      isCached: isOfflineCache || (freshness['is_cached'] as bool? ?? false),
      legalDisclaimer: json['legal_disclaimer'] as String? ??
          'Risk classifications and hazard alerts are advisory estimates based on historical and environmental records.',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'route_id': routeId,
      'analysis_id': analysisId,
      'status': status,
      'overall_risk_level': overallRiskLevel.name.toUpperCase(),
      'overall_risk_score': overallRiskScore,
      'total_distance_meters': totalDistanceMeters,
      'total_duration_seconds': totalDurationSeconds,
      'total_sections': totalSections,
      'high_risk_sections': highRiskSections,
      'medium_risk_sections': mediumRiskSections,
      'low_risk_sections': lowRiskSections,
      'unassessed_sections': unassessedSections,
      'sections': sections.map((s) => s.toJson()).toList(),
      'alerts': alerts,
      'hotspots': hotspots,
      'road_conditions': roadConditions,
      'weather': weather,
      'data_freshness': {
        'status': dataFreshnessStatus,
        'fetched_at': fetchedAt.toIso8601String(),
        'is_cached': isCached,
      },
      'legal_disclaimer': legalDisclaimer,
    };
  }
}
