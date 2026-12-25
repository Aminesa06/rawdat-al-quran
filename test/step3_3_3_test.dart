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
import 'package:rawdat_al_quran/features/groups/domain/group_instructor.dart';
import 'package:rawdat_al_quran/features/groups/domain/groups_repository.dart';
import 'package:rawdat_al_quran/features/groups/domain/school_group.dart';
import 'package:rawdat_al_quran/features/groups/presentation/groups_providers.dart';
import 'package:rawdat_al_quran/features/students/domain/student.dart';
import 'package:rawdat_al_quran/features/students/domain/student_history_entry.dart';
import 'package:rawdat_al_quran/features/students/domain/student_note.dart';
import 'package:rawdat_al_quran/features/students/domain/student_transfer.dart';
import 'support/test_app_update_override.dart';
import 'package:rawdat_al_quran/features/students/domain/students_repository.dart';
import 'package:rawdat_al_quran/features/students/presentation/students_list_screen.dart';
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

class _FakeStudentsRepo implements StudentsRepository {
  _FakeStudentsRepo(
    this._students, {
    this.shouldFail = false,
    this.pendingCompleter,
    this.secondarySupervisorGroupIds = const {'g1'},
  });

  final List<Student> _students;
  final bool shouldFail;
  final Completer<List<Student>>? pendingCompleter;
  final Set<String> secondarySupervisorGroupIds;

