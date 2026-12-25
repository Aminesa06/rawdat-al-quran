import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/database/scoped_local_database.dart';
import '../../../core/security/direct_write_guard.dart';
import '../../auth/domain/user_profile.dart';
import '../domain/group_instructor.dart';
import '../domain/groups_repository.dart';
import '../domain/school_group.dart';

class OfflineOperationException implements Exception {
  const OfflineOperationException(this.message);
  final String message;

  @override
  String toString() => message;
}

class InvalidGroupDataException implements Exception {
  const InvalidGroupDataException(this.message);
  final String message;

  @override
  String toString() => message;
}

class UnauthorizedGroupActionException implements Exception {
  const UnauthorizedGroupActionException(this.message);
  final String message;

  @override
  String toString() => message;
}

class GroupRemoteException implements Exception {
  const GroupRemoteException(this.message);
  final String message;

  @override
  String toString() => message;
}

class SupabaseGroupsRepository implements GroupsRepository {
  SupabaseGroupsRepository({
    required SupabaseClient? supabase,
    required ScopedLocalDatabase localDatabase,
    DirectWriteGuard? directWriteGuard,
    Future<bool> Function(String groupId)? secondaryGroupScopeChecker,
  })  : _supabase = supabase,
        _localDatabase = localDatabase,
        _directWriteGuard = directWriteGuard,
        _secondaryGroupScopeChecker = secondaryGroupScopeChecker;

  final SupabaseClient? _supabase;
  final ScopedLocalDatabase _localDatabase;
  final DirectWriteGuard? _directWriteGuard;
  final Future<bool> Function(String groupId)? _secondaryGroupScopeChecker;

  Future<void> _validateSecondaryGroupScope(String groupId) async {
    final checker = _secondaryGroupScopeChecker;
    if (checker == null) return;
    if (!await checker(groupId)) {
      throw const UnauthorizedGroupActionException(
        'لا يملك المشرف الثانوي صلاحية إدارة هذا الفوج.',
      );
    }
  }

