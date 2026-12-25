import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../../core/constants/app_constants.dart';
import '../../attendance/presentation/attendance_screen.dart';
import '../../auth/domain/user_profile.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../schedules/domain/group_session.dart';
import 'role_home_providers.dart';

/// محتوى الشاشة الرئيسية لكل دور.
/// شريط التطبيق والتنقل يملكهما RoleShellScaffold لتجنب التكرار.
class RoleHomeScreen extends ConsumerWidget {
  const RoleHomeScreen({required this.role, super.key});

  final UserRole role;

  String get _roleTitle {
    switch (role) {
      case UserRole.admin:
        return 'الرئيسية · الأدمن';
      case UserRole.mainSupervisor:
        return 'الرئيسية · المشرف الرئيسي';
      case UserRole.secondarySupervisor:
        return 'الرئيسية · المشرف الثانوي';
      case UserRole.instructor:
        return 'الرئيسية · المؤطّر';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authControllerProvider);
    final profile = authState.profile;

    if (authState.status != AuthStatus.authenticated || profile == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48),
              const SizedBox(height: AppSpacing.sm),
              const Text('تعذر تحميل بيانات المستخدم الرئيسية.'),
              const SizedBox(height: AppSpacing.md),
              FilledButton(
                onPressed: () =>
                    ref.read(authControllerProvider.notifier).restoreSession(),
                child: const Text('إعادة المحاولة'),
              ),
            ],
          ),
        ),
      );
    }

    final homeAsync = ref.watch(roleHomeSnapshotProvider(role));
    return homeAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('تعذر تحميل ملخص اليوم.'),
              const SizedBox(height: AppSpacing.md),
              ElevatedButton(
                onPressed: () => invalidateRoleHomeData(ref, role),
                child: const Text('إعادة المحاولة'),
              ),
            ],
          ),
        ),
      ),
      data: (snapshot) {
        final now = DateTime.now();
        final current = snapshot.sessionAt(now);
        final next = snapshot.nextSession(now);

        return RefreshIndicator(
          onRefresh: () async {
            invalidateRoleHomeData(ref, role);
            await ref.read(roleHomeSnapshotProvider(role).future);
          },
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.screenMargin),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(AppConstants.schoolName,
                          style: AppTypography.sectionTitle),
                      const SizedBox(height: AppSpacing.xs),
                      Text(_roleTitle, style: AppTypography.secondary),
                      const SizedBox(height: AppSpacing.xs),
                      Text(profile.fullName, style: AppTypography.body),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              _SummaryCard(snapshot: snapshot),
              const SizedBox(height: AppSpacing.sm),
              if (current != null)
                _SessionCard(
                  title: 'الحصة الجارية',
                  session: current,
                  groupName: _groupName(snapshot, current),
                  onOpenAttendance: current.allowedOps.attendance
                      ? () => _openAttendance(context, current, snapshot)
                      : null,
                )
              else if (next != null)
                _SessionCard(
                  title: 'الحصة التالية اليوم',
                  session: next,
                  groupName: _groupName(snapshot, next),
                )
              else
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(AppSpacing.md),
                    child: Text('لا توجد حصة متبقية اليوم.'),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  String _groupName(RoleHomeSnapshot snapshot, GroupSession session) {
    for (final group in snapshot.groups) {
      if (group.id == session.groupId) return group.name;
    }
    return 'الفوج';
  }

  Future<void> _openAttendance(
    BuildContext context,
    GroupSession session,
    RoleHomeSnapshot snapshot,
  ) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => AttendanceScreen(
          session: session,
          groupName: _groupName(snapshot, session),
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.snapshot});

  final RoleHomeSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          children: [
            Expanded(
              child: _SummaryValue(
                label: 'الأفواج',
                value: snapshot.groups.length.toString(),
                icon: Icons.groups_outlined,
              ),
            ),
            Expanded(
              child: _SummaryValue(
                label: 'طلبة',
                value: snapshot.studentCount.toString(),
                icon: Icons.person_outline,
              ),
            ),
            Expanded(
              child: _SummaryValue(
                label: 'حصص اليوم',
                value: snapshot.todaySessions.length.toString(),
                icon: Icons.calendar_today_outlined,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryValue extends StatelessWidget {
  const _SummaryValue({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(icon),
        const SizedBox(height: AppSpacing.xs),
        Text(value, style: AppTypography.sectionTitle),
        Text(label, style: AppTypography.secondary),
      ],
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({
    required this.title,
    required this.session,
    required this.groupName,
    this.onOpenAttendance,
  });

  final String title;
  final GroupSession session;
  final String groupName;
  final VoidCallback? onOpenAttendance;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: AppTypography.sectionTitle),
            const SizedBox(height: AppSpacing.xs),
            Text('$groupName · ${session.sessionType.labelAr}',
                style: AppTypography.bodyMedium),
            Text('${session.startTime} - ${session.endTime}',
                style: AppTypography.secondary),
            if (onOpenAttendance != null) ...[
              const SizedBox(height: AppSpacing.sm),
              ElevatedButton.icon(
                onPressed: onOpenAttendance,
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('فتح سجل الحضور'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
