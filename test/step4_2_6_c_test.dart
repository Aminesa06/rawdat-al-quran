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
import 'package:rawdat_al_quran/features/schedules/domain/group_session.dart';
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

class _FakeStudentsRepo implements StudentsRepository {
  _FakeStudentsRepo(this._students);
  final List<Student> _students;

  @override
  Future<List<Student>> fetchStudents(
          {required UserProfile user,
          String query = '',
          String? groupId,
          bool? isActive}) async =>
      _students;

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

class _FakeAttendanceRepo implements AttendanceRepository {
  _FakeAttendanceRepo({
    this.initialRecords = const [],
    this.absences = const {},
    this.absencesError,
    this.onSave,
  });

  final List<AttendanceRecord> initialRecords;
  final Map<String, int> absences;
  final Object? absencesError;
  final Future<AttendanceRecord> Function(AttendanceRecord record)? onSave;

  int fetchAbsencesCalls = 0;

  @override
  Future<List<AttendanceRecord>> fetchAttendanceForSession({
    required UserProfile user,
    required String sessionId,
  }) async =>
      initialRecords;

  @override
  Future<AttendanceRecord> saveAttendance({
    required UserProfile actor,
    required AttendanceRecord record,
  }) async {
    if (onSave != null) return onSave!(record);
    return record;
  }

  @override
  Future<AttendanceRecord> updateAttendance({
    required UserProfile actor,
    required AttendanceRecord record,
  }) async =>
      record;

  @override
  Future<Map<String, int>> fetchConsecutiveAbsencesForGroup({
    required UserProfile user,
    required String groupId,
    required String currentSessionId,
    required DateTime beforeSessionDate,
    required String beforeStartTime,
  }) async {
    fetchAbsencesCalls++;
    if (absencesError != null) throw absencesError!;
    return absences;
  }
}

UserProfile _admin() => UserProfile(
      id: 'u-1',
      username: 'admin_1',
      fullName: 'أدمن',
      role: UserRole.admin,
      isActive: true,
      sessionVersion: 1,
      updatedAt: DateTime.utc(2026, 12, 18),
    );

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final student = Student(
    id: 'stu-1',
    studentCode: 'STU-000001',
    firstName: 'أحمد',
    lastName: 'علي',
    birthDate: DateTime(2015, 5, 1),
    guardianName: 'علي',
    guardianPhone: '0550123456',
    groupId: 'g1',
    isActive: true,
    updatedAt: DateTime.utc(2026, 12, 18),
  );

  final openSession = GroupSession(
    id: 'sess-1',
    groupId: 'g1',
    sessionType: SessionType.memorization,
    allowedOps: const SessionAllowedOps(attendance: true),
    sessionDate: DateTime(2026, 12, 18),
    startTime: '08:00:00',
    endTime: '10:00:00',
    isExceptional: false,
    updatedAt: DateTime.utc(2026, 12, 18),
  );

  group('Step 4.2.6-C Consecutive Absences Alert UI', () {
    testWidgets('shows alert when previous absences = 2 and student is absent',
        (tester) async {
      final repo = _FakeAttendanceRepo(
        absences: {'stu-1': 2},
        initialRecords: [
          AttendanceRecord(
            id: 'att-1',
            sessionId: 'sess-1',
            studentId: 'stu-1',
            status: AttendanceStatus.absent,
            source: AttendanceSource.manual,
            recordedBy: 'u-1',
            recordedAtDevice: DateTime.utc(2026, 12, 18, 8, 5),
          ),
        ],
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin())),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo([student])),
          attendanceRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: AttendanceScreen(session: openSession)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('تنبيه: 3 غيابات متتالية'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('hides alert when previous absences = 1 and student is absent',
        (tester) async {
      final repo = _FakeAttendanceRepo(
        absences: {'stu-1': 1},
        initialRecords: [
          AttendanceRecord(
            id: 'att-1',
            sessionId: 'sess-1',
            studentId: 'stu-1',
            status: AttendanceStatus.absent,
            source: AttendanceSource.manual,
            recordedBy: 'u-1',
            recordedAtDevice: DateTime.utc(2026, 12, 18, 8, 5),
          ),
        ],
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin())),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo([student])),
          attendanceRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: AttendanceScreen(session: openSession)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('تنبيه: 3 غيابات متتالية'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'hides alert when student is present even with 2 previous absences',
        (tester) async {
      final repo = _FakeAttendanceRepo(absences: {'stu-1': 2});

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin())),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo([student])),
          attendanceRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: AttendanceScreen(session: openSession)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('تنبيه: 3 غيابات متتالية'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'toggling present -> absent -> present updates alert immediately',
        (tester) async {
      final repo = _FakeAttendanceRepo(absences: {'stu-1': 2});

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin())),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo([student])),
          attendanceRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: AttendanceScreen(session: openSession)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('تنبيه: 3 غيابات متتالية'), findsNothing);

      await tester.tap(find.text('غائب'));
      await tester.pumpAndSettle();
      expect(find.text('تنبيه: 3 غيابات متتالية'), findsOneWidget);

      await tester.tap(find.text('حاضر'));
      await tester.pumpAndSettle();
      expect(find.text('تنبيه: 3 غيابات متتالية'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('provider error does not block saving attendance',
        (tester) async {
      var saved = false;
      final repo = _FakeAttendanceRepo(
        absencesError: Exception('network error'),
        onSave: (r) async {
          saved = true;
          return r;
        },
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin())),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo([student])),
          attendanceRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: AttendanceScreen(session: openSession)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('تنبيه: 3 غيابات متتالية'), findsNothing);
      await tester.tap(find.text('حفظ الحضور'));
      await tester.pumpAndSettle();

      expect(saved, isTrue);
      expect(find.text('تم حفظ سجل الحضور بنجاح.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'does not call consecutiveAbsencesProvider or show alert when attendance is disallowed',
        (tester) async {
      final disallowedSession = GroupSession(
        id: 'sess-2',
        groupId: 'g1',
        sessionType: SessionType.activity,
        allowedOps: const SessionAllowedOps(attendance: false),
        sessionDate: DateTime(2026, 12, 18),
        startTime: '08:00:00',
        endTime: '10:00:00',
        isExceptional: false,
        updatedAt: DateTime.utc(2026, 12, 18),
      );
      final repo = _FakeAttendanceRepo(absences: {'stu-1': 3});

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin())),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo([student])),
          attendanceRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child:
              MaterialApp(home: AttendanceScreen(session: disallowedSession)),
        ),
      );
      await tester.pumpAndSettle();

      expect(repo.fetchAbsencesCalls, 0);
      expect(find.text('تنبيه: 3 غيابات متتالية'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });
}
