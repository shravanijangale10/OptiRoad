import 'package:flutter/material.dart';
import 'package:app/core/theme/app_colors.dart';
import 'package:intl/intl.dart';

class OfflineBanner extends StatelessWidget {
  final DateTime cachedAt;

  const OfflineBanner({Key? key, required this.cachedAt}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final formattedTime = DateFormat('MMM d, h:mm a').format(cachedAt);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: AppColors.alertWarning.withOpacity(0.15),
      child: Row(
        children: [
          const Icon(Icons.cloud_off_rounded, size: 18, color: AppColors.alertWarning),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Offline Mode · Showing cached data from $formattedTime',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: Color(0xFF92400E), // Amber 800
              ),
            ),
          ),
        ],
      ),
    );
  }
}
