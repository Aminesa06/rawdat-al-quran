import 'dart:async';
import 'package:flutter/material.dart';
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

class _FakeTransferStudentsRepo implements StudentsRepository {
  _FakeTransferStudentsRepo({
    required this.students,
    this.onTransfer,
    this.onSetActive,
    this.onDeletePermanently,
  });

  final List<Student> students;
  final Future<Student> Function(
      String studentId, String toGroupId, String? notes)? onTransfer;
  final Future<Student> Function(String studentId, bool isActive)? onSetActive;
  final Future<void> Function(String studentId)? onDeletePermanently;

  @override
  Future<List<Student>> fetchStudents(
          {required UserProfile user,
          String query = '',
          String? groupId,
          bool? isActive}) async =>
      students;

  @override
  Future<List<StudentTransfer>> fetchStudentTransfers(String studentId) async =>
      const [];

  @override
  Future<List<StudentHistoryEntry>> fetchStudentHistory(
          String studentId) async =>
      const [];

  @override
  Future<Student> transferStudent({
    required UserProfile actor,
    required String studentId,
    required String toGroupId,
    String? notes,
  }) async {
    if (onTransfer != null) {
      return onTransfer!(studentId, toGroupId, notes);
    }
    return students.first;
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
      required bool isActive}) async {
    if (onSetActive != null) {
      return onSetActive!(studentId, isActive);
    }
    return students.first;
  }

  @override
  Future<void> deleteStudentPermanently(
      {required UserProfile actor, required String studentId}) async {
    if (onDeletePermanently != null) {
      return onDeletePermanently!(studentId);
    }
  }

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

