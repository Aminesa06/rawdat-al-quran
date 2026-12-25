import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';
import 'package:rawdat_al_quran/features/groups/data/supabase_groups_repository.dart';
import 'package:rawdat_al_quran/features/groups/domain/group_instructor.dart';
import 'package:rawdat_al_quran/features/groups/domain/groups_repository.dart';
import 'package:rawdat_al_quran/features/groups/domain/school_group.dart';
import 'package:rawdat_al_quran/features/groups/presentation/groups_providers.dart';
import 'package:rawdat_al_quran/features/memorization/application/memorization_providers.dart';
import 'package:rawdat_al_quran/features/memorization/data/quran_warsh_service.dart';
import 'package:rawdat_al_quran/features/ratings/application/ratings_providers.dart';
import 'package:rawdat_al_quran/features/students/domain/student.dart';
import 'package:rawdat_al_quran/features/students/domain/student_history_entry.dart';
import 'package:rawdat_al_quran/features/students/domain/student_note.dart';
import 'package:rawdat_al_quran/features/students/domain/student_transfer.dart';
import 'package:rawdat_al_quran/features/students/domain/students_repository.dart';
import 'package:rawdat_al_quran/features/students/presentation/student_profile_screen.dart';
import 'package:rawdat_al_quran/features/students/presentation/students_providers.dart';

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

class _FakeProfileStudentsRepo implements StudentsRepository {
  _FakeProfileStudentsRepo({
    this.students = const [],
    this.transfers = const [],
    this.history = const [],
    this.offlineTransfers = false,
  });

  final List<Student> students;
  final List<StudentTransfer> transfers;
  final List<StudentHistoryEntry> history;
  final bool offlineTransfers;

  @override
  Future<List<Student>> fetchStudents(
          {required UserProfile user,
          String query = '',
          String? groupId,
          bool? isActive}) async =>
      students;

  @override
  Future<List<StudentTransfer>> fetchStudentTransfers(String studentId) async {
    if (offlineTransfers) {
      throw const OfflineOperationException(
          'يتطلب عرض سجل النقل اتصالاً بالإنترنت.');
    }
    return transfers;
  }

  @override
  Future<List<StudentHistoryEntry>> fetchStudentHistory(
          String studentId) async =>
      history;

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
      id: 'a0000001-0000-0000-0000-000000000001',
      username: 'u_${role.dbValue}',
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
      name: 'فوج الإمام نافع',
      gender: GroupGender.male,
      secondarySupervisorId: 'a0000003-0000-0000-0000-000000000003',
      updatedAt: DateTime.utc(2026, 12, 18),
    ),
  ];

  final student = Student(
    id: 's1',
    studentCode: 'STU-000001',
    firstName: 'يوسف',
    lastName: 'بن عيسى',
    birthDate: DateTime(2015, 5, 10),
    guardianName: 'عيسى',
    guardianPhone: '0550112233',
    groupId: 'g1',
    isActive: true,
    updatedAt: DateTime.utc(2026, 12, 18),
  );

  group('Step 3.3.5.1 StudentProfileScreen', () {
    testWidgets(
        'displays student info, copies phone, and shows history for admin',
        (tester) async {
      String? copiedText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(
            _FakeProfileStudentsRepo(
              students: [student],
              transfers: [
                StudentTransfer(
                  id: 't1',
                  studentId: 's1',
                  fromGroupId: 'g0',
                  toGroupId: 'g1',
                  transferredBy: 'a1',
                  transferredAt: DateTime.utc(2026, 12, 10),
                  notes: 'نقل تنظيمي',
                ),
              ],
              history: [
                StudentHistoryEntry(
                  id: 'h1',
                  studentId: 's1',
                  snapshot: const {'first_name': 'يوسف'},
                  changeType: 'update',
                  changedBy: 'a1',
                  changedAt: DateTime.utc(2026, 12, 12),
                ),
              ],
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: StudentProfileScreen(studentId: 's1'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('يوسف بن عيسى'), findsWidgets);
      expect(find.text('STU-000001'), findsOneWidget);
      expect(find.text('فوج الإمام نافع'), findsOneWidget);
      expect(find.text('المشرف الثانوي للفوج'), findsOneWidget);
      expect(find.text('0550112233'), findsOneWidget);
      expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
      expect(find.text('سجل النقل بين الأفواج'), findsOneWidget);
      expect(find.text('نقل تنظيمي'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('سجل التعديلات'), 200);
      expect(find.text('سجل التعديلات'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.copy));
      await tester.pump();
      expect(copiedText, '0550112233');

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('hides edit button and history from instructor',
        (tester) async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.instructor))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(
            _FakeProfileStudentsRepo(students: [student]),
          ),
          studentMemorizationProvider(student.id).overrideWith(
            (ref) async => const [],
          ),
          studentRatingsProvider(student.id).overrideWith(
            (ref) async => const [],
          ),
          studentNotesProvider(student.id).overrideWith(
            (ref) async => const [],
          ),
          quranWarshServiceProvider.overrideWithValue(
            QuranWarshService(
              assetLoader: () async => '{"surahs":[],"pages":[]}',
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: StudentProfileScreen(studentId: 's1'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.edit_outlined), findsNothing);
      expect(find.text('سجل التعديلات'), findsNothing);
      expect(find.text('لا توجد عمليات نقل مسجلة.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('distinguishes offline transfers state from empty state',
        (tester) async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(
            _FakeProfileStudentsRepo(
                students: [student], offlineTransfers: true),
          ),
          studentMemorizationProvider(student.id).overrideWith(
            (ref) async => const [],
          ),
          studentRatingsProvider(student.id).overrideWith(
            (ref) async => const [],
          ),
          studentNotesProvider(student.id).overrideWith(
            (ref) async => const [],
          ),
          quranWarshServiceProvider.overrideWithValue(
            QuranWarshService(
              assetLoader: () async => '{"surahs":[],"pages":[]}',
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: StudentProfileScreen(studentId: 's1'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
          find.text('سجل النقل غير متاح دون اتصال بالإنترنت.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });
}
