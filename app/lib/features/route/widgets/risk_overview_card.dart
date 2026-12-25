import 'package:flutter/material.dart';
import 'package:app/core/theme/app_colors.dart';
import 'package:app/models/safety_model.dart';

class RiskOverviewCard extends StatelessWidget {
  final SafetyModel safety;

  const RiskOverviewCard({Key? key, required this.safety}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Risk Assessment Summary',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: safety.overallRiskLevel.color.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    safety.overallRiskLevel.displayName,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: safety.overallRiskLevel.color,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Overall risk score indicator bar when classified
            if (!safety.isModelPending && safety.overallRiskScore != null) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Overall Route Risk Index',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.textSecondary),
                  ),
                  Text(
                    '${(safety.overallRiskScore! * 100).toStringAsFixed(0)}%',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: safety.overallRiskLevel.color,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: safety.overallRiskScore!.clamp(0.0, 1.0),
                  minHeight: 6,
                  backgroundColor: AppColors.divider,
                  valueColor: AlwaysStoppedAnimation<Color>(safety.overallRiskLevel.color),
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Honest Unassessed Status Banner
            if (safety.isModelPending)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.riskUnassessed.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.riskUnassessed.withOpacity(0.2)),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, size: 16, color: AppColors.riskUnassessed),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Risk assessment is not evaluated: regional incident coverage and exposure data are insufficient for continuous risk scoring. Verified historical black spots and active hazards are displayed separately.',
                        style: TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),

            // Breakdown counters
            Row(
              children: [
                _buildCountBox('High', safety.highRiskSections.toString(), AppColors.riskHigh),
                const SizedBox(width: 8),
                _buildCountBox('Medium', safety.mediumRiskSections.toString(), AppColors.riskMedium),
                const SizedBox(width: 8),
                _buildCountBox('Low', safety.lowRiskSections.toString(), AppColors.riskLow),
                if (safety.unassessedSections > 0) ...[
                  const SizedBox(width: 8),
                  _buildCountBox(
                    'Unassessed',
                    safety.unassessedSections.toString(),
                    AppColors.riskUnassessed,
                    subtitle: '${safety.unassessedDistanceKm.toStringAsFixed(1)} km',
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _buildLegendDot(AppColors.riskLow, 'Low (Green)'),
                const SizedBox(width: 14),
                _buildLegendDot(AppColors.riskMedium, 'Medium (Yellow)'),
                const SizedBox(width: 14),
                _buildLegendDot(AppColors.riskHigh, 'High (Red)'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLegendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(fontSize: 10, color: AppColors.textSecondary, fontWeight: FontWeight.w500),
        ),
      ],
    );
  }

  Widget _buildCountBox(String label, String value, Color color, {String? subtitle}) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withOpacity(0.2)),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w500,
                color: color,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
