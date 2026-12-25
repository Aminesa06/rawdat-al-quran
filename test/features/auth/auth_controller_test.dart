import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory directory;
  late LocalDatabase database;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('auth_controller_');
    database = LocalDatabase.testing(
      databaseFactory: databaseFactoryFfi,
      databasePath: '${directory.path}${Platform.pathSeparator}auth.db',
    );
  });

  tearDown(() async {
    await database.close();
    if (directory.existsSync()) await directory.delete(recursive: true);
  });

  test('stale restore cannot overwrite a newer sign-out', () async {
    final repository = _ControlledAuthRepository(database);
    final controller = AuthController(repository);
    addTearDown(controller.dispose);

    final staleRestore = Completer<AuthState>();
    repository.restoreResults.add(staleRestore);

    final restoreFuture = controller.restoreSession();
    await controller.signOut();
    staleRestore.complete(AuthState.authenticated(_profile));
    await restoreFuture;

    expect(controller.state.status, AuthStatus.unauthenticated);
  });

  test('restoreSession failure does not leave auth state checking', () async {
    final repository = _ControlledAuthRepository(database);
    final controller = AuthController(repository);
    addTearDown(controller.dispose);

    final failedRestore = Completer<AuthState>();
    repository.restoreResults.add(failedRestore);
    final restoreFuture = controller.restoreSession();

    failedRestore.completeError(StateError('restore failed'));
    await restoreFuture;

    expect(controller.state.status, AuthStatus.unauthenticated);
    expect(controller.state.errorMessage, 'تعذر استعادة الجلسة.');
  });
}

final _profile = UserProfile(
  id: 'user-1',
  username: 'user-1',
  fullName: 'User One',
  role: UserRole.instructor,
  isActive: true,
  sessionVersion: 1,
  updatedAt: DateTime.utc(2026, 1, 2),
);

class _ControlledAuthRepository extends AuthRepository {
  _ControlledAuthRepository(LocalDatabase database)
      : super(
          supabase: null,
          localDatabase: database,
        );

  final List<Completer<AuthState>> restoreResults = [];

  @override
  Future<AuthState> restoreSession() => restoreResults.removeAt(0).future;

  @override
  Future<void> signOut() async {}
}
