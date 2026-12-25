import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../groups/domain/school_group.dart';
import '../../groups/presentation/groups_providers.dart';
import '../../schedules/domain/group_session.dart';
import '../../schedules/presentation/schedules_providers.dart';
import '../../students/presentation/students_providers.dart';
import '../../auth/domain/user_profile.dart';

class RoleHomeSnapshot {
  const RoleHomeSnapshot({
    required this.groups,
    required this.todaySessions,
    required this.studentCount,
  });

  final List<SchoolGroup> groups;
  final List<GroupSession> todaySessions;
  final int studentCount;

  GroupSession? sessionAt(DateTime now) {
    for (final session in todaySessions) {
      final start = _combine(session.sessionDate, session.startTime);
      final end = _combine(session.sessionDate, session.endTime);
      if (!now.isBefore(start) && !now.isAfter(end)) return session;
    }
    return null;
  }

  GroupSession? nextSession(DateTime now) {
    for (final session in todaySessions) {
      if (_combine(session.sessionDate, session.startTime).isAfter(now)) {
        return session;
      }
    }
    return null;
  }

  static DateTime _combine(DateTime date, String time) {
    final parts = time.split(':');
    final hour = int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 0;
    final minute = int.tryParse(parts.length > 1 ? parts[1] : '') ?? 0;
    return DateTime(date.year, date.month, date.day, hour, minute);
  }
}

List<GroupSessionsRangeQuery> roleHomeSessionQueries(
  Iterable<String> groupIds,
  DateTime today,
) {
  final dayStart = DateTime(today.year, today.month, today.day);
  final toDate = dayStart.add(const Duration(days: 6));
  return groupIds
      .map(
        (groupId) => (
          groupId: groupId,
          fromDate: dayStart,
          toDate: toDate,
        ),
      )
      .toList(growable: false);
}

void invalidateRoleHomeData(WidgetRef ref, UserRole role) {
  final previousSnapshot = ref.read(roleHomeSnapshotProvider(role)).valueOrNull;
  for (final query in roleHomeSessionQueries(
    previousSnapshot?.groups.map((group) => group.id) ?? const <String>[],
    DateTime.now(),
  )) {
    ref.invalidate(groupSessionsInRangeProvider(query));
  }
  ref.invalidate(groupsListProvider);
  ref.invalidate(studentsListProvider);
  ref.invalidate(roleHomeSnapshotProvider(role));
}

final roleHomeSnapshotProvider = FutureProvider.autoDispose
    .family<RoleHomeSnapshot, UserRole>((ref, role) async {
  final profile = ref.watch(authControllerProvider).profile;
  if (profile == null || profile.role != role) {
    return const RoleHomeSnapshot(
      groups: [],
      todaySessions: [],
      studentCount: 0,
    );
  }

  final groups = await ref.watch(groupsListProvider.future);
  final today = DateTime.now();
  final sessions = <GroupSession>[];

  for (final query in roleHomeSessionQueries(
    groups.map((group) => group.id),
    today,
  )) {
    sessions.addAll(
      await ref.watch(groupSessionsInRangeProvider(query).future),
    );
  }

  sessions.removeWhere((s) =>
      s.sessionDate.year != today.year ||
      s.sessionDate.month != today.month ||
      s.sessionDate.day != today.day);

  final students = await ref.watch(studentsListProvider.future);
  sessions.sort((a, b) {
    final aStart = RoleHomeSnapshot._combine(a.sessionDate, a.startTime);
    final bStart = RoleHomeSnapshot._combine(b.sessionDate, b.startTime);
    return aStart.compareTo(bStart);
  });

  return RoleHomeSnapshot(
    groups: groups,
    todaySessions: sessions,
    studentCount: students.length,
  );
});
