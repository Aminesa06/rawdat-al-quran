import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../../core/constants/app_constants.dart';
import '../../auth/domain/user_profile.dart';
import '../../auth/presentation/auth_controller.dart';
import '../application/reports_providers.dart';
import '../data/monthly_report_pdf_service.dart';
import '../data/supabase_reports_repository.dart';
import '../domain/reports_repository.dart';
import '../domain/school_report.dart';

/// شاشة التقارير والإحصائيات المدرسية (للأدمن والمشرف الرئيسي فقط).
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  late DateTime _periodStart;
  late DateTime _periodEnd;
  final ReportPeriodType _reportType = ReportPeriodType.monthly;
  bool _isGeneratingPdf = false;
  bool _isArchiving = false;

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
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: DateTime(2035, 12, 31),
      initialDate: _periodStart,
      helpText: 'اختر الشهر والسنة',
    );
    if (picked != null) {
      setState(() {
        _periodStart = DateTime(picked.year, picked.month, 1);
        _periodEnd = DateTime(picked.year, picked.month + 1, 0);
      });
    }
  }

  String _reportFileName() {
    final type = _reportType.dbValue;
    return '${type}_report_${_formatDate(_periodStart)}_${_formatDate(_periodEnd)}.pdf';
  }

  Future<void> _exportPdf(
    ReportsStatisticsResult stats, {
    required bool share,
  }) async {
    if (_isGeneratingPdf) return;
    setState(() => _isGeneratingPdf = true);

    try {
      const pdfService = MonthlyReportPdfService();
      final bytes = await pdfService.generate(
        stats: stats,
        periodStart: _periodStart,
        periodEnd: _periodEnd,
        schoolName:
            '${AppConstants.fullSchoolTitle} - ${AppConstants.schoolSubtitle}',
        reportType: _reportType,
      );
      if (share) {
        await Printing.sharePdf(
          bytes: bytes,
          filename: _reportFileName(),
        );
      } else {
        await Printing.layoutPdf(onLayout: (_) async => bytes);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر توليد ملف PDF للتقرير.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isGeneratingPdf = false);
      }
    }
  }

  Future<void> _exportCertificates(ReportsStatisticsResult stats) async {
    if (_isGeneratingPdf) return;
    setState(() => _isGeneratingPdf = true);
    try {
      final bytes =
          await const MonthlyReportPdfService().generateCertificates(
        stats: stats,
        periodStart: _periodStart,
        periodEnd: _periodEnd,
        schoolName:
            '${AppConstants.fullSchoolTitle} - ${AppConstants.schoolSubtitle}',
      );
      if (bytes != null) {
        await Printing.layoutPdf(onLayout: (_) async => bytes);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('لا يوجد طلبة مستحقون في هذه الفترة.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر توليد الشهادات.')),
        );
      }
    } finally {
      if (mounted) setState(() => _isGeneratingPdf = false);
    }
  }

  Future<void> _archiveReport(
    UserProfile actor,
    ReportsStatisticsResult stats,
    SavedReportsQuery savedQuery,
  ) async {
    if (_isArchiving) return;
    setState(() => _isArchiving = true);

    try {
      const pdfService = MonthlyReportPdfService();
      final bytes = await pdfService.generate(
        stats: stats,
        periodStart: _periodStart,
        periodEnd: _periodEnd,
        schoolName:
            '${AppConstants.fullSchoolTitle} - ${AppConstants.schoolSubtitle}',
        reportType: _reportType,
      );
      await ref.read(reportsRepositoryProvider).archiveMonthlyReport(
            actor: actor,
            periodStart: _periodStart,
            periodEnd: _periodEnd,
            pdfBytes: bytes,
            summaryData: {
              'total_students': stats.totalStudents,
              'active_students': stats.activeStudents,
              'attendance_rate': stats.overallAttendanceRate,
              'average_rating': stats.overallAverageStars,
              'total_memorized_ayahs': stats.totalMemorizedAyahs,
              'total_memorized_pages': stats.totalMemorizedPages,
              'period_memorized_pages': stats.periodPages,
              'group_statistics': stats.groups
                  .map((g) => {
                        'group_id': g.groupId,
                        'group_name': g.groupName,
                        'total_students': g.totalStudents,
                        'active_students': g.activeStudents,
                        'attendance_rate': g.attendanceRate,
                        'average_rating': g.averageStars,
                        'total_memorized_ayahs': g.totalMemorizedAyahs,
                        'total_memorized_pages': g.totalMemorizedPages,
                      })
                  .toList(growable: false),
              'students_by_progress': stats.studentsByProgress
                  .map((s) => {
                        'student_id': s.studentId,
                        'student_name': s.studentName,
                        'group_id': s.groupId,
                        'memorized_ayahs': s.memorizedAyahs,
                        'memorized_pages': s.memorizedPages,
                        'attendance_rate': s.attendanceRate,
                        'average_rating': s.averageStars,
                      })
                  .toList(growable: false),
            },
            reportType: _reportType,
          );
      ref.invalidate(savedReportsProvider(savedQuery));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تمت أرشفة التقرير بنجاح.')),
        );
      }
    } on DuplicateReportArchiveException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } on UnauthorizedReportActionException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } on ReportArchiveException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر أرشفة التقرير.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isArchiving = false);
      }
    }
  }

  Future<void> _downloadArchivedReport(
    UserProfile user,
    SchoolReport report,
  ) async {
    try {
      final bytes = await ref.read(reportsRepositoryProvider).downloadReportPdf(
            user: user,
            report: report,
          );
      await Printing.layoutPdf(onLayout: (_) async => bytes);
    } on UnauthorizedReportActionException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } on ReportArchiveException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر تنزيل التقرير.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final statsQuery = (
      periodStart: _periodStart,
      periodEnd: _periodEnd,
      groupId: null,
    );
    final savedQuery = (
      reportType: ReportPeriodType.monthly,
      groupId: null,
    );

    final statsAsync = ref.watch(reportsStatisticsProvider(statsQuery));
    final savedAsync = ref.watch(savedReportsProvider(savedQuery));
    final profile = ref.watch(authControllerProvider).profile;
    final role = profile?.role;
    final isAdmin = role == UserRole.admin;
    final canExportPdf =
        role == UserRole.admin || role == UserRole.mainSupervisor;
    final currentStats = statsAsync.valueOrNull;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('التقارير والإحصائيات'),
          actions: [
            if (canExportPdf && currentStats != null) ...[
              IconButton(
                tooltip: 'معاينة وطباعة PDF',
                onPressed: _isGeneratingPdf
                    ? null
                    : () => _exportPdf(currentStats, share: false),
                icon: _isGeneratingPdf
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.picture_as_pdf_outlined),
              ),
              IconButton(
                tooltip: 'مشاركة PDF',
                onPressed: _isGeneratingPdf
                    ? null
                    : () => _exportPdf(currentStats, share: true),
                icon: const Icon(Icons.share_outlined),
              ),
              IconButton(
                tooltip: 'شهادات التقدير',
                onPressed: _isGeneratingPdf
                    ? null
                    : () => _exportCertificates(currentStats),
                icon: const Icon(Icons.workspace_premium_outlined),
              ),
            ],
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: const ListTile(
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: AppSpacing.md),
                  title: Text('نوع التقرير'),
                  subtitle: Text('التقرير الشهري'),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Card(
              child: ListTile(
                leading: const Icon(Icons.date_range, color: AppColors.primary),
                title: const Text('فترة الإحصائيات'),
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
            Text('إحصائيات المدرسة', style: AppTypography.sectionTitle),
            const SizedBox(height: AppSpacing.sm),
            statsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, __) => Column(
                children: [
                  Text(
                    'تعذر تحميل إحصائيات المدرسة.',
                    style: AppTypography.bodyMedium
                        .copyWith(color: AppColors.error),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  TextButton(
                    onPressed: () =>
                        ref.invalidate(reportsStatisticsProvider(statsQuery)),
                    child: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
              data: (result) {
                if (result == null) {
                  return Text('لا توجد إحصائيات متاحة.',
                      style: AppTypography.secondary);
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
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('إجمالي الطلبة: ${result.totalStudents}'),
                            Text('الطلبة النشطون: ${result.activeStudents}'),
                            Text('نسبة الحضور العامة: $attText'),
                            Text('متوسط التقييم العام: $starsText'),
                            Text(
                                'إجمالي الآيات المحفوظة: ${result.totalMemorizedAyahs}'),
                          ],
                        ),
                      ),
                    ),
                    if (result.groups.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      ...result.groups.map(
                        (g) => Card(
                          margin: const EdgeInsets.only(bottom: AppSpacing.xs),
                          child: ListTile(
                            title: Text(g.groupName),
                            subtitle: Text(
                              'الطلبة: ${g.totalStudents} • الحضور: ${(g.attendanceRate * 100).toStringAsFixed(1)}% • الآيات: ${g.totalMemorizedAyahs}',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.lg),
            if (isAdmin && profile != null && currentStats != null) ...[
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _isArchiving
                      ? null
                      : () => _archiveReport(profile, currentStats, savedQuery),
                  icon: _isArchiving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.archive_outlined),
                  label: const Text('أرشفة التقرير'),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            Text('التقارير الشهرية المحفوظة',
                style: AppTypography.sectionTitle),
            const SizedBox(height: AppSpacing.sm),
            savedAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, __) => Column(
                children: [
                  Text(
                    'تعذر تحميل التقارير المحفوظة.',
                    style: AppTypography.bodyMedium
                        .copyWith(color: AppColors.error),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  TextButton(
                    onPressed: () =>
                        ref.invalidate(savedReportsProvider(savedQuery)),
                    child: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
              data: (reports) {
                if (reports.isEmpty) {
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Text(
                        'لا توجد تقارير محفوظة.',
                        style: AppTypography.secondary,
                      ),
                    ),
                  );
                }
                return Column(
                  children: reports
                      .map(
                        (r) => Card(
                          margin: const EdgeInsets.only(bottom: AppSpacing.xs),
                          child: ListTile(
                            leading: const Icon(Icons.description_outlined,
                                color: AppColors.primary),
                            title: Text('تقرير ${r.reportType.labelAr}'),
                            subtitle: Text(
                              'الفترة: ${_formatDate(r.periodStart)} إلى ${_formatDate(r.periodEnd)}\nتاريخ الإنشاء: ${_formatDate(r.createdAt)}',
                            ),
                            trailing: (r.storagePath != null &&
                                    profile != null &&
                                    role != UserRole.instructor)
                                ? IconButton(
                                    tooltip: 'تنزيل التقرير',
                                    icon: const Icon(Icons.download_outlined),
                                    onPressed: () =>
                                        _downloadArchivedReport(profile, r),
                                  )
                                : null,
                          ),
                        ),
                      )
                      .toList(growable: false),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