List<Override> _stableStudentProfileOverrides(String studentId) => [
      studentMemorizationProvider(studentId).overrideWith(
        (ref) async => const [],
      ),
      studentRatingsProvider(studentId).overrideWith(
        (ref) async => const [],
      ),
      studentNotesProvider(studentId).overrideWith(
        (ref) async => const [],
      ),
      quranWarshServiceProvider.overrideWithValue(
        QuranWarshService(
          assetLoader: () async => '{"surahs":[],"pages":[]}',
        ),
      ),
    ];

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final groups = [
    SchoolGroup(
      id: 'g1',
      name: 'فوج الإمام نافع',
      gender: GroupGender.male,
      updatedAt: DateTime.utc(2026, 12, 18),
    ),
    SchoolGroup(
      id: 'g2',
      name: 'فوج الإمام ورش',
      gender: GroupGender.male,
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

  group('Step 3.3.6.1-A Transfer Student UI', () {
    testWidgets('hides transfer button for instructor', (tester) async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.instructor))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(
              _FakeTransferStudentsRepo(students: [student])),
          ..._stableStudentProfileOverrides(student.id),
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

      expect(find.text('نقل الطالب'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'transfers student, excludes current group, prevents duplicate taps',
        (tester) async {
      final completer = Completer<Student>();
      var calls = 0;
      String? targetGroupId;
      String? transferNotes;

      final repo = _FakeTransferStudentsRepo(
        students: [student],
        onTransfer: (id, toGroup, notes) {
          calls++;
          targetGroupId = toGroup;
          transferNotes = notes;
          return completer.future;
        },
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(repo),
          ..._stableStudentProfileOverrides(student.id),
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

      await tester.tap(find.text('نقل الطالب'));
      await tester.pumpAndSettle();

      expect(find.text('نقل الطالب إلى فوج آخر'), findsOneWidget);
      expect(find.text('فوج الإمام ورش'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'نقل بناءً على طلب الولي');
      await tester.tap(find.text('تأكيد النقل'));
      await tester.pump();
      await tester.tap(find.byType(ElevatedButton));
      await tester.pump();
      expect(calls, 1);

      completer.complete(student);
      await tester.pumpAndSettle();
      expect(targetGroupId, 'g2');
      expect(transferNotes, 'نقل بناءً على طلب الولي');
      expect(find.text('تم نقل الطالب بنجاح.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('shows offline error inside transfer dialog', (tester) async {
      final repo = _FakeTransferStudentsRepo(
        students: [student],
        onTransfer: (_, __, ___) async => throw const OfflineOperationException(
            'يتطلب نقل الطالب اتصالاً بالإنترنت.'),
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.mainSupervisor))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(repo),
          ..._stableStudentProfileOverrides(student.id),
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

      await tester.tap(find.text('نقل الطالب'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تأكيد النقل'));
      await tester.pumpAndSettle();

      expect(find.text('يتطلب نقل الطالب اتصالاً بالإنترنت.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('hides deactivate/reactivate button for instructor',
        (tester) async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.instructor))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(
            _FakeTransferStudentsRepo(students: [student]),
          ),
          ..._stableStudentProfileOverrides(student.id),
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

      expect(find.text('تعطيل الطالب'), findsNothing);
      expect(find.text('إعادة تفعيل الطالب'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'deactivates active student with confirmation and prevents duplicate taps',
        (tester) async {
      final completer = Completer<Student>();
      var calls = 0;
      bool? requestedActive;

      final repo = _FakeTransferStudentsRepo(
        students: [student],
        onSetActive: (_, isActive) {
          calls++;
          requestedActive = isActive;
          return completer.future;
        },
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(repo),
          ..._stableStudentProfileOverrides(student.id),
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

      await tester.tap(find.text('تعطيل الطالب'));
      await tester.pumpAndSettle();

      expect(find.text('تأكيد التعطيل'), findsOneWidget);
      await tester.tap(find.text('تأكيد التعطيل'));
      await tester.pump();
      await tester.tap(find.byType(ElevatedButton));
      await tester.pump();
      expect(calls, 1);

      completer.complete(
        Student(
          id: student.id,
          studentCode: student.studentCode,
          firstName: student.firstName,
          lastName: student.lastName,
          birthDate: student.birthDate,
          guardianName: student.guardianName,
          guardianPhone: student.guardianPhone,
          groupId: student.groupId,
          isActive: false,
          updatedAt: student.updatedAt,
        ),
      );
      await tester.pumpAndSettle();
      expect(requestedActive, isFalse);
      expect(find.text('تم تعطيل الطالب بنجاح.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('reactivates inactive student with confirmation',
        (tester) async {
      final inactiveStudent = Student(
        id: student.id,
        studentCode: student.studentCode,
        firstName: student.firstName,
        lastName: student.lastName,
        birthDate: student.birthDate,
        guardianName: student.guardianName,
        guardianPhone: student.guardianPhone,
        groupId: student.groupId,
        isActive: false,
        updatedAt: student.updatedAt,
      );
      bool? requestedActive;

      final repo = _FakeTransferStudentsRepo(
        students: [inactiveStudent],
        onSetActive: (_, isActive) async {
          requestedActive = isActive;
          return student;
        },
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(
              _FakeAuthRepo(_user(UserRole.secondarySupervisor))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(repo),
          ..._stableStudentProfileOverrides(student.id),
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

      await tester.tap(find.text('إعادة تفعيل الطالب'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تأكيد التفعيل'));
      await tester.pumpAndSettle();

      expect(requestedActive, isTrue);
      expect(find.text('تمت إعادة تفعيل الطالب بنجاح.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('shows offline error inside toggle active dialog',
        (tester) async {
      final repo = _FakeTransferStudentsRepo(
        students: [student],
        onSetActive: (_, __) async => throw const OfflineOperationException(
            'يتطلب تغيير حالة الطالب اتصالاً بالإنترنت.'),
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.mainSupervisor))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(repo),
          ..._stableStudentProfileOverrides(student.id),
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

      await tester.tap(find.text('تعطيل الطالب'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تأكيد التعطيل'));
      await tester.pumpAndSettle();

      expect(find.text('يتطلب تغيير حالة الطالب اتصالاً بالإنترنت.'),
          findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    for (final nonAdminRole in const [
      UserRole.mainSupervisor,
      UserRole.secondarySupervisor,
      UserRole.instructor,
    ]) {
      testWidgets('hides permanent delete button for ${nonAdminRole.dbValue}',
          (tester) async {
        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider
                .overrideWithValue(_FakeAuthRepo(_user(nonAdminRole))),
            groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
            studentsRepositoryProvider.overrideWithValue(
              _FakeTransferStudentsRepo(students: [student]),
            ),
            ..._stableStudentProfileOverrides(student.id),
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

        expect(find.text('حذف الطالب نهائياً'), findsNothing);

        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      });
    }

    testWidgets(
        'admin sees permanent delete warning, confirms delete, and prevents duplicate taps',
        (tester) async {
      final completer = Completer<void>();
      var calls = 0;
      String? deletedId;

      final repo = _FakeTransferStudentsRepo(
        students: [student],
        onDeletePermanently: (studentId) {
          calls++;
          deletedId = studentId;
          return completer.future;
        },
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(repo),
          ..._stableStudentProfileOverrides(student.id),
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

      await tester.tap(find.text('حذف الطالب نهائياً'));
      await tester.pumpAndSettle();

      expect(find.textContaining('نهائي ولا يمكن التراجع عنه'), findsOneWidget);
      expect(
          find.textContaining(
              'الحضور، الحفظ، التقييمات، التحويلات، التاريخ، الملاحظات وحضور النشاطات'),
          findsOneWidget);
      expect(find.textContaining('تعطيل الطالب بديلاً أكثر أماناً'),
          findsOneWidget);

      await tester.tap(find.text('تأكيد الحذف النهائي'));
      await tester.pump();
      await tester.tap(find.byType(ElevatedButton));
      await tester.pump();
      expect(calls, 1);

      completer.complete();
      await tester.pumpAndSettle();
      expect(deletedId, 's1');
      expect(find.text('تم حذف الطالب نهائياً.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('shows offline error inside permanent delete dialog',
        (tester) async {
      final repo = _FakeTransferStudentsRepo(
        students: [student],
        onDeletePermanently: (_) async => throw const OfflineOperationException(
            'يتطلب حذف الطالب نهائياً اتصالاً بالإنترنت.'),
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(repo),
          ..._stableStudentProfileOverrides(student.id),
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

      await tester.tap(find.text('حذف الطالب نهائياً'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تأكيد الحذف النهائي'));
      await tester.pumpAndSettle();

      expect(find.text('يتطلب حذف الطالب نهائياً اتصالاً بالإنترنت.'),
          findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });
}
