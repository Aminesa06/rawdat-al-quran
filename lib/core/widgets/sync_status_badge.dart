import 'package:flutter/material.dart';
import '../../app/theme/app_colors.dart';
import '../../app/theme/app_typography.dart';

enum SyncBadgeStatus {
  synced,
  pending,
  failed,
}

/// شارة حالة المزامنة المشتركة (تمت / انتظار / تعذرت) وفق مرجع Figma 4:23.
class SyncStatusBadge extends StatelessWidget {
  const SyncStatusBadge({
    required this.status,
    this.onTap,
    super.key,
  });

  final SyncBadgeStatus status;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (String label, Color color, IconData icon) = switch (status) {
      SyncBadgeStatus.synced => ('تمت', AppColors.success, Icons.cloud_done_outlined),
      SyncBadgeStatus.pending => ('انتظار', AppColors.warning, Icons.cloud_upload_outlined),
      SyncBadgeStatus.failed => ('تعذرت', AppColors.error, Icons.cloud_off_outlined),
    };

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: AppTypography.label.copyWith(color: color, fontSize: 12),
          ),
        ],
      ),
      ),
    );
  }
}
