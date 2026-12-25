import 'package:latlong2/latlong.dart';
import 'package:app/models/risk_model.dart';

class SectionModel {
  final String id;
  final int sectionIndex;
  final List<LatLng> coordinates;
  final String roadName;
  final double lengthMeters;
  final RiskLevel riskLevel;
  final double? riskScore;
  final List<RiskFactorItem> riskFactors;

  SectionModel({
    required this.id,
    required this.sectionIndex,
    required this.coordinates,
    required this.roadName,
    required this.lengthMeters,
    required this.riskLevel,
    this.riskScore,
    required this.riskFactors,
  });

  String get formattedLength {
    final km = lengthMeters / 1000.0;
    return '${km.toStringAsFixed(2)} km';
  }

  factory SectionModel.fromJson(Map<String, dynamic> json) {
    final rawGeometry = json['geometry'] as Map<String, dynamic>? ?? {};
    final rawCoords = (rawGeometry['coordinates'] as List<dynamic>?) ?? [];

    final List<LatLng> latLngList = [];
    for (final pt in rawCoords) {
      if (pt is List && pt.length >= 2) {
        final lng = (pt[0] as num).toDouble();
        final lat = (pt[1] as num).toDouble();
        latLngList.add(LatLng(lat, lng));
      }
    }

    final rawFactors = (json['risk_factors'] as List<dynamic>?) ?? [];
    final factors = rawFactors
        .map((f) => RiskFactorItem.fromJson(f as Map<String, dynamic>))
        .toList();

    return SectionModel(
      id: json['id'] as String? ?? '',
      sectionIndex: json['section_index'] as int? ?? 0,
      coordinates: latLngList,
      roadName: (json['road_name'] as String?) ?? 'Unnamed Road',
      lengthMeters: (json['length_meters'] as num?)?.toDouble() ?? 0.0,
      riskLevel: RiskLevel.fromString(json['risk_level'] as String?),
      riskScore: (json['risk_score'] as num?)?.toDouble(),
      riskFactors: factors,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'section_index': sectionIndex,
      'geometry': {
        'type': 'LineString',
        'coordinates': coordinates.map((c) => [c.longitude, c.latitude]).toList(),
      },
      'road_name': roadName,
      'length_meters': lengthMeters,
      'risk_level': riskLevel.name.toUpperCase(),
      'risk_score': riskScore,
      'risk_factors': riskFactors.map((f) => {'type': f.type, 'value': f.value, 'weight': f.weight}).toList(),
    };
  }
}
