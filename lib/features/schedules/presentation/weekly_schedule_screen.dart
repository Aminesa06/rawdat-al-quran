import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../attendance/presentation/attendance_screen.dart';
import '../../auth/domain/user_profile.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../groups/data/supabase_groups_repository.dart';
import '../../groups/domain/school_group.dart';
import '../../groups/presentation/groups_providers.dart';
import '../../memorization/presentation/memorization_screen.dart';
import '../data/supabase_schedules_repository.dart';
import '../domain/group_session.dart';
import '../domain/weekly_schedule.dart';
import 'schedules_providers.dart';
import 'session_form_screen.dart';

/// شاشة عرض الجدول الأسبوعي والحصص.
class WeeklyScheduleScreen extends ConsumerStatefulWidget {
  const WeeklyScheduleScreen({
    super.key,
    this.initialGroupId,
    this.initialWeekStartDate,
    this.embedded = false,
  });

  final String? initialGroupId;
  final DateTime? initialWeekStartDate;
  final bool embedded;

  @override
  ConsumerState<WeeklyScheduleScreen> createState() =>
      _WeeklyScheduleScreenState();
}

class _WeeklyScheduleScreenState extends ConsumerState<WeeklyScheduleScreen> {
  String? _selectedGroupId;
  late DateTime _weekStartDate;

  @override
  void initState() {
    super.initState();
    _selectedGroupId = widget.initialGroupId;
    _weekStartDate = _normalizeWeekStart(
      widget.initialWeekStartDate ?? DateTime.now(),
    );
  }

  /// توحيد بداية الأسبوع إلى يوم السبت (00:00).
  DateTime _normalizeWeekStart(DateTime date) {
    final normalized = DateTime(date.year, date.month, date.day);
    final diff = (normalized.weekday - DateTime.saturday + 7) % 7;
    return normalized.subtract(Duration(days: diff));
  }

  void _goToPreviousWeek() {
    setState(() {
      _weekStartDate = _weekStartDate.subtract(const Duration(days: 7));
    });
  }

  void _goToNextWeek() {
    setState(() {
      _weekStartDate = _weekStartDate.add(const Duration(days: 7));
    });
  }

  String _formatDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(authControllerProvider).profile?.role;
    final canManage = role == UserRole.admin ||
        role == UserRole.mainSupervisor ||
        role == UserRole.secondarySupervisor;

    final groupsAsync = ref.watch(groupsListProvider);
    final weekEndDate = _weekStartDate.add(const Duration(days: 6));

