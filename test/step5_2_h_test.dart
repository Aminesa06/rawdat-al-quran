import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';
import 'package:rawdat_al_quran/features/groups/domain/group_instructor.dart';
import 'package:rawdat_al_quran/features/groups/domain/groups_repository.dart';
import 'package:rawdat_al_quran/features/groups/domain/school_group.dart';
import 'package:rawdat_al_quran/features/groups/presentation/groups_providers.dart';
import 'package:rawdat_al_quran/features/memorization/application/memorization_providers.dart';
import 'package:rawdat_al_quran/features/memorization/data/quran_warsh_service.dart';
import 'package:rawdat_al_quran/features/memorization/domain/memorization_record.dart';
import 'package:rawdat_al_quran/features/memorization/domain/memorization_repository.dart';
import 'package:rawdat_al_quran/features/ratings/domain/student_rating.dart';
import 'package:rawdat_al_quran/features/students/domain/student.dart';
import 'package:rawdat_al_quran/features/students/domain/student_history_entry.dart';
import 'package:rawdat_al_quran/features/students/domain/student_note.dart';
import 'package:rawdat_al_quran/features/students/domain/student_transfer.dart';
import 'package:rawdat_al_quran/features/students/domain/students_repository.dart';
import 'package:rawdat_al_quran/features/students/presentation/student_profile_screen.dart';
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

class _FakeMemorizationRepo implements MemorizationRepository {
  _FakeMemorizationRepo({this.records = const [], this.error});

  final List<MemorizationRecord> records;
  final Object? error;

  @override
  Future<List<MemorizationRecord>> fetchMemorizationForSession(
          {required UserProfile user, required String sessionId}) async =>
      const [];

  @override
  Future<List<MemorizationRecord>> fetchMemorizationForStudent(
      {required UserProfile user, required String studentId}) async {
    if (error != null) throw error!;
    return records;
  }

  @override
  Future<MemorizationRecord> saveMemorization(
          {required UserProfile actor, required MemorizationRecord record}) =>
      throw UnimplementedError();

  @override
  Future<MemorizationRecord> updateMemorization(
          {required UserProfile actor, required MemorizationRecord record}) =>
      throw UnimplementedError();

  @override
  Future<MemorizationWithRatingResult> updateMemorizationWithRating({
    required UserProfile actor,
    required MemorizationRecord memorization,
    required StudentRating rating,
  }) =>
      throw UnimplementedError();

  @override
  Future<MemorizationWithRatingResult> saveMemorizationWithRating({
    required UserProfile actor,
    required MemorizationRecord memorization,
    required StudentRating rating,
  }) =>
      throw UnimplementedError();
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

  final quranService = QuranWarshService(
    assetLoader: () => File('assets/quran/quran_warsh_604.json').readAsString(),
  );

  final groups = [
    SchoolGroup(
      id: 'g1',
      name: 'فوج النور',
      gender: GroupGender.male,
      updatedAt: DateTime.utc(2026, 12, 18),
    ),
  ];

  final student = Student(
    id: 's1',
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

  group('Step 5.2-H StudentProfileScreen Quran Progress Section', () {
    testWidgets(
        'displays unique memorized ayahs, total ayahs, percentage, and progress bar',
        (tester) async {
      await tester.runAsync(() => quranService.load());
      final records = [
        MemorizationRecord(
          id: 'm1',
          sessionId: 'sess-1',
          studentId: 's1',
          surahNumber: 114,
          ayahFrom: 1,
          ayahTo: 6,
          pageNumber: 604,
          recordedBy: 'u-1',
          recordedAtDevice: DateTime.utc(2026, 12, 18, 9, 0),
        ),
        MemorizationRecord(
          id: 'm2',
          sessionId: 'sess-2',
          studentId: 's1',
          surahNumber: 114,
          ayahFrom: 1,
          ayahTo: 6,
          pageNumber: 604,
          recordedBy: 'u-1',
          recordedAtDevice: DateTime.utc(2026, 12, 18, 10, 0),
        ),
      ];

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin())),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo([student])),
          quranWarshServiceProvider.overrideWithValue(quranService),
          memorizationRepositoryProvider.overrideWithValue(
            _FakeMemorizationRepo(records: records),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: StudentProfileScreen(studentId: 's1')),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('التقدم القرآني'),
        200,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.text('التقدم القرآني'), findsOneWidget);
      expect(find.text('الآيات المحفوظة: 6 من 6214'), findsOneWidget);
      expect(find.text('صفحات شملها الحفظ: 1 من 604'), findsOneWidget);
      expect(find.text('أحزاب شملها الحفظ: 1'), findsOneWidget);
      expect(find.text('أجزاء شملها الحفظ: 1'), findsOneWidget);
      expect(
        find.text('أبعد موضع مسجّل: سورة الناس • آية 6 • صفحة 604'),
        findsOneWidget,
      );
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('shows 0% and empty message when no memorization records exist',
        (tester) async {
      await tester.runAsync(() => quranService.load());
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin())),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo([student])),
          quranWarshServiceProvider.overrideWithValue(quranService),
          memorizationRepositoryProvider
              .overrideWithValue(_FakeMemorizationRepo()),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: StudentProfileScreen(studentId: 's1')),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('0.0%'),
        200,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.text('0.0%'), findsOneWidget);
      expect(
        find.text('لم يبدأ الحفظ بعد (من سورة الناس إلى سورة البقرة).'),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('shows error state and retry when fetching memorization fails',
        (tester) async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin())),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo([student])),
          quranWarshServiceProvider.overrideWithValue(quranService),
          memorizationRepositoryProvider.overrideWithValue(
            _FakeMemorizationRepo(error: Exception('network error')),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: StudentProfileScreen(studentId: 's1')),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('تعذر تحميل التقدم القرآني.'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('تعذر تحميل التقدم القرآني.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });
}
