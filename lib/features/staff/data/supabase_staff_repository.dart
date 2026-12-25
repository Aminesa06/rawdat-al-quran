import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/security/direct_write_guard.dart';
import '../../auth/domain/user_profile.dart';
import '../domain/staff_member.dart';
import '../domain/staff_management_policy.dart';
import '../domain/staff_repository.dart';

class StaffOfflineException implements Exception {
  const StaffOfflineException(this.message);
  final String message;

  @override
  String toString() => message;
}

class StaffAuthorizationException implements Exception {
  const StaffAuthorizationException(this.message);
  final String message;

  @override
  String toString() => message;
}

class StaffValidationException implements Exception {
  const StaffValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

class StaffRemoteException implements Exception {
  const StaffRemoteException(this.message);
  final String message;

  @override
  String toString() => message;
}

class SupabaseStaffRepository implements StaffRepository {
  SupabaseStaffRepository({
    required SupabaseClient? supabase,
    required DirectWriteGuard? directWriteGuard,
  })  : _supabase = supabase,
        _directWriteGuard = directWriteGuard;

  final SupabaseClient? _supabase;
  final DirectWriteGuard? _directWriteGuard;

  @override
  Future<List<StaffMember>> fetchStaff({String query = ''}) async {
    final client = _supabase;
    if (client == null) {
      throw const StaffOfflineException(
        'تتطلب إدارة المؤطرين والمشرفين اتصالاً بالإنترنت.',
      );
    }

    try {
      final rows = await client
          .from('profiles')
          .select(
              'id,username,full_name,role,is_active,session_version,updated_at')
          .inFilter(
              'role',
              StaffManagementPolicy.directoryRoles
                  .map((role) => role.dbValue)
                  .toList())
          .order('full_name')
          .timeout(const Duration(seconds: 8));

      final members = (rows as List<dynamic>)
          .map((row) => StaffMember.fromJson(row as Map<String, dynamic>))
          .toList(growable: false);
      final normalizedQuery = query.trim().toLowerCase();
      if (normalizedQuery.isEmpty) return members;
      return members
          .where((member) =>
              member.fullName.toLowerCase().contains(normalizedQuery) ||
              member.username.toLowerCase().contains(normalizedQuery))
          .toList(growable: false);
    } on SocketException {
      throw const StaffOfflineException('لا يوجد اتصال بالخادم.');
    } on TimeoutException {
      throw const StaffOfflineException('انتهت مهلة الاتصال بالخادم.');
    } on PostgrestException catch (error) {
      throw StaffRemoteException(
          'تعذر تحميل الحسابات (${error.code ?? 'PostgREST'}).');
    }
  }

  @override
  Future<StaffMember> updateStaff({
    required StaffMember member,
    required String fullName,
    required bool isActive,
    required String role,
  }) async {
    final client = _supabase;
    final guard = _directWriteGuard;
    if (client == null) {
      throw const StaffOfflineException(
        'تتطلب إدارة الحسابات اتصالاً بالإنترنت.',
      );
    }
    if (guard == null) {
      throw const StaffAuthorizationException(
        'لا يمكن تعديل الحساب دون حارس كتابة موثوق.',
      );
    }

    final actorId = guard.validateCurrentUserRemote(
      operation: DirectWriteOperation.account,
      allowedRoles: const {UserRole.admin, UserRole.mainSupervisor},
    );
    if (actorId == member.id) {
      throw const StaffValidationException(
        'لا يمكن تعطيل الحساب المستخدم حاليًا أو تغيير دوره من هذه الشاشة.',
      );
    }

    final targetRole = UserRole.fromDb(role);
    final actorRole = guard.authState.profile?.role;
    if (actorRole == null ||
        !StaffManagementPolicy.canManageTargetRole(
            actorRole: actorRole, targetRole: targetRole)) {
      throw const StaffValidationException(
        'يمكن إدارة حسابات المؤطرين والمشرفين الثانويين فقط.',
      );
    }
    final cleanName = fullName.trim();
    if (cleanName.isEmpty) {
      throw const StaffValidationException('يرجى إدخال الاسم الكامل.');
    }
    if (guard.authState.profile?.role == UserRole.mainSupervisor &&
        targetRole != UserRole.instructor &&
        targetRole != UserRole.secondarySupervisor) {
      throw const StaffAuthorizationException(
        'لا يملك المشرف الرئيسي صلاحية تعيين دور آخر.',
      );
    }

    try {
      final row = await client
          .from('profiles')
          .update({
            'full_name': cleanName,
            'role': targetRole.dbValue,
            'is_active': isActive,
            'session_version': member.sessionVersion + 1,
          })
          .eq('id', member.id)
          .eq('session_version', member.sessionVersion)
          .select(
              'id,username,full_name,role,is_active,session_version,updated_at')
          .single()
          .timeout(const Duration(seconds: 8));
      return StaffMember.fromJson(row);
    } on SocketException {
      throw const StaffOfflineException('لا يوجد اتصال بالخادم.');
    } on TimeoutException {
      throw const StaffOfflineException('انتهت مهلة الاتصال بالخادم.');
    } on PostgrestException catch (error) {
      throw StaffRemoteException(
          'تعذر حفظ بيانات الحساب (${error.code ?? 'PostgREST'}).');
    }
  }

