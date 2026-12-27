import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:app/core/theme/app_colors.dart';
import 'package:app/data/datasources/api_remote_datasource.dart';
import 'package:app/features/auth/auth_controller.dart';
import 'package:app/features/auth/login_screen.dart';
import 'package:app/features/navigation/main_navigation_shell.dart';
import 'package:file_picker/file_picker.dart';
import 'package:app/core/config/backend_config.dart';

class ReviewerPortalScreen extends StatefulWidget {
  final ApiRemoteDataSource? apiDataSource;

  const ReviewerPortalScreen({Key? key, this.apiDataSource}) : super(key: key);

  @override
  State<ReviewerPortalScreen> createState() => _ReviewerPortalScreenState();
}

class _ReviewerPortalScreenState extends State<ReviewerPortalScreen> {
  late final ApiRemoteDataSource _api;
  final TextEditingController _keyController = TextEditingController();

  String? _authenticatedKey;
  bool _isAuthenticating = false;
  String? _authError;

  // Real Database Metrics
  Map<String, dynamic>? _adminMetrics;

  // Moderation Reports
  List<Map<String, dynamic>> _pendingReports = [];
  bool _isUploadingCsv = false;

  List<Map<String, dynamic>> _verifiedReports = [];

  @override
  void initState() {
    super.initState();
    _api = widget.apiDataSource ?? ApiRemoteDataSource();
  }

  @override
  void dispose() {
    _keyController.dispose();
    super.dispose();
  }

  Future<void> _authenticate() async {
    final key = _keyController.text.trim();
    if (key.isEmpty) {
      setState(() => _authError = 'Reviewer key cannot be empty');
      return;
    }

    setState(() {
      _isAuthenticating = true;
      _authError = null;
    });

    try {
      final summary = await _api.fetchAdminRiskSummary(key);
      final reports = await _api.fetchAdminReports(key);
      final verifiedReports = await _api.fetchVerifiedReports(key);

      setState(() {
        _authenticatedKey = key;
        _adminMetrics = summary;
        _pendingReports = reports;
	_verifiedReports = verifiedReports;
        _isAuthenticating = false;
      });
    } on ApiException catch (e) {
      setState(() {
        _isAuthenticating = false;
        if (e.statusCode == 401 || e.statusCode == 403) {
          _authError =
              'Access Denied: Invalid reviewer key. All administrative operations require valid server-side authorization.';
        } else {
          _authError = 'Authentication error: ${e.message}';
        }
      });
    } catch (e) {
      setState(() {
        _isAuthenticating = false;
        _authError = 'Connection failed: ${e.toString()}';
      });
    }
  }

  Future<void> _refreshData() async {
    if (_authenticatedKey == null) return;

    try {
      final summary = await _api.fetchAdminRiskSummary(_authenticatedKey!);
      final reports = await _api.fetchAdminReports(_authenticatedKey!);
      final verifiedReports =await _api.fetchVerifiedReports(_authenticatedKey!);

      if (mounted) {
        setState(() {
          _adminMetrics = summary;
          _pendingReports = reports;
	  _verifiedReports = verifiedReports;
        });
      }
    } catch (_) {
      // Keep existing data on failure
    }
  }

  Future<void> _pickAndUploadCsv() async {
  if (_authenticatedKey == null || _isUploadingCsv) return;

  try {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['csv'],
    );

    if (file == null) return;

    final bytes = await file.readAsBytes();

    setState(() => _isUploadingCsv = true);

    final uploadResult = await _api.uploadAdminCsv(
      bytes: bytes,
      filename: file.name,
      reviewerKey: _authenticatedKey!,
    );

    if (!mounted) return;

    await _refreshData();

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Import successful: ${uploadResult['dataset']} | '
          'Inserted: ${uploadResult['inserted']} | '
          'Updated: ${uploadResult['updated']} | '
          'Failed: ${uploadResult['failed']}',
        ),
        duration: const Duration(seconds: 6),
      ),
    );
  } catch (e) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('CSV upload failed: $e')),
      );
    }
  } finally {
    if (mounted) {
      setState(() => _isUploadingCsv = false);
    }
  }
}

  Future<void> _moderateReport(String reportId, String status) async {
    if (_authenticatedKey == null) return;

    try {
      await _api.updateReportVerification(reportId, status, _authenticatedKey!);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Report successfully marked as $status.'),
            backgroundColor: status == 'VERIFIED'
                ? AppColors.primary
                : AppColors.riskFailed,
          ),
        );
      }
      await _refreshData();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Moderation action failed: ${e.message}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error: ${e.toString()}')));
      }
    }
  }

  void _signOut() {
    setState(() {
      _authenticatedKey = null;
      _adminMetrics = null;
      _pendingReports = [];
      _keyController.clear();
      _authError = null;
      _verifiedReports = [];
    });
  }
