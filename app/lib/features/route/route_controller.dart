import 'package:flutter/material.dart';
import 'package:app/core/services/alert_sound_service.dart';
import 'package:app/data/cache/database_helper.dart';
import 'package:app/data/cache/offline_tile_provider.dart';
import 'package:app/data/repositories/route_repository.dart';
import 'package:app/data/repositories/safety_repository.dart';
import 'package:app/models/route_model.dart';
import 'package:app/models/safety_model.dart';
import 'package:app/models/section_model.dart';

enum RouteScreenState {
  idle,
  loadingRoute,
  routeReady,
  analyzing,
  loaded,
  error,
}

class RouteController extends ChangeNotifier {
  final RouteRepository routeRepository;
  final SafetyRepository safetyRepository;
  final AlertSoundService alertSoundService;

  RouteController({
    RouteRepository? routeRepository,
    SafetyRepository? safetyRepository,
    AlertSoundService? alertSoundService,
  })  : routeRepository = routeRepository ?? RouteRepository(),
        safetyRepository = safetyRepository ?? SafetyRepository(),
        alertSoundService = alertSoundService ?? AlertSoundService() {
    this.alertSoundService.addListener(_onAlertSoundChanged);
  }

  void _onAlertSoundChanged() {
    notifyListeners();
  }

  @override
  void dispose() {
    alertSoundService.removeListener(_onAlertSoundChanged);
    super.dispose();
  }

  RouteScreenState state = RouteScreenState.idle;
  RouteModel? currentRoute;
  SafetyModel? currentSafety;
  SectionModel? selectedSection;
  String? errorMessage;
  bool isRefreshing = false;
  bool isDownloadingOffline = false;
  double offlineDownloadProgress = 0.0;
  bool isCurrentRouteDownloaded = false;

  bool get isAlertsMuted => alertSoundService.isMuted;

  Future<void> toggleAlertsMute() async {
    await alertSoundService.toggleMute();
  }

  int _generation = 0;

  void selectSection(SectionModel? section) {
    selectedSection = section;
    notifyListeners();
  }

  Future<void> calculateRoute({
    required double originLat,
    required double originLng,
    required double destLat,
    required double destLng,
    String? originName,
    String? destName,
  }) async {
    final gen = ++_generation;
    state = RouteScreenState.loadingRoute;
    errorMessage = null;
    currentSafety = null;
    selectedSection = null;
    notifyListeners();

    try {
      final route = await routeRepository.createRoute(
        originLat: originLat,
        originLng: originLng,
        destLat: destLat,
        destLng: destLng,
        originName: originName,
        destName: destName,
      );

      if (_generation != gen) return; // Discard stale request

      currentRoute = route;
      state = RouteScreenState.routeReady;
    } catch (e) {
      if (_generation != gen) return;
      errorMessage = 'Failed to calculate driving route: ${e.toString()}';
      state = RouteScreenState.error;
    } finally {
      notifyListeners();
    }
  }

  Future<void> analyzeSafety() async {
    if (currentRoute == null) return;
    final gen = ++_generation;

    if (currentSafety != null) {
      isRefreshing = true;
    } else {
      state = RouteScreenState.analyzing;
    }
    notifyListeners();

    try {
      // Step 1: Trigger pipeline on backend
      await routeRepository.triggerAnalysis(currentRoute!.id);
      if (_generation != gen) return;

      // Step 2: Fetch consolidated safety response
      final safety = await safetyRepository.getSafety(currentRoute!.id);
      if (_generation != gen) return;

      currentSafety = safety;
      state = RouteScreenState.loaded;
      isCurrentRouteDownloaded = await routeRepository.databaseHelper.isRouteDownloaded(currentRoute!.id);
      await alertSoundService.evaluateAndBeep(safety);
    } catch (e) {
      if (_generation != gen) return;
      errorMessage = 'Safety assessment failed: ${e.toString()}';
      state = RouteScreenState.error;
    } finally {
      isRefreshing = false;
      notifyListeners();
    }
  }

  Future<bool> downloadCurrentRouteOffline() async {
    if (currentRoute == null || currentSafety == null || isDownloadingOffline) {
      return false;
    }
    isDownloadingOffline = true;
    offlineDownloadProgress = 0.0;
    notifyListeners();

    try {
      final db = routeRepository.databaseHelper;
      await db.saveCachedRoute(currentRoute!.id, currentRoute!.toJson());
      await db.saveCachedSafety(
        routeId: currentSafety!.routeId,
        analysisId: currentSafety!.analysisId,
        data: currentSafety!.toJson(),
        status: currentSafety!.status,
      );

      final tileCount = await OfflineCachedTileProvider.downloadRouteTiles(
        currentRoute!.coordinates,
        databaseHelper: db,
        onProgress: (done, total) {
          if (total > 0) {
            offlineDownloadProgress = done / total;
            notifyListeners();
          }
        },
      );

      await db.saveDownloadedRouteMetadata(
        routeId: currentRoute!.id,
        originName: currentRoute!.originName,
        destName: currentRoute!.destName,
        overallRiskLevel: currentSafety!.overallRiskLevel.name.toUpperCase(),
        totalDistanceMeters: currentRoute!.distanceMeters,
        tileCount: tileCount,
      );
      isCurrentRouteDownloaded = true;
      return true;
    } catch (_) {
      return false;
    } finally {
      isDownloadingOffline = false;
      offlineDownloadProgress = 1.0;
      notifyListeners();
    }
  }

  Future<bool> loadOfflineRoute(String routeId) async {
    final gen = ++_generation;
    state = RouteScreenState.analyzing;
    errorMessage = null;
    notifyListeners();

    try {
      final db = routeRepository.databaseHelper;
      final cachedRoute = await db.getCachedRoute(routeId);
      final cachedSafety = await db.getLatestCachedSafety(routeId);
      if (_generation != gen) return false;

      if (cachedRoute == null || cachedSafety == null) {
        errorMessage = 'Offline route data not found in SQLite cache.';
        state = RouteScreenState.error;
        notifyListeners();
        return false;
      }

      currentRoute = RouteModel.fromJson(cachedRoute);
      currentSafety = SafetyModel.fromJson(cachedSafety, isOfflineCache: true);
      selectedSection = null;
      isCurrentRouteDownloaded = true;
      state = RouteScreenState.loaded;
      notifyListeners();
      await alertSoundService.evaluateAndBeep(currentSafety!);
      return true;
    } catch (e) {
      if (_generation != gen) return false;
      errorMessage = 'Failed to load offline route: ${e.toString()}';
      state = RouteScreenState.error;
      notifyListeners();
      return false;
    }
  }

  void reset() {
    _generation++;
    currentRoute = null;
    currentSafety = null;
    selectedSection = null;
    errorMessage = null;
    isCurrentRouteDownloaded = false;
    offlineDownloadProgress = 0.0;
    state = RouteScreenState.idle;
    notifyListeners();
  }
}
