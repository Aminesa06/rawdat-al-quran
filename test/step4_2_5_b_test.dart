import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/features/attendance/application/attendance_providers.dart';
import 'package:rawdat_al_quran/features/attendance/domain/attendance_record.dart';
import 'package:rawdat_al_quran/features/attendance/domain/attendance_repository.dart';
import 'package:rawdat_al_quran/features/attendance/presentation/attendance_screen.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';
import 'package:rawdat_al_quran/features/groups/domain/group_instructor.dart';
import 'package:rawdat_al_quran/features/groups/domain/groups_repository.dart';
import 'package:rawdat_al_quran/features/groups/domain/school_group.dart';
import 'package:rawdat_al_quran/features/groups/presentation/groups_providers.dart';
import 'package:rawdat_al_quran/features/schedules/domain/group_session.dart';
import 'package:rawdat_al_quran/features/schedules/domain/schedules_repository.dart';
import 'package:rawdat_al_quran/features/schedules/domain/weekly_schedule.dart';
import 'package:rawdat_al_quran/features/schedules/presentation/schedules_providers.dart';
import 'package:rawdat_al_quran/features/schedules/presentation/weekly_schedule_screen.dart';
import 'package:rawdat_al_quran/features/students/domain/student.dart';
import 'package:rawdat_al_quran/features/students/domain/student_history_entry.dart';
import 'package:rawdat_al_quran/features/students/domain/student_note.dart';
import 'package:rawdat_al_quran/features/students/domain/student_transfer.dart';
import 'package:rawdat_al_quran/features/students/domain/students_repository.dart';
import 'package:rawdat_al_quran/features/students/presentation/students_providers.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeAuthRepo extends AuthRepository {
  _FakeAuthRepo(this._profile)
      : super(supabase: null, localDatabase: LocalDatabase.instance);

  final UserProfile _profile;

  @override
  Future<AuthState> restoreSession() async => AuthState.authenticated(_profile);
}

class _FakeGroupsRepo implements GroupsRepository {
  _FakeGroupsRepo(this._groups);
  final List<SchoolGroup> _groups;

  @override
  Future<List<SchoolGroup>> fetchGroupsForUser(UserProfile user) async =>
      _groups;

  @override
  Future<List<SchoolGroup>> fetchAssignedGroups(UserProfile user) async =>
      _groups;

  @override
  Future<SchoolGroup> createGroup(
          {required String name,
          required GroupGender gender,
          String? secondarySupervisorId}) =>
      throw UnimplementedError();

  @override
  Future<SchoolGroup> updateGroup(
          {required String groupId,
          required String name,
          required GroupGender gender,
          String? secondarySupervisorId}) =>
      throw UnimplementedError();

  @override
  Future<List<AssignableInstructor>> searchAssignableInstructors(
          {required String groupId, String query = ''}) async =>
      const [];

  @override
  Future<void> assignInstructor(
      {required String groupId,
      required String instructorId,
      InstructorRoleType roleType = InstructorRoleType.primary}) async {}

  @override
  Future<void> removeInstructor(
      {required String groupId, required String instructorId}) async {}

  @override
  Future<List<GroupInstructorDetail>> fetchGroupInstructors(
          String groupId) async =>
      const [];

  @override
  Future<List<SecondarySupervisorOption>>
      fetchActiveSecondarySupervisors() async => const [];
}

class _FakeSchedulesRepo implements SchedulesRepository {
  _FakeSchedulesRepo({required this.schedule, required this.sessions});
  final WeeklySchedule schedule;
  final List<GroupSession> sessions;

  @override
  Future<WeeklySchedule?> fetchWeeklySchedule(
          {required UserProfile user,
          required String groupId,
          required DateTime weekStartDate}) async =>
      schedule;

  @override
  Future<List<GroupSession>> fetchSessionsBySchedule(
          {required UserProfile user,
          required String weeklyScheduleId}) async =>
      sessions;

  @override
  Future<List<GroupSession>> fetchGroupSessionsInRange(
          {required UserProfile user,
          required String groupId,
          required DateTime fromDate,
          required DateTime toDate}) async =>
      sessions;

  @override
  Future<WeeklySchedule> createWeeklySchedule(
          {required UserProfile actor,
          required String groupId,
          required DateTime weekStartDate,
          String? copiedFromWeekId}) =>
      throw UnimplementedError();

  @override
  Future<GroupSession> createSession(
          {required UserProfile actor,
          String? weeklyScheduleId,
          required String groupId,
          required SessionType sessionType,
          required SessionAllowedOps allowedOps,
          required DateTime sessionDate,
          required String startTime,
          required String endTime,
          bool isExceptional = false}) =>
      throw UnimplementedError();

  @override
  Future<GroupSession> updateSession(
          {required UserProfile actor,
          required String sessionId,
          required SessionType sessionType,
          required SessionAllowedOps allowedOps,
          required DateTime sessionDate,
          required String startTime,
          required String endTime,
          required bool isExceptional}) =>
      throw UnimplementedError();

  @override
  Future<void> deleteSession(
          {required UserProfile actor, required String sessionId}) =>
      throw UnimplementedError();
}

class _FakeAttendanceRepo implements AttendanceRepository {
  @override
  Future<List<AttendanceRecord>> fetchAttendanceForSession(
          {required UserProfile user, required String sessionId}) async =>
      const [];