  @override
  Future<StaffMember> resetPassword({
    required StaffMember member,
    required String newPassword,
  }) async {
    final client = _supabase;
    final guard = _directWriteGuard;
    if (client == null) {
      throw const StaffOfflineException(
        'تتطلب إعادة تعيين كلمة المرور اتصالاً بالإنترنت.',
      );
    }
    if (guard == null) {
      throw const StaffAuthorizationException(
        'لا يمكن إعادة التعيين دون حارس كتابة موثوق.',
      );
    }

    final actorId = guard.validateCurrentUserRemote(
      operation: DirectWriteOperation.account,
      allowedRoles: const {UserRole.admin, UserRole.mainSupervisor},
    );
    final actorRole = guard.authState.profile?.role;
    if (actorRole == null ||
        !StaffManagementPolicy.canResetPassword(
          actorRole: actorRole,
          targetRole: member.role,
        ) ||
        actorId == member.id) {
      throw const StaffAuthorizationException(
        'لا تملك صلاحية إعادة تعيين كلمة مرور هذا الحساب.',
      );
    }
    if (newPassword.length < 8 || newPassword.length > 256) {
      throw const StaffValidationException(
        'كلمة المرور يجب أن تتكون من 8 إلى 256 حرفًا.',
      );
    }

    try {
      final response = await client.functions.invoke(
        'manage-staff-account',
        body: {
          'action': 'reset_password',
          'target_id': member.id,
          'new_password': newPassword,
        },
      );
      final data = response.data;
      if (data is! Map || data['profile'] is! Map) {
        throw const StaffRemoteException(
          'تم تغيير كلمة المرور لكن تعذر إبطال الجلسات القديمة.',
        );
      }
      return StaffMember.fromJson(
        Map<String, dynamic>.from(data['profile'] as Map),
      );
    } on FunctionException catch (error) {
      final details = error.details;
      final code = details is Map ? details['code']?.toString() : null;
      if (code == 'PASSWORD_CHANGED_SESSION_VERSION_UPDATE_FAILED' ||
          code == 'PASSWORD_CHANGED_SESSION_REVOCATION_FAILED' ||
          code == 'PASSWORD_CHANGED_SESSION_INVALIDATION_FAILED') {
        throw const StaffRemoteException(
          'تم تغيير كلمة المرور لكن تعذر إبطال الجلسات القديمة.',
        );
      }
      throw const StaffRemoteException(
        'تعذر إعادة تعيين كلمة المرور أو أن الطلب مرفوض.',
      );
    } on SocketException {
      throw const StaffOfflineException('لا يوجد اتصال بالخادم.');
    } on TimeoutException {
      throw const StaffOfflineException('انتهت مهلة الاتصال بالخادم.');
    }
  }

