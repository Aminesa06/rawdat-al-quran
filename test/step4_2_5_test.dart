import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/features/attendance/application/attendance_providers.dart';
import 'package:rawdat_al_quran/features/attendance/data/supabase_attendance_repository.dart';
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
    this.onSave,
  });

  final List<AttendanceRecord> initialRecords;
  final Future<AttendanceRecord> Function(AttendanceRecord record)? onSave;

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
  }) async {
    return record;
  }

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

  final students = [
    Student(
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
    ),
    Student(
      id: 'stu-2',
      studentCode: 'STU-000002',
      firstName: 'يوسف',
      lastName: 'سعيد',
      birthDate: DateTime(2016, 3, 10),
      guardianName: 'سعيد',
      guardianPhone: '0660123456',
      groupId: 'g1',
      isActive: true,
      updatedAt: DateTime.utc(2026, 12, 18),
    ),
  ];

  final openSession = GroupSession(
    id: 'sess-1',
    groupId: 'g1',
    sessionType: SessionType.memorization,
    allowedOps: const SessionAllowedOps(attendance: true),
    sessionDate: DateTime(2026, 12, 18),
    startTime: '00:00:00',
    endTime: '23:59:00',
    isExceptional: false,
    updatedAt: DateTime.utc(2026, 12, 18),
  );

  group('Step 4.2.5 AttendanceScreen', () {
    testWidgets('loads students and existing attendance records',
        (tester) async {
      final existing = AttendanceRecord(
        id: 'att-1',
        sessionId: 'sess-1',
        studentId: 'stu-1',
        status: AttendanceStatus.absent,
        source: AttendanceSource.manual,
        absenceNote: 'مريض',
        recordedBy: 'u-1',
        recordedAtDevice: DateTime.utc(2026, 12, 18, 8, 0),
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo(students)),
          attendanceRepositoryProvider.overrideWithValue(
            _FakeAttendanceRepo(initialRecords: [existing]),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home:
                AttendanceScreen(session: openSession, groupName: 'فوج النور'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('تسجيل الحضور'), findsOneWidget);
      expect(find.text('الفوج: فوج النور'), findsOneWidget);
      expect(find.text('أحمد علي'), findsOneWidget);
      expect(find.text('يوسف سعيد'), findsOneWidget);
      expect(find.text('مريض'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'toggles present/absent, updates counters, and shows absence note field',
        (tester) async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo(students)),
          attendanceRepositoryProvider.overrideWithValue(_FakeAttendanceRepo()),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: AttendanceScreen(session: openSession),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('ملاحظة الغياب (اختياري)'), findsNothing);

      await tester.tap(find.text('غائب').first);
      await tester.pumpAndSettle();

      expect(find.text('1'), findsNWidgets(2));
      expect(find.text('ملاحظة الغياب (اختياري)'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('saves attendance successfully and shows confirmation',
        (tester) async {
      final savedIds = <String>[];
      final repo = _FakeAttendanceRepo(
        onSave: (record) async {
          savedIds.add(record.studentId);
          return record;
        },
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo(students)),
          attendanceRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: AttendanceScreen(session: openSession),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('حفظ الحضور'));
      await tester.pumpAndSettle();

      expect(savedIds, ['stu-1', 'stu-2']);
      expect(find.text('تم حفظ سجل الحضور بنجاح.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('shows error snackbar when saving attendance fails',
        (tester) async {
      final repo = _FakeAttendanceRepo(
        onSave: (_) async => throw const UnauthorizedAttendanceActionException(
          'ليس لديك صلاحية تسجيل أو تعديل الحضور لهذه الحصة.',
        ),
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo(students)),
          attendanceRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: AttendanceScreen(session: openSession),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('حفظ الحضور'));
      await tester.pumpAndSettle();

      expect(
        find.text('ليس لديك صلاحية تسجيل أو تعديل الحضور لهذه الحصة.'),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('disables recording when attendance op is not allowed',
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

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo(students)),
          attendanceRepositoryProvider.overrideWithValue(_FakeAttendanceRepo()),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: AttendanceScreen(session: disallowedSession),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('تسجيل الحضور غير مفعل لهذه الحصة.'), findsOneWidget);
      final saveButton = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'حفظ الحضور'),
      );
      expect(saveButton.onPressed, isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });
}
