import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_common_ffi.dart';
import 'package:rawdat_al_quran/app/app.dart';
import 'package:rawdat_al_quran/app/router/app_router.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/services/maintenance_service.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';
import 'package:rawdat_al_quran/features/groups/data/supabase_groups_repository.dart';
import 'package:rawdat_al_quran/features/groups/domain/group_instructor.dart';
import 'package:rawdat_al_quran/features/groups/domain/groups_repository.dart';
import 'package:rawdat_al_quran/features/groups/domain/school_group.dart';
import 'package:rawdat_al_quran/features/groups/presentation/groups_providers.dart';
import 'package:rawdat_al_quran/features/students/domain/student.dart';
import 'package:rawdat_al_quran/features/students/domain/student_history_entry.dart';
import 'package:rawdat_al_quran/features/students/domain/student_note.dart';
import 'support/test_app_update_override.dart';
import 'package:rawdat_al_quran/features/students/domain/student_transfer.dart';
import 'package:rawdat_al_quran/features/students/domain/students_repository.dart';
import 'package:rawdat_al_quran/features/students/presentation/student_form_screen.dart';
import 'package:rawdat_al_quran/features/students/presentation/students_providers.dart';

class _FakeAuthRepo extends AuthRepository {
  _FakeAuthRepo(this._profile)
      : super(supabase: null, localDatabase: LocalDatabase.instance);

  final UserProfile _profile;

  @override
  Future<AuthState> restoreSession() async => AuthState.authenticated(_profile);
}

class _FakeMaintenanceService extends MaintenanceService {
  _FakeMaintenanceService()
      : super(supabase: null, localDatabase: LocalDatabase.instance);

  @override
  Future<MaintenanceConfig> fetchMaintenanceStatus() async =>
      const MaintenanceConfig(enabled: false);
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

class _FakeFormStudentsRepo implements StudentsRepository {
  _FakeFormStudentsRepo({
    this.students = const [],
    this.onCreate,
    this.onUpdate,
  });

  final List<Student> students;
  final Future<Student> Function(
      String firstName, String lastName, String groupId)? onCreate;
  final Future<Student> Function(String firstName)? onUpdate;

  @override
  Future<List<Student>> fetchStudents(
          {required UserProfile user,
          String query = '',
          String? groupId,
          bool? isActive}) async =>
      students;

  @override
  Future<Student> createStudent({
    required UserProfile actor,
    required String firstName,
    required String lastName,
    required DateTime birthDate,
    required String guardianName,
    required String guardianPhone,
    required String groupId,
  }) async {
    if (onCreate != null) return onCreate!(firstName, lastName, groupId);
    return students.first;
  }