    final content = groupsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'تعذر تحميل قائمة الأفواج.',
                style:
                    AppTypography.bodyMedium.copyWith(color: AppColors.error),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.md),
              ElevatedButton(
                onPressed: () => ref.invalidate(groupsListProvider),
                child: const Text('إعادة المحاولة'),
              ),
            ],
          ),
        ),
      ),
      data: (groups) {
        if (groups.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.screenMargin),
              child: Text(
                'لا توجد أفواج متاحة لعرض جدولها.',
                style: AppTypography.secondary,
                textAlign: TextAlign.center,
              ),
            ),
          );
        }

        final effectiveGroupId = (_selectedGroupId != null &&
                groups.any((g) => g.id == _selectedGroupId))
            ? _selectedGroupId!
            : groups.first.id;

        final scheduleQuery = (
          groupId: effectiveGroupId,
          weekStartDate: _weekStartDate,
        );
        final scheduleAsync = ref.watch(weeklyScheduleProvider(scheduleQuery));

        return Column(
          children: [
            _ControlsHeader(
              groups: groups,
              selectedGroupId: effectiveGroupId,
              weekStartLabel: _formatDate(_weekStartDate),
              weekEndLabel: _formatDate(weekEndDate),
              onGroupChanged: (id) {
                if (id != null) {
                  setState(() => _selectedGroupId = id);
                }
              },
              onPreviousWeek: _goToPreviousWeek,
              onNextWeek: _goToNextWeek,
            ),
            Expanded(
              child: scheduleAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, __) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.screenMargin),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'تعذر تحميل الجدول الأسبوعي.',
                          style: AppTypography.bodyMedium
                              .copyWith(color: AppColors.error),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        ElevatedButton(
                          onPressed: () => ref.invalidate(
                            weeklyScheduleProvider(scheduleQuery),
                          ),
                          child: const Text('إعادة المحاولة'),
                        ),
                      ],
                    ),
                  ),
                ),
                data: (schedule) {
                  if (schedule == null) {
                    return _NoScheduleBody(
                      actor: ref.watch(authControllerProvider).profile,
                      groups: groups,
                      groupId: effectiveGroupId,
                      fromDate: _weekStartDate,
                      toDate: weekEndDate,
                      canManage: canManage,
                      onRetryRange: () => ref.invalidate(
                        groupSessionsInRangeProvider((
                          groupId: effectiveGroupId,
                          fromDate: _weekStartDate,
                          toDate: weekEndDate,
                        )),
                      ),
                      onChanged: () {
                        ref.invalidate(weeklyScheduleProvider(scheduleQuery));
                        ref.invalidate(
                          groupSessionsInRangeProvider((
                            groupId: effectiveGroupId,
                            fromDate: _weekStartDate,
                            toDate: weekEndDate,
                          )),
                        );
                      },
                    );
                  }

                  return _ScheduleSessionsBody(
                    actor: ref.watch(authControllerProvider).profile,
                    groups: groups,
                    schedule: schedule,
                    canManage: canManage,
                    onRetry: () => ref.invalidate(
                      scheduleSessionsProvider(schedule.id),
                    ),
                    onChanged: () {
                      ref.invalidate(scheduleSessionsProvider(schedule.id));
                      ref.invalidate(weeklyScheduleProvider(scheduleQuery));
                    },
                  );
                },
              ),
            ),
          ],
        );
      },
    );

    if (widget.embedded) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: SizedBox.expand(child: content),
      );
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('الجدول الأسبوعي')),
        body: content,
      ),
    );
  }
}

class _ControlsHeader extends StatelessWidget {
  const _ControlsHeader({
    required this.groups,
    required this.selectedGroupId,
    required this.weekStartLabel,
    required this.weekEndLabel,
    required this.onGroupChanged,
    required this.onPreviousWeek,
    required this.onNextWeek,
  });

