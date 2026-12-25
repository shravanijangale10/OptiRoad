import 'package:flutter/material.dart';
import 'package:app/core/theme/app_colors.dart';

class WeatherObservationCard extends StatelessWidget {
  final List<Map<String, dynamic>> weather;
  final bool isOfflineCache;

  const WeatherObservationCard({
    Key? key,
    required this.weather,
    this.isOfflineCache = false,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (weather.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              Icon(Icons.cloud_off_rounded, color: AppColors.riskUnassessed, size: 28),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Live Weather Unavailable',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Live atmospheric observation was unreachable from Open-Meteo. OptiRoad does not substitute default temperatures or assumed clear skies.',
                      style: TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.35),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    final obs = weather.first;
    final temp = obs['temperature_c'];
    final condition = obs['condition'] as String? ?? 'Observed';
    final precip = obs['precipitation_mm'];
    final vis = obs['visibility_meters'];
    final wind = obs['wind_speed_kmh'];

    // Determine worst (minimum) visibility across all corridor observations
    double? minVis;
    String? worstVisWarning;
    for (final w in weather) {
      final v = (w['visibility_meters'] as num?)?.toDouble();
      if (v != null && (minVis == null || v < minVis)) {
        minVis = v;
        worstVisWarning = w['visibility_warning'] as String?;
      }
    }
    final bool isSevereVis = minVis != null && minVis < 200.0;
    final bool isLowVis = minVis != null && minVis >= 200.0 && minVis < 1000.0;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(
                        isOfflineCache ? Icons.history_rounded : Icons.wb_sunny_outlined,
                        color: isOfflineCache ? AppColors.riskMedium : AppColors.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isOfflineCache ? 'Historical Weather Observation' : 'Live Weather Observation',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: isOfflineCache ? AppColors.riskMedium.withOpacity(0.15) : AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    isOfflineCache ? 'Cached Open-Meteo' : 'Open-Meteo',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: isOfflineCache ? AppColors.riskMedium : AppColors.primaryDark,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildMetric(Icons.thermostat_rounded, '${temp != null ? temp.toString() : "--"}°C', condition),
                _buildMetric(Icons.water_drop_outlined, '${precip != null ? precip.toString() : "--"} mm/h', 'Precipitation'),
                _buildMetric(Icons.visibility_outlined, '${vis != null ? (vis / 1000.0).toStringAsFixed(1) : "--"} km', 'Visibility'),
                _buildMetric(Icons.air_rounded, '${wind != null ? wind.toString() : "--"} km/h', 'Wind'),
              ],
            ),
            if (isSevereVis || isLowVis) ...[
              const SizedBox(height: 12),
              Container(
                key: Key(isSevereVis ? 'severe_visibility_banner' : 'low_visibility_banner'),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: (isSevereVis ? AppColors.riskHigh : AppColors.riskMedium).withOpacity(0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: (isSevereVis ? AppColors.riskHigh : AppColors.riskMedium).withOpacity(0.4),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      isSevereVis ? Icons.visibility_off_rounded : Icons.foggy,
                      size: 18,
                      color: isSevereVis ? AppColors.riskHigh : AppColors.riskMedium,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isSevereVis
                                ? 'SEVERE VISIBILITY ALERT (${minVis.toInt()}m)'
                                : 'LOW VISIBILITY WARNING (${minVis.toInt()}m)',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: isSevereVis ? AppColors.riskHigh : const Color(0xFFB45309),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            worstVisWarning ??
                                (isSevereVis
                                    ? 'Dense fog or heavy precipitation ahead. Reduce speed immediately and use fog lamps.'
                                    : 'Reduced visibility along route. Use low-beam headlights and maintain safe following distance.'),
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.textPrimary,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMetric(IconData icon, String value, String label) {
    return Expanded(
      child: Column(
        children: [
          Icon(icon, size: 18, color: AppColors.textSecondary),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
