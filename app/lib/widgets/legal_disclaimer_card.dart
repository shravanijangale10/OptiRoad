import 'package:flutter/material.dart';
import 'package:app/core/theme/app_colors.dart';

class LegalDisclaimerCard extends StatelessWidget {
  final String disclaimer;

  const LegalDisclaimerCard({
    Key? key,
    this.disclaimer =
        'Risk classifications and hazard alerts are advisory estimates based on historical and environmental records. They do not constitute a guarantee of road conditions or accident immunity.',
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.textMuted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              disclaimer,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