  @override
  Future<StaffMember> createStaff({
    required String username,
    required String fullName,
    required String password,
    required String role,
    String? groupId,
    required String idempotencyKey,
  }) async {
    final client = _supabase;
    final guard = _directWriteGuard;
    if (client == null) {
      throw const StaffOfflineException(
        'تتطلب إدارة الحسابات اتصالاً بالإنترنت.',
      );
    }
    if (guard == null) {
      throw const StaffAuthorizationException(
        'لا يمكن إنشاء الحساب دون حارس كتابة موثوق.',
      );
    }
    guard.validateCurrentUserRemote(
      operation: DirectWriteOperation.account,
      allowedRoles: const {UserRole.admin, UserRole.mainSupervisor},
    );
    final actorRole = guard.authState.profile?.role;
    final targetRole = UserRole.fromDb(role);
    if (actorRole == null ||
        !StaffManagementPolicy.canCreateTargetRole(
          actorRole: actorRole,
          targetRole: targetRole,
        )) {
      throw const StaffAuthorizationException(
        'لا تملك صلاحية إنشاء هذا الدور.',
      );
    }
    final cleanUsername = username.trim().toLowerCase();
    final cleanName = fullName.trim();
    if (!RegExp(r'^[a-z0-9_]{3,64}$').hasMatch(cleanUsername) ||
        cleanName.isEmpty ||
        password.length < 8 ||
        idempotencyKey.isEmpty) {
      throw const StaffValidationException('بيانات الحساب غير صالحة.');
    }
    try {
      final response = await client.functions.invoke(
        'manage-staff-account',
        body: {
          'action': 'create',
          'username': cleanUsername,
          'full_name': cleanName,
          'password': password,
          'role': role,
          if (groupId != null) 'group_id': groupId,
          'idempotency_key': idempotencyKey,
        },
      );
      final data = response.data;
      if (data is! Map || data['profile'] is! Map) {
        throw const StaffRemoteException('تعذر إنشاء الحساب.');
      }
      return StaffMember.fromJson(
          Map<String, dynamic>.from(data['profile'] as Map));
    } on FunctionException catch (_) {
      throw const StaffRemoteException('تعذر إنشاء الحساب أو أن الطلب مرفوض.');
    } on SocketException {
      throw const StaffOfflineException('لا يوجد اتصال بالخادم.');
    } on TimeoutException {
      throw const StaffOfflineException('انتهت مهلة الاتصال بالخادم.');
    }
  }

  @override
  Future<StaffMember> updateInstructorName({
    required String instructorId,
    required String fullName,
  }) async {
    final client = _supabase;
    final guard = _directWriteGuard;
    if (client == null) {
      throw const StaffOfflineException(
        'تتطلب إدارة الحسابات اتصالاً بالإنترنت.',
      );
    }
    if (guard == null) {
      throw const StaffAuthorizationException(
        'لا يمكن تعديل الحساب دون حارس كتابة موثوق.',
      );
    }
    guard.validateCurrentUserRemote(
      operation: DirectWriteOperation.account,
      allowedRoles: const {
        UserRole.admin,
        UserRole.mainSupervisor,
        UserRole.secondarySupervisor,
      },
    );
    final cleanName = fullName.trim();
    if (instructorId.trim().isEmpty || cleanName.isEmpty) {
      throw const StaffValidationException('بيانات الحساب غير صالحة.');
    }
    try {
      final response = await client.functions.invoke(
        'manage-staff-account',
        body: {
          'action': 'update_instructor_name',
          'instructor_id': instructorId,
          'full_name': cleanName,
        },
      );
      final data = response.data;
      if (data is! Map || data['profile'] is! Map) {
        throw const StaffRemoteException('تعذر تعديل اسم المؤطر.');
      }
      return StaffMember.fromJson(
          Map<String, dynamic>.from(data['profile'] as Map));
    } on FunctionException catch (_) {
      throw const StaffRemoteException(
          'تعذر تعديل اسم المؤطر أو أن الطلب مرفوض.');
    } on SocketException {
      throw const StaffOfflineException('لا يوجد اتصال بالخادم.');
    } on TimeoutException {
      throw const StaffOfflineException('انتهت مهلة الاتصال بالخادم.');
    }
  }
}
