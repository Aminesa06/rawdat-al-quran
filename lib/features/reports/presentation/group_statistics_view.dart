import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../auth/domain/user_profile.dart';
import '../../auth/presentation/auth_controller.dart';
import '../application/reports_providers.dart';

/// واجهة إحصائيات الفوج ضمن تبويب «الإحصاءات» في تفاصيل الفوج.
class GroupStatisticsView extends ConsumerStatefulWidget {
  const GroupStatisticsView({
    super.key,
    required this.groupId,
  });

  final String groupId;

  @override
  ConsumerState<GroupStatisticsView> createState() =>
      _GroupStatisticsViewState();
}

class _GroupStatisticsViewState extends ConsumerState<GroupStatisticsView> {
  late DateTime _periodStart;
  late DateTime _periodEnd;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _periodStart = DateTime(now.year, now.month, 1);
    _periodEnd = DateTime(now.year, now.month + 1, 0);
  }

  String _formatDate(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  Future<void> _pickPeriod() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: DateTime(2035),
      initialDateRange: DateTimeRange(start: _periodStart, end: _periodEnd),
    );
    if (picked != null) {
      setState(() {
        _periodStart = picked.start;
        _periodEnd = picked.end;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(authControllerProvider).profile?.role;
    if (role == UserRole.instructor) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          child: Text(
            'ليس لديك صلاحية الاطلاع على الإحصائيات التحليلية للفوج.',
            style: AppTypography.bodyMedium.copyWith(color: AppColors.warning),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final query = (
      periodStart: _periodStart,
      periodEnd: _periodEnd,
      groupId: widget.groupId,
    );
    final statsAsync = ref.watch(reportsStatisticsProvider(query));

    return Directionality(
      textDirection: TextDirection.rtl,
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.screenMargin),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.date_range, color: AppColors.primary),
              title: const Text('الفترة الزمنية'),
              subtitle: Text(
                '${_formatDate(_periodStart)} إلى ${_formatDate(_periodEnd)}',
              ),
              trailing: TextButton(
                onPressed: _pickPeriod,
                child: const Text('تغيير'),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          statsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, __) => Column(
              children: [
                Text(
                  'تعذر تحميل إحصائيات الفوج.',
                  style:
                      AppTypography.bodyMedium.copyWith(color: AppColors.error),
                ),
                const SizedBox(height: AppSpacing.sm),
                ElevatedButton(
                  onPressed: () =>
                      ref.invalidate(reportsStatisticsProvider(query)),
                  child: const Text('إعادة المحاولة'),
                ),
              ],
            ),
            data: (result) {
              if (result == null || result.totalStudents == 0) {
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Text(
                      'لا توجد بيانات إحصائية متاحة لهذا الفوج في الفترة المحددة.',
                      style: AppTypography.secondary,
                    ),
                  ),
                );
              }

              final attText = result.overallAttendanceRate != null
                  ? '${(result.overallAttendanceRate! * 100).toStringAsFixed(1)}%'
                  : 'لا توجد سجلات';
              final starsText = result.overallAverageStars != null
                  ? '${result.overallAverageStars!.toStringAsFixed(1)} / 5'
                  : 'لا توجد تقييمات';

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('ملخص الفوج', style: AppTypography.sectionTitle),
                          const SizedBox(height: AppSpacing.sm),
                          Text('إجمالي الطلبة: ${result.totalStudents}'),
                          Text('الطلبة النشطون: ${result.activeStudents}'),
                          Text('نسبة الحضور: $attText'),
                          Text('متوسط التقييم: $starsText'),
                          Text(
                              'إجمالي الآيات المحفوظة: ${result.totalMemorizedAyahs}'),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text('تقدم الطلبة', style: AppTypography.sectionTitle),
                  const SizedBox(height: AppSpacing.sm),
                  ...result.studentsByProgress.map(
                    (s) => Card(
                      margin: const EdgeInsets.only(bottom: AppSpacing.xs),
                      child: ListTile(
                        title: Text(s.studentName),
                        subtitle: Text('الآيات المحفوظة: ${s.memorizedAyahs}'),
                        trailing: s.averageStars != null
                            ? Text('${s.averageStars!.toStringAsFixed(1)} ★')
                            : null,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