  final List<SchoolGroup> groups;
  final String selectedGroupId;
  final String weekStartLabel;
  final String weekEndLabel;
  final ValueChanged<String?> onGroupChanged;
  final VoidCallback onPreviousWeek;
  final VoidCallback onNextWeek;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenMargin,
        AppSpacing.md,
        AppSpacing.screenMargin,
        AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            value: selectedGroupId,
            decoration: const InputDecoration(
              labelText: 'الفوج',
              border: OutlineInputBorder(),
            ),
            items: groups
                .map(
                  (g) => DropdownMenuItem<String>(
                    value: g.id,
                    child: Text(g.name),
                  ),
                )
                .toList(growable: false),
            onChanged: onGroupChanged,
          ),
          const SizedBox(height: AppSpacing.sm),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'الأسبوع السابق',
                    onPressed: onPreviousWeek,
                    icon: const Icon(Icons.chevron_right),
                  ),
                  Expanded(
                    child: Text(
                      'الأسبوع: $weekStartLabel إلى $weekEndLabel',
                      style: AppTypography.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  IconButton(
                    tooltip: 'الأسبوع التالي',
                    onPressed: onNextWeek,
                    icon: const Icon(Icons.chevron_left),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NoScheduleBody extends ConsumerWidget {
  const _NoScheduleBody({
    required this.actor,
    required this.groups,
    required this.groupId,
    required this.fromDate,
    required this.toDate,
    required this.canManage,
    required this.onRetryRange,
    required this.onChanged,
  });

  final UserProfile? actor;
  final List<SchoolGroup> groups;
  final String groupId;
  final DateTime fromDate;
  final DateTime toDate;
  final bool canManage;
  final VoidCallback onRetryRange;
  final VoidCallback onChanged;

  Future<void> _createWeeklySchedule(
      BuildContext context, WidgetRef ref) async {
    if (actor == null) return;
    try {
      await ref.read(schedulesRepositoryProvider).createWeeklySchedule(
            actor: actor!,
            groupId: groupId,
            weekStartDate: fromDate,
          );
      onChanged();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم إنشاء الجدول الأسبوعي بنجاح.')),
        );
      }
    } on ScheduleConflictException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } on UnauthorizedScheduleActionException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } on OfflineOperationException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر إنشاء الجدول الأسبوعي.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rangeQuery = (groupId: groupId, fromDate: fromDate, toDate: toDate);
    final sessionsAsync = ref.watch(groupSessionsInRangeProvider(rangeQuery));

    return sessionsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'تعذر تحميل الحصص.',
                style:
                    AppTypography.bodyMedium.copyWith(color: AppColors.error),
              ),
              const SizedBox(height: AppSpacing.md),
              ElevatedButton(
                onPressed: onRetryRange,
                child: const Text('إعادة المحاولة'),
              ),
            ],
          ),
        ),
      ),
      data: (sessions) {
        final hasCached = sessions.any((s) => s.isFromCache);
        return ListView(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          children: [
            if (hasCached) const _CachedDataBanner(),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'لا يوجد جدول أسبوعي مسجل لهذا الأسبوع.',
                      style: AppTypography.bodyMedium,
                    ),
                    if (canManage) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          OutlinedButton.icon(
                            onPressed: (hasCached || actor == null)
                                ? null
                                : () => _createWeeklySchedule(context, ref),
                            icon: const Icon(Icons.calendar_today_outlined),
                            label: const Text('إنشاء جدول أسبوعي'),
                          ),
                          OutlinedButton.icon(
                            onPressed: (hasCached || actor == null)
                                ? null
                                : () => _openSessionForm(
                                      context: context,
                                      actor: actor!,
                                      groups: groups,
                                      initialGroupId: groupId,
                                      initialDate: fromDate,
                                      onChanged: onChanged,
                                    ),
                            icon: const Icon(Icons.add),
                            label: const Text('إضافة حصة'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (sessions.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              Text('حصص ضمن هذا الأسبوع', style: AppTypography.sectionTitle),
              const SizedBox(height: AppSpacing.sm),
              ...sessions.map(
                (s) => _SessionCard(
                  session: s,
                  canManage: canManage && !hasCached && actor != null,
                  onOpenAttendance: s.allowedOps.attendance
                      ? () => _openAttendanceScreen(
                            context: context,
                            session: s,
                            groups: groups,
                          )
                      : null,
                  onOpenMemorization: s.allowedOps.memorization
                      ? () => _openMemorizationScreen(
                            context: context,
                            session: s,
                            groups: groups,
                          )
                      : null,
                  onEdit: actor == null
                      ? null
                      : () => _openSessionForm(
                            context: context,
                            actor: actor!,
                            groups: groups,
                            initialGroupId: s.groupId,
                            existingSession: s,
                            onChanged: onChanged,
                          ),
                  onDelete: actor == null
                      ? null
                      : () => _confirmDeleteSession(
                            context: context,
                            ref: ref,
                            actor: actor!,
                            session: s,
                            onChanged: onChanged,
                          ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _ScheduleSessionsBody extends ConsumerWidget {
  const _ScheduleSessionsBody({
    required this.actor,
    required this.groups,
    required this.schedule,
    required this.canManage,
    required this.onRetry,
    required this.onChanged,
  });

  final UserProfile? actor;
  final List<SchoolGroup> groups;
  final WeeklySchedule schedule;
  final bool canManage;
  final VoidCallback onRetry;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionsAsync = ref.watch(scheduleSessionsProvider(schedule.id));

    return sessionsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'تعذر تحميل حصص الجدول الأسبوعي.',
                style:
                    AppTypography.bodyMedium.copyWith(color: AppColors.error),
              ),
              const SizedBox(height: AppSpacing.md),
              ElevatedButton(
                onPressed: onRetry,
                child: const Text('إعادة المحاولة'),
              ),
            ],
          ),
        ),
      ),
      data: (sessions) {
        final hasCached =
            schedule.isFromCache || sessions.any((s) => s.isFromCache);
        final sorted = [...sessions]..sort((a, b) {
            final dateCmp = a.sessionDate.compareTo(b.sessionDate);
            if (dateCmp != 0) return dateCmp;
            return a.startTime.compareTo(b.startTime);
          });

        return ListView(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          children: [
            if (hasCached) const _CachedDataBanner(),
            if (canManage) ...[
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton.icon(
                  onPressed: (hasCached || actor == null)
                      ? null
                      : () => _openSessionForm(
                            context: context,
                            actor: actor!,
                            groups: groups,
                            initialGroupId: schedule.groupId,
                            weeklyScheduleId: schedule.id,
                            initialDate: schedule.weekStartDate,
                            onChanged: onChanged,
                          ),
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة حصة'),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            if (sorted.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Text(
                    'لا توجد حصص مبرمجة في هذا الجدول الأسبوعي.',
                    style: AppTypography.secondary,
                  ),
                ),
              )
            else
              ...sorted.map(
                (s) => _SessionCard(
                  session: s,
                  canManage: canManage && !hasCached && actor != null,
                  onOpenAttendance: s.allowedOps.attendance
                      ? () => _openAttendanceScreen(
                            context: context,
                            session: s,
                            groups: groups,
                          )
                      : null,
                  onOpenMemorization: s.allowedOps.memorization
                      ? () => _openMemorizationScreen(
                            context: context,
                            session: s,
                            groups: groups,
                          )
                      : null,
                  onEdit: actor == null
                      ? null
                      : () => _openSessionForm(
                            context: context,
                            actor: actor!,
                            groups: groups,
                            initialGroupId: s.groupId,
                            weeklyScheduleId: schedule.id,
                            existingSession: s,
                            onChanged: onChanged,
                          ),
                  onDelete: actor == null
                      ? null
                      : () => _confirmDeleteSession(
                            context: context,
                            ref: ref,
                            actor: actor!,
                            session: s,
                            onChanged: onChanged,
                          ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _CachedDataBanner extends StatelessWidget {
  const _CachedDataBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.warning),
      ),
      child: Row(
        children: [
          const Icon(Icons.cloud_off, color: AppColors.warning),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'يتم عرض البيانات من النسخة المحلية (وضع عدم الاتصال).',
              style: AppTypography.secondary.copyWith(color: AppColors.warning),
            ),
          ),
        ],
      ),
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({
    required this.session,
    required this.canManage,
    this.onEdit,
    this.onDelete,
    this.onOpenAttendance,
    this.onOpenMemorization,
  });

  final GroupSession session;
  final bool canManage;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onOpenAttendance;
  final VoidCallback? onOpenMemorization;

  String _formatDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String _shortTime(String time) {
    final parts = time.split(':');
    if (parts.length >= 2) {
      return '${parts[0].padLeft(2, '0')}:${parts[1].padLeft(2, '0')}';
    }
    return time;
  }

  String _durationLabel() {
    final startParts = session.startTime.split(':');
    final endParts = session.endTime.split(':');
    if (startParts.length < 2 || endParts.length < 2) return '';
    final startMinutes = (int.tryParse(startParts[0]) ?? 0) * 60 +
        (int.tryParse(startParts[1]) ?? 0);
    final endMinutes = (int.tryParse(endParts[0]) ?? 0) * 60 +
        (int.tryParse(endParts[1]) ?? 0);
    final diff = endMinutes - startMinutes;
    if (diff <= 0) return '';
    return ' ($diff دقيقة)';
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: InkWell(
        onTap: session.allowedOps.attendance ? onOpenAttendance : null,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      session.sessionType.labelAr,
                      style: AppTypography.sectionTitle,
                    ),
                  ),
                  if (session.isExceptional)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.secondary.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'استثنائية',
                        style: AppTypography.secondary.copyWith(
                          color: AppColors.secondary,
                        ),
                      ),
                    ),
                  if (canManage) ...[
                    const SizedBox(width: AppSpacing.xs),
                    IconButton(
                      tooltip: 'تعديل الحصة',
                      onPressed: onEdit,
                      icon: const Icon(Icons.edit_outlined),
                    ),
                    IconButton(
                      tooltip: 'حذف الحصة',
                      onPressed: onDelete,
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'التاريخ: ${_formatDate(session.sessionDate)}',
                style: AppTypography.bodyMedium,
              ),
              const SizedBox(height: 2),
              Text(
                'الوقت: ${_shortTime(session.startTime)} - ${_shortTime(session.endTime)}${_durationLabel()}',
                style: AppTypography.secondary,
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  _OpBadge(
                    label: 'الحضور',
                    enabled: session.allowedOps.attendance,
                  ),
                  _OpBadge(
                    label: 'الحفظ',
                    enabled: session.allowedOps.memorization,
                  ),
                  _OpBadge(
                    label: 'التقييم',
                    enabled: session.allowedOps.rating,
                  ),
                ],
              ),
              if (session.allowedOps.memorization &&
                  onOpenMemorization != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: onOpenMemorization,
                    icon: const Icon(Icons.menu_book_outlined),
                    label: const Text('تسجيل الحفظ'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _OpBadge extends StatelessWidget {
  const _OpBadge({
    required this.label,
    required this.enabled,
  });

  final String label;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final color = enabled ? AppColors.primary : AppColors.textSecondary;
    return Container(
      padding:
          const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        enabled ? '$label: مسموح' : '$label: غير مسموح',
        style: AppTypography.secondary.copyWith(color: color),
      ),
    );
  }
}

Future<void> _openAttendanceScreen({
  required BuildContext context,
  required GroupSession session,
  required List<SchoolGroup> groups,
}) async {
  String? groupName;
  for (final g in groups) {
    if (g.id == session.groupId) {
      groupName = g.name;
      break;
    }
  }
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => AttendanceScreen(
        session: session,
        groupName: groupName,
      ),
    ),
  );
}

Future<void> _openMemorizationScreen({
  required BuildContext context,
  required GroupSession session,
  required List<SchoolGroup> groups,
}) async {
  String? groupName;
  for (final g in groups) {
    if (g.id == session.groupId) {
      groupName = g.name;
      break;
    }
  }
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => MemorizationScreen(
        session: session,
        groupName: groupName,
      ),
    ),
  );
}

