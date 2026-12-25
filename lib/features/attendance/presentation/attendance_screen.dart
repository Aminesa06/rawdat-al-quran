import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../../core/utils/uuid.dart';
import '../../auth/domain/user_profile.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../schedules/domain/group_session.dart';
import '../../students/domain/student.dart';
import '../../students/presentation/students_providers.dart';
import '../application/attendance_providers.dart';
import '../data/supabase_attendance_repository.dart';
import '../domain/attendance_record.dart';
import 'qr_attendance_scanner_screen.dart';

/// شاشة تسجيل الحضور اليدوي للحصة (إطار Figma 13:2181).
class AttendanceScreen extends ConsumerStatefulWidget {
  const AttendanceScreen({
    super.key,
    required this.session,
    this.groupName,
  });

  final GroupSession session;
  final String? groupName;

  @override
  ConsumerState<AttendanceScreen> createState() => _AttendanceScreenState();
}

AttendanceStatus attendanceStatusForStudent({
  required Map<String, AttendanceStatus> draftStatuses,
  required Map<String, AttendanceRecord> existingRecords,
  required String studentId,
}) {
  return draftStatuses[studentId] ??
      existingRecords[studentId]?.status ??
      AttendanceStatus.absent;
}

class _AttendanceScreenState extends ConsumerState<AttendanceScreen> {
  final Map<String, AttendanceStatus> _statuses = {};
  final Map<String, TextEditingController> _noteControllers = {};
  final Map<String, AttendanceRecord> _existingByStudent = {};
  bool _initializedFromExisting = false;
  bool _isSubmitting = false;

