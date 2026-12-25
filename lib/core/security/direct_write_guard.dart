import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;

import '../../features/auth/domain/auth_state.dart';
import '../../features/auth/domain/user_profile.dart';
import '../sync/domain/sync_identity.dart';

enum DirectWriteOperation {
  attendance,
  memorization,
  rating,
  groups,
  students,
  schedules,
  reports,
  account,
}

enum DirectWriteFailureCode {
  unauthenticated,
  missingProfile,
  inactiveProfile,
  missingIdentity,
  actorMismatch,
  remoteIdentityMismatch,
  remoteSyncNotAllowed,
  offlineOnlyOperation,
  forbiddenRole,
}

class DirectWriteGuardException implements Exception {
  const DirectWriteGuardException(this.code, this.message);

  final DirectWriteFailureCode code;
  final String message;

  @override
  String toString() => 'DirectWriteGuardException($code): $message';
}

/// Central identity gate for mutations that leave the device.
///
/// The guard does not replace Supabase RLS. It only ensures that the local
/// application identity, the actor, and the current Supabase session agree
/// before a client-side mutation is attempted.
class DirectWriteGuard {
  const DirectWriteGuard({
    required this.authState,
    required this.supabase,
    required this.syncIdentity,
    this.authStateReader,
    this.syncIdentityReader,
  });

  final AuthState authState;
  final SupabaseClient? supabase;
  final SyncIdentity syncIdentity;
  final AuthState Function()? authStateReader;
  final SyncIdentity Function()? syncIdentityReader;

  AuthState get _currentAuthState => authStateReader?.call() ?? authState;
  SyncIdentity get _currentSyncIdentity =>
      syncIdentityReader?.call() ?? syncIdentity;

  static const _offlineFirst = <DirectWriteOperation>{
    DirectWriteOperation.attendance,
    DirectWriteOperation.memorization,
    DirectWriteOperation.rating,
  };

  String validateLocal({
    required String actorId,
    required DirectWriteOperation operation,
  }) {
    final profileId = _validateApplicationIdentity();
    _validateActor(actorId, profileId);

    final remoteId = supabase?.auth.currentUser?.id.trim();
    if (remoteId != null && remoteId.isNotEmpty && remoteId != profileId) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.remoteIdentityMismatch,
        'جلسة Supabase الحالية تخص مستخدمًا مختلفًا.',
      );
    }

    if (_currentAuthState.isOfflineSession &&
        !_offlineFirst.contains(operation)) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.offlineOnlyOperation,
        'هذه العملية تتطلب جلسة متصلة ولا تسمح بها سياسة العمل دون اتصال.',
      );
    }
    return profileId;
  }

  String validateRemote({
    required String actorId,
    required DirectWriteOperation operation,
    Set<UserRole>? allowedRoles,
  }) {
    final profileId = validateLocal(actorId: actorId, operation: operation);
    _validateRole(allowedRoles);
    final remoteId = supabase?.auth.currentUser?.id.trim();
    if (remoteId == null || remoteId.isEmpty) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.unauthenticated,
        'لا توجد جلسة Supabase مصادق عليها للكتابة.',
      );
    }
    if (remoteId != profileId) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.remoteIdentityMismatch,
        'هوية Supabase لا تطابق هوية التطبيق المحلية.',
      );
    }
    final currentIdentity = _currentSyncIdentity;
    if (!currentIdentity.canSyncRemotely ||
        currentIdentity.currentUserId?.trim() != remoteId) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.remoteSyncNotAllowed,
        'هوية المزامنة لا تسمح بكتابة بعيدة.',
      );
    }
    return remoteId;
  }

  String validateCurrentUserRemote({
    required DirectWriteOperation operation,
    Set<UserRole>? allowedRoles,
  }) {
    final profileId = _validateApplicationIdentity();
    return validateRemote(
      actorId: profileId,
      operation: operation,
      allowedRoles: allowedRoles,
    );
  }

  void _validateRole(Set<UserRole>? allowedRoles) {
    if (allowedRoles == null || allowedRoles.isEmpty) return;
    final role = _currentAuthState.profile?.role;
    if (role == null || !allowedRoles.contains(role)) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.forbiddenRole,
        'لا يملك المستخدم الدور المطلوب لتنفيذ هذه العملية.',
      );
    }
  }

  String _validateApplicationIdentity() {
    final currentAuthState = _currentAuthState;
    if (currentAuthState.status != AuthStatus.authenticated) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.unauthenticated,
        'لا يمكن تنفيذ كتابة دون حالة مصادقة فعالة.',
      );
    }
    final profile = currentAuthState.profile;
    if (profile == null || profile.id.trim().isEmpty) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.missingProfile,
        'لا توجد هوية تطبيق محلية موثوقة.',
      );
    }
    if (!profile.isActive) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.inactiveProfile,
        'الحساب المحلي غير فعال.',
      );
    }
    final identityId = _currentSyncIdentity.currentUserId?.trim();
    if (identityId == null || identityId.isEmpty || identityId != profile.id) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.missingIdentity,
        'هوية المزامنة المحلية مفقودة أو غير متسقة.',
      );
    }
    return profile.id;
  }

  void _validateActor(String actorId, String profileId) {
    if (actorId.trim().isEmpty || actorId != profileId) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.actorMismatch,
        'الممثل لا يطابق هوية المستخدم الموثوقة.',
      );
    }
  }
}
