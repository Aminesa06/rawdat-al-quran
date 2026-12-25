import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../../core/utils/uuid.dart';
import '../../auth/domain/user_profile.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../ratings/application/ratings_providers.dart';
import '../../ratings/data/supabase_ratings_repository.dart';
import '../../ratings/domain/student_rating.dart';
import '../../schedules/domain/group_session.dart';
import '../../students/presentation/students_providers.dart';
import '../application/memorization_providers.dart';
import '../data/quran_warsh_service.dart';
import '../data/supabase_memorization_repository.dart';
import '../domain/memorization_record.dart';
import '../domain/memorization_repository.dart';

/// شاشة تسجيل ومتابعة حفظ الطلبة داخل الحصة.
class MemorizationScreen extends ConsumerStatefulWidget {
  const MemorizationScreen({
    super.key,
    required this.session,
    this.groupName,
  });

  final GroupSession session;
  final String? groupName;

  @override
  ConsumerState<MemorizationScreen> createState() => _MemorizationScreenState();
}

class _MemorizationScreenState extends ConsumerState<MemorizationScreen> {
  String? _selectedStudentId;
  QuranWarshData? _quranData;
  String? _quranLoadError;

  @override
  void initState() {
    super.initState();
    _loadQuranData();
  }

  Future<void> _loadQuranData() async {
    try {
      final data = await ref.read(quranWarshServiceProvider).load();
      if (mounted) {
        setState(() {
          _quranData = data;
          _quranLoadError = null;
        });
      }
    } on QuranWarshDataException catch (e) {
      if (mounted) {
        setState(() => _quranLoadError = e.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _quranLoadError = 'تعذر تحميل بيانات القرآن الكريم.');
      }
    }
  }

  DateTime _combineDateAndTime(DateTime date, String time) {
    final parts = time.split(':');
    final h = int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 0;
    final m = int.tryParse(parts.length > 1 ? parts[1] : '') ?? 0;
    return DateTime(date.year, date.month, date.day, h, m);
  }

  bool _canRecordNow(UserProfile? profile) {
    if (profile == null || !widget.session.allowedOps.memorization)
      return false;
    if (profile.role == UserRole.admin ||
        profile.role == UserRole.mainSupervisor) {
      return true;
    }
    if (profile.role == UserRole.secondarySupervisor) {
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
    return false;
  }

  String _permissionHint(UserProfile? profile) {
    if (!widget.session.allowedOps.memorization) {
      return 'تسجيل الحفظ غير مفعل لهذه الحصة.';
    }
    if (!widget.session.allowedOps.rating) {
      return 'يجب تفعيل التقييم في الحصة لتسجيل الحفظ.';
    }
    if (profile?.role == UserRole.instructor) {
      return 'يُسمح للمؤطر بتسجيل الحفظ أثناء وقت الحصة فقط.';
    }
    return 'ليس لديك صلاحية تسجيل الحفظ.';
  }

  String _formatDate(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  Future<void> _openRecordDialog({
    required UserProfile actor,
    required String studentId,
    required QuranWarshData quranData,
    MemorizationRecord? existing,
    StudentRating? existingRating,
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _MemorizationRecordDialog(
        actor: actor,
        session: widget.session,
        studentId: studentId,
        quranData: quranData,
        existing: existing,
        existingRating: existingRating,
      ),
    );

    if (saved == true && mounted) {
      ref.invalidate(sessionMemorizationProvider(widget.session.id));
      ref.invalidate(sessionRatingsProvider(widget.session.id));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            existing != null
                ? 'تم تعديل سجل الحفظ بنجاح.'
                : 'تم حفظ سجل الحفظ والتقييم بنجاح.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(authControllerProvider).profile;
    final canRecord = _canRecordNow(profile);
    final canAddNew = canRecord && widget.session.allowedOps.rating;
    final recordsAsync =
        ref.watch(sessionMemorizationProvider(widget.session.id));
    final ratingsAsync = ref.watch(sessionRatingsProvider(widget.session.id));
    final studentsAsync =
        ref.watch(studentsForGroupProvider(widget.session.groupId));

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('تسجيل الحفظ'),
        ),
        body: _quranLoadError != null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _quranLoadError!,
                      style: AppTypography.bodyMedium
                          .copyWith(color: AppColors.error),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    ElevatedButton(
                      onPressed: _loadQuranData,
                      child: const Text('إعادة المحاولة'),
                    ),
                  ],
                ),
              )
            : _quranData == null
                ? const Center(child: CircularProgressIndicator())
                : studentsAsync.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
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

