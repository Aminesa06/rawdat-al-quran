import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../auth/domain/user_profile.dart';
import '../../groups/data/supabase_groups_repository.dart';
import '../../groups/domain/school_group.dart';
import '../data/supabase_schedules_repository.dart';
import '../domain/group_session.dart';
import 'schedules_providers.dart';

/// نموذج إضافة أو تعديل حصة ضمن الجدول الأسبوعي.
class SessionFormScreen extends ConsumerStatefulWidget {
  const SessionFormScreen({
    super.key,
    required this.actor,
    required this.groups,
    required this.initialGroupId,
    this.weeklyScheduleId,
    this.initialDate,
    this.existingSession,
  });

  final UserProfile actor;
  final List<SchoolGroup> groups;
  final String initialGroupId;
  final String? weeklyScheduleId;
  final DateTime? initialDate;
  final GroupSession? existingSession;

  @override
  ConsumerState<SessionFormScreen> createState() => _SessionFormScreenState();
}

class _SessionFormScreenState extends ConsumerState<SessionFormScreen> {
  late String _groupId;
  late SessionType _sessionType;
  late bool _allowAttendance;
  late bool _allowMemorization;
  late bool _allowRating;
  late DateTime _sessionDate;
  late TimeOfDay _startTime;
  late TimeOfDay _endTime;
  late bool _isExceptional;

  bool _isSubmitting = false;
  String? _errorMessage;

