import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:app/core/services/alert_sound_service.dart';
import 'package:app/core/theme/app_colors.dart';
import 'package:app/features/route/offline_routes_sheet.dart';
import 'package:app/features/route/route_controller.dart';
import 'package:app/features/route/widgets/safety_map.dart';
import 'package:app/features/route/widgets/risk_overview_card.dart';
import 'package:app/features/route/widgets/weather_observation_card.dart';
import 'package:app/features/route/widgets/section_list.dart';
import 'package:app/features/section/section_detail_sheet.dart';
import 'package:app/models/risk_model.dart';
import 'package:app/widgets/offline_banner.dart';
import 'package:app/widgets/legal_disclaimer_card.dart';

class RouteSafetyScreen extends StatelessWidget {
  final ValueChanged<int>? onNavigateTab;
  final bool showBackButton;

  const RouteSafetyScreen({
    Key? key,
    this.onNavigateTab,
    this.showBackButton = true,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final routeCtrl = context.watch<RouteController>();

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: showBackButton,
        title: const Text('Safety Assessment'),
        actions: [
          IconButton(
            key: const Key('toggle_mute_alerts_btn'),
            icon: Icon(
              routeCtrl.isAlertsMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
              color: routeCtrl.isAlertsMuted ? AppColors.textMuted : null,
            ),
            tooltip: routeCtrl.isAlertsMuted ? 'Unmute Alert Beeps' : 'Mute Alert Beeps',
            onPressed: () => routeCtrl.toggleAlertsMute(),
          ),
          IconButton(
            key: const Key('open_offline_routes_btn'),
            icon: const Icon(Icons.offline_bolt_outlined),
            tooltip: 'Offline Saved Routes',
            onPressed: () => OfflineRoutesSheet.show(context),
          ),
          if (routeCtrl.state == RouteScreenState.loaded) ...[
            if (routeCtrl.isDownloadingOffline)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              IconButton(
                key: const Key('download_offline_btn'),
                icon: Icon(
                  routeCtrl.isCurrentRouteDownloaded
                      ? Icons.offline_pin_rounded
                      : Icons.download_for_offline_outlined,
                  color: routeCtrl.isCurrentRouteDownloaded ? AppColors.riskLow : null,
                ),
                tooltip: routeCtrl.isCurrentRouteDownloaded
                    ? 'Saved for Offline Navigation'
                    : 'Download Route & Map for Offline',
                onPressed: () async {
                  final ok = await routeCtrl.downloadCurrentRouteOffline();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          ok
                              ? 'Route, map tiles, and safety info saved for offline access.'
                              : 'Failed to download route for offline access.',
                        ),
                      ),
                    );
                  }
                },
              ),
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Re-analyze',
              onPressed: routeCtrl.isRefreshing ? null : () => routeCtrl.analyzeSafety(),
            ),
          ],
        ],
      ),
      body: Builder(
        builder: (context) {
          if (routeCtrl.currentRoute == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1B4D3E).withOpacity(0.08),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.shield_outlined, color: Color(0xFF1B4D3E), size: 48),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Awaiting Route Selection',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Select a starting point and destination in Explore or Home to evaluate road-safety hazards, weather microclimates, and terrain.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.4),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF3C7).withOpacity(0.5),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFF59E0B).withOpacity(0.3)),
                      ),
                      child: const Text(
                        'Candidate C: Missing evidence is not proof of road safety.',
                        style: TextStyle(fontSize: 11, color: Color(0xFF92400E), fontWeight: FontWeight.w500),
                      ),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1B4D3E),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.explore_outlined, size: 18),
                      label: const Text('Explore Routes', style: TextStyle(fontWeight: FontWeight.w700)),
                      onPressed: () {
                        if (onNavigateTab != null) {
                          onNavigateTab!(1);
                        }
                      },
                    ),
                  ],
                ),
              ),
            );
          }

          if (routeCtrl.state == RouteScreenState.analyzing && routeCtrl.currentSafety == null) {
            return const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text(
                    'Analyzing terrain, weather, and historical hazards...',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Dividing route into geodesic 1-2 km sections',
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                ],
              ),
            );
          }

          if (routeCtrl.state == RouteScreenState.error && routeCtrl.currentSafety == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.warning_amber_rounded, color: AppColors.riskFailed, size: 48),
                    const SizedBox(height: 12),
                    Text(
                      routeCtrl.errorMessage ?? 'Assessment failed',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: () => routeCtrl.analyzeSafety(),
                      child: const Text('Retry Analysis'),
                    ),
                  ],
                ),
              ),
            );
          }

          if (routeCtrl.currentSafety == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.route_outlined, color: AppColors.primary, size: 48),
                    const SizedBox(height: 16),
                    const Text(
                      'Route Ready for Assessment',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${routeCtrl.currentRoute!.originName} → ${routeCtrl.currentRoute!.destName}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 14, color: AppColors.textSecondary, fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1B4D3E),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.shield_outlined, size: 18),
                      label: const Text('Analyze Safety Hazards', style: TextStyle(fontWeight: FontWeight.w700)),
                      onPressed: () => routeCtrl.analyzeSafety(),
                    ),
                  ],
                ),
              ),
            );
          }

          final route = routeCtrl.currentRoute!;
          final safety = routeCtrl.currentSafety!;
          final hasHighRisk = safety.overallRiskLevel == RiskLevel.high ||
              safety.sections.any((s) => s.riskLevel == RiskLevel.high);
          final hasSevereVis = AlertSoundService.hasSevereVisibilityAlert(safety);

          return Column(
            children: [
              // Active High Risk / Severe Visibility Alert Banner with Mute Option
              if (hasHighRisk || hasSevereVis)
                Container(
                  key: const Key('critical_safety_alert_banner'),
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  color: AppColors.riskHigh.withOpacity(0.12),
                  child: Row(
                    children: [
                      const Icon(Icons.warning_rounded, color: AppColors.riskHigh, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          hasHighRisk && hasSevereVis
                              ? 'HIGH RISK & SEVERE VISIBILITY ALERT along route'
                              : (hasSevereVis
                                  ? 'SEVERE VISIBILITY ALERT along route'
                                  : 'HIGH RISK SECTION DETECTED along route'),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.riskHigh,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: Icon(
                          routeCtrl.isAlertsMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                          size: 16,
                          color: AppColors.riskHigh,
                        ),
                        label: Text(
                          routeCtrl.isAlertsMuted ? 'Muted' : 'Mute',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.riskHigh),
                        ),
                        onPressed: () => routeCtrl.toggleAlertsMute(),
                      ),
                    ],
                  ),
                ),

              // Offline banner or refresh indicator
              if (safety.isCached)
                OfflineBanner(cachedAt: safety.fetchedAt)
              else if (routeCtrl.isRefreshing)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  color: AppColors.primary.withOpacity(0.12),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Updating safety assessment...',
                        style: TextStyle(fontSize: 12, color: AppColors.primaryDark),
                      ),
                    ],
                  ),
                ),

              // Interactive Map (Top Half)
              Expanded(
                flex: 4,
                child: SafetyMap(
                  route: route,
                  safety: safety,
                  selectedSection: routeCtrl.selectedSection,
                  onSectionTapped: (section) {
                    routeCtrl.selectSection(section);
                    SectionDetailSheet.show(context, section);
                  },
                ),
              ),

              // Safety Information Sheet (Bottom Half)
              Expanded(
                flex: 5,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      RiskOverviewCard(safety: safety),
                      const SizedBox(height: 12),
                      WeatherObservationCard(
                        weather: safety.weather,
                        isOfflineCache: safety.isCached,
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Route Sections & Road Risk',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Tap any section to view terrain, slope, and hazard factors.',
                        style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 12),
                      SectionList(
                        sections: safety.sections,
                        selectedSection: routeCtrl.selectedSection,
                        onSectionSelected: (section) {
                          routeCtrl.selectSection(section);
                          SectionDetailSheet.show(context, section);
                        },
                      ),
                      const SizedBox(height: 16),
                      LegalDisclaimerCard(disclaimer: safety.legalDisclaimer),
                    ],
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