  @override
  Future<AttendanceRecord> saveAttendance(
          {required UserProfile actor, required AttendanceRecord record}) =>
      throw UnimplementedError();

  @override
  Future<AttendanceRecord> updateAttendance(
          {required UserProfile actor, required AttendanceRecord record}) =>
      throw UnimplementedError();

  @override
  Future<Map<String, int>> fetchConsecutiveAbsencesForGroup({
    required UserProfile user,
    required String groupId,
    required String currentSessionId,
    required DateTime beforeSessionDate,
    required String beforeStartTime,
  }) async =>
      const {};
}

class _FakeStudentsRepo implements StudentsRepository {
  @override
  Future<List<Student>> fetchStudents(
          {required UserProfile user,
          String query = '',
          String? groupId,
          bool? isActive}) async =>
      const [];

  @override
  Future<Student> createStudent(
          {required UserProfile actor,
          required String firstName,
          required String lastName,
          required DateTime birthDate,
          required String guardianName,
          required String guardianPhone,
          required String groupId}) =>
      throw UnimplementedError();

  @override
  Future<Student> updateStudent(
          {required UserProfile actor,
          required String studentId,
          required String firstName,
          required String lastName,
          required DateTime birthDate,
          required String guardianName,
          required String guardianPhone}) =>
      throw UnimplementedError();

  @override
  Future<Student> setStudentActive(
          {required UserProfile actor,
          required String studentId,
          required bool isActive}) =>
      throw UnimplementedError();

  @override
  Future<Student> transferStudent(
          {required UserProfile actor,
          required String studentId,
          required String toGroupId,
          String? notes}) =>
      throw UnimplementedError();

  @override
  Future<List<StudentTransfer>> fetchStudentTransfers(String studentId) async =>
      const [];

  @override
  Future<List<StudentHistoryEntry>> fetchStudentHistory(
          String studentId) async =>
      const [];

  @override
  Future<void> deleteStudentPermanently(
      {required UserProfile actor, required String studentId}) async {}

  @override
  Future<List<StudentNote>> fetchStudentNotes(String studentId) async =>
      const [];

  @override
  Future<StudentNote> addStudentNote(
          {required String studentId, required String content}) =>
      throw UnimplementedError();

  @override
  Future<StudentNote> updateStudentNote(
          {required String noteId, required String content}) =>
      throw UnimplementedError();

  @override
  Future<void> deleteStudentNote(String noteId) async {}
}

UserProfile _user(UserRole role) => UserProfile(
      id: 'u-1',
      username: 'user_${role.dbValue}',
      fullName: 'مستخدم ${role.dbValue}',
      role: role,
      isActive: true,
      sessionVersion: 1,
      updatedAt: DateTime.utc(2026, 12, 18),
    );

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final groups = [
    SchoolGroup(
      id: 'g1',
      name: 'فوج النور',
      gender: GroupGender.male,
      updatedAt: DateTime.utc(2026, 12, 18),
    ),
  ];

  final weekStart = DateTime(2026, 12, 19);
  final schedule = WeeklySchedule(
    id: 'ws-1',
    groupId: 'g1',
    weekStartDate: weekStart,
    createdBy: 'u-1',
    createdAt: DateTime.utc(2026, 12, 18),
  );

  group('Step 4.2.5-B Session to AttendanceScreen Navigation', () {
    testWidgets(
        'tapping session card opens AttendanceScreen when attendance is allowed',
        (tester) async {
      final session = GroupSession(
        id: 's-1',
        weeklyScheduleId: 'ws-1',
        groupId: 'g1',
        sessionType: SessionType.memorization,
        allowedOps: const SessionAllowedOps(attendance: true),
        sessionDate: DateTime(2026, 12, 20),
        startTime: '08:00:00',
        endTime: '10:00:00',
        isExceptional: false,
        updatedAt: DateTime.utc(2026, 12, 18),
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.instructor))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          schedulesRepositoryProvider.overrideWithValue(
            _FakeSchedulesRepo(schedule: schedule, sessions: [session]),
          ),
          attendanceRepositoryProvider.overrideWithValue(_FakeAttendanceRepo()),
          studentsRepositoryProvider.overrideWithValue(_FakeStudentsRepo()),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: WeeklyScheduleScreen(initialWeekStartDate: weekStart),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();

      expect(find.byType(AttendanceScreen), findsOneWidget);
      expect(find.text('الفوج: فوج النور'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'tapping session card does not open AttendanceScreen when attendance is disallowed',
        (tester) async {
      final session = GroupSession(
        id: 's-2',
        weeklyScheduleId: 'ws-1',
        groupId: 'g1',
        sessionType: SessionType.activity,
        allowedOps: const SessionAllowedOps(attendance: false),
        sessionDate: DateTime(2026, 12, 20),
        startTime: '14:00:00',
        endTime: '15:00:00',
        isExceptional: false,
        updatedAt: DateTime.utc(2026, 12, 18),
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.instructor))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          schedulesRepositoryProvider.overrideWithValue(
            _FakeSchedulesRepo(schedule: schedule, sessions: [session]),
          ),
          attendanceRepositoryProvider.overrideWithValue(_FakeAttendanceRepo()),
          studentsRepositoryProvider.overrideWithValue(_FakeStudentsRepo()),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: WeeklyScheduleScreen(initialWeekStartDate: weekStart),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('نشاط'));
      await tester.pumpAndSettle();

      expect(find.byType(AttendanceScreen), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });
}
