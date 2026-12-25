import 'package:flutter_test/flutter_test.dart';

import 'package:rawdat_al_quran/core/security/direct_write_guard.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_identity.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';

void main() {
  final profile = UserProfile(
    id: 'user-a',
    username: 'user-a',
    fullName: 'User A',
    role: UserRole.instructor,
    isActive: true,
    sessionVersion: 1,
    updatedAt: DateTime.utc(2025),
  );

  DirectWriteGuard guard({
    AuthState? authState,
    SyncIdentity? identity,
  }) {
    return DirectWriteGuard(
      authState: authState ?? AuthState.authenticated(profile),
      supabase: null,
      syncIdentity: identity ?? const SyncIdentity('user-a'),
    );
  }

  test('matching actor and trusted identity allows offline-first local write',
      () {
    expect(
      guard().validateLocal(
        actorId: 'user-a',
        operation: DirectWriteOperation.attendance,
      ),
      'user-a',
    );
  });

  test('actor mismatch is rejected before a local mutation', () {
    expect(
      () => guard().validateLocal(
        actorId: 'user-b',
        operation: DirectWriteOperation.rating,
      ),
      throwsA(isA<DirectWriteGuardException>().having(
        (e) => e.code,
        'code',
        DirectWriteFailureCode.actorMismatch,
      )),
    );
  });

  test('missing authentication is rejected', () {
    expect(
      () => guard(
        authState: const AuthState.unauthenticated(),
      ).validateLocal(
        actorId: 'user-a',
        operation: DirectWriteOperation.attendance,
      ),
      throwsA(isA<DirectWriteGuardException>().having(
        (e) => e.code,
        'code',
        DirectWriteFailureCode.unauthenticated,
      )),
    );
  });

  test('offline session allows only the approved offline-first operations', () {
    final offline = guard(
      authState: AuthState.authenticated(profile, isOfflineSession: true),
    );

    expect(
      () => offline.validateLocal(
        actorId: 'user-a',
        operation: DirectWriteOperation.groups,
      ),
      throwsA(isA<DirectWriteGuardException>().having(
        (e) => e.code,
        'code',
        DirectWriteFailureCode.offlineOnlyOperation,
      )),
    );
    expect(
      offline.validateLocal(
        actorId: 'user-a',
        operation: DirectWriteOperation.memorization,
      ),
      'user-a',
    );
  });

  test('remote write is rejected without an authenticated Supabase session',
      () {
    expect(
      () => guard().validateRemote(
        actorId: 'user-a',
        operation: DirectWriteOperation.attendance,
      ),
      throwsA(isA<DirectWriteGuardException>().having(
        (e) => e.code,
        'code',
        DirectWriteFailureCode.unauthenticated,
      )),
    );
  });

  test('remote write rejects a trusted user with a forbidden role', () {
    expect(
      () => guard().validateRemote(
        actorId: 'user-a',
        operation: DirectWriteOperation.groups,
        allowedRoles: const {UserRole.admin, UserRole.mainSupervisor},
      ),
      throwsA(isA<DirectWriteGuardException>().having(
        (e) => e.code,
        'code',
        DirectWriteFailureCode.forbiddenRole,
      )),
    );
  });
}
