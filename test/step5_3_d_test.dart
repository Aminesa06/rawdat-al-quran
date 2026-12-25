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
import 'package:rawdat_al_quran/features/ratings/application/ratings_providers.dart';
import 'package:rawdat_al_quran/features/ratings/domain/ratings_repository.dart';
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
  _FakeStudentsRepo({
    required this.students,
    List<StudentNote>? initialNotes,
  }) : notes = List.of(initialNotes ?? const []);

  final List<Student> students;
  final List<StudentNote> notes;
  int fetchNotesCalls = 0;
  String? addedContent;
  String? updatedNoteId;
  String? updatedContent;
  String? deletedNoteId;

  @override
  Future<List<Student>> fetchStudents(
          {required UserProfile user,
          String query = '',
          String? groupId,
          bool? isActive}) async =>
      students;

  @override
  Future<List<StudentNote>> fetchStudentNotes(String studentId) async {
    fetchNotesCalls++;
    return List.of(notes);
  }

  @override
  Future<StudentNote> addStudentNote(
      {required String studentId, required String content}) async {
    addedContent = content;
    final created = StudentNote(
      id: 'n-new',
      studentId: studentId,
      authorId: 'u-1',
      content: content,
      createdAt: DateTime.utc(2026, 12, 18, 12, 0),
      updatedAt: DateTime.utc(2026, 12, 18, 12, 0),
    );
    notes.insert(0, created);
    return created;
  }

  @override
  Future<StudentNote> updateStudentNote(
      {required String noteId, required String content}) async {
    updatedNoteId = noteId;
    updatedContent = content;
    final idx = notes.indexWhere((n) => n.id == noteId);
    final updated = StudentNote(
      id: noteId,
      studentId: notes[idx].studentId,
      authorId: notes[idx].authorId,
      content: content,
      createdAt: notes[idx].createdAt,
      updatedAt: DateTime.utc(2026, 12, 18, 13, 0),
    );
    notes[idx] = updated;
    return updated;
  }

  @override
  Future<void> deleteStudentNote(String noteId) async {
    deletedNoteId = noteId;
    notes.removeWhere((n) => n.id == noteId);
  }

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
  Future<void> deleteStudentPermanently(
      {required UserProfile actor, required String studentId}) async {}

  @override
  Future<List<StudentTransfer>> fetchStudentTransfers(String studentId) async =>
      const [];

  @override
  Future<List<StudentHistoryEntry>> fetchStudentHistory(
          String studentId) async =>
      const [];
}

class _FakeMemorizationRepo implements MemorizationRepository {
  @override
  Future<List<MemorizationRecord>> fetchMemorizationForSession(
          {required UserProfile user, required String sessionId}) async =>
      const [];

  @override
  Future<List<MemorizationRecord>> fetchMemorizationForStudent(
          {required UserProfile user, required String studentId}) async =>
      const [];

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
  Future<MemorizationWithRatingResult> saveMemorizationWithRating(
          {required UserProfile actor,
          required MemorizationRecord memorization,
          required StudentRating rating}) =>
      throw UnimplementedError();
}

class _FakeRatingsRepo implements RatingsRepository {
  @override
  Future<List<StudentRating>> fetchRatingsForSession(
          {required UserProfile user, required String sessionId}) async =>
      const [];

  @override
  Future<List<StudentRating>> fetchRatingsForStudent(
          {required UserProfile user, required String studentId}) async =>
      const [];

  @override
  Future<StudentRating> saveRating(
          {required UserProfile actor, required StudentRating rating}) =>
      throw UnimplementedError();

  @override
  Future<StudentRating> updateRating(
          {required UserProfile actor, required StudentRating rating}) =>
      throw UnimplementedError();
}

