import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:app/core/theme/app_colors.dart';
import 'package:app/core/constants/api_constants.dart';
import 'package:app/data/cache/database_helper.dart';
import 'package:app/features/profile/reviewer_portal_screen.dart';
import 'package:provider/provider.dart';
import 'package:app/features/auth/auth_controller.dart';
import 'package:app/features/auth/login_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({Key? key}) : super(key: key);

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _isCheckingHealth = false;
  Map<String, dynamic>? _healthData;
  String? _healthError;

  int? _cachedRoutesCount;
  int? _cachedSafetyCount;
  bool _isLoadingCacheStats = false;

  @override
  void initState() {
    super.initState();
    _loadCacheStats();
  }

  Future<void> _loadCacheStats() async {
    setState(() => _isLoadingCacheStats = true);
    try {
      final db = await DatabaseHelper.instance.database;
      final routes = await db.rawQuery('SELECT COUNT(*) as cnt FROM cached_routes');
      final safety = await db.rawQuery('SELECT COUNT(*) as cnt FROM cached_safety');
      setState(() {
        _cachedRoutesCount = (routes.first['cnt'] as int?) ?? 0;
        _cachedSafetyCount = (safety.first['cnt'] as int?) ?? 0;
      });
    } catch (_) {
      // Graceful fallback if sqflite is running in test mock
    } finally {
      setState(() => _isLoadingCacheStats = false);
    }
  }

  Future<void> _clearCache() async {
    try {
      final db = await DatabaseHelper.instance.database;
      await db.delete('cached_routes');
      await db.delete('cached_safety');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Offline route and safety cache cleared.')),
        );
      }
      await _loadCacheStats();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to clear cache: $e')),
        );
      }
    }
  }

  Future<void> _checkBackendHealth() async {
    setState(() {
      _isCheckingHealth = true;
      _healthError = null;
    });

    try {
      final response = await http
          .get(Uri.parse(ApiConstants.healthUrl))
          .timeout(const Duration(seconds: 4));

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body) as Map<String, dynamic>;
        setState(() {
          _healthData = decoded;
        });
      } else {
        setState(() {
          _healthError = 'HTTP ${response.statusCode}: ${response.reasonPhrase}';
        });
      }
    } catch (e) {
      setState(() {
        _healthError = 'Server check failed: $e';
      });
    } finally {
      setState(() => _isCheckingHealth = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('System & Profile'),
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // App Banner
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: AppColors.border),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: const Color(0xFF1B4D3E),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.shield_rounded, color: Colors.white, size: 28),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'OptiRoad',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'AI Road Accident Hotspot & Risk System',
                            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                          ),
                          Text(
                            'Version 1.0.0 (Candidate C Formalized)',
                            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Authenticated User Profile Card
            Builder(
              builder: (ctx) {
                AuthController? auth;
                try {
                  auth = Provider.of<AuthController?>(ctx);
                } catch (_) {}
                final user = auth?.currentUser;

                return Card(
                  key: const Key('profile_user_card'),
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
                          children: [
                            CircleAvatar(
                              radius: 20,
                              backgroundColor: AppColors.primaryLight,
                              child: Icon(
                                user != null ? Icons.person : Icons.person_outline,
                                color: AppColors.primaryDark,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    user?.fullName.isNotEmpty == true ? user!.fullName : 'Guest Citizen',
                                    key: const Key('profile_user_name'),
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textPrimary,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    user?.email.isNotEmpty == true ? user!.email : 'Unauthenticated Session',
                                    key: const Key('profile_user_email'),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: (user?.isAdmin ?? false)
                                    ? AppColors.riskMedium.withOpacity(0.15)
                                    : AppColors.primaryLight,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                (user?.isAdmin ?? false) ? 'ADMIN' : (user != null ? 'CITIZEN' : 'GUEST'),
                                key: const Key('profile_user_role_badge'),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: (user?.isAdmin ?? false) ? AppColors.riskMedium : AppColors.primaryDark,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (user != null) ...[
                          const Divider(height: 24, color: AppColors.border),
                          if (user.phoneNumber.isNotEmpty)
                            _buildHealthRow('Phone Number', user.phoneNumber),
                          if (user.dateOfBirth.isNotEmpty)
                            _buildHealthRow('Date of Birth', user.dateOfBirth),
                          _buildHealthRow('Account Role', user.role),
                        ],
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            key: const Key('profile_logout_btn'),
                            icon: Icon(
                              user != null ? Icons.logout_rounded : Icons.login_rounded,
                              size: 16,
                              color: user != null ? AppColors.riskFailed : AppColors.primaryDark,
                            ),
                            label: Text(
                              user != null ? 'Sign Out' : 'Sign In / Switch Account',
                              style: TextStyle(
                                color: user != null ? AppColors.riskFailed : AppColors.primaryDark,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            onPressed: () async {
                              if (user != null && auth != null) {
                                await auth.logout();
                              }
                              if (ctx.mounted) {
                                Navigator.of(ctx, rootNavigator: true).pushAndRemoveUntil(
                                  MaterialPageRoute(builder: (_) => const LoginScreen()),
                                  (route) => false,
                                );
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 16),

            // Candidate C Safety Policy Card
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
                    const Row(
                      children: [
                        Icon(Icons.policy_outlined, color: AppColors.primary, size: 20),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Candidate C Safety Invariants',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '• Overall risk scores remain null without calibrated empirical models.\n'
                      '• Overall risk level strictly defaults to UNASSESSED.\n'
                      '• Missing data, offline mode, or provider failures never imply SAFE or CLEAR.\n'
                      '• Expired road-condition reports (>30 days) are excluded from active alerts.\n'
                      '• Community submissions enter PENDING state requiring verification.',
                      style: TextStyle(fontSize: 12, height: 1.5, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Offline Cache Card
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
                    const Row(
                      children: [
                        Icon(Icons.storage_rounded, color: AppColors.primary, size: 20),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Local Offline SQLite Cache',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_isLoadingCacheStats)
                      const LinearProgressIndicator(minHeight: 2)
                    else ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              'Cached Driving Routes:',
                              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _cachedRoutesCount != null ? '$_cachedRoutesCount record(s)' : 'Available',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              'Cached Safety Assessments:',
                              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _cachedSafetyCount != null ? '$_cachedSafetyCount record(s)' : 'Available',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const Key('profile_clear_cache_btn'),
                        icon: const Icon(Icons.delete_outline, size: 16, color: AppColors.riskFailed),
                        label: const Text('Clear Offline Cache', style: TextStyle(color: AppColors.riskFailed, fontSize: 13)),
                        onPressed: () {
                          showDialog(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Clear Offline Cache?'),
                              content: const Text('This will remove locally stored routes and safety snapshots.'),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                                ElevatedButton(
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    _clearCache();
                                  },
                                  child: const Text('Clear'),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Backend Health Diagnostic Card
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
                    const Row(
                      children: [
                        Icon(Icons.health_and_safety_outlined, color: AppColors.primary, size: 20),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Backend Diagnostics & PostGIS Health',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_healthError != null)
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.riskFailed.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(_healthError!, style: const TextStyle(fontSize: 12, color: AppColors.riskFailed)),
                      ),
                    if (_healthData != null) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildHealthRow('Host', ApiConstants.baseUrl),
                            _buildHealthRow('Status', _healthData!['status'] ?? 'unknown'),
                            _buildHealthRow('Database', _healthData!['database'] ?? _healthData!['dependencies']?['database']?['status'] ?? 'unknown'),
                            _buildHealthRow('PostGIS Spatial', _healthData!['postgis'] ?? _healthData!['dependencies']?['postgis']?['status'] ?? 'unknown'),
                            if (_healthData!['postgis_version'] != null)
                              _buildHealthRow('PostGIS Version', _healthData!['postgis_version'].toString()),
                            if (_healthData!['uptime_seconds'] != null)
                              _buildHealthRow('Uptime', '${_healthData!['uptime_seconds']}s'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        key: const Key('profile_check_health_btn'),
                        onPressed: _isCheckingHealth ? null : _checkBackendHealth,
                        icon: _isCheckingHealth
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.sync, size: 16),
                        label: Text(_isCheckingHealth ? 'Pinging API...' : 'Run Diagnostics Check'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Reviewer & Admin Moderation Portal Card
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
                    const Row(
                      children: [
                        Icon(Icons.admin_panel_settings_outlined, color: AppColors.primary, size: 20),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Reviewer & Admin Moderation Portal',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Protected portal for authorized road-safety reviewers to inspect live database aggregates and moderate pending community hazard submissions.',
                      style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const Key('profile_open_reviewer_portal_btn'),
                        icon: const Icon(Icons.shield_outlined, size: 16),
                        label: const Text('Access Reviewer Portal'),
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const ReviewerPortalScreen()),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHealthRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
