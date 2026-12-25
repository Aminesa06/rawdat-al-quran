import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../features/auth/domain/auth_state.dart';
import '../../../features/auth/presentation/auth_controller.dart';
import '../../database/local_database.dart';
import '../domain/sync_identity.dart';
import 'sync_queue_maintenance.dart';
import 'sync_queue_providers.dart';

enum SyncConnectivityState { unknown, none, available }

abstract interface class SyncConnectivityMonitor {
  Future<SyncConnectivityState> currentState();

  Stream<SyncConnectivityState> get states;
}

class ConnectivityPlusSyncMonitor implements SyncConnectivityMonitor {
  ConnectivityPlusSyncMonitor({Connectivity? connectivity})
      : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  @override
  Future<SyncConnectivityState> currentState() async {
    try {
      return _map(await _connectivity.checkConnectivity());
    } catch (_) {
      return SyncConnectivityState.unknown;
    }
  }

  @override
  Stream<SyncConnectivityState> get states => _connectivity.onConnectivityChanged
      .map(_map)
      .distinct();

  SyncConnectivityState _map(List<ConnectivityResult> results) {
    if (results.isEmpty || results.contains(ConnectivityResult.none)) {
      return SyncConnectivityState.none;
    }
    return SyncConnectivityState.available;
  }
}

class SyncLifecycleService with WidgetsBindingObserver {
  SyncLifecycleService({
    required SyncConnectivityMonitor connectivity,
    required SyncIdentity initialIdentity,
    required Future<void> Function() requestSync,
    this.remoteSyncEnabled = false,
    this.onSyncRequestError,
    bool observeWidgets = true,
  })  : _connectivity = connectivity,
        _identity = initialIdentity,
        _requestSync = requestSync,
        _observeWidgets = observeWidgets;

  final SyncConnectivityMonitor _connectivity;
  final Future<void> Function() _requestSync;
  final bool _observeWidgets;
  final bool remoteSyncEnabled;
  final void Function(Object error, StackTrace stackTrace)?
      onSyncRequestError;

  SyncIdentity _identity;
  SyncConnectivityState _connectivityState = SyncConnectivityState.unknown;
  StreamSubscription<SyncConnectivityState>? _connectivitySubscription;
  bool _started = false;
  bool _disposed = false;
  bool _evaluationInFlight = false;
  bool _evaluationRequested = false;
  int _eligibilityGeneration = 0;
  int _connectivityVersion = 0;
  int? _inFlightEligibilityGeneration;

  SyncConnectivityState get connectivityState => _connectivityState;
  SyncIdentity get identity => _identity;

  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    if (_observeWidgets) WidgetsBinding.instance.addObserver(this);

    final connectivityVersion = _connectivityVersion;
    _connectivitySubscription = _connectivity.states.listen(
      _handleConnectivityState,
      onError: (_, __) {},
    );
    final initialState = await _connectivity.currentState();
    if (!_disposed && connectivityVersion == _connectivityVersion) {
      _connectivityState = initialState;
    }
  }

  void updateIdentity(SyncIdentity identity) {
    if (_disposed) return;
    if (_identity.currentUserId == identity.currentUserId &&
        _identity.canSyncRemotely == identity.canSyncRemotely) {
      return;
    }
    _identity = identity;
    _eligibilityGeneration++;
    _evaluate();
  }

  void notifyAuthRestored() {
    _evaluate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _evaluate();
  }

  void handleLifecycleState(AppLifecycleState state) {
    didChangeAppLifecycleState(state);
  }

  void _handleConnectivityState(SyncConnectivityState next) {
    if (_disposed) return;
    _connectivityVersion++;
    if (next == _connectivityState) return;
    final wasAvailable = _connectivityState == SyncConnectivityState.available;
    _connectivityState = next;
    _eligibilityGeneration++;
    if (!wasAvailable && next == SyncConnectivityState.available) {
      _evaluate();
    }
  }

  void _evaluate() {
    if (_disposed ||
        !remoteSyncEnabled ||
        !_identity.canSyncRemotely ||
        _connectivityState != SyncConnectivityState.available) {
      return;
    }
    if (_evaluationInFlight) {
      if (_inFlightEligibilityGeneration != _eligibilityGeneration) {
        _evaluationRequested = true;
      }
      return;
    }
    final generation = _eligibilityGeneration;
    _inFlightEligibilityGeneration = generation;
    _evaluationInFlight = true;
    unawaited(() async {
      try {
        if (!_disposed &&
            generation == _eligibilityGeneration &&
            _identity.canSyncRemotely &&
            _connectivityState == SyncConnectivityState.available) {
          await _requestSync();
        }
      } catch (error, stackTrace) {
        try {
          onSyncRequestError?.call(error, stackTrace);
        } catch (_) {
          // Error reporting must not break lifecycle cleanup.
        }
      } finally {
        _evaluationInFlight = false;
        if (_evaluationRequested) {
          _evaluationRequested = false;
          _evaluate();
        }
      }
    }());
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    if (_observeWidgets) WidgetsBinding.instance.removeObserver(this);
    await _connectivitySubscription?.cancel();
    _connectivitySubscription = null;
  }
}

final syncConnectivityMonitorProvider = Provider<SyncConnectivityMonitor>((ref) {
  return ConnectivityPlusSyncMonitor();
});

final syncRemoteSyncEnabledProvider = Provider<bool>((ref) => true);

typedef SyncRunRequest = Future<void> Function();

final syncRunRequestProvider = Provider<SyncRunRequest>((ref) {
  return () async {
    final userId = ref.read(syncIdentityProvider).currentUserId;
    if (userId == null) return;
    final database = ref.read(localDatabaseProvider);
    await requeueNetworkFailures(database, userId);
    try {
      await ref.read(syncQueueCoordinatorProvider).run();
    } finally {
      await finalizeSyncedOperations(database, userId);
    }
  };
});

final syncLifecycleServiceProvider = Provider<SyncLifecycleService>((ref) {
  final service = SyncLifecycleService(
    connectivity: ref.watch(syncConnectivityMonitorProvider),
    initialIdentity: ref.read(syncIdentityProvider),
    remoteSyncEnabled: ref.watch(syncRemoteSyncEnabledProvider),
    requestSync: ref.watch(syncRunRequestProvider),
  );

  ref.listen<SyncIdentity>(syncIdentityProvider, (_, next) {
    service.updateIdentity(next);
  });
  ref.listen<AuthState>(authControllerProvider, (_, next) {
    if (next.status == AuthStatus.authenticated) {
      service.notifyAuthRestored();
    }
  });
  // يلتقط المحاولات المؤجلة، والجلسة التي فُتحت دون اتصال.
  Future<void> retry() async {
    if (!service.remoteSyncEnabled) return;
    if (service.connectivityState != SyncConnectivityState.available) return;
    await ref.read(authControllerProvider.notifier).refreshOfflineSession();
    service.notifyAuthRestored();
  }

  final timer = Timer.periodic(
    const Duration(seconds: 30),
    (_) => unawaited(retry()),
  );
  ref.onDispose(() {
    timer.cancel();
    service.dispose();
  });
  unawaited(service.start().then((_) {
    if (ref.read(authControllerProvider).status == AuthStatus.authenticated) {
      service.notifyAuthRestored();
    }
  }));
  return service;
});
