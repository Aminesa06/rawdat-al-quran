import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../app/theme/app_colors.dart';
import '../sync/application/sync_queue_providers.dart';
import '../../features/auth/presentation/auth_controller.dart';
import '../../features/auth/domain/user_profile.dart';
import 'sync_status_badge.dart';
import '../services/app_update_service.dart';
import '../database/local_database.dart';
import '../sync/domain/sync_queue_operation.dart';

class RoleNavItem {
  const RoleNavItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
}

/// عناصر التنقل السفلي الخمسة المعتمدة لكل دور وفق Figma 11:1882.
List<RoleNavItem> navItemsForRole(UserRole role) {
  switch (role) {
    case UserRole.admin:
    case UserRole.mainSupervisor:
      return const [
        RoleNavItem(
          label: 'الرئيسية',
          icon: Icons.home_outlined,
          activeIcon: Icons.home,
        ),
        RoleNavItem(
          label: 'الطلبة',
          icon: Icons.person_outline,
          activeIcon: Icons.person,
        ),
        RoleNavItem(
          label: 'الأفواج',
          icon: Icons.groups_outlined,
          activeIcon: Icons.groups,
        ),
        RoleNavItem(
          label: 'التأطير',
          icon: Icons.business_center_outlined,
          activeIcon: Icons.business_center,
        ),
        RoleNavItem(
          label: 'المزيد',
          icon: Icons.more_horiz_outlined,
          activeIcon: Icons.more_horiz,
        ),
      ];
    case UserRole.secondarySupervisor:
      return const [
        RoleNavItem(
          label: 'الرئيسية',
          icon: Icons.home_outlined,
          activeIcon: Icons.home,
        ),
        RoleNavItem(
          label: 'الطلبة',
          icon: Icons.person_outline,
          activeIcon: Icons.person,
        ),
        RoleNavItem(
          label: 'الأفواج',
          icon: Icons.groups_outlined,
          activeIcon: Icons.groups,
        ),
        RoleNavItem(
          label: 'الجدول',
          icon: Icons.calendar_today_outlined,
          activeIcon: Icons.calendar_today,
        ),
        RoleNavItem(
          label: 'المزيد',
          icon: Icons.more_horiz_outlined,
          activeIcon: Icons.more_horiz,
        ),
      ];
    case UserRole.instructor:
      return const [
        RoleNavItem(
          label: 'الرئيسية',
          icon: Icons.home_outlined,
          activeIcon: Icons.home,
        ),
        RoleNavItem(
          label: 'أفواجي',
          icon: Icons.groups_outlined,
          activeIcon: Icons.groups,
        ),
        RoleNavItem(
          label: 'الجدول',
          icon: Icons.calendar_today_outlined,
          activeIcon: Icons.calendar_today,
        ),
        RoleNavItem(
          label: 'الإعلانات',
          icon: Icons.notifications_none,
          activeIcon: Icons.notifications,
        ),
        RoleNavItem(
          label: 'المزيد',
          icon: Icons.more_horiz_outlined,
          activeIcon: Icons.more_horiz,
        ),
      ];
  }
}

/// الهيكل المشترك للتنقل حسب الدور (AppBar + شارة المزامنة + شريط التنقل السفلي).
class RoleShellScaffold extends ConsumerWidget {
  const RoleShellScaffold({
    required this.role,
    required this.title,
    required this.currentIndex,
    required this.onDestinationSelected,
    required this.body,
    this.syncStatus,
    this.actions,
    super.key,
  });

  final UserRole role;
  final String title;
  final int currentIndex;
  final ValueChanged<int> onDestinationSelected;
  final Widget body;
  final SyncBadgeStatus? syncStatus;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = navItemsForRole(role);
    final update = ref.watch(appUpdateProvider);
    final queueStatus = ref.watch(syncBadgeStatusProvider);
    final SyncBadgeStatus resolvedSyncStatus = syncStatus ??
        queueStatus.when<SyncBadgeStatus>(
          data: (status) => status,
          loading: () => SyncBadgeStatus.pending,
          error: (_, __) => SyncBadgeStatus.failed,
        );

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(title),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Center(
              child: SyncStatusBadge(
                status: resolvedSyncStatus,
                onTap: () => context.push('/sync/blocked'),
              ),
            ),
          ),
          IconButton(
            tooltip: 'تسجيل الخروج',
            icon: const Icon(Icons.logout),
            onPressed: () async {
              final userId = ref.read(authControllerProvider).profile?.id;
              var count = 0;
              if (userId != null) {
                count = (await ref.read(localDatabaseProvider).readSyncQueue(
                  statuses: SyncQueueStatus.values.map((s) => s.dbValue),
                  sessionUserId: userId,
                )).length;
              }
              if (!context.mounted) return;
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  title: const Text('تسجيل الخروج'),
                  content: Text(count == 0
                      ? 'هل أنت متأكد من رغبتك في تسجيل الخروج؟'
                      : 'لديك $count عملية غير مرسلة. ستبقى مرتبطة بهذا الحساب ولن تُرسل إلا عند دخوله مجدداً.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
                    ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('تسجيل الخروج')),
                  ],
                ),
              );
              if (confirmed == true && context.mounted) {
                await ref.read(authControllerProvider.notifier).signOut();
              }
            },
          ),
          if (actions != null) ...actions!,
        ],
      ),
      body: Column(
        children: [
          if (update.kind == AppUpdateKind.optional)
            MaterialBanner(
              content: const Text('تتوفر نسخة أحدث من التطبيق.'),
              actions: [
                TextButton(
                  onPressed: update.hasUsableUpdateUrl
                      ? () => launchUrl(Uri.parse(update.updateUrl))
                      : null,
                  child: const Text('تحديث'),
                ),
              ],
            ),
          Expanded(child: body),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: currentIndex,
        onDestinationSelected: onDestinationSelected,
        backgroundColor: AppColors.surface,
        indicatorColor: AppColors.secondaryLight.withValues(alpha: 0.25),
        height: 72,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: items
            .map(
              (item) => NavigationDestination(
                icon: Icon(item.icon, color: AppColors.textSecondary),
                selectedIcon: Icon(item.activeIcon, color: AppColors.primary),
                label: item.label,
              ),
            )
            .toList(growable: false),
      ),
    );
  }
}
