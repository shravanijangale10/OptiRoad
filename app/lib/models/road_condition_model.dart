class RoadConditionReportModel {
  final String id;
  final double latitude;
  final double longitude;
  final String hazardType;
  final String severity;
  final String? description;
  final String? photoUrl;
  final String status;
  final DateTime reportedAt;
  final DateTime? verifiedAt;

  const RoadConditionReportModel({
    required this.id,
    required this.latitude,
    required this.longitude,
    required this.hazardType,
    required this.severity,
    this.description,
    this.photoUrl,
    required this.status,
    required this.reportedAt,
    this.verifiedAt,
  });

  bool get isPending => status.toUpperCase() == 'PENDING';
  bool get isVerified => status.toUpperCase() == 'VERIFIED';
  bool get isRejected => status.toUpperCase() == 'REJECTED';

  factory RoadConditionReportModel.fromJson(Map<String, dynamic> json) {
    return RoadConditionReportModel(
      id: json['id'] as String? ?? '',
      latitude: (json['latitude'] as num?)?.toDouble() ?? 0.0,
      longitude: (json['longitude'] as num?)?.toDouble() ?? 0.0,
      hazardType: json['hazard_type'] as String? ?? 'OTHER',
      severity: json['severity'] as String? ?? 'MEDIUM',
      description: json['description'] as String?,
      photoUrl: json['photo_url'] as String?,
      status: json['status'] as String? ?? 'PENDING',
      reportedAt: json['reported_at'] != null
          ? DateTime.parse(json['reported_at'] as String)
          : DateTime.now(),
      verifiedAt: json['verified_at'] != null
          ? DateTime.tryParse(json['verified_at'] as String)
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'latitude': latitude,
      'longitude': longitude,
      'hazard_type': hazardType,
      'severity': severity,
      'description': description,
      'photo_url': photoUrl,
      'status': status,
      'reported_at': reportedAt.toIso8601String(),
      'verified_at': verifiedAt?.toIso8601String(),
    };
  }
}
