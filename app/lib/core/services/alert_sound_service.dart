import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:app/data/cache/database_helper.dart';
import 'package:app/models/risk_model.dart';
import 'package:app/models/safety_model.dart';

/// Service that triggers warning beeps for High Risk and Severe Visibility alerts,
/// with duplicate-alert prevention and a persistent mute option.
class AlertSoundService extends ChangeNotifier {
  static const String _muteSessionKey = 'alerts_muted';

  final DatabaseHelper databaseHelper;
  final Future<void> Function()? _customBeepPlayer;
  final Duration cooldown;

  bool _isMuted = false;
  bool _muteLoaded = false;
  final Map<String, DateTime> _alertedHistory = {};

  AlertSoundService({
    DatabaseHelper? databaseHelper,
    Future<void> Function()? customBeepPlayer,
    this.cooldown = const Duration(seconds: 30),
  })  : databaseHelper = databaseHelper ?? DatabaseHelper.instance,
        _customBeepPlayer = customBeepPlayer;

  bool get isMuted => _isMuted;

  Future<void> loadMutePreference() async {
    if (_muteLoaded) return;
    _muteLoaded = true;
    final val = await databaseHelper.getSessionValue(_muteSessionKey);
    if (val != null) {
      _isMuted = val == 'true';
      notifyListeners();
    }
  }

  Future<void> setMuted(bool muted) async {
    _isMuted = muted;
    _muteLoaded = true;
    await databaseHelper.saveSessionValue(_muteSessionKey, muted.toString());
    notifyListeners();
  }

  Future<void> toggleMute() async {
    await setMuted(!_isMuted);
  }

  /// Evaluates a [SafetyModel] and plays a warning beep if High Risk or Severe Visibility
  /// is detected, subject to duplicate-alert prevention and mute state.
  /// Returns `true` if a beep was actually emitted.
  Future<bool> evaluateAndBeep(SafetyModel safety, {DateTime? now}) async {
    await loadMutePreference();
    if (_isMuted) return false;

    final currentTime = now ?? DateTime.now().toUtc();
    final hasHighRisk = safety.overallRiskLevel == RiskLevel.high ||
        safety.sections.any((s) => s.riskLevel == RiskLevel.high);

    final hasSevereVisibility = hasSevereVisibilityAlert(safety);

    if (!hasHighRisk && !hasSevereVisibility) {
      return false;
    }

    final triggerKeys = <String>[];
    if (hasHighRisk) triggerKeys.add('high_risk:${safety.analysisId}');
    if (hasSevereVisibility) triggerKeys.add('severe_vis:${safety.analysisId}');

    // Check if at least one active trigger hasn't already alerted within cooldown
    bool shouldBeep = false;
    for (final key in triggerKeys) {
      final lastAlerted = _alertedHistory[key];
      if (lastAlerted == null || currentTime.difference(lastAlerted) >= cooldown) {
        shouldBeep = true;
        _alertedHistory[key] = currentTime;
      }
    }

    if (!shouldBeep) return false;

    await _emitBeep();
    return true;
  }

  /// Returns true if any weather observation has visibility < 200m
  /// or if any safety alert is of type `severe_visibility`.
  static bool hasSevereVisibilityAlert(SafetyModel safety) {
    for (final w in safety.weather) {
      final vis = (w['visibility_meters'] as num?)?.toDouble();
      final level = (w['visibility_level'] as String?)?.toUpperCase();
      if (level == 'SEVERE' || (vis != null && vis < 200.0)) {
        return true;
      }
    }
    for (final a in safety.alerts) {
      if ((a['alert_type'] as String?) == 'severe_visibility') {
        return true;
      }
    }
    return false;
  }

  /// Returns true if any weather observation has visibility < 1000m (but >= 200m)
  /// or if any safety alert is of type `low_visibility`.
  static bool hasLowVisibilityAlert(SafetyModel safety) {
    for (final w in safety.weather) {
      final vis = (w['visibility_meters'] as num?)?.toDouble();
      final level = (w['visibility_level'] as String?)?.toUpperCase();
      if (level == 'LOW' || (vis != null && vis >= 200.0 && vis < 1000.0)) {
        return true;
      }
    }
    for (final a in safety.alerts) {
      if ((a['alert_type'] as String?) == 'low_visibility') {
        return true;
      }
    }
    return false;
  }

  Future<void> _emitBeep() async {
    if (_customBeepPlayer != null) {
      await _customBeepPlayer();
      return;
    }
    try {
      await SystemSound.play(SystemSoundType.alert);
      await HapticFeedback.heavyImpact();
    } catch (_) {
      // Ignore platform audio errors in headless/test environments
    }
  }

  @visibleForTesting
  void clearHistory() {
    _alertedHistory.clear();
  }
}

