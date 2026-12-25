import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/groups/data/supabase_groups_repository.dart';
import 'package:rawdat_al_quran/features/groups/domain/group_instructor.dart';
import 'package:rawdat_al_quran/features/groups/domain/groups_repository.dart';
import 'package:rawdat_al_quran/features/groups/domain/school_group.dart';
import 'package:rawdat_al_quran/features/groups/presentation/group_form_screen.dart';
import 'package:rawdat_al_quran/features/groups/presentation/groups_providers.dart';

class _FakeFormGroupsRepo implements GroupsRepository {
  _FakeFormGroupsRepo({
    this.onCreate,
  });

  final Future<SchoolGroup> Function(
      String name, GroupGender gender, String? supId)? onCreate;

  @override
  Future<List<SchoolGroup>> fetchGroupsForUser(UserProfile user) async =>
      const [];

  @override
  Future<List<SchoolGroup>> fetchAssignedGroups(UserProfile user) async =>
      const [];

  @override
  Future<List<SecondarySupervisorOption>>
      fetchActiveSecondarySupervisors() async => const [];

  @override
  Future<SchoolGroup> createGroup({
    required String name,
    required GroupGender gender,
    String? secondarySupervisorId,
  }) async {
    if (onCreate != null) {
      return onCreate!(name, gender, secondarySupervisorId);
    }
    return SchoolGroup(
      id: 'b0000001-0000-0000-0000-000000000001',
      name: name,
      gender: gender,
      secondarySupervisorId: secondarySupervisorId,
      updatedAt: DateTime.utc(2026, 12, 18),
    );
  }

  @override
  Future<SchoolGroup> updateGroup({
    required String groupId,
    required String name,
    required GroupGender gender,
    String? secondarySupervisorId,
  }) async =>
      SchoolGroup(
        id: groupId,
        name: name,
        gender: gender,
        secondarySupervisorId: secondarySupervisorId,
        updatedAt: DateTime.utc(2026, 12, 18),
      );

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
}

void main() {
  group('Step 3.2.3 GroupFormScreen', () {
    testWidgets('validates empty name and handles duplicate 23505 error',
        (tester) async {
      final repo = _FakeFormGroupsRepo(
        onCreate: (_, __, ___) async =>
            throw const PostgrestException(message: 'duplicate', code: '23505'),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [groupsRepositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(
            home: Directionality(
                textDirection: TextDirection.rtl, child: GroupFormScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('إنشاء الفوج'));
      await tester.pump();
      expect(find.text('يرجى إدخال اسم الفوج'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).first, 'فوج مكرر');
      await tester.tap(find.text('إنشاء الفوج'));
      await tester.pumpAndSettle();
      expect(find.text('اسم الفوج مستخدم مسبقاً'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'prevents duplicate taps while saving and handles offline error',
        (tester) async {
      final completer = Completer<SchoolGroup>();
      var calls = 0;
      final repo = _FakeFormGroupsRepo(
        onCreate: (name, gender, sup) {
          calls++;
          return completer.future;
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [groupsRepositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(
            home: Directionality(
                textDirection: TextDirection.rtl, child: GroupFormScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'فوج جديد');
      await tester.tap(find.text('إنشاء الفوج'));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.tap(find.byType(ElevatedButton));
      await tester.pump();
      expect(calls, 1);

      completer.completeError(const OfflineOperationException(
          'يتطلب إنشاء الفوج اتصالاً بالإنترنت.'));
      await tester.pumpAndSettle();
      expect(find.text('يتطلب إنشاء الفوج اتصالاً بالإنترنت.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });
}
