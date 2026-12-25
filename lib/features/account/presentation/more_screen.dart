import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../app/router/app_router.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../auth/domain/user_profile.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../../core/database/local_database.dart';
import '../../../core/sync/domain/sync_queue_operation.dart';

bool canAccessRestrictedMore(UserRole? role) =>
    role == UserRole.admin || role == UserRole.mainSupervisor;

/// شاشة «المزيد» وفق تصميم Figma (50:79, 50:280, 50:497, 50:686).
class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  String _roleSubtitle(UserRole? role) {
    switch (role) {
      case UserRole.admin:
        return 'الوحدات المتاحة للأدمن';
      case UserRole.mainSupervisor:
        return 'الوحدات المتاحة للمشرف الرئيسي';
      case UserRole.secondarySupervisor:
        return 'الوحدات المتاحة للمشرف الثانوي';
      case UserRole.instructor:
        return 'الوحدات المتاحة للمؤطّر';
      case null:
        return '';
    }
  }

  Future<void> _confirmSignOut(BuildContext context, WidgetRef ref) async {
    final userId = ref.read(authControllerProvider).profile?.id;
    var queuedCount = 0;
    if (userId != null) {
      final rows = await ref.read(localDatabaseProvider).readSyncQueue(
        statuses: SyncQueueStatus.values.map((status) => status.dbValue),
        sessionUserId: userId,
      );
      queuedCount = rows.length;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تسجيل الخروج'),
        content: Text(queuedCount == 0
            ? 'هل أنت متأكد من رغبتك في تسجيل الخروج من التطبيق؟'
            : 'لديك $queuedCount عملية غير مرسلة. ستبقى محفوظة لهذا الحساب ولن تُرسل إلا عند دخوله مجدداً. هل تريد المتابعة؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('تسجيل الخروج'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(authControllerProvider.notifier).signOut();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(authControllerProvider).profile?.role;
    final basePath = role != null ? AppRoutes.homeForRole(role) : '';

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.screenMargin),
      children: [
        Text('المزيد', style: AppTypography.screenTitle),
        const SizedBox(height: AppSpacing.xs),
        Text(_roleSubtitle(role), style: AppTypography.secondary),
        const SizedBox(height: AppSpacing.md),
        Card(
          child: Column(
            children: [
              ListTile(
                leading:
                    const Icon(Icons.person_outline, color: AppColors.primary),
                title: Text('حسابي', style: AppTypography.bodyMedium),
                subtitle: Text('بيانات الحساب وكلمة المرور',
                    style: AppTypography.secondary),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => context.go('$basePath/more/account'),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.link, color: AppColors.primary),
                title: Text('تواصلوا معنا', style: AppTypography.bodyMedium),
                subtitle: Text('صفحة المسجد وروابط المطوّر',
                    style: AppTypography.secondary),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => context.go('$basePath/more/contact'),
              ),
              if (role == UserRole.admin ||
                  role == UserRole.mainSupervisor) ...[
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.calendar_today_outlined,
                      color: AppColors.primary),
                  title: Text('الجدول', style: AppTypography.bodyMedium),
                  subtitle: Text('عرض الجدول الأسبوعي والحصص',
                      style: AppTypography.secondary),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => context.go('$basePath/more/schedule'),
                ),
              ],
              if (role == UserRole.admin ||
                  role == UserRole.mainSupervisor) ...[
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.bar_chart_outlined,
                      color: AppColors.primary),
                  title: Text('التقارير والإحصائيات',
                      style: AppTypography.bodyMedium),
                  subtitle: Text('إحصائيات المدرسة والتقارير المحفوظة',
                      style: AppTypography.secondary),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => context.go('$basePath/more/reports'),
                ),
              ],
              if (role == UserRole.admin) ...[
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.image_outlined,
                      color: AppColors.primary),
                  title: Text('إدارة الشعار الموسمي',
                      style: AppTypography.bodyMedium),
                  subtitle: Text('اختيار الشعار الظاهر في الدخول',
                      style: AppTypography.secondary),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => context.go('$basePath/more/seasonal-logo-settings'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.contact_phone_outlined,
                      color: AppColors.primary),
                  title: Text('إدارة معلومات التواصل',
                      style: AppTypography.bodyMedium),
                  subtitle: Text('تعديل بيانات التواصل الظاهرة للمستخدمين',
                      style: AppTypography.secondary),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () =>
                      context.go('$basePath/more/contact-settings'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.receipt_long_outlined,
                      color: AppColors.primary),
                  title: Text('السجلات', style: AppTypography.bodyMedium),
                  subtitle: Text(
                    'الحضور والحفظ والتقييمات وإجماليات المدرسة',
                    style: AppTypography.secondary,
                  ),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => context.go('$basePath/more/reports'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.engineering_outlined,
                      color: AppColors.primary),
                  title:
                      Text('إعدادات الصيانة', style: AppTypography.bodyMedium),
                  subtitle: Text('الحالة والرسالة وموعد العودة',
                      style: AppTypography.secondary),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () =>
                      context.go('$basePath/more/maintenance-settings'),
                ),
              ],
              const Divider(height: 1),
              ListTile(
                leading:
                    const Icon(Icons.event_outlined, color: AppColors.primary),
                title:
                    Text('الأنشطة المدرسية', style: AppTypography.bodyMedium),
                subtitle: Text('عرض الأنشطة المدرسية وإدارتها حسب الصلاحية',
                    style: AppTypography.secondary),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => context.go('$basePath/more/activities'),
              ),
              if (canAccessRestrictedMore(role)) ...[
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.backup_outlined,
                      color: AppColors.primary),
                  title:
                      Text('النسخ الاحتياطي', style: AppTypography.bodyMedium),
                  subtitle: Text('نسخ واستعادة بيانات التشغيل المحلية',
                      style: AppTypography.secondary),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => context.go('$basePath/more/backup'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.folder_copy_outlined,
                      color: AppColors.primary),
                  title: Text('المستندات الإدارية',
                      style: AppTypography.bodyMedium),
                  subtitle: Text('المستندات الخاصة بالمدرسة',
                      style: AppTypography.secondary),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => context.go('$basePath/more/documents'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.table_view_outlined,
                      color: AppColors.primary),
                  title: Text('استيراد وتصدير الطلبة',
                      style: AppTypography.bodyMedium),
                  subtitle: Text('ملف CSV متوافق مع Excel ومعاينة آمنة',
                      style: AppTypography.secondary),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => context.go('$basePath/more/student-csv'),
                ),
              ],
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.logout, color: AppColors.error),
                title: Text(
                  'تسجيل الخروج',
                  style:
                      AppTypography.bodyMedium.copyWith(color: AppColors.error),
                ),
                onTap: () => _confirmSignOut(context, ref),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
