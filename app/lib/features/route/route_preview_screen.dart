import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:app/core/theme/app_colors.dart';
import 'package:app/features/route/route_controller.dart';
import 'package:app/features/route/widgets/safety_map.dart';
import 'package:app/features/route/route_safety_screen.dart';

class RoutePreviewScreen extends StatelessWidget {
  const RoutePreviewScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final routeCtrl = context.watch<RouteController>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Route Preview'),
      ),
      body: Builder(
        builder: (context) {
          if (routeCtrl.state == RouteScreenState.loadingRoute) {
            return const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text(
                    'Calculating driving route via OSRM...',
                    style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
                  ),
                ],
              ),
            );
          }

          if (routeCtrl.state == RouteScreenState.error || routeCtrl.currentRoute == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.error_outline_rounded, color: AppColors.riskFailed, size: 48),
                    const SizedBox(height: 12),
                    Text(
                      routeCtrl.errorMessage ?? 'Failed to calculate route',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Back to Search'),
                    ),
                  ],
                ),
              ),
            );
          }

          final route = routeCtrl.currentRoute!;

          return Stack(
            children: [
              // Full Screen Map with Route Polyline
              Positioned.fill(
                child: SafetyMap(route: route),
              ),

              // Bottom Route Summary Card with "Analyze Safety" Action
              Positioned(
                bottom: 16,
                left: 16,
                right: 16,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.navigation_rounded, color: AppColors.primary, size: 24),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  route.formattedDistance,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                Text(
                                  'Estimated Travel Time: ${route.formattedDuration}',
                                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Divider(),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            const Icon(Icons.circle, color: AppColors.originPin, size: 10),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                route.originName,
                                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            const Icon(Icons.flag_rounded, color: AppColors.destPin, size: 12),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                route.destName,
                                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton.icon(
                          icon: const Icon(Icons.security_rounded),
                          label: const Text('Analyze Route Safety'),
                          onPressed: () {
                            routeCtrl.analyzeSafety();
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const RouteSafetyScreen(),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
