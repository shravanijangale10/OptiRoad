import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:app/core/theme/app_colors.dart';
import 'package:app/data/cache/database_helper.dart';
import 'package:app/features/route/route_controller.dart';
import 'package:app/models/risk_model.dart';
import 'package:app/widgets/risk_badge.dart';

class OfflineRoutesSheet extends StatefulWidget {
  final ValueChanged<String>? onRouteSelected;

  const OfflineRoutesSheet({Key? key, this.onRouteSelected}) : super(key: key);

  static Future<void> show(
    BuildContext context, {
    ValueChanged<String>? onRouteSelected,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => OfflineRoutesSheet(onRouteSelected: onRouteSelected),
    );
  }

  @override
  State<OfflineRoutesSheet> createState() => _OfflineRoutesSheetState();
}

class _OfflineRoutesSheetState extends State<OfflineRoutesSheet> {
  List<Map<String, dynamic>> _routes = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadRoutes();
  }

  Future<void> _loadRoutes() async {
    final rows = await DatabaseHelper.instance.getDownloadedRoutes();
    if (mounted) {
      setState(() {
        _routes = rows;
        _loading = false;
      });
    }
  }

  Future<void> _deleteRoute(String routeId) async {
    await DatabaseHelper.instance.deleteDownloadedRoute(routeId);
    await _loadRoutes();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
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
              children: const [
                Icon(Icons.offline_pin_rounded, color: AppColors.primaryDark, size: 22),
                SizedBox(width: 8),
                Text(
                  'Downloaded Offline Routes',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Routes, map tiles, and safety assessments cached in SQLite for offline navigation.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_routes.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: const Column(
                  children: [
                    Icon(Icons.cloud_download_outlined, size: 36, color: AppColors.textMuted),
                    SizedBox(height: 8),
                    Text(
                      'No offline routes downloaded yet',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Open any analyzed route and tap Download Offline to save maps and safety data.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 340),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _routes.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final r = _routes[index];
                    final routeId = r['route_id'] as String? ?? '';
                    final origin = r['origin_name'] as String? ?? 'Origin';
                    final dest = r['dest_name'] as String? ?? 'Destination';
                    final riskLevel = RiskLevel.fromString(r['overall_risk_level'] as String?);
                    final distKm = ((r['total_distance_meters'] as num?)?.toDouble() ?? 0.0) / 1000.0;
                    final tileCount = r['tile_count'] as int? ?? 0;
                    final downloadedAtStr = r['downloaded_at'] as String?;
                    String timeLabel = '';
                    if (downloadedAtStr != null) {
                      try {
                        final dt = DateTime.parse(downloadedAtStr).toLocal();
                        timeLabel = DateFormat('MMM d, HH:mm').format(dt);
                      } catch (_) {}
                    }

                    return InkWell(
                      onTap: () async {
                        Navigator.of(context).pop();
                        if (widget.onRouteSelected != null) {
                          widget.onRouteSelected!(routeId);
                        } else {
                          await context.read<RouteController>().loadOfflineRoute(routeId);
                        }
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.card,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '$origin → $dest',
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textPrimary,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      RiskBadge(level: riskLevel, compact: true),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${distKm.toStringAsFixed(1)} km • $tileCount map tiles${timeLabel.isNotEmpty ? ' • $timeLabel' : ''}',
                                          style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, color: AppColors.textMuted, size: 20),
                              tooltip: 'Remove offline copy',
                              onPressed: () => _deleteRoute(routeId),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

