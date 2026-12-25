import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_common_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;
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
import 'package:rawdat_al_quran/features/groups/presentation/assign_instructor_screen.dart';
import 'package:rawdat_al_quran/features/groups/presentation/group_details_screen.dart';
import 'support/test_app_update_override.dart';
import 'package:rawdat_al_quran/features/groups/presentation/groups_providers.dart';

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

class _FakeAssignGroupsRepo implements GroupsRepository {
  _FakeAssignGroupsRepo({
    this.instructors = const [],
    this.groups = const [],
    this.assignedDetails = const [],
    this.onAssign,
    this.onRemove,
  });

  final List<AssignableInstructor> instructors;
  final List<SchoolGroup> groups;
  final List<GroupInstructorDetail> assignedDetails;
  final Future<void> Function(String instructorId, InstructorRoleType roleType)?
      onAssign;
  final Future<void> Function(String instructorId)? onRemove;

  @override
  Future<List<AssignableInstructor>> searchAssignableInstructors({
    required String groupId,
    String query = '',
  }) async {
    if (query.isEmpty) return instructors;
    return instructors.where((i) => i.fullName.contains(query)).toList();
  }

  @override
  Future<void> assignInstructor({
    required String groupId,
    required String instructorId,
    InstructorRoleType roleType = InstructorRoleType.primary,
  }) async {
    if (onAssign != null) {
      await onAssign!(instructorId, roleType);
    }
  }

  @override
  Future<void> removeInstructor(
      {required String groupId, required String instructorId}) async {
    if (onRemove != null) {
      await onRemove!(instructorId);
    }
  }

  @override
  Future<List<GroupInstructorDetail>> fetchGroupInstructors(
          String groupId) async =>
      assignedDetails.where((d) => d.groupId == groupId).toList();

  @override
  Future<List<SchoolGroup>> fetchGroupsForUser(UserProfile user) async =>
      groups;

  @override
  Future<List<SchoolGroup>> fetchAssignedGroups(UserProfile user) async =>
      groups;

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
  Future<List<SecondarySupervisorOption>>
      fetchActiveSecondarySupervisors() async => const [];
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Step 3.2.4 AssignInstructorScreen', () {
    testWidgets(
        'searches instructors and handles duplicate 23505 and offline errors',
        (tester) async {
      final repo = _FakeAssignGroupsRepo(
        instructors: const [
          AssignableInstructor(
              id: 'inst-1', fullName: 'أحمد المؤطر', username: 'ahmed'),
        ],
        onAssign: (_, __) async =>
            throw const PostgrestException(message: 'duplicate', code: '23505'),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [groupsRepositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: AssignInstructorScreen(groupId: 'grp-1'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('أحمد المؤطر'), findsOneWidget);
      await tester.tap(find.text('إسناد'));
      await tester.pumpAndSettle();
      expect(
          find.text('هذا المؤطّر مسند بالفعل إلى هذا الفوج.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('shows offline error when assigning offline', (tester) async {
      final repo = _FakeAssignGroupsRepo(
        instructors: const [
          AssignableInstructor(
              id: 'inst-1', fullName: 'أحمد المؤطر', username: 'ahmed'),
        ],
        onAssign: (_, __) async => throw const OfflineOperationException(
            'يتطلب إسناد المؤطر اتصالاً بالإنترنت.'),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [groupsRepositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: AssignInstructorScreen(groupId: 'grp-1'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('إسناد'));
      await tester.pumpAndSettle();
      expect(
          find.text('يتطلب إسناد المؤطر اتصالاً بالإنترنت.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('authorized user can cancel and confirm instructor removal',
        (tester) async {
      var removeCalls = 0;
      final group = SchoolGroup(
        id: 'grp-1',
        name: 'فوج الإمام نافع',
        gender: GroupGender.male,
        updatedAt: DateTime.utc(2026, 12, 18),
      );
      final details = [
        const GroupInstructorDetail(
          groupId: 'grp-1',
          instructorId: 'inst-1',
          fullName: 'عبد الرحمن بوعلام',
          roleType: InstructorRoleType.primary,
        ),
      ];
      final repo = _FakeAssignGroupsRepo(
        groups: [group],
        assignedDetails: details,
        onRemove: (_) async => removeCalls++,
      );
      final admin = UserProfile(
        id: 'a0000001-0000-0000-0000-000000000001',
        username: 'admin',
        fullName: 'الأدمن',
        role: UserRole.admin,
        isActive: true,
        sessionVersion: 1,
        updatedAt: DateTime.utc(2026, 12, 18),
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(admin)),
          groupsRepositoryProvider.overrideWithValue(repo),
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
              child: GroupDetailsScreen(groupId: 'grp-1'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('المؤطّرون'));
      await tester.pumpAndSettle();

      // إلغاء الإزالة
      await tester.tap(find.byIcon(Icons.person_remove_outlined));
      await tester.pumpAndSettle();
      expect(find.text('إزالة المؤطّر'), findsOneWidget);
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(removeCalls, 0);

      // تأكيد الإزالة
      await tester.tap(find.byIcon(Icons.person_remove_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إزالة'));
      await tester.pumpAndSettle();
      expect(removeCalls, 1);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'instructor does not see assign or remove buttons in GroupDetailsScreen',
        (tester) async {
      final group = SchoolGroup(
        id: 'grp-1',
        name: 'فوج الإمام نافع',
        gender: GroupGender.male,
        updatedAt: DateTime.utc(2026, 12, 18),
      );
      final details = [
        const GroupInstructorDetail(
          groupId: 'grp-1',
          instructorId: 'inst-1',
          fullName: 'عبد الرحمن بوعلام',
          roleType: InstructorRoleType.primary,
        ),
      ];
      final repo =
          _FakeAssignGroupsRepo(groups: [group], assignedDetails: details);
      final instructor = UserProfile(
        id: 'inst-1',
        username: 'inst_1',
        fullName: 'عبد الرحمن بوعلام',
        role: UserRole.instructor,
        isActive: true,
        sessionVersion: 1,
        updatedAt: DateTime.utc(2026, 12, 18),
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(instructor)),
          groupsRepositoryProvider.overrideWithValue(repo),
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
              child: GroupDetailsScreen(groupId: 'grp-1'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('المؤطّرون'));
      await tester.pumpAndSettle();

      expect(find.text('إسناد مؤطّر'), findsNothing);
      expect(find.byIcon(Icons.person_remove_outlined), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('instructor is redirected away from assign-instructor route',
        (tester) async {
      final instructor = UserProfile(
        id: 'inst-1',
        username: 'inst_1',
        fullName: 'عبد الرحمن بوعلام',
        role: UserRole.instructor,
        isActive: true,
        sessionVersion: 1,
        updatedAt: DateTime.utc(2026, 12, 18),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appUpdateServiceOverride(),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo(instructor)),
            maintenanceServiceProvider
                .overrideWithValue(_FakeMaintenanceService()),
            groupsRepositoryProvider.overrideWithValue(_FakeAssignGroupsRepo()),
          ],
          child: const RawdatAlQuranApp(),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
          tester.element(find.byType(RawdatAlQuranApp)));
      container
          .read(appRouterProvider)
          .go('${AppRoutes.instructorHome}/groups/grp-1/assign-instructor');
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
      expect(find.byType(AssignInstructorScreen), findsNothing);
    });
  });
}
