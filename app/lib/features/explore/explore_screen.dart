import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:app/core/theme/app_colors.dart';
import 'package:app/features/home/home_controller.dart';
import 'package:app/features/route/route_controller.dart';
import 'package:app/features/search/location_search_screen.dart';
import 'package:app/features/route/widgets/safety_map.dart';

class ExploreScreen extends StatelessWidget {
  final ValueChanged<int>? onNavigateTab;

  const ExploreScreen({Key? key, this.onNavigateTab}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final homeCtrl = context.watch<HomeController>();
    final routeCtrl = context.watch<RouteController>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Explore Routes'),
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Route Discovery & Inspection',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Select starting point and destination to find corridors and verify safety evidence.',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),

            // Route Input Card
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: AppColors.border),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    // Origin Input
                    InkWell(
                      key: const Key('explore_origin_input'),
                      onTap: () async {
                        final result = await Navigator.push<Map<String, dynamic>>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const LocationSearchScreen(title: 'Starting Point'),
                          ),
                        );
                        if (result != null) {
                          homeCtrl.setOrigin(
                            result['latitude'] as double,
                            result['longitude'] as double,
                            result['display_name'] as String,
                          );
                        }
                      },
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.circle, color: AppColors.originPin, size: 14),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                homeCtrl.origin?.name ?? 'Choose starting point',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: homeCtrl.origin != null ? FontWeight.w600 : FontWeight.w400,
                                  color: homeCtrl.origin != null ? AppColors.textPrimary : AppColors.textMuted,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Swap and GPS Actions
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: TextButton.icon(
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: homeCtrl.isLocating ? null : () => homeCtrl.useCurrentLocation(),
                            icon: homeCtrl.isLocating
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.my_location, size: 16, color: AppColors.primary),
                            label: const Text(
                              'My GPS Location',
                              style: TextStyle(fontSize: 12),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        IconButton(
                          padding: const EdgeInsets.all(4),
                          constraints: const BoxConstraints(),
                          icon: const Icon(Icons.swap_vert_rounded, color: AppColors.primary),
                          tooltip: 'Swap locations',
                          onPressed: homeCtrl.swapLocations,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    // Destination Input
                    InkWell(
                      key: const Key('explore_dest_input'),
                      onTap: () async {
                        final result = await Navigator.push<Map<String, dynamic>>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const LocationSearchScreen(title: 'Destination'),
                          ),
                        );
                        if (result != null) {
                          homeCtrl.setDestination(
                            result['latitude'] as double,
                            result['longitude'] as double,
                            result['display_name'] as String,
                          );
                        }
                      },
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.location_on, color: AppColors.destPin, size: 16),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                homeCtrl.destination?.name ?? 'Choose destination',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: homeCtrl.destination != null ? FontWeight.w600 : FontWeight.w400,
                                  color: homeCtrl.destination != null ? AppColors.textPrimary : AppColors.textMuted,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Calculate Button
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: ElevatedButton(
                        key: const Key('explore_find_route_btn'),
                        onPressed: homeCtrl.canPlanRoute && routeCtrl.state != RouteScreenState.loadingRoute
                            ? () {
                                routeCtrl.calculateRoute(
                                  originLat: homeCtrl.origin!.latitude,
                                  originLng: homeCtrl.origin!.longitude,
                                  destLat: homeCtrl.destination!.latitude,
                                  destLng: homeCtrl.destination!.longitude,
                                  originName: homeCtrl.origin!.name,
                                  destName: homeCtrl.destination!.name,
                                );
                              }
                            : null,
                        child: routeCtrl.state == RouteScreenState.loadingRoute
                            ? const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                  ),
                                  SizedBox(width: 10),
                                  Text('Routing via OSRM...'),
                                ],
                              )
                            : const Text('Find Driving Route'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Route Status / Error / Preview
            if (routeCtrl.state == RouteScreenState.error) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.riskFailed.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.riskFailed.withOpacity(0.3)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, color: AppColors.riskFailed, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        routeCtrl.errorMessage ?? 'Failed to compute route',
                        style: const TextStyle(fontSize: 13, color: AppColors.riskFailed),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            if (routeCtrl.currentRoute != null) ...[
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: AppColors.border),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              'Active Route Geometry',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppColors.primaryLight,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'OSRM Verified',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppColors.primaryDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          _buildMetric(
                            icon: Icons.straighten,
                            label: 'Distance',
                            value: '${(routeCtrl.currentRoute!.distanceMeters / 1000).toStringAsFixed(1)} km',
                          ),
                          const SizedBox(width: 16),
                          _buildMetric(
                            icon: Icons.timer_outlined,
                            label: 'Est. Drive',
                            value: (() {
  final totalMinutes =
      (routeCtrl.currentRoute!.durationSeconds / 60).round();

  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;

  if (hours > 0) {
    return minutes > 0 ? '$hours hrs $minutes mins' : '$hours hrs';
  }

  return '$minutes mins';
})(),),
                          const SizedBox(width: 16),
                          _buildMetric(
                            icon: Icons.polyline,
                            label: 'Waypoints',
                            value: '${routeCtrl.currentRoute!.coordinates.length}',
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Route Map Preview (200px height)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          height: 200,
                          width: double.infinity,
                          child: SafetyMap(
                            route: routeCtrl.currentRoute!,
                            safety: routeCtrl.currentSafety,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // CTA Button to View Route Safety
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton.icon(
                          key: const Key('explore_inspect_safety_btn'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF1B4D3E),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: const Icon(Icons.shield_outlined, size: 20),
                          label: Text(
                            routeCtrl.currentSafety != null
                                ? 'View Safety Assessment'
                                : 'Inspect Route Safety Hazards',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                          ),
                          onPressed: () {
                            if (routeCtrl.currentSafety == null) {
                              routeCtrl.analyzeSafety();
                            }
                            if (onNavigateTab != null) {
                              onNavigateTab!(2); // Switch to Safety Tab
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ] else ...[
              // Helpful presets when no route is active
              Card(
                elevation: 0,
                color: AppColors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: AppColors.border),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Popular Regional Corridors',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Tap a corridor to populate origin and destination:',
                        style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 12),
                      _buildPresetTile(
                        title: 'Pune Station to Panvel Interchange',
                        subtitle: 'Traverses Bhor Ghat (Khandala) corridor',
                        onTap: () {
                          homeCtrl.setOrigin(18.5204, 73.8567, 'Pune Station');
                          homeCtrl.setDestination(18.9890, 73.1230, 'Panvel Interchange');
                        },
                      ),
                      const Divider(height: 16),
                      _buildPresetTile(
                        title: 'Pune to Lavasa Ghat',
                        subtitle: 'Monitored ghat terrain & hairpin curves',
                        onTap: () {
                          homeCtrl.setOrigin(18.5204, 73.8567, 'Pune Center');
                          homeCtrl.setDestination(18.4088, 73.5074, 'Lavasa International');
                        },
                      ),
                      const Divider(height: 16),
                      _buildPresetTile(
                        title: 'Shivaji Nagar to Hadapsar',
                        subtitle: 'Urban Pune transit corridor',
                        onTap: () {
                          homeCtrl.setOrigin(18.5314, 73.8446, 'Shivaji Nagar');
                          homeCtrl.setDestination(18.5089, 73.9260, 'Hadapsar');
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMetric({required IconData icon, required String label, required String value}) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 14, color: AppColors.textSecondary),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPresetTile({required String title, required String subtitle, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            const Icon(Icons.navigation_outlined, size: 16, color: AppColors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  Text(subtitle, style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                ],
              ),
            ),
            const Icon(Icons.arrow_forward_ios, size: 12, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }
}
