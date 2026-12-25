import 'package:flutter/material.dart';
import 'package:app/core/theme/app_colors.dart';

enum RiskLevel {
  low,
  medium,
  high,
  unassessed,
  failed;

  static RiskLevel fromString(String? level) {
    if (level == null) return RiskLevel.unassessed;
    switch (level.toUpperCase()) {
      case 'LOW':
        return RiskLevel.low;
      case 'MEDIUM':
      case 'MODERATE':
        return RiskLevel.medium;
      case 'HIGH':
      case 'CRITICAL':
        return RiskLevel.high;
      case 'FAILED':
        return RiskLevel.failed;
      default:
        return RiskLevel.unassessed;
    }
  }

  String get displayName {
    switch (this) {
      case RiskLevel.low:
        return 'Low Risk';
      case RiskLevel.medium:
        return 'Medium Risk';
      case RiskLevel.high:
        return 'High Risk';
      case RiskLevel.unassessed:
        return 'Risk Not Assessed';
      case RiskLevel.failed:
        return 'Failed';
    }
  }

  Color get color {
    switch (this) {
      case RiskLevel.low:
        return AppColors.riskLow;
      case RiskLevel.medium:
        return AppColors.riskMedium;
      case RiskLevel.high:
        return AppColors.riskHigh;
      case RiskLevel.unassessed:
        return AppColors.riskUnassessed;
      case RiskLevel.failed:
        return AppColors.riskFailed;
    }
  }

  IconData get icon {
    switch (this) {
      case RiskLevel.low:
        return Icons.check_circle_outline;
      case RiskLevel.medium:
        return Icons.warning_amber_rounded;
      case RiskLevel.high:
        return Icons.report_problem_rounded;
      case RiskLevel.unassessed:
        return Icons.help_outline_rounded;
      case RiskLevel.failed:
        return Icons.error_outline_rounded;
    }
  }
}

class RiskFactorItem {
  final String type;
  final double value;
  final double weight;

  RiskFactorItem({
    required this.type,
    required this.value,
    required this.weight,
  });

  factory RiskFactorItem.fromJson(Map<String, dynamic> json) {
    return RiskFactorItem(
      type: json['type'] as String? ?? 'General',
      value: (json['value'] as num?)?.toDouble() ?? 0.0,
      weight: (json['weight'] as num?)?.toDouble() ?? 0.0,
    );
  }
}