Future<void> _resolveReport(String reportId) async {
  if (_authenticatedKey == null) return;

  try {
    await _api.resolveReport(reportId, _authenticatedKey!);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Hazard successfully marked as RESOLVED.'),
          backgroundColor: AppColors.primary,
        ),
      );
    }

    await _refreshData();
  } on ApiException catch (e) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to resolve report: ${e.message}'),
        ),
      );
    }
  } catch (e) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    }
  }
}

  AuthController? _getAuthController() {
    try {
      return Provider.of<AuthController>(context, listen: false);
    } catch (_) {
      return null;
    }
  }

  void _handleBackNavigation() {
    // 1. If previous route exists in the navigation stack, navigate to actual previous route
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }

    // 2. Safe, intentional fallback when opened as initial route / no previous route exists:
    // Determine target route according to current authentication flow:
    final auth = _getAuthController();
    if (auth != null && auth.isAuthenticated) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const MainNavigationShell()),
      );
    } else if (auth != null) {
      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handleBackNavigation();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            key: const Key('reviewer_portal_back_btn'),
            icon: const Icon(Icons.arrow_back),
            tooltip: 'Go back',
            onPressed: _handleBackNavigation,
          ),
          title: const Text('Reviewer & Admin Portal'),
          elevation: 0,
          actions: [
            if (_authenticatedKey != null)
              IconButton(
                icon: const Icon(Icons.logout, size: 20),
                tooltip: 'Sign Out Reviewer',
                onPressed: _signOut,
              ),
          ],
        ),
        body: _authenticatedKey == null
            ? _buildAuthView()
            : _buildDashboardView(),
      ),
    );
  }

  Widget _buildAuthView() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Security Header
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.security_rounded,
                  color: AppColors.primaryDark,
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Restricted Area',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      'Server-Enforced Reviewer Authorization',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'This portal allows authorized safety officials to inspect live database metrics, moderate pending community road hazard reports and importing csv',
            style: TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 20),

          // Key Input Card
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
                  const Text(
                    'Reviewer Secret Key *',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('reviewer_key_field'),
                    controller: _keyController,
                    obscureText: true,
                    decoration: InputDecoration(
                      hintText: 'Enter secret authorization key',
                      prefixIcon: const Icon(
                        Icons.key,
                        color: AppColors.primary,
                        size: 18,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: ElevatedButton.icon(
                      key: const Key('reviewer_auth_submit_btn'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1B4D3E),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: _isAuthenticating ? null : _authenticate,
                      icon: _isAuthenticating
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.lock_open_rounded, size: 18),
                      label: Text(
                        _isAuthenticating
                            ? 'Authenticating...'
                            : 'Authenticate Reviewer Session',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          if (_authError != null)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.riskFailed.withOpacity(0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: AppColors.riskFailed.withOpacity(0.2),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.error_outline,
                    color: AppColors.riskFailed,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _authError!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.riskFailed,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildReportPhoto(String? photoUrl) {
  if (photoUrl == null || photoUrl.isEmpty) {
    return const SizedBox.shrink();
  }

  final imageUrl = photoUrl.startsWith('http')
    ? photoUrl
    : '${BackendConfig.instance.activeRootUrl}$photoUrl';

  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Align(
      alignment: Alignment.centerLeft,
      child: GestureDetector(
        onTap: () {
          showDialog(
            context: context,
            builder: (context) => Dialog(
              child: InteractiveViewer(
                child: Image.network(imageUrl),
              ),
            ),
          );
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 180,
            height: 100,
            child: Image.network(
              imageUrl,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const Center(
                child: Text('Unable to load hazard photo'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

  Widget _buildDashboardView() {
    return RefreshIndicator(
      onRefresh: _refreshData,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Session Banner
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.primary.withOpacity(0.2)),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.verified_user_rounded,
                    color: AppColors.primaryDark,
                    size: 16,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Session Authenticated • Reviewer Access Granted',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primaryDark,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Section 1: Real Database Aggregates
            const Text(
              'Database-Backed Administrative Metrics',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Real aggregates computed directly from PostgreSQL/PostGIS spatial tables.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),

            if (_adminMetrics != null) ...[
              Row(
                children: [
                  _buildMetricCard(
                    'Routes Analyzed',
                    '${_adminMetrics!['total_routes_analyzed'] ?? 0}',
                    Icons.alt_route,
                  ),
                  const SizedBox(width: 10),
                  _buildMetricCard(
                    'Ghat Passes',
                    '${_adminMetrics!['monitored_ghats_count'] ?? 0}',
                    Icons.terrain_outlined,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _buildMetricCard(
                    'High-Risk Hotspots',
                    '${_adminMetrics!['high_risk_cluster_count'] ?? 0}',
                    Icons.warning_amber_rounded,
                  ),
                  const SizedBox(width: 10),
                  _buildMetricCard(
                    'Verified Hazards',
                    '${_adminMetrics!['verified_reports_count'] ?? 0}',
                    Icons.verified_outlined,
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Candidate C Invariant Note
                            // Average Risk Score — calculated from completed route analyses
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Average Risk Score',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _adminMetrics!['average_risk_score'] != null
                          ? (_adminMetrics!['average_risk_score'] as num)
                              .toStringAsFixed(2)
                          : 'Not Available',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Average score across completed route analyses.',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 20),

            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: const BorderSide(color: AppColors.border),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(
                          Icons.upload_file_rounded,
                          color: AppColors.primary,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Import Original Accident Data',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Upload a supported CSV dataset to import records '
                      'into the project database.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _isUploadingCsv ? null : _pickAndUploadCsv,
                        icon: _isUploadingCsv
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.upload_file),
                        label: Text(
                          _isUploadingCsv
                              ? 'Importing CSV...'
                              : 'Choose CSV File',
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF1B4D3E),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),
            // Section 2: Pending Hazard Moderation
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Pending Hazard Submissions (${_pendingReports.length})',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.refresh, size: 18),
                  onPressed: _refreshData,
                  tooltip: 'Refresh Moderation Queue',
                ),
              ],
            ),
            const SizedBox(height: 8),

            if (_pendingReports.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border),
                ),
                child: const Center(
                  child: Text(
                    'No pending community hazard reports in queue.',
                    style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _pendingReports.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final report = _pendingReports[index];
                  final reportId = report['id'] as String? ?? '';
                  final hazardType =
                      report['hazard_type'] as String? ?? 'Hazard';
                  final severity = report['severity'] as String? ?? 'Moderate';
                  final desc =
                      report['description'] as String? ??
                      'No description provided';
                  final reportedAt = report['reported_at'] as String? ?? '';
                  final latitude = report['latitude'];
                  final longitude = report['longitude'];
                  final locationName = report['location_name'] as String?;
                  final photoUrl = report['photo_url'] as String?;

                  return Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: const BorderSide(color: AppColors.border),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  hazardType,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.riskMedium.withOpacity(0.12),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  severity,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.riskMedium,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),

                          Text(
                            desc,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),

                          const SizedBox(height: 10),

                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.location_on,
                                size: 17,
                                color: AppColors.primary,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      locationName?.isNotEmpty == true
                                          ? locationName!
                                          : 'Location name not available',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      'Latitude: ${latitude ?? "N/A"}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                    Text(
                                      'Longitude: ${longitude ?? "N/A"}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),

                          _buildReportPhoto(photoUrl),
                          const SizedBox(height: 6),
                          Text(
                            'Reported: ${reportedAt.isNotEmpty ? reportedAt.substring(0, 10) : "Recent"}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.textMuted,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppColors.riskFailed,
                                    side: const BorderSide(
                                      color: AppColors.riskFailed,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                  ),
                                  icon: const Icon(Icons.close, size: 14),
                                  label: const Text(
                                    'Reject',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                  onPressed: () =>
                                      _moderateReport(reportId, 'REJECTED'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF1B4D3E),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                  ),
                                  icon: const Icon(Icons.check, size: 14),
                                  label: const Text(
                                    'Verify',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                  onPressed: () =>
                                      _moderateReport(reportId, 'VERIFIED'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
           const SizedBox(height: 24),
 // Section 3: Verified Hazards Awaiting Resolution
            Text(
              'Verified Hazards Awaiting Resolution (${_verifiedReports.length})',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),

            const SizedBox(height: 10),

            if (_verifiedReports.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border),
                ),
                child: const Center(
                  child: Text(
                    'No verified hazards awaiting resolution.',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _verifiedReports.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final report = _verifiedReports[index];

                  final reportId = report['id'] as String? ?? '';
                  final hazardType =
                      report['hazard_type'] as String? ?? 'Hazard';
                  final severity =
                      report['severity'] as String? ?? 'Unknown';
                  final description =
                      report['description'] as String? ??
                          'No description provided';
                  final locationName =
                      report['location_name'] as String?;
                  final photoUrl = report['photo_url'] as String?;
                  final verifiedAt =
                      report['verified_at']?.toString() ?? '';

                  return Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: const BorderSide(color: AppColors.border),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            hazardType,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text('Severity: $severity'),
                          const SizedBox(height: 6),
                          Text(description),
                          const SizedBox(height: 6),
                          Text(
                            'Location: ${locationName?.isNotEmpty == true ? locationName : "Not available"}',
                          ),
                          _buildReportPhoto(photoUrl),
                          if (verifiedAt.isNotEmpty)
                            Text(
                              'Verified: ${verifiedAt.length >= 10 ? verifiedAt.substring(0, 10) : verifiedAt}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.textMuted,
                              ),
                            ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: reportId.isEmpty
                                  ? null
                                  : () => _resolveReport(reportId),
                              icon: const Icon(
                                Icons.check_circle_outline,
                                size: 16,
                              ),
                              label: const Text('Mark as Resolved'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF1B4D3E),
                                foregroundColor: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricCard(String label, String value, IconData icon) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: AppColors.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              value,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
