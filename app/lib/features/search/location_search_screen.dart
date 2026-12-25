import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:app/core/theme/app_colors.dart';
import 'package:app/features/search/search_controller.dart';

class LocationSearchScreen extends StatelessWidget {
  final String title;

  const LocationSearchScreen({Key? key, required this.title}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => LocationSearchController(),
      child: Scaffold(
        appBar: AppBar(
          title: Text(title),
        ),
        body: Consumer<LocationSearchController>(
          builder: (context, searchCtrl, _) {
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: 'Search city, landmark, or area...',
                      prefixIcon: const Icon(Icons.search, color: AppColors.primary),
                      suffixIcon: searchCtrl.isLoading
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                            )
                          : null,
                    ),
                    onChanged: searchCtrl.onQueryChanged,
                  ),
                ),

                if (searchCtrl.error != null)
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppColors.riskFailed.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.riskFailed.withOpacity(0.2)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline, size: 18, color: AppColors.riskFailed),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            searchCtrl.error!,
                            style: const TextStyle(color: AppColors.textPrimary, fontSize: 13),
                          ),
                        ),
                        if (searchCtrl.lastQuery.length >= 2) ...[
                          const SizedBox(width: 8),
                          TextButton(
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: searchCtrl.isLoading ? null : () => searchCtrl.retry(),
                            child: const Text('Retry', style: TextStyle(fontWeight: FontWeight.w700)),
                          ),
                        ],
                      ],
                    ),
                  ),

                Expanded(
                  child: ListView.separated(
                    itemCount: searchCtrl.results.length,
                    separatorBuilder: (_, __) => const Divider(height: 1, indent: 56),
                    itemBuilder: (context, index) {
                      final item = searchCtrl.results[index];
                      return ListTile(
                        leading: const CircleAvatar(
                          backgroundColor: AppColors.surface,
                          child: Icon(Icons.place_outlined, color: AppColors.primary, size: 20),
                        ),
                        title: Text(
                          item['display_name'] as String? ?? 'Unknown',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${(item['latitude'] as double).toStringAsFixed(4)}, ${(item['longitude'] as double).toStringAsFixed(4)}',
                          style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                        ),
                        onTap: () {
                          Navigator.pop(context, item);
                        },
                      );
                    },
                  ),
                ),

                // OSM Mandatory Attribution
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  color: AppColors.surface,
                  child: const Center(
                    child: Text(
                      'Search data © OpenStreetMap contributors, ODbL 1.0',
                      style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