  @override
  void dispose() {
    for (final c in _noteControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _controllerFor(String studentId, String? initialNote) {
    return _noteControllers.putIfAbsent(
      studentId,
      () => TextEditingController(text: initialNote ?? ''),
    );
  }

  DateTime _combineDateAndTime(DateTime date, String time) {
    final parts = time.split(':');
    final h = int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 0;
    final m = int.tryParse(parts.length > 1 ? parts[1] : '') ?? 0;
    return DateTime(date.year, date.month, date.day, h, m);
  }

  bool _canRecordNow(UserProfile? profile) {
    if (profile == null || !widget.session.allowedOps.attendance) return false;
    if (profile.role == UserRole.admin ||
        profile.role == UserRole.mainSupervisor) {
      return true;
    }
    final now = DateTime.now();
    final start = _combineDateAndTime(
      widget.session.sessionDate,
      widget.session.startTime,
    );
    final end = _combineDateAndTime(
      widget.session.sessionDate,
      widget.session.endTime,
    );
    if (profile.role == UserRole.instructor) {
      return !now.isBefore(start) && !now.isAfter(end);
    }
    if (profile.role == UserRole.secondarySupervisor) {
      // أثناء الحصة وبعدها.
      return !now.isBefore(start);
    }
    return false;
  }

  bool _canUseQrNow(UserProfile? profile) {
    if (!_canRecordNow(profile) || !widget.session.allowedOps.attendance) {
      return false;
    }
    final now = DateTime.now();
    final start = _combineDateAndTime(
      widget.session.sessionDate,
      widget.session.startTime,
    );
    final end = _combineDateAndTime(
      widget.session.sessionDate,
      widget.session.endTime,
    );
    return !now.isBefore(start) && !now.isAfter(end);
  }

  String _permissionHint(UserProfile? profile) {
    if (!widget.session.allowedOps.attendance) {
      return 'تسجيل الحضور غير مفعل لهذه الحصة.';
    }
    if (profile?.role == UserRole.instructor) {
      return 'يُسمح للمؤطر بتسجيل الحضور أثناء وقت الحصة فقط.';
    }
    if (profile?.role == UserRole.secondarySupervisor) {
      return 'يُسمح للمشرف الثانوي بالتسجيل ابتداءً من وقت بداية الحصة.';
    }
    return 'ليس لديك صلاحية تسجيل الحضور.';
  }

  String _formatDate(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  Future<void> _saveAll(
    UserProfile actor,
    List<Student> students,
  ) async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);

    final repo = ref.read(attendanceRepositoryProvider);
    final now = DateTime.now().toUtc();
    // التسجيل المتأخر: المشرف الثانوي بعد انتهاء الحصة فقط.
    final isLateEntry = actor.role == UserRole.secondarySupervisor &&
        DateTime.now().isAfter(_combineDateAndTime(
          widget.session.sessionDate,
          widget.session.endTime,
        ));

    try {
      for (final student in students) {
        final existing = _existingByStudent[student.id];
        final status = attendanceStatusForStudent(
          draftStatuses: _statuses,
          existingRecords: _existingByStudent,
          studentId: student.id,
        );
        final noteText = _noteControllers[student.id]?.text.trim();
        final absenceNote =
            status == AttendanceStatus.absent && (noteText?.isNotEmpty ?? false)
                ? noteText
                : null;

        if (existing != null) {
          final updated = AttendanceRecord(
            id: existing.id,
            sessionId: existing.sessionId,
            studentId: existing.studentId,
            status: status,
            source: AttendanceSource.manual,
            absenceNote: absenceNote,
            recordedBy: existing.recordedBy,
            recordedAtDevice: existing.recordedAtDevice,
            isLateEntry: existing.isLateEntry || isLateEntry,
            updatedBy: actor.id,
          );
          _existingByStudent[student.id] =
              await repo.updateAttendance(actor: actor, record: updated);
        } else {
          final created = AttendanceRecord(
            id: newUuid(),
            sessionId: widget.session.id,
            studentId: student.id,
            status: status,
            source: AttendanceSource.manual,
            absenceNote: absenceNote,
            recordedBy: actor.id,
            recordedAtDevice: now,
            isLateEntry: isLateEntry,
          );
          _existingByStudent[student.id] =
              await repo.saveAttendance(actor: actor, record: created);
        }
      }

      ref.invalidate(sessionAttendanceProvider(widget.session.id));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حفظ سجل الحضور بنجاح.')),
        );
      }
    } on UnauthorizedAttendanceActionException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر حفظ سجل الحضور. حاول مرة أخرى.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(authControllerProvider).profile;
    final canRecord = _canRecordNow(profile);
    final attendanceAsync =
        ref.watch(sessionAttendanceProvider(widget.session.id));
    final studentsAsync =
        ref.watch(studentsForGroupProvider(widget.session.groupId));
    final absencesAsync = widget.session.allowedOps.attendance
        ? ref.watch(
            consecutiveAbsencesProvider((
              groupId: widget.session.groupId,
              currentSessionId: widget.session.id,
              beforeSessionDate: widget.session.sessionDate,
              beforeStartTime: widget.session.startTime,
            )),
          )
        : null;
    final previousAbsences =
        absencesAsync?.valueOrNull ?? const <String, int>{};

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('تسجيل الحضور'),
          actions: [
            if (_canUseQrNow(profile))
              IconButton(
                tooltip: 'تسجيل الحضور عبر QR',
                icon: const Icon(Icons.qr_code_scanner),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => QrAttendanceScannerScreen(
                      sessionId: widget.session.id,
                    ),
                  ),
                ),
              ),
          ],
        ),
        body: attendanceAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'تعذر تحميل سجل الحضور.',
                  style:
                      AppTypography.bodyMedium.copyWith(color: AppColors.error),
                ),
                const SizedBox(height: AppSpacing.md),
                ElevatedButton(
                  onPressed: () => ref.invalidate(
                    sessionAttendanceProvider(widget.session.id),
                  ),
                  child: const Text('إعادة المحاولة'),
                ),
              ],
            ),
          ),
          data: (records) {
            if (!_initializedFromExisting) {
              _initializedFromExisting = true;
              for (final r in records) {
                _existingByStudent[r.studentId] = r;
                _statuses[r.studentId] = r.status;
                _controllerFor(r.studentId, r.absenceNote);
              }
            }

            return studentsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, __) => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'تعذر تحميل قائمة الطلبة.',
                      style: AppTypography.bodyMedium
                          .copyWith(color: AppColors.error),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    ElevatedButton(
                      onPressed: () => ref.invalidate(
                        studentsForGroupProvider(widget.session.groupId),
                      ),
                      child: const Text('إعادة المحاولة'),
                    ),
                  ],
                ),
              ),
              data: (allStudents) {
                final students = allStudents
                    .where((s) =>
                        s.groupId == widget.session.groupId && s.isActive)
                    .toList(growable: false);

                var presentCount = 0;
                var absentCount = 0;
                for (final s in students) {
                  final st = attendanceStatusForStudent(
                    draftStatuses: _statuses,
                    existingRecords: _existingByStudent,
                    studentId: s.id,
                  );
                  if (st == AttendanceStatus.present) {
                    presentCount++;
                  } else {
                    absentCount++;
                  }
                }

                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.screenMargin),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(AppSpacing.md),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'حصة ${widget.session.sessionType.labelAr}',
                                    style: AppTypography.sectionTitle,
                                  ),
                                  if (widget.groupName != null) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      'الفوج: ${widget.groupName}',
                                      style: AppTypography.bodyMedium,
                                    ),
                                  ],
                                  const SizedBox(height: 2),
                                  Text(
                                    'التاريخ: ${_formatDate(widget.session.sessionDate)}',
                                    style: AppTypography.secondary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Row(
                            children: [
                              Expanded(
                                child: _CounterCard(
                                  label: 'الحضور',
                                  count: presentCount,
                                  color: AppColors.primary,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: _CounterCard(
                                  label: 'الغياب',
                                  count: absentCount,
                                  color: AppColors.error,
                                ),
                              ),
                            ],
                          ),
                          if (!canRecord) ...[
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              _permissionHint(profile),
                              style: AppTypography.secondary.copyWith(
                                color: AppColors.warning,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Expanded(
                      child: students.isEmpty
                          ? Center(
                              child: Text(
                                'لا يوجد طلبة نشطون في هذا الفوج.',
                                style: AppTypography.secondary,
                              ),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.screenMargin,
                              ),
                              itemCount: students.length,
                              itemBuilder: (context, index) {
                                final student = students[index];
                                final status = attendanceStatusForStudent(
                                  draftStatuses: _statuses,
                                  existingRecords: _existingByStudent,
                                  studentId: student.id,
                                );
                                final noteController = _controllerFor(
                                  student.id,
                                  _existingByStudent[student.id]?.absenceNote,
                                );
                                final prevAbsences =
                                    previousAbsences[student.id] ?? 0;
                                final showAbsenceAlert =
                                    widget.session.allowedOps.attendance &&
                                        status == AttendanceStatus.absent &&
                                        (prevAbsences + 1) >= 3;

                                return Card(
                                  margin: const EdgeInsets.only(
                                      bottom: AppSpacing.sm),
                                  child: Padding(
                                    padding:
                                        const EdgeInsets.all(AppSpacing.md),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                student.fullName,
                                                style: AppTypography.bodyMedium,
                                              ),
                                            ),
                                            ChoiceChip(
                                              label: const Text('حاضر'),
                                              selected: status ==
                                                  AttendanceStatus.present,
                                              onSelected: canRecord
                                                  ? (_) => setState(() {
                                                        _statuses[student.id] =
                                                            AttendanceStatus
                                                                .present;
                                                      })
                                                  : null,
                                            ),
                                            const SizedBox(
                                                width: AppSpacing.xs),
                                            ChoiceChip(
                                              label: const Text('غائب'),
                                              selected: status ==
                                                  AttendanceStatus.absent,
                                              onSelected: canRecord
                                                  ? (_) => setState(() {
                                                        _statuses[student.id] =
                                                            AttendanceStatus
                                                                .absent;
                                                      })
                                                  : null,
                                            ),
                                          ],
                                        ),
                                        if (showAbsenceAlert) ...[
                                          const SizedBox(height: AppSpacing.xs),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: AppSpacing.sm,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: AppColors.error
                                                  .withValues(alpha: 0.1),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Row(
                                              children: [
                                                const Icon(
                                                  Icons.warning_amber_rounded,
                                                  size: 16,
                                                  color: AppColors.error,
                                                ),
                                                const SizedBox(
                                                  width: AppSpacing.xs,
                                                ),
                                                Text(
                                                  'تنبيه: 3 غيابات متتالية',
                                                  style: AppTypography.secondary
                                                      .copyWith(
                                                    color: AppColors.error,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                        if (status ==
                                            AttendanceStatus.absent) ...[
                                          const SizedBox(height: AppSpacing.sm),
                                          TextField(
                                            controller: noteController,
                                            enabled: canRecord,
                                            decoration: const InputDecoration(
                                              labelText:
                                                  'ملاحظة الغياب (اختياري)',
                                              border: OutlineInputBorder(),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                    if (students.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.all(AppSpacing.screenMargin),
                        child: SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            onPressed:
                                (canRecord && !_isSubmitting && profile != null)
                                    ? () => _saveAll(profile, students)
                                    : null,
                            child: _isSubmitting
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2),
                                  )
                                : const Text('حفظ الحضور'),
                          ),
                        ),
                      ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _CounterCard extends StatelessWidget {
  const _CounterCard({
    required this.label,
    required this.count,
    required this.color,
  });

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: AppTypography.bodyMedium),
            Text(
              '$count',
              style: AppTypography.sectionTitle.copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }
}