UserProfile _user(UserRole role, {String id = 'u-1'}) => UserProfile(
      id: id,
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

  group('Step 5.3-D StudentProfileScreen Notes Section', () {
    testWidgets(
        'shows empty state, prevents blank note, adds note and refreshes',
        (tester) async {
      await tester.runAsync(() => quranService.load());
      final repo = _FakeStudentsRepo(students: [student]);

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.instructor))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(repo),
          quranWarshServiceProvider.overrideWithValue(quranService),
          memorizationRepositoryProvider
              .overrideWithValue(_FakeMemorizationRepo()),
          ratingsRepositoryProvider.overrideWithValue(_FakeRatingsRepo()),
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
        find.text('ملاحظات الطالب'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('لا توجد ملاحظات مسجلة.'), findsOneWidget);

      await tester.tap(find.text('إضافة ملاحظة'));
      await tester.pumpAndSettle();

      // Blank note rejected
      await tester.enterText(find.byType(TextField), '   ');
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(find.text('يرجى إدخال نص الملاحظة.'), findsOneWidget);

      // Valid note added
      await tester.enterText(find.byType(TextField), 'ملاحظة جديدة');
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();

      expect(repo.addedContent, 'ملاحظة جديدة');
      expect(repo.fetchNotesCalls, greaterThanOrEqualTo(2));
      expect(find.text('ملاحظة جديدة'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('instructor can edit own note only and cannot delete',
        (tester) async {
      await tester.runAsync(() => quranService.load());
      final ownNote = StudentNote(
        id: 'n-own',
        studentId: 's1',
        authorId: 'u-1',
        content: 'ملاحظتي',
        createdAt: DateTime.utc(2026, 12, 18),
        updatedAt: DateTime.utc(2026, 12, 18),
      );
      final otherNote = StudentNote(
        id: 'n-other',
        studentId: 's1',
        authorId: 'u-other',
        content: 'ملاحظة زميل',
        createdAt: DateTime.utc(2026, 12, 18),
        updatedAt: DateTime.utc(2026, 12, 18),
      );
      final repo = _FakeStudentsRepo(
        students: [student],
        initialNotes: [ownNote, otherNote],
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(
              _FakeAuthRepo(_user(UserRole.instructor, id: 'u-1'))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(repo),
          quranWarshServiceProvider.overrideWithValue(quranService),
          memorizationRepositoryProvider
              .overrideWithValue(_FakeMemorizationRepo()),
          ratingsRepositoryProvider.overrideWithValue(_FakeRatingsRepo()),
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
        find.text('ملاحظة زميل'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('تعديل الملاحظة'), findsOneWidget);
      expect(find.byTooltip('حذف الملاحظة'), findsNothing);

      await tester.tap(find.byTooltip('تعديل الملاحظة'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'ملاحظتي المعدلة');
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();

      expect(repo.updatedNoteId, 'n-own');
      expect(repo.updatedContent, 'ملاحظتي المعدلة');
      expect(find.text('ملاحظتي المعدلة'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('admin can edit any note and delete with confirmation',
        (tester) async {
      await tester.runAsync(() => quranService.load());
      final otherNote = StudentNote(
        id: 'n-other',
        studentId: 's1',
        authorId: 'u-other',
        content: 'ملاحظة زميل',
        createdAt: DateTime.utc(2026, 12, 18),
        updatedAt: DateTime.utc(2026, 12, 18),
      );
      final repo = _FakeStudentsRepo(
        students: [student],
        initialNotes: [otherNote],
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(
              _FakeAuthRepo(_user(UserRole.admin, id: 'u-admin'))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(repo),
          quranWarshServiceProvider.overrideWithValue(quranService),
          memorizationRepositoryProvider
              .overrideWithValue(_FakeMemorizationRepo()),
          ratingsRepositoryProvider.overrideWithValue(_FakeRatingsRepo()),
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
        find.text('ملاحظة زميل'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('تعديل الملاحظة'), findsOneWidget);
      expect(find.byTooltip('حذف الملاحظة'), findsOneWidget);

      await tester.tap(find.byTooltip('تعديل الملاحظة'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'تعديل الأدمن');
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();

      expect(repo.updatedNoteId, 'n-other');
      expect(repo.updatedContent, 'تعديل الأدمن');
      expect(find.text('تعديل الأدمن'), findsOneWidget);

      await tester.tap(find.byTooltip('حذف الملاحظة'));
      await tester.pumpAndSettle();
      expect(find.text('تأكيد الحذف'), findsOneWidget);
      await tester.tap(find.text('تأكيد الحذف'));
      await tester.pumpAndSettle();

      expect(repo.deletedNoteId, 'n-other');
      expect(find.text('تعديل الأدمن'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });
}