  bool get _isEditing => widget.existingSession != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingSession;
    if (existing != null) {
      _groupId = existing.groupId;
      _sessionType = existing.sessionType;
      _allowAttendance = existing.allowedOps.attendance;
      _allowMemorization = existing.allowedOps.memorization;
      _allowRating = existing.allowedOps.rating;
      _sessionDate = existing.sessionDate;
      _startTime = _parseTime(existing.startTime);
      _endTime = _parseTime(existing.endTime);
      _isExceptional = existing.isExceptional;
    } else {
      _groupId = widget.initialGroupId;
      _sessionType = SessionType.memorization;
      _allowAttendance = true;
      _allowMemorization = true;
      _allowRating = true;
      _sessionDate = widget.initialDate ?? DateTime.now();
      _startTime = const TimeOfDay(hour: 8, minute: 0);
      _endTime = const TimeOfDay(hour: 10, minute: 0);
      _isExceptional = false;
    }
  }

  TimeOfDay _parseTime(String raw) {
    final parts = raw.split(':');
    final h = int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 8;
    final m = int.tryParse(parts.length > 1 ? parts[1] : '') ?? 0;
    return TimeOfDay(hour: h.clamp(0, 23), minute: m.clamp(0, 59));
  }

  String _formatTimeForDb(TimeOfDay t) {
    final h = t.hour.toString().padLeft(2, '0');
    final m = t.minute.toString().padLeft(2, '0');
    return '$h:$m:00';
  }

  String _formatTimeShort(TimeOfDay t) {
    final h = t.hour.toString().padLeft(2, '0');
    final m = t.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  String _formatDate(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  int _toMinutes(TimeOfDay t) => t.hour * 60 + t.minute;

  void _onSessionTypeChanged(SessionType? type) {
    if (type == null) return;
    setState(() {
      _sessionType = type;
      if (!_isEditing) {
        if (type == SessionType.memorization) {
          _allowAttendance = true;
          _allowMemorization = true;
          _allowRating = true;
        } else if (type == SessionType.other) {
          _allowAttendance = false;
          _allowMemorization = false;
          _allowRating = false;
        } else {
          _allowAttendance = true;
          _allowMemorization = false;
          _allowRating = false;
        }
      }
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _sessionDate,
      firstDate: DateTime(2024),
      lastDate: DateTime(2035),
    );
    if (picked != null) {
      setState(() => _sessionDate = picked);
    }
  }

  Future<void> _pickStartTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _startTime,
    );
    if (picked != null) {
      setState(() => _startTime = picked);
    }
  }

  Future<void> _pickEndTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _endTime,
    );
    if (picked != null) {
      setState(() => _endTime = picked);
    }
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;

    if (_toMinutes(_endTime) <= _toMinutes(_startTime)) {
      setState(() {
        _errorMessage = 'يجب أن يكون وقت النهاية بعد وقت البداية.';
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    final allowedOps = SessionAllowedOps(
      attendance: _allowAttendance,
      memorization: _allowMemorization,
      rating: _allowRating,
    );
    final repo = ref.read(schedulesRepositoryProvider);

    try {
      if (_isEditing) {
        await repo.updateSession(
          actor: widget.actor,
          sessionId: widget.existingSession!.id,
          sessionType: _sessionType,
          allowedOps: allowedOps,
          sessionDate: _sessionDate,
          startTime: _formatTimeForDb(_startTime),
          endTime: _formatTimeForDb(_endTime),
          isExceptional: _isExceptional,
        );
      } else {
        await repo.createSession(
          actor: widget.actor,
          weeklyScheduleId: widget.weeklyScheduleId,
          groupId: _groupId,
          sessionType: _sessionType,
          allowedOps: allowedOps,
          sessionDate: _sessionDate,
          startTime: _formatTimeForDb(_startTime),
          endTime: _formatTimeForDb(_endTime),
          isExceptional: _isExceptional,
        );
      }
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } on ScheduleConflictException catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = e.message;
        });
      }
    } on UnauthorizedScheduleActionException catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = e.message;
        });
      }
    } on OfflineOperationException catch (e) {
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
          _errorMessage = _isEditing
              ? 'تعذر تعديل الحصة. حاول مرة أخرى.'
              : 'تعذر إضافة الحصة. حاول مرة أخرى.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_isEditing ? 'تعديل حصة' : 'إضافة حصة'),
        ),
        body: ListView(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          children: [
            DropdownButtonFormField<String>(
              value: _groupId,
              decoration: const InputDecoration(
                labelText: 'الفوج',
                border: OutlineInputBorder(),
              ),
              items: widget.groups
                  .map(
                    (g) => DropdownMenuItem<String>(
                      value: g.id,
                      child: Text(g.name),
                    ),
                  )
                  .toList(growable: false),
              onChanged: _isEditing
                  ? null
                  : (id) {
                      if (id != null) setState(() => _groupId = id);
                    },
            ),
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<SessionType>(
              value: _sessionType,
              decoration: const InputDecoration(
                labelText: 'نوع الحصة',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(
                  value: SessionType.memorization,
                  child: Text('حفظ'),
                ),
                DropdownMenuItem(
                  value: SessionType.activity,
                  child: Text('نشاطات'),
                ),
                DropdownMenuItem(
                  value: SessionType.other,
                  child: Text('أخرى'),
                ),
              ],
              onChanged: _onSessionTypeChanged,
            ),
            const SizedBox(height: AppSpacing.md),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('تاريخ الحصة'),
              subtitle: Text(_formatDate(_sessionDate)),
              trailing: const Icon(Icons.calendar_today_outlined),
              onTap: _pickDate,
            ),
            Row(
              children: [
                Expanded(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('وقت البداية'),
                    subtitle: Text(_formatTimeShort(_startTime)),
                    trailing: const Icon(Icons.access_time),
                    onTap: _pickStartTime,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('وقت النهاية'),
                    subtitle: Text(_formatTimeShort(_endTime)),
                    trailing: const Icon(Icons.access_time),
                    onTap: _pickEndTime,
                  ),
                ),
              ],
            ),
            const Divider(),
            Text('العمليات المسموحة', style: AppTypography.sectionTitle),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('الحضور'),
              value: _allowAttendance,
              onChanged: (v) => setState(() => _allowAttendance = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('الحفظ'),
              value: _allowMemorization,
              onChanged: (v) => setState(() => _allowMemorization = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('التقييم'),
              value: _allowRating,
              onChanged: (v) => setState(() => _allowRating = v),
            ),
            const Divider(),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('حصة استثنائية'),
              value: _isExceptional,
              onChanged: (v) => setState(() => _isExceptional = v),
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                _errorMessage!,
                style: AppTypography.bodyMedium.copyWith(color: AppColors.error),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            ElevatedButton(
              onPressed: _isSubmitting ? null : _submit,
              child: _isSubmitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(_isEditing ? 'حفظ التعديلات' : 'حفظ الحصة'),
            ),
          ],
        ),
      ),
    );
  }
}
