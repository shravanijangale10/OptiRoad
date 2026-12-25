import 'package:app/data/datasources/api_remote_datasource.dart';
import 'package:app/data/cache/database_helper.dart';
import 'package:app/models/safety_model.dart';
import 'package:app/models/risk_model.dart';
import 'package:app/models/section_model.dart';

class SafetyRepository {
  final ApiRemoteDataSource remoteDataSource;
  final DatabaseHelper databaseHelper;

  SafetyRepository({
    ApiRemoteDataSource? remoteDataSource,
    DatabaseHelper? databaseHelper,
  })  : remoteDataSource = remoteDataSource ?? ApiRemoteDataSource(),
        databaseHelper = databaseHelper ?? DatabaseHelper.instance;

  Future<SafetyModel> getSafety(String routeId) async {
    try {
      final remoteSafety = await remoteDataSource.fetchSafety(routeId);

      // Save to SQLite cache by composite route_id + analysis_id
      try {
        await databaseHelper.saveCachedSafety(
          routeId: remoteSafety.routeId,
          analysisId: remoteSafety.analysisId,
          data: remoteSafety.toJson(),
          status: remoteSafety.status,
        );
      } catch (_) {}

      return remoteSafety;
    } catch (e) {
      // Offline fallback: check cached safety assessment
      final cachedJson = await databaseHelper.getLatestCachedSafety(routeId);
      if (cachedJson != null) {
        final meta = cachedJson['_cached_metadata'] as Map<String, dynamic>?;
        final isLegacy = meta?['is_legacy'] as bool? ?? false;
        final expiresAtStr = meta?['expires_at'] as String?;
        final fetchedAtStr = meta?['fetched_at'] as String?;

        final now = DateTime.now().toUtc();
        final fetchedAt = fetchedAtStr != null ? DateTime.parse(fetchedAtStr).toUtc() : now;
        final expiresAt = expiresAtStr != null ? DateTime.parse(expiresAtStr).toUtc() : now;

        String freshnessTier;
        bool isExpired = false;

        // Exact 72-hour cutoff and legacy expiration check
        if (isLegacy || now.isAfter(expiresAt) || now.isAtSameMomentAs(expiresAt)) {
          freshnessTier = 'EXPIRED';
          isExpired = true;
        } else {
          final ageHours = now.difference(fetchedAt).inMinutes / 60.0;
          if (ageHours >= 2.0) {
            freshnessTier = 'STALE_CACHE';
          } else {
            freshnessTier = 'CACHED';
          }
        }

        final parsedModel = SafetyModel.fromJson(cachedJson, isOfflineCache: true);

        if (isExpired) {
          // Preserve Candidate C invariants on expired cache:
          // All risk scores null, risk level UNASSESSED, all sections UNASSESSED
          final unassessedSections = parsedModel.sections.map((s) => SectionModel(
            id: s.id,
            sectionIndex: s.sectionIndex,
            coordinates: s.coordinates,
            roadName: s.roadName,
            lengthMeters: s.lengthMeters,
            riskLevel: RiskLevel.unassessed,
            riskScore: null,
            riskFactors: s.riskFactors,
          )).toList();

          return SafetyModel(
            routeId: parsedModel.routeId,
            analysisId: parsedModel.analysisId,
            status: parsedModel.status,
            overallRiskLevel: RiskLevel.unassessed,
            overallRiskScore: null,
            totalDistanceMeters: parsedModel.totalDistanceMeters,
            totalDurationSeconds: parsedModel.totalDurationSeconds,
            totalSections: parsedModel.totalSections,
            highRiskSections: 0,
            mediumRiskSections: 0,
            lowRiskSections: 0,
            unassessedSections: parsedModel.totalSections,
            sections: unassessedSections,
            alerts: parsedModel.alerts,
            hotspots: parsedModel.hotspots,
            roadConditions: parsedModel.roadConditions,
            weather: parsedModel.weather,
            dataFreshnessStatus: 'EXPIRED',
            fetchedAt: parsedModel.fetchedAt,
            isCached: true,
            legalDisclaimer: 'Safety assessment expired (>72 hours old). Cannot be used for road safety evaluation. Please reconnect to refresh.',
          );
        }

        return SafetyModel(
          routeId: parsedModel.routeId,
          analysisId: parsedModel.analysisId,
          status: parsedModel.status,
          overallRiskLevel: parsedModel.overallRiskLevel,
          overallRiskScore: parsedModel.overallRiskScore,
          totalDistanceMeters: parsedModel.totalDistanceMeters,
          totalDurationSeconds: parsedModel.totalDurationSeconds,
          totalSections: parsedModel.totalSections,
          highRiskSections: parsedModel.highRiskSections,
          mediumRiskSections: parsedModel.mediumRiskSections,
          lowRiskSections: parsedModel.lowRiskSections,
          unassessedSections: parsedModel.unassessedSections,
          sections: parsedModel.sections,
          alerts: parsedModel.alerts,
          hotspots: parsedModel.hotspots,
          roadConditions: parsedModel.roadConditions,
          weather: parsedModel.weather,
          dataFreshnessStatus: freshnessTier,
          fetchedAt: parsedModel.fetchedAt,
          isCached: true,
          legalDisclaimer: parsedModel.legalDisclaimer,
        );
      }
      rethrow;
    }
  }
}