  @override
  Future<List<Student>> fetchStudents({
    required UserProfile user,
    String query = '',
    String? groupId,
    bool? isActive,
  }) async {
    if (pendingCompleter != null) {
      return pendingCompleter!.future;
    }
    if (shouldFail) throw Exception('network error');
    return _students.where((s) {
      if (user.role == UserRole.secondarySupervisor &&
          !secondarySupervisorGroupIds.contains(s.groupId)) {
        return false;
      }
      if (groupId != null && groupId.isNotEmpty && s.groupId != groupId)
        return false;
      if (isActive != null && s.isActive != isActive) return false;
      final q = query.trim().toLowerCase();
      if (q.isNotEmpty &&
          !s.fullName.toLowerCase().contains(q) &&
          !s.studentCode.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();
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
    SchoolGroup(
      id: 'g2',
      name: 'فوج الإمام ورش',
      gender: GroupGender.male,
      updatedAt: DateTime.utc(2026, 12, 18),
    ),
  ];

  final students = [
    Student(
      id: 's1',
      studentCode: 'STU-000001',
      firstName: 'يوسف',
      lastName: 'بن عيسى',
      birthDate: DateTime(2015, 1, 1),
      guardianName: 'عيسى',
      guardianPhone: '0550112233',
      groupId: 'g1',
      isActive: true,
      updatedAt: DateTime.utc(2026, 12, 18),
      isFromCache: true,
    ),
    Student(
      id: 's2',
      studentCode: 'STU-000002',
      firstName: 'سليم',
      lastName: 'بن عمر',
      birthDate: DateTime(2015, 1, 1),
      guardianName: 'عمر',
      guardianPhone: '0550445566',
      groupId: 'g2',
      isActive: false,
      updatedAt: DateTime.utc(2026, 12, 18),
    ),
  ];

  group('Step 3.3.3 StudentsListScreen', () {
    testWidgets(
        'displays students, cached banner, and filters by name/code and status',
        (tester) async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo(students)),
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
                child: Scaffold(body: StudentsListScreen())),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('يوسف بن عيسى'), findsOneWidget);
      expect(find.text('سليم بن عمر'), findsOneWidget);
      expect(find.text('يتم عرض الطلبة من النسخة المحفوظة محلياً (دون اتصال).'),
          findsOneWidget);
      expect(find.text('إضافة طالب'), findsOneWidget);

      // بحث برقم الطالب
      await tester.enterText(find.byType(TextField), 'STU-000002');
      await tester.pumpAndSettle();
      expect(find.text('سليم بن عمر'), findsOneWidget);
      expect(find.text('يوسف بن عيسى'), findsNothing);

      // بحث غير مطابق -> لا نتائج مطابقة
      await tester.enterText(find.byType(TextField), 'غير موجود');
      await tester.pumpAndSettle();
      expect(find.text('لا نتائج مطابقة.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('shows error state with retry when repository fails',
        (tester) async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo(students, shouldFail: true)),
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
                child: Scaffold(body: StudentsListScreen())),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('تعذر تحميل قائمة الطلبة.'), findsOneWidget);
      expect(find.text('إعادة المحاولة'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('instructor is blocked from accessing /admin/students route',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appUpdateServiceOverride(),
            authRepositoryProvider
                .overrideWithValue(_FakeAuthRepo(_user(UserRole.instructor))),
            maintenanceServiceProvider
                .overrideWithValue(_FakeMaintenanceService()),
            groupsRepositoryProvider
                .overrideWithValue(_FakeGroupsRepo(const [])),
            studentsRepositoryProvider
                .overrideWithValue(_FakeStudentsRepo(const [])),
          ],
          child: const RawdatAlQuranApp(),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
          tester.element(find.byType(RawdatAlQuranApp)));
      container.read(appRouterProvider).go('${AppRoutes.adminHome}/students');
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
      expect(find.byType(StudentsListScreen), findsNothing);
    });

    testWidgets(
        'filters by group dropdown, status dropdown, and combined search',
        (tester) async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo(students)),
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
                child: Scaffold(body: StudentsListScreen())),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // فلتر الفوج: اختيار فوج الإمام نافع (g1)
      await tester.tap(find.text('جميع الأفواج'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('فوج الإمام نافع').last);
      await tester.pumpAndSettle();
      expect(find.text('يوسف بن عيسى'), findsOneWidget);
      expect(find.text('سليم بن عمر'), findsNothing);

      // إعادة الفوج إلى الكل ثم فلتر الحالة: غير نشط
      await tester.tap(find.text('فوج الإمام نافع').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('جميع الأفواج').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('الكل'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('غير نشط').last);
      await tester.pumpAndSettle();
      expect(find.text('سليم بن عمر'), findsOneWidget);
      expect(find.text('يوسف بن عيسى'), findsNothing);

      // الجمع بين البحث وفلتر الحالة (غير نشط + STU-000002)
      await tester.enterText(find.byType(TextField), 'STU-000002');
      await tester.pumpAndSettle();
      expect(find.text('سليم بن عمر'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('shows loading indicator while fetching students',
        (tester) async {
      final completer = Completer<List<Student>>();
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_FakeAuthRepo(_user(UserRole.admin))),
          groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
          studentsRepositoryProvider.overrideWithValue(
            _FakeStudentsRepo(students, pendingCompleter: completer),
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
                child: Scaffold(body: StudentsListScreen())),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completer.complete(students);
      await tester.pumpAndSettle();
      expect(find.text('يوسف بن عيسى'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'shows add student button for admin, main_supervisor, and secondary_supervisor',
        (tester) async {
      for (final role in [
        UserRole.admin,
        UserRole.mainSupervisor,
        UserRole.secondarySupervisor,
      ]) {
        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider
                .overrideWithValue(_FakeAuthRepo(_user(role))),
            groupsRepositoryProvider.overrideWithValue(_FakeGroupsRepo(groups)),
            studentsRepositoryProvider
                .overrideWithValue(_FakeStudentsRepo(students)),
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
                  child: Scaffold(body: StudentsListScreen())),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('إضافة طالب'), findsOneWidget);

        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    });

    testWidgets('secondary_supervisor sees only students from assigned groups',
        (tester) async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(
              _FakeAuthRepo(_user(UserRole.secondarySupervisor))),
          groupsRepositoryProvider
              .overrideWithValue(_FakeGroupsRepo([groups.first])),
          studentsRepositoryProvider.overrideWithValue(
            _FakeStudentsRepo(students,
                secondarySupervisorGroupIds: const {'g1'}),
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
                child: Scaffold(body: StudentsListScreen())),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('يوسف بن عيسى'), findsOneWidget);
      expect(find.text('سليم بن عمر'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });
}
