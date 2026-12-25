import 'package:latlong2/latlong.dart';

class RouteModel {
  final String id;
  final double originLat;
  final double originLng;
  final double destLat;
  final double destLng;
  final String originName;
  final String destName;
  final List<LatLng> coordinates;
  final double distanceMeters;
  final double durationSeconds;
  final DateTime createdAt;

  RouteModel({
    required this.id,
    required this.originLat,
    required this.originLng,
    required this.destLat,
    required this.destLng,
    required this.originName,
    required this.destName,
    required this.coordinates,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.createdAt,
  });

  String get formattedDistance {
    final km = distanceMeters / 1000.0;
    return '${km.toStringAsFixed(1)} km';
  }

 String get formattedDuration {
  final totalMinutes = (durationSeconds / 60.0).round();
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;

  if (hours > 0) {
    return minutes > 0 ? '$hours hr $minutes min' : '$hours hr';
  }

  return '0 hr $minutes min';
}

  factory RouteModel.fromJson(Map<String, dynamic> json) {
    // GeoJSON coordinates come as [[lng, lat], [lng, lat], ...]
    final rawGeometry = json['route_geometry'] as Map<String, dynamic>? ?? {};
    final rawCoords = (rawGeometry['coordinates'] as List<dynamic>?) ?? [];
    
    final List<LatLng> latLngList = [];
    for (final pt in rawCoords) {
      if (pt is List && pt.length >= 2) {
        // [longitude, latitude] -> LatLng(latitude, longitude)
        final lng = (pt[0] as num).toDouble();
        final lat = (pt[1] as num).toDouble();
        latLngList.add(LatLng(lat, lng));
      }
    }

    return RouteModel(
      id: json['id'] as String,
      originLat: (json['origin_lat'] as num).toDouble(),
      originLng: (json['origin_lng'] as num).toDouble(),
      destLat: (json['dest_lat'] as num).toDouble(),
      destLng: (json['dest_lng'] as num).toDouble(),
      originName: (json['origin_name'] as String?) ?? 'Origin',
      destName: (json['dest_name'] as String?) ?? 'Destination',
      coordinates: latLngList,
      distanceMeters: (json['distance_meters'] as num).toDouble(),
      durationSeconds: (json['duration_seconds'] as num).toDouble(),
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'] as String)
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'origin_lat': originLat,
      'origin_lng': originLng,
      'dest_lat': destLat,
      'dest_lng': destLng,
      'origin_name': originName,
      'dest_name': destName,
      'route_geometry': {
        'type': 'LineString',
        'coordinates': coordinates.map((c) => [c.longitude, c.latitude]).toList(),
      },
      'distance_meters': distanceMeters,
      'duration_seconds': durationSeconds,
      'created_at': createdAt.toIso8601String(),
    };
  }
}