  void _validateRemoteMutation() {
    final guard = _directWriteGuard;
    if (guard == null) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.missingIdentity,
        'لا يمكن تنفيذ الكتابة البعيدة دون حارس كتابة موثوق.',
      );
    }
    guard.validateCurrentUserRemote(operation: DirectWriteOperation.groups);
  }

  void _validateRoleMutation(Set<UserRole> allowedRoles) {
    final guard = _directWriteGuard;
    if (guard == null) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.missingIdentity,
        'لا يمكن التحقق من هوية المستخدم الموثوقة.',
      );
    }
    guard.validateCurrentUserRemote(
      operation: DirectWriteOperation.groups,
      allowedRoles: allowedRoles,
    );
  }

  @override
  Future<List<SchoolGroup>> fetchGroupsForUser(UserProfile user) async {
    final client = _supabase;
    if (client != null) {
      try {
        final rows = await client
            .from('groups')
            .select()
            .order('name')
            .timeout(const Duration(seconds: 8));

        final groups = (rows as List<dynamic>)
            .map((e) => SchoolGroup.fromJson(e as Map<String, dynamic>))
            .toList(growable: false);

        var visibleGroups = groups;
        if (user.role == UserRole.instructor) {
          final giRows = await client
              .from('group_instructors')
              .select()
              .eq('instructor_id', user.id)
              .timeout(const Duration(seconds: 8));
          final assignments = (giRows as List<dynamic>)
              .map((e) => GroupInstructor.fromJson(e as Map<String, dynamic>))
              .toList(growable: false);
          await _cacheInstructorAssignments(user.id, assignments);
          final assignedIds = assignments.map((a) => a.groupId).toSet();
          visibleGroups = groups
              .where((g) => assignedIds.contains(g.id))
              .toList(growable: false);
        }

        if (user.role == UserRole.secondarySupervisor) {
          visibleGroups = groups
              .where((g) => g.secondarySupervisorId == user.id)
              .toList(growable: false);
        }
        await _cacheGroups(visibleGroups);
        return visibleGroups;
      } on PostgrestException catch (error) {
        throw GroupRemoteException(
          error.code == '42501'
              ? 'لا تملك صلاحية عرض هذه الأفواج.'
              : 'تعذر تحميل الأفواج من الخادم.',
        );
      } catch (_) {
        return _readCachedGroups(user);
      }
    }
    return _readCachedGroups(user);
  }

  Future<List<SchoolGroup>> _readCachedGroups(UserProfile user) async {
    final isSecondary = user.role == UserRole.secondarySupervisor;
    final rows = user.role == UserRole.instructor
        ? await _localDatabase.readGroupsForInstructor(user.id)
        : await _localDatabase.query(
            'local_groups',
            where: isSecondary ? 'secondary_supervisor_id = ?' : null,
            whereArgs: isSecondary ? [user.id] : null,
            orderBy: 'name',
          );
    return rows.map(SchoolGroup.fromSqliteMap).toList(growable: false);
  }

  @override
  Future<List<SchoolGroup>> fetchAssignedGroups(UserProfile user) async {
    if (user.role != UserRole.secondarySupervisor &&
        user.role != UserRole.instructor) {
      return const [];
    }
    final groups = await fetchGroupsForUser(user);
    if (user.role == UserRole.secondarySupervisor) {
      return groups
          .where((g) => g.secondarySupervisorId == user.id)
          .toList(growable: false);
    }
    return groups;
  }

  @override
  Future<SchoolGroup> createGroup({
    required String name,
    required GroupGender gender,
    String? secondarySupervisorId,
  }) async {
    _validateGroupName(name);
    final client = _supabase;
    if (client == null) {
      throw const OfflineOperationException(
          'يتطلب إنشاء الفوج اتصالاً بالإنترنت.');
    }
    _validateRemoteMutation();
    _validateRoleMutation(const {UserRole.admin, UserRole.mainSupervisor});

    final row = await client
        .from('groups')
        .insert({
          'name': name.trim(),
          'gender': gender.dbValue,
          'secondary_supervisor_id': secondarySupervisorId,
        })
        .select()
        .single()
        .timeout(const Duration(seconds: 8));

    final created = SchoolGroup.fromJson(row);
    final db = _localDatabase;
    await db.insert(
      'local_groups',
      created.toSqliteMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return created;
  }

  @override
  Future<SchoolGroup> updateGroup({
    required String groupId,
    required String name,
    required GroupGender gender,
    String? secondarySupervisorId,
  }) async {
    _validateGroupName(name);
    final client = _supabase;
    if (client == null) {
      throw const OfflineOperationException(
          'يتطلب تعديل الفوج اتصالاً بالإنترنت.');
    }
    _validateRemoteMutation();
    _validateRoleMutation(const {UserRole.admin, UserRole.mainSupervisor});

    final row = await client
        .from('groups')
        .update({
          'name': name.trim(),
          'gender': gender.dbValue,
          'secondary_supervisor_id': secondarySupervisorId,
        })
        .eq('id', groupId)
        .select()
        .single()
        .timeout(const Duration(seconds: 8));

    final updated = SchoolGroup.fromJson(row);
    final db = _localDatabase;
    await db.insert(
      'local_groups',
      updated.toSqliteMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return updated;
  }

  void _validateGroupName(String name) {
    if (name.trim().isEmpty) {
      throw const InvalidGroupDataException('يرجى إدخال اسم الفوج.');
    }
  }

  @override
  Future<List<AssignableInstructor>> searchAssignableInstructors({
    required String groupId,
    String query = '',
  }) async {
    final client = _supabase;
    if (client == null) {
      throw const OfflineOperationException(
          'يتطلب البحث عن المؤطرين اتصالاً بالإنترنت.');
    }

    final rows = await client.rpc(
      'search_assignable_instructors',
      params: {
        'p_group_id': groupId,
        'p_query': query.trim(),
      },
    ).timeout(const Duration(seconds: 8));

    return (rows as List<dynamic>)
        .map((e) => AssignableInstructor.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  @override
  Future<void> assignInstructor({
    required String groupId,
    required String instructorId,
    InstructorRoleType roleType = InstructorRoleType.primary,
  }) async {
    final client = _supabase;
    if (client == null) {
      throw const OfflineOperationException(
          'يتطلب إسناد المؤطر اتصالاً بالإنترنت.');
    }
    _validateRemoteMutation();
    _validateRoleMutation(const {
      UserRole.admin,
      UserRole.mainSupervisor,
      UserRole.secondarySupervisor,
    });
    await _validateSecondaryGroupScope(groupId);

    await client.from('group_instructors').insert({
      'group_id': groupId,
      'instructor_id': instructorId,
      'role_type': roleType.dbValue,
    }).timeout(const Duration(seconds: 8));
  }

  @override
  Future<void> removeInstructor({
    required String groupId,
    required String instructorId,
  }) async {
    final client = _supabase;
    if (client == null) {
      throw const OfflineOperationException(
          'يتطلب إزالة إسناد المؤطر اتصالاً بالإنترنت.');
    }
    _validateRemoteMutation();
    _validateRoleMutation(const {
      UserRole.admin,
      UserRole.mainSupervisor,
      UserRole.secondarySupervisor,
    });
    await _validateSecondaryGroupScope(groupId);

    await client
        .from('group_instructors')
        .delete()
        .eq('group_id', groupId)
        .eq('instructor_id', instructorId)
        .timeout(const Duration(seconds: 8));
  }

  @override
  Future<List<GroupInstructorDetail>> fetchGroupInstructors(
      String groupId) async {
    final client = _supabase;
    if (client != null) {
      try {
        final rows = await client
            .from('group_instructors')
            .select(
                'group_id, instructor_id, role_type, assigned_at, profiles(full_name)')
            .eq('group_id', groupId)
            .timeout(const Duration(seconds: 8));

        final list = (rows as List<dynamic>).map((e) {
          final map = e as Map<String, dynamic>;
          final profileMap = map['profiles'] as Map<String, dynamic>?;
          return GroupInstructorDetail(
            groupId: map['group_id'] as String,
            instructorId: map['instructor_id'] as String,
            fullName: profileMap?['full_name'] as String? ?? 'مؤطر',
            roleType: InstructorRoleType.fromDb(
                map['role_type'] as String? ?? 'primary'),
            isFromCache: false,
          );
        }).toList(growable: false);

        final assignments = (rows as List<dynamic>)
            .map((e) => GroupInstructor.fromJson(e as Map<String, dynamic>))
            .toList(growable: false);
        await _cacheGroupInstructors(groupId, assignments);
        return list;
      } catch (_) {
        throw const OfflineOperationException(
          'يتطلب عرض مؤطري الفوج اتصالاً بالإنترنت.',
        );
      }
    }
    throw const OfflineOperationException(
      'يتطلب عرض مؤطري الفوج اتصالاً بالإنترنت.',
    );
  }

  Future<void> _cacheGroupInstructors(
    String groupId,
    List<GroupInstructor> assignments,
  ) async {
    final db = _localDatabase;
    final batch = db.batch();
    batch.delete(
      'local_group_instructors',
      where: 'group_id = ?',
      whereArgs: [groupId],
    );
    for (final a in assignments) {
      batch.insert(
        'local_group_instructors',
        a.toSqliteMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  @override
  Future<List<SecondarySupervisorOption>>
      fetchActiveSecondarySupervisors() async {
    final client = _supabase;
    if (client == null) {
      throw const OfflineOperationException(
          'يتطلب جلب المشرفين الثانويين اتصالاً بالإنترنت.');
    }

    final rows = await client
        .from('profiles')
        .select('id, full_name, username')
        .eq('role', 'secondary_supervisor')
        .eq('is_active', true)
        .order('full_name')
        .timeout(const Duration(seconds: 8));

    return (rows as List<dynamic>)
        .map((e) =>
            SecondarySupervisorOption.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<void> _cacheGroups(List<SchoolGroup> groups) async {
    final db = _localDatabase;
    final batch = db.batch();
    for (final g in groups) {
      batch.insert(
        'local_groups',
        g.toSqliteMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> _cacheInstructorAssignments(
    String instructorId,
    List<GroupInstructor> assignments,
  ) async {
    final db = _localDatabase;
    final batch = db.batch();
    batch.delete(
      'local_group_instructors',
      where: 'instructor_id = ?',
      whereArgs: [instructorId],
    );
    for (final a in assignments) {
      batch.insert(
        'local_group_instructors',
        a.toSqliteMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }
}
