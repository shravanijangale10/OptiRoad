import 'package:flutter/material.dart';

class AppColors {
  // Brand
  static const Color primary = Color(0xFF10B981); // Emerald Green 500
  static const Color primaryDark = Color(0xFF059669); // Emerald 600
  static const Color primaryLight = Color(0xFFD1FAE5); // Emerald 100

  // Surface & Backgrounds (Clean Light Design)
  static const Color background = Color(0xFFFFFFFF);
  static const Color surface = Color(0xFFF9FAFB);
  static const Color card = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFE5E7EB);
  static const Color divider = Color(0xFFF3F4F6);

  // Text Hierarchy
  static const Color textPrimary = Color(0xFF111827);
  static const Color textSecondary = Color(0xFF4B5563);
  static const Color textMuted = Color(0xFF9CA3AF);
  static const Color textInverse = Color(0xFFFFFFFF);

  // Risk Classification System (Strict Adherence)
  static const Color riskLow = Color(0xFF10B981); // Valid LOW (Green)
  static const Color riskMedium = Color(0xFFF59E0B); // Valid MEDIUM (Amber)
  static const Color riskHigh = Color(0xFFEF4444); // Valid HIGH (Red)
  static const Color riskUnassessed = Color(0xFF64748B); // Slate Gray (Neutral Unassessed)
  static const Color riskFailed = Color(0xFFDC2626); // Crimson Red

  // Map & Route Accents
  static const Color routePreview = Color(0xFF2563EB); // Royal Blue
  static const Color originPin = Color(0xFF10B981); // Green
  static const Color destPin = Color(0xFFEF4444); // Red
  static const Color hotspotPin = Color(0xFFDC2626); // Crimson
  static const Color alertWarning = Color(0xFFF59E0B); // Amber
}