                      if (students.isEmpty) {
                        return Center(
                          child: Text(
                            'لا يوجد طلبة نشطون في هذا الفوج.',
                            style: AppTypography.secondary,
                          ),
                        );
                      }

                      final effectiveStudentId = (_selectedStudentId != null &&
                              students.any((s) => s.id == _selectedStudentId))
                          ? _selectedStudentId!
                          : students.first.id;

                      return recordsAsync.when(
                        loading: () =>
                            const Center(child: CircularProgressIndicator()),
                        error: (_, __) => Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'تعذر تحميل سجلات الحفظ.',
                                style: AppTypography.bodyMedium
                                    .copyWith(color: AppColors.error),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              ElevatedButton(
                                onPressed: () => ref.invalidate(
                                  sessionMemorizationProvider(
                                      widget.session.id),
                                ),
                                child: const Text('إعادة المحاولة'),
                              ),
                            ],
                          ),
                        ),
                        data: (allRecords) {
                          final studentRecords = allRecords
                              .where((r) => r.studentId == effectiveStudentId)
                              .toList(growable: false);
                          final allRatings = ratingsAsync.valueOrNull ??
                              const <StudentRating>[];
                          StudentRating? existingRating;
                          for (final r in allRatings) {
                            if (r.studentId == effectiveStudentId) {
                              existingRating = r;
                              break;
                            }
                          }

                          return ListView(
                            padding:
                                const EdgeInsets.all(AppSpacing.screenMargin),
                            children: [
                              Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(AppSpacing.md),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                              const SizedBox(height: AppSpacing.md),
                              DropdownButtonFormField<String>(
                                value: effectiveStudentId,
                                decoration: const InputDecoration(
                                  labelText: 'الطالب',
                                  border: OutlineInputBorder(),
                                ),
                                items: students
                                    .map(
                                      (s) => DropdownMenuItem<String>(
                                        value: s.id,
                                        child: Text(s.fullName),
                                      ),
                                    )
                                    .toList(growable: false),
                                onChanged: (id) {
                                  if (id != null) {
                                    setState(() => _selectedStudentId = id);
                                  }
                                },
                              ),
                              if (!canAddNew) ...[
                                const SizedBox(height: AppSpacing.sm),
                                Text(
                                  _permissionHint(profile),
                                  style: AppTypography.secondary.copyWith(
                                    color: AppColors.warning,
                                  ),
                                ),
                              ],
                              const SizedBox(height: AppSpacing.md),
                              SizedBox(
                                width: double.infinity,
                                child: Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: AppSpacing.sm,
                                  runSpacing: AppSpacing.sm,
                                  children: [
                                    Text(
                                      'سجلات الحفظ في هذه الحصة',
                                      style: AppTypography.sectionTitle,
                                    ),
                                    ElevatedButton.icon(
                                      onPressed: (canAddNew && profile != null)
                                          ? () => _openRecordDialog(
                                                actor: profile,
                                                studentId: effectiveStudentId,
                                                quranData: _quranData!,
                                                existingRating: existingRating,
                                              )
                                          : null,
                                      icon: const Icon(Icons.add),
                                      label: const Text('إضافة سجل حفظ'),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              if (studentRecords.isEmpty)
                                Card(
                                  child: Padding(
                                    padding:
                                        const EdgeInsets.all(AppSpacing.md),
                                    child: Text(
                                      'لا توجد سجلات حفظ مسجلة لهذا الطالب في هذه الحصة.',
                                      style: AppTypography.secondary,
                                    ),
                                  ),
                                )
                              else
                                ...studentRecords.map((record) {
                                  final surah = _quranData!.getSurahByNumber(
                                    record.surahNumber,
                                  );
                                  final surahName = surah?.nameAr ??
                                      'سورة ${record.surahNumber}';
                                  return Card(
                                    margin: const EdgeInsets.only(
                                        bottom: AppSpacing.sm),
                                    child: ListTile(
                                      title: Text('سورة $surahName'),
                                      subtitle: Text(
                                        'من الآية ${record.ayahFrom} إلى ${record.ayahTo} • صفحة ${record.pageNumber}',
                                      ),
                                      trailing: canRecord && profile != null
                                          ? IconButton(
                                              tooltip: 'تعديل سجل الحفظ',
                                              icon: const Icon(
                                                  Icons.edit_outlined),
                                              onPressed: () =>
                                                  _openRecordDialog(
                                                actor: profile,
                                                studentId: effectiveStudentId,
                                                quranData: _quranData!,
                                                existing: record,
                                                existingRating: existingRating,
                                              ),
                                            )
                                          : null,
                                    ),
                                  );
                                }),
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

class _MemorizationRecordDialog extends ConsumerStatefulWidget {
  const _MemorizationRecordDialog({
    required this.actor,
    required this.session,
    required this.studentId,
    required this.quranData,
    this.existing,
    this.existingRating,
  });

  final UserProfile actor;
  final GroupSession session;
  final String studentId;
  final QuranWarshData quranData;
  final MemorizationRecord? existing;
  final StudentRating? existingRating;

  @override
  ConsumerState<_MemorizationRecordDialog> createState() =>
      _MemorizationRecordDialogState();
}

class _MemorizationRecordDialogState
    extends ConsumerState<_MemorizationRecordDialog> {
  late int _surahNumber;
  late TextEditingController _ayahFromController;
  late TextEditingController _ayahToController;
  late TextEditingController _pageController;
  late TextEditingController _commentController;
  int? _stars;
  bool _isSubmitting = false;
  String? _errorMessage;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    _stars = widget.existingRating?.stars;
    _commentController = TextEditingController(
      text: widget.existingRating?.comment ?? '',
    );
    final existing = widget.existing;
    if (existing != null) {
      _surahNumber = existing.surahNumber;
      _ayahFromController = TextEditingController(text: '${existing.ayahFrom}');
      _ayahToController = TextEditingController(text: '${existing.ayahTo}');
      _pageController = TextEditingController(text: '${existing.pageNumber}');
    } else {
      final firstSurah = widget.quranData.memorizationOrderSurahs.first;
      _surahNumber = firstSurah.number;
      _ayahFromController = TextEditingController(text: '1');
      _ayahToController =
          TextEditingController(text: '${firstSurah.ayahCount}');
      _pageController = TextEditingController(text: '${firstSurah.startPage}');
    }
  }

  @override
  void dispose() {
    _ayahFromController.dispose();
    _ayahToController.dispose();
    _pageController.dispose();
    _commentController.dispose();
    super.dispose();
  }

  void _onSurahChanged(int? surahNumber) {
    if (surahNumber == null) return;
    final surah = widget.quranData.getSurahByNumber(surahNumber);
    if (surah == null) return;
    setState(() {
      _surahNumber = surahNumber;
      _ayahFromController.text = '1';
      _ayahToController.text = '${surah.ayahCount}';
      _pageController.text = '${surah.startPage}';
      _errorMessage = null;
    });
  }

  DateTime _sessionEnd() {
    final parts = widget.session.endTime.split(':');
    final hour = int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 0;
    final minute = int.tryParse(parts.length > 1 ? parts[1] : '') ?? 0;
    return DateTime(
      widget.session.sessionDate.year,
      widget.session.sessionDate.month,
      widget.session.sessionDate.day,
      hour,
      minute,
    );
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;

    final ayahFrom = int.tryParse(_ayahFromController.text.trim());
    final ayahTo = int.tryParse(_ayahToController.text.trim());
    final pageNumber = int.tryParse(_pageController.text.trim());
    final surah = widget.quranData.getSurahByNumber(_surahNumber);

    if (surah == null ||
        ayahFrom == null ||
        ayahTo == null ||
        pageNumber == null) {
      setState(() => _errorMessage = 'يرجى إدخال أرقام صحيحة للآيات والصفحة.');
      return;
    }
    if (ayahFrom < 1 || ayahTo < ayahFrom || ayahTo > surah.ayahCount) {
      setState(() {
        _errorMessage =
            'نطاق الآيات غير صالح لسورة ${surah.nameAr} (1 إلى ${surah.ayahCount}).';
      });
      return;
    }
    if (pageNumber < 1 || pageNumber > widget.quranData.totalPages) {
      setState(() {
        _errorMessage =
            'رقم الصفحة يجب أن يكون بين 1 و${widget.quranData.totalPages}.';
      });
      return;
    }
    if (!_isEditing && (_stars == null || _stars! < 1 || _stars! > 5)) {
      setState(() {
        _errorMessage = 'يرجى اختيار تقييم من 1 إلى 5 نجوم.';
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    final repo = ref.read(memorizationRepositoryProvider);
    final now = DateTime.now().toUtc();
    final isLateEntry = widget.actor.role == UserRole.secondarySupervisor &&
        DateTime.now().isAfter(_sessionEnd());
    final commentText = _commentController.text.trim();
    final comment = commentText.isEmpty ? null : commentText;

    try {
      if (_isEditing) {
        final existing = widget.existing!;
        final updated = MemorizationRecord(
          id: existing.id,
          sessionId: existing.sessionId,
          studentId: existing.studentId,
          surahNumber: _surahNumber,
          ayahFrom: ayahFrom,
          ayahTo: ayahTo,
          pageNumber: pageNumber,
          recordedBy: existing.recordedBy,
          recordedAtDevice: existing.recordedAtDevice,
          isLateEntry: existing.isLateEntry || isLateEntry,
        );
        final existingRating = widget.existingRating;
        if (existingRating == null) {
          throw const MemorizationRatingContractException(
            'لا يمكن تعديل الحفظ دون التقييم المرتبط به.',
          );
        }
        await repo.updateMemorizationWithRating(
          actor: widget.actor,
          memorization: updated,
          rating: StudentRating(
            id: existingRating.id,
            sessionId: existingRating.sessionId,
            studentId: existingRating.studentId,
            stars: _stars ?? existingRating.stars,
            comment: comment,
            ratedBy: existingRating.ratedBy,
            recordedAtDevice: existingRating.recordedAtDevice,
            isLateEntry: existingRating.isLateEntry || isLateEntry,
          ),
        );
      } else {
        final createdMem = MemorizationRecord(
          id: newUuid(),
          sessionId: widget.session.id,
          studentId: widget.studentId,
          surahNumber: _surahNumber,
          ayahFrom: ayahFrom,
          ayahTo: ayahTo,
          pageNumber: pageNumber,
          recordedBy: widget.actor.id,
          recordedAtDevice: now,
          isLateEntry: isLateEntry,
        );
        final rating = StudentRating(
          id: widget.existingRating?.id ?? newUuid(),
          sessionId: widget.session.id,
          studentId: widget.studentId,
          stars: _stars!,
          comment: comment,
          ratedBy: widget.existingRating?.ratedBy ?? widget.actor.id,
          recordedAtDevice: widget.existingRating?.recordedAtDevice ?? now,
          isLateEntry:
              (widget.existingRating?.isLateEntry ?? false) || isLateEntry,
        );
        await repo.saveMemorizationWithRating(
          actor: widget.actor,
          memorization: createdMem,
          rating: rating,
        );
      }

      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } on InvalidMemorizationDataException catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = e.message;
        });
      }
    } on MemorizationRatingContractException catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = e.message;
        });
      }
    } on UnauthorizedMemorizationActionException catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = e.message;
        });
      }
    } on UnauthorizedRatingActionException catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = 'تعذر حفظ سجل الحفظ. حاول مرة أخرى.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final surahs = widget.quranData.memorizationOrderSurahs;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(_isEditing ? 'تعديل سجل الحفظ' : 'إضافة سجل حفظ'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<int>(
                value: _surahNumber,
                decoration: const InputDecoration(
                  labelText: 'السورة',
                  border: OutlineInputBorder(),
                ),
                items: surahs
                    .map(
                      (s) => DropdownMenuItem<int>(
                        value: s.number,
                        child: Text('${s.number}. ${s.nameAr}'),
                      ),
                    )
                    .toList(growable: false),
                onChanged: _onSurahChanged,
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ayahFromController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'من الآية',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: TextField(
                      controller: _ayahToController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'إلى الآية',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _pageController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'الصفحة',
                  border: OutlineInputBorder(),
                ),
              ),
              if (!_isEditing || widget.existingRating != null) ...[
                Builder(
                  builder: (context) {
                    final canEditRating =
                        !_isEditing || widget.session.allowedOps.rating;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          _isEditing
                              ? (canEditRating
                                  ? 'تقييم الأداء'
                                  : 'تقييم الأداء (للقراءة فقط)')
                              : 'تقييم الأداء (إجباري 1–5 نجوم)',
                          style: AppTypography.bodyMedium,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(5, (index) {
                            final starValue = index + 1;
                            final selected = (_stars ?? 0) >= starValue;
                            return IconButton(
                              key: ValueKey('rating_star_$starValue'),
                              tooltip: '$starValue نجوم',
                              onPressed: (_isSubmitting || !canEditRating)
                                  ? null
                                  : () => setState(() {
                                        _stars = starValue;
                                        _errorMessage = null;
                                      }),
                              icon: Icon(
                                selected ? Icons.star : Icons.star_border,
                                color: selected
                                    ? AppColors.secondary
                                    : AppColors.textSecondary,
                              ),
                            );
                          }),
                        ),
                        TextField(
                          controller: _commentController,
                          enabled: canEditRating,
                          decoration: const InputDecoration(
                            labelText: 'ملاحظة التقييم (اختياري)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
              if (_errorMessage != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  _errorMessage!,
                  style:
                      AppTypography.secondary.copyWith(color: AppColors.error),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed:
                _isSubmitting ? null : () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: _isSubmitting ? null : _submit,
            child: _isSubmitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(_isEditing ? 'حفظ التعديل' : 'حفظ'),
          ),
        ],
      ),
    );
  }
}
