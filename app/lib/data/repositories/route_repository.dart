import 'package:app/data/datasources/api_remote_datasource.dart';
import 'package:app/data/cache/database_helper.dart';
import 'package:app/models/route_model.dart';

class RouteRepository {
  final ApiRemoteDataSource remoteDataSource;
  final DatabaseHelper databaseHelper;

  RouteRepository({
    ApiRemoteDataSource? remoteDataSource,
    DatabaseHelper? databaseHelper,
  })  : remoteDataSource = remoteDataSource ?? ApiRemoteDataSource(),
        databaseHelper = databaseHelper ?? DatabaseHelper.instance;

  Future<RouteModel> createRoute({
    required double originLat,
    required double originLng,
    required double destLat,
    required double destLng,
    String? originName,
    String? destName,
  }) async {
    final route = await remoteDataSource.createRoute(
      originLat: originLat,
      originLng: originLng,
      destLat: destLat,
      destLng: destLng,
      originName: originName,
      destName: destName,
    );

    // Save to local cache
    try {
      await databaseHelper.saveCachedRoute(route.id, route.toJson());
    } catch (_) {}

    return route;
  }

  Future<RouteModel> getRoute(String routeId) async {
    try {
      final remoteRoute = await remoteDataSource.getRoute(routeId);
      await databaseHelper.saveCachedRoute(remoteRoute.id, remoteRoute.toJson());
      return remoteRoute;
    } catch (e) {
      // Offline fallback
      final cached = await databaseHelper.getCachedRoute(routeId);
      if (cached != null) {
        return RouteModel.fromJson(cached);
      }
      rethrow;
    }
  }

  Future<String> triggerAnalysis(String routeId) async {
    return await remoteDataSource.triggerAnalysis(routeId);
  }
}