  @override
  Future<Student> updateStudent({
    required UserProfile actor,
    required String studentId,
    required String firstName,
    required String lastName,
    required DateTime birthDate,
    required String guardianName,
    required String guardianPhone,
  }) async {
    if (onUpdate != null) return onUpdate!(firstName);
    return students.first;
  }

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
      updatedAt: DateTime.utc(2026, 12, 18),
    ),
  ];

  final existingStudent = Student(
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

  group('Step 3.3.4 StudentFormScreen', () {
    testWidgets('validates required fields and Algerian 10-digit phone',
        (tester) async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(_FakeFormStudentsRepo()),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Directionality(
                textDirection: TextDirection.rtl, child: StudentFormScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('إضافة الطالب'));
      await tester.pumpAndSettle();
      final formKey =
          tester.widget<Form>(find.byType(Form)).key as GlobalKey<FormState>;
      expect(
        tester
            .widget<ElevatedButton>(
              find.widgetWithText(ElevatedButton, 'إضافة الطالب'),
            )
            .onPressed,
        isNull,
      );
      expect(formKey.currentState!.validate(), isFalse);
      await tester.pump();
      expect(find.text('يرجى إدخال الاسم'), findsOneWidget);
      expect(find.text('يرجى إدخال اللقب'), findsOneWidget);
      expect(find.text('يرجى إدخال اسم ولي الأمر'), findsOneWidget);
      expect(find.text('يرجى إدخال رقم الهاتف'), findsOneWidget);

      await tester.ensureVisible(find.byType(TextFormField).at(3));
      await tester.enterText(find.byType(TextFormField).at(3), '012345');
      await tester.ensureVisible(find.text('إضافة الطالب'));
      await tester.pumpAndSettle();
      expect(formKey.currentState!.validate(), isFalse);
      await tester.pump();
      expect(
        find.text(
            'رقم الهاتف يجب أن يتكون من 10 أرقام ويبدأ بـ 05 أو 06 أو 07'),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'edit mode loads student data, displays read-only group, and handles offline error',
        (tester) async {
      final repo = _FakeFormStudentsRepo(
        students: [existingStudent],
        onUpdate: (_) async => throw const OfflineOperationException(
            'يتطلب تعديل بيانات الطالب اتصالاً بالإنترنت.'),
      );
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(repo),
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
              child: StudentFormScreen(studentId: 's1'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('يوسف'), findsOneWidget);
      expect(find.text('بن عيسى'), findsOneWidget);
      expect(find.text('فوج الإمام نافع'), findsOneWidget);
      expect(find.byType(DropdownButtonFormField<String>), findsNothing);

      await tester.ensureVisible(find.text('حفظ التعديلات'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ التعديلات'));
      await tester.pumpAndSettle();
      expect(find.text('يتطلب تعديل بيانات الطالب اتصالاً بالإنترنت.'),
          findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('instructor sees unauthorized message on StudentFormScreen',
        (tester) async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.instructor))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(_FakeFormStudentsRepo()),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Directionality(
                textDirection: TextDirection.rtl, child: StudentFormScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('لا تملك صلاحية إدارة الطلبة.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'creates student with valid fields and sends groupId without student_code',
        (tester) async {
      String? createdFirst;
      String? createdLast;
      String? createdGroup;
      final repo = _FakeFormStudentsRepo(
        students: [existingStudent],
        onCreate: (f, l, g) async {
          createdFirst = f;
          createdLast = l;
          createdGroup = g;
          return existingStudent;
        },
      );
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Directionality(
                textDirection: TextDirection.rtl, child: StudentFormScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), 'أحمد');
      await tester.enterText(find.byType(TextFormField).at(1), 'سعيد');
      await tester.tap(find.byType(OutlinedButton).first);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('OK'));
      await tester.pump(const Duration(milliseconds: 500));

      await tester.enterText(find.byType(TextFormField).at(2), 'سعيد');
      await tester.enterText(find.byType(TextFormField).at(3), '0550112233');

      await tester.ensureVisible(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('فوج الإمام نافع').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('إضافة الطالب'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إضافة الطالب'));
      await tester.pumpAndSettle();

      expect(createdFirst, 'أحمد');
      expect(createdLast, 'سعيد');
      expect(createdGroup, 'g1');

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('updates student with new values and keeps group read-only',
        (tester) async {
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String? updatedFirst;
      final repo = _FakeFormStudentsRepo(
        students: [existingStudent],
        onUpdate: (f) async {
          updatedFirst = f;
          return existingStudent;
        },
      );
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(repo),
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
              child: StudentFormScreen(studentId: 's1'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), 'يوسف المعدّل');
      final saveButton = find.widgetWithText(ElevatedButton, 'حفظ التعديلات');
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();

      final buttonRect = tester.getRect(saveButton);
      expect(buttonRect.top, greaterThanOrEqualTo(0));
      expect(buttonRect.bottom, lessThanOrEqualTo(900));

      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(updatedFirst, 'يوسف المعدّل');
      expect(find.byType(DropdownButtonFormField<String>), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('prevents duplicate taps while saving using Completer',
        (tester) async {
      final completer = Completer<Student>();
      var calls = 0;
      final repo = _FakeFormStudentsRepo(
        students: [existingStudent],
        onUpdate: (_) {
          calls++;
          return completer.future;
        },
      );
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(repo),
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
              child: StudentFormScreen(studentId: 's1'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('حفظ التعديلات'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ التعديلات'));
      await tester.pump();
      await tester.tap(find.byType(ElevatedButton));
      await tester.pump();
      expect(calls, 1);

      completer.complete(existingStudent);
      await tester.pump(const Duration(milliseconds: 100));

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'allows admin, main_supervisor, and secondary_supervisor to use StudentFormScreen',
        (tester) async {
      for (final role in [
        UserRole.admin,
        UserRole.mainSupervisor,
        UserRole.secondarySupervisor,
      ]) {
        final container = ProviderContainer(
          overrides: [
            appUpdateServiceOverride(),
            authRepositoryProvider
                .overrideWithValue(_FakeAuthRepo(_user(role))),
            groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
            studentsRepositoryProvider
                .overrideWithValue(_FakeFormStudentsRepo()),
          ],
        );
        addTearDown(container.dispose);
        await container.read(authControllerProvider.notifier).restoreSession();

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: Directionality(
                  textDirection: TextDirection.rtl, child: StudentFormScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('إضافة الطالب'), findsOneWidget);
        expect(find.text('لا تملك صلاحية إدارة الطلبة.'), findsNothing);

        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    });

    testWidgets(
        'blocks instructor from /students/create and /students/:id/edit via GoRouter',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appUpdateServiceOverride(),
            authRepositoryProvider
                .overrideWithValue(_FakeAuthRepo(_user(UserRole.instructor))),
            maintenanceServiceProvider
                .overrideWithValue(_FakeMaintenanceService()),
            groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
            studentsRepositoryProvider
                .overrideWithValue(_FakeFormStudentsRepo()),
          ],
          child: const RawdatAlQuranApp(),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
          tester.element(find.byType(RawdatAlQuranApp)));

      container
          .read(appRouterProvider)
          .go('${AppRoutes.adminHome}/students/create');
      await tester.pumpAndSettle();
      expect(
        container
            .read(appRouterProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        AppRoutes.instructorHome,
      );

      container
          .read(appRouterProvider)
          .go('${AppRoutes.adminHome}/students/s1/edit');
      await tester.pumpAndSettle();
      expect(
        container
            .read(appRouterProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        AppRoutes.instructorHome,
      );
    });
  });
}
