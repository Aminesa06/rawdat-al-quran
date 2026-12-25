import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/presentation/auth_controller.dart';
import 'local_database.dart';
import 'scoped_local_database.dart';

/// Application-composition provider for the operational cache scope.
///
/// Authentication owns the verified profile; feature repositories receive only
/// the resulting scoped API and never receive the raw database handle.
final scopedLocalDatabaseProvider = Provider<ScopedLocalDatabase>((ref) {
  final authState = ref.watch(authControllerProvider);
  final ownerUserId = authState.profile?.id.trim();
  if (ownerUserId == null || ownerUserId.isEmpty) {
    throw StateError(
        'An authenticated profile is required for operational cache access');
  }

  final scope = ScopedLocalDatabase(
    ref.watch(localDatabaseProvider),
    ownerUserId,
  );
  ref.onDispose(scope.invalidate);
  return scope;
});
