import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:app/core/theme/app_colors.dart';
import 'package:app/data/cache/offline_tile_provider.dart';
import 'package:app/models/route_model.dart';
import 'package:app/models/safety_model.dart';
import 'package:app/models/section_model.dart';

class SafetyMap extends StatefulWidget {
  final RouteModel route;
  final SafetyModel? safety;
  final SectionModel? selectedSection;
  final Function(SectionModel)? onSectionTapped;

  const SafetyMap({
    Key? key,
    required this.route,
    this.safety,
    this.selectedSection,
    this.onSectionTapped,
  }) : super(key: key);

  @override
  State<SafetyMap> createState() => _SafetyMapState();
}

class _SafetyMapState extends State<SafetyMap> {
  late final MapController _mapController;

  @override
  void initState() {
    super.initState();
    _mapController = MapController();
  }

  void _recenter() {
    if (widget.route.coordinates.isNotEmpty) {
      final bounds = LatLngBounds.fromPoints(widget.route.coordinates);
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: bounds,
          padding: const EdgeInsets.all(40),
        ),
      );
    }
  }

  void _showHazardDetails({
    required BuildContext context,
    required String title,
    required String subtitle,
    required String severity,
    required String source,
    String? description,
    String? sectionAssociation,
    List<dynamic>? statistics,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) {
        return SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: severity.toUpperCase() == 'CRITICAL' || severity.toUpperCase() == 'HIGH'
                          ? AppColors.riskHigh.withOpacity(0.12)
                          : (severity.toUpperCase() == 'UNKNOWN'
                              ? AppColors.riskUnassessed.withOpacity(0.12)
                              : AppColors.riskMedium.withOpacity(0.12)),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      severity.toUpperCase(),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: severity.toUpperCase() == 'CRITICAL' || severity.toUpperCase() == 'HIGH'
                            ? AppColors.riskHigh
                            : (severity.toUpperCase() == 'UNKNOWN'
                                ? AppColors.riskUnassessed
                                : AppColors.riskMedium),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.textSecondary),
              ),
              if (description != null && description.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  description,
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.35),
                ),
              ],
              if (statistics != null && statistics.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  'Collision Breakdown by Accident Type:',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: statistics.map((stat) {
                    final type = stat['accident_type'] as String? ?? 'Other';
                    final count = stat['count'] ?? 0;
                    final pct = (stat['percentage'] as num?)?.toDouble() ?? 0.0;
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(
                        '$type — $count (${pct.toStringAsFixed(1)}%)',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Source: ', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      source,
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                    ),
                  ),
                ],
              ),
              if (sectionAssociation != null) ...[
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Associated Section:', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                    Text(sectionAssociation, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                  ],
                ),
              ],
              const SizedBox(height: 16),
            ],
          ),
        ),
      );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final originLatLng = LatLng(widget.route.originLat, widget.route.originLng);
    final destLatLng = LatLng(widget.route.destLat, widget.route.destLng);

    // Build Polylines
    final List<Polyline> polylines = [];

    if (widget.safety != null && widget.safety!.sections.isNotEmpty) {
      // Risk-colored sections
      for (final sec in widget.safety!.sections) {
        final isSelected = widget.selectedSection?.id == sec.id;
        polylines.add(
          Polyline(
            points: sec.coordinates,
            color: sec.riskLevel.color,
            strokeWidth: isSelected ? 7.0 : 5.0,
          ),
        );
      }
    } else {
      // Unanalyzed single route preview polyline
      polylines.add(
        Polyline(
          points: widget.route.coordinates,
          color: AppColors.routePreview,
          strokeWidth: 5.0,
        ),
      );
    }

    // Build Markers
    final List<Marker> markers = [
      // Origin Pin
      Marker(
        point: originLatLng,
        width: 36,
        height: 36,
        child: const Icon(Icons.location_on, color: AppColors.originPin, size: 36),
      ),
      // Destination Pin
      Marker(
        point: destLatLng,
        width: 36,
        height: 36,
        child: const Icon(Icons.flag_rounded, color: AppColors.destPin, size: 36),
      ),
    ];

    if (widget.safety != null) {
      // 1. Verified Hotspot Markers
      for (final h in widget.safety!.hotspots) {
        final lat = (h['latitude'] as num?)?.toDouble();
        final lng = (h['longitude'] as num?)?.toDouble();
        if (lat != null && lng != null && lat != 0.0) {
          final totalAccidents = h['total_accidents'] ?? 0;
          final riskLevel = h['risk_level'] as String? ?? 'HIGH';
          final radius = h['radius_meters'] ?? 500;
          markers.add(
            Marker(
              point: LatLng(lat, lng),
              width: 32,
              height: 32,
              child: GestureDetector(
                onTap: () {
                  _showHazardDetails(
                    context: context,
                    title: 'Accident Black Spot Cluster',
                    subtitle: '$totalAccidents recorded historical collisions',
                    severity: riskLevel,
                    source: 'MoRTH & MSRDC Zero Fatality Corridor Audit',
                    description: 'Surveyed cluster radius: ${radius}m. High frequency of severe and rollover incidents.',
                    statistics: (h['statistics'] as List<dynamic>?) ?? [],
                  );
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.hotspotPin,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: [
                      BoxShadow(color: Colors.black.withOpacity(0.25), blurRadius: 4, offset: const Offset(0, 2)),
                    ],
                  ),
                  child: const Icon(Icons.report_problem_rounded, color: Colors.white, size: 16),
                ),
              ),
            ),
          );
        }
      }

      // 2. Verified Road Condition Markers
      for (final rc in widget.safety!.roadConditions) {
        final lat = (rc['latitude'] as num?)?.toDouble();
        final lng = (rc['longitude'] as num?)?.toDouble();
        if (lat != null && lng != null && lat != 0.0) {
          final hazardType = rc['hazard_type'] as String? ?? 'Hazard';
          final severity = rc['severity'] as String? ?? 'MEDIUM';
          final desc = rc['description'] as String? ?? 'Caution advised';
          final status = rc['status'] as String? ?? 'VERIFIED';
          markers.add(
            Marker(
              point: LatLng(lat, lng),
              width: 30,
              height: 30,
              child: GestureDetector(
                onTap: () {
                  _showHazardDetails(
                    context: context,
                    title: 'Road Hazard: $hazardType',
                    subtitle: 'Status: $status',
                    severity: severity,
                    source: 'Verified Field Inspection Report',
                    description: desc,
                  );
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.alertWarning,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: [
                      BoxShadow(color: Colors.black.withOpacity(0.2), blurRadius: 4, offset: const Offset(0, 2)),
                    ],
                  ),
                  child: const Icon(Icons.construction_rounded, color: Colors.white, size: 15),
                ),
              ),
            ),
          );
        }
      }

      // 3. Ghat Section Centroid Markers
      for (final a in widget.safety!.alerts) {
        if (a['alert_type'] == 'ghat_section') {
          final lat = (a['latitude'] as num?)?.toDouble();
          final lng = (a['longitude'] as num?)?.toDouble();
          if (lat != null && lng != null && lat != 0.0) {
            final msg = a['message'] as String? ?? 'Ghat Section';
            final severity = a['severity'] as String? ?? 'MEDIUM';
            markers.add(
              Marker(
                point: LatLng(lat, lng),
                width: 32,
                height: 32,
                child: GestureDetector(
                  onTap: () {
                    _showHazardDetails(
                      context: context,
                      title: 'Mountain Pass (Ghat Section)',
                      subtitle: msg,
                      severity: severity,
                      source: 'Corridor alignment derived from OpenStreetMap waypoints and Survey of India topographical elevation profiles.',
                      description: '$msg\n\nTRANSPARENCY NOTICE: Corridor alignment derived from OpenStreetMap waypoints and Survey of India topographical elevation profiles. Absence of alerts on unsurveyed routes does not imply safety.',
                    );
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF7C3AED),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withOpacity(0.2), blurRadius: 4, offset: const Offset(0, 2)),
                      ],
                    ),
                    child: const Icon(Icons.terrain_rounded, color: Colors.white, size: 16),
                  ),
                ),
              ),
            );
          }
        }
      }

      // 4. Historical Landslide Event Markers
      for (final a in widget.safety!.alerts) {
        if (a['alert_type'] == 'historical_landslide') {
          final lat = (a['latitude'] as num?)?.toDouble();
          final lng = (a['longitude'] as num?)?.toDouble();
          if (lat != null && lng != null && lat != 0.0) {
            final msg = a['message'] as String? ?? 'Historical Landslide Record';
            final severity = a['severity'] as String? ?? 'UNKNOWN';
            markers.add(
              Marker(
                point: LatLng(lat, lng),
                width: 32,
                height: 32,
                child: GestureDetector(
                  onTap: () {
                    _showHazardDetails(
                      context: context,
                      title: 'Historical Landslide Record',
                      subtitle: 'Documented Historical Incident',
                      severity: severity,
                      source: 'Landslide Compendium of Maharashtra',
                      description: '$msg\n\nDISCLAIMER: Historical event record only. Does NOT indicate an active slope failure or imminent hazard.',
                    );
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF8D6E63), // Distinct earth brown
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withOpacity(0.25), blurRadius: 4, offset: const Offset(0, 2)),
                      ],
                    ),
                    child: const Icon(Icons.landscape_rounded, color: Colors.white, size: 16),
                  ),
                ),
              ),
            );
          }
        }
      }
    }

    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: widget.route.coordinates.isNotEmpty
                ? widget.route.coordinates[widget.route.coordinates.length ~/ 2]
                : originLatLng,
            initialZoom: 9.0,
            onMapReady: _recenter,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.optiroad.app',
              tileProvider: OfflineCachedTileProvider(),
            ),
            PolylineLayer(polylines: polylines),
            MarkerLayer(markers: markers),
          ],
        ),

        // Map Control Floating Buttons
        Positioned(
          top: 16,
          right: 16,
          child: Column(
            children: [
              FloatingActionButton.small(
                heroTag: 'recenter_btn',
                backgroundColor: AppColors.card,
                foregroundColor: AppColors.textPrimary,
                onPressed: _recenter,
                child: const Icon(Icons.my_location_rounded),
              ),
              const SizedBox(height: 8),
              FloatingActionButton.small(
                heroTag: 'zoom_in_btn',
                backgroundColor: AppColors.card,
                foregroundColor: AppColors.textPrimary,
                onPressed: () {
                  _mapController.move(_mapController.camera.center, _mapController.camera.zoom + 1);
                },
                child: const Icon(Icons.add),
              ),
              const SizedBox(height: 8),
              FloatingActionButton.small(
                heroTag: 'zoom_out_btn',
                backgroundColor: AppColors.card,
                foregroundColor: AppColors.textPrimary,
                onPressed: () {
                  _mapController.move(_mapController.camera.center, _mapController.camera.zoom - 1);
                },
                child: const Icon(Icons.remove),
              ),
            ],
          ),
        ),

        // OSM Attribution (Mandatory)
        Positioned(
          bottom: 4,
          left: 6,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.8),
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Text(
              '© OpenStreetMap contributors',
              style: TextStyle(fontSize: 10, color: AppColors.textSecondary),
            ),
          ),
        ),
      ],
    );
  }
}