Future<void> _openSessionForm({
  required BuildContext context,
  required UserProfile actor,
  required List<SchoolGroup> groups,
  required String initialGroupId,
  String? weeklyScheduleId,
  DateTime? initialDate,
  GroupSession? existingSession,
  required VoidCallback onChanged,
}) async {
  final saved = await Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      builder: (_) => SessionFormScreen(
        actor: actor,
        groups: groups,
        initialGroupId: initialGroupId,
        weeklyScheduleId: weeklyScheduleId,
        initialDate: initialDate,
        existingSession: existingSession,
      ),
    ),
  );
  if (saved == true) {
    onChanged();
  }
}

Future<void> _confirmDeleteSession({
  required BuildContext context,
  required WidgetRef ref,
  required UserProfile actor,
  required GroupSession session,
  required VoidCallback onChanged,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('حذف الحصة'),
        content: Text(
          'هل أنت متأكد من حذف حصة «${session.sessionType.labelAr}»؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('تأكيد الحذف'),
          ),
        ],
      ),
    ),
  );

  if (confirmed != true || !context.mounted) return;

  try {
    await ref.read(schedulesRepositoryProvider).deleteSession(
          actor: actor,
          sessionId: session.id,
        );
    onChanged();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حذف الحصة بنجاح.')),
      );
    }
  } on ScheduleSessionNotFoundException catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  } on UnauthorizedScheduleActionException catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  } on OfflineOperationException catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر حذف الحصة.')),
      );
    }
  }
}
