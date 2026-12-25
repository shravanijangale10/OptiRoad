import 'package:flutter/material.dart';
import 'package:app/core/theme/app_colors.dart';
import 'package:app/models/section_model.dart';
import 'package:app/models/risk_model.dart';
import 'package:app/widgets/risk_badge.dart';

class SectionDetailSheet extends StatelessWidget {
  final SectionModel section;

  const SectionDetailSheet({Key? key, required this.section})
      : super(key: key);

  static void show(BuildContext context, SectionModel section) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SectionDetailSheet(section: section),
    );
  }

  List<String> _getDriverMessages() {
    final messages = <String>[];

    for (final f in section.riskFactors) {
      if (!f.type.startsWith('ai_input_')) {
        final type = f.type.toLowerCase();

        if (type.contains('black_spot') ||
            type.contains('hotspot') ||
            type.contains('accident')) {
          if (f.value > 0) {
            messages.add('Accident-prone area nearby.');
          }
        } else if (type.contains('landslide')) {
          if (f.value > 0) {
            messages.add('Landslide-prone area nearby.');
          }
        } else if (type.contains('ghat')) {
          if (f.value > 0) {
            messages.add('Ghat road section detected.');
          }
        } else if (type.contains('visibility')) {
          if (f.value > 0 && f.value < 1000) {
            messages.add('Poor visibility reported.');
          }
        } else if (type.contains('rain')) {
          if (f.value > 0) {
            messages.add('Rainfall-related road conditions recorded.');
          }
        } else if (type.contains('road_condition') ||
            type.contains('road_hazard')) {
          if (f.value > 0) {
            messages.add('Road hazard reported nearby.');
          }
        }
      }
    }

    for (final f in section.riskFactors) {
      if (!f.type.startsWith('ai_input_')) continue;

      switch (f.type) {
        case 'ai_input_bearing_changes':
          if (f.value >= 90) {
            messages.add('Road has frequent turns.');
          } else if (f.value >= 40) {
            messages.add('Curved road ahead.');
          }
          break;

        case 'ai_input_ghat_elevation_m':
        case 'ai_input_ghat_sharp_turns':
          if (f.value > 0) {
            messages.add('Mountain ghat road conditions detected.');
          }
          if (f.type == 'ai_input_ghat_sharp_turns' &&
              f.value > 0) {
            messages.add('Sharp turns ahead.');
          }
          break;

        case 'ai_input_hotspot_dist_m':
          if (f.value >= 0 && f.value <= 500) {
            messages.add('Accident-prone area nearby.');
          }
          break;

        case 'ai_input_hotspot_accidents':
          if (f.value > 0) {
            messages.add('Previous accidents recorded in this area.');
          }
          break;

        case 'ai_input_landslide_dist_m':
          if (f.value >= 0 && f.value <= 200) {
            messages.add('Landslide-prone area nearby.');
          }
          break;

        case 'ai_input_road_hazard_count':
          if (f.value > 0) {
            messages.add('Road hazards reported nearby.');
          }
          break;

        case 'ai_input_visibility_m':
          if (f.value >= 0 && f.value < 200) {
            messages.add('Extremely poor visibility. Drive with caution.');
          } else if (f.value >= 200 && f.value < 1000) {
            messages.add('Poor visibility ahead.');
          }
          break;

        case 'ai_input_rainfall_mm':
          if (f.value >= 15) {
            messages.add('Heavy rainfall conditions detected.');
          } else if (f.value >= 5) {
            messages.add('Rainfall detected. Road surfaces may be slippery.');
          }
          break;

        case 'ai_input_wind_kmh':
          if (f.value >= 30) {
            messages.add('Strong winds in this area.');
          }
          break;
      }
    }

    return messages.toSet().toList();
  }

  String _recommendedAction() {
    final level = section.riskLevel.toString().toUpperCase();

    if (level.contains('HIGH')) {
      return 'Reduce speed, stay alert and proceed with extra caution.';
    }

    if (level.contains('MEDIUM')) {
      return 'Drive carefully and watch for changing road conditions.';
    }

    if (level.contains('LOW')) {
      return 'Continue carefully and follow normal road safety rules.';
    }

    return 'Risk assessment is not available. Drive carefully.';
  }

  Color _riskColor() {
    final level = section.riskLevel.toString().toUpperCase();

    if (level.contains('HIGH')) return AppColors.riskHigh;
    if (level.contains('MEDIUM')) return AppColors.riskMedium;
    if (level.contains('LOW')) return AppColors.riskLow;

    return AppColors.riskUnassessed;
  }

  Widget _buildCondition(String message) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: AppColors.riskMedium,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: AppColors.textPrimary,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final displayRiskLevel =
        (section.riskScore == null && section.riskFactors.isEmpty)
            ? RiskLevel.unassessed
            : section.riskLevel;

    final messages = _getDriverMessages();

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(20),
        ),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            const SizedBox(height: 16),

            Row(
              children: [
                Expanded(
                  child: Text(
                    'Section ${section.sectionIndex + 1}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                RiskBadge(level: displayRiskLevel),
              ],
            ),

            const SizedBox(height: 12),

            Text(
              section.roadName,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),

            const SizedBox(height: 4),

            Text(
              'Road Length: ${section.formattedLength}',
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textMuted,
              ),
            ),

            const SizedBox(height: 18),
            const Divider(),
            const SizedBox(height: 12),

            const Text(
              'Road Conditions Ahead',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),

            const SizedBox(height: 10),

            if (messages.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border),
                ),
                child: const Text(
                  'No specific road condition warnings are available for this section. This does not guarantee that the road is free of hazards.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                    height: 1.5,
                  ),
                ),
              )
            else
              ...messages.map(_buildCondition),

            const SizedBox(height: 18),

            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _riskColor().withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: _riskColor().withValues(alpha: 0.35),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Recommended Action',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _recommendedAction(),
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ),

            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}