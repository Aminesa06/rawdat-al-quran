import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/sync/application/sync_lifecycle_service.dart';
import 'package:rawdat_al_quran/core/sync/application/sync_queue_providers.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_identity.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test('fake connectivity monitor cancels its stream before close', () async {
    final monitor = _FakeConnectivityMonitor(SyncConnectivityState.none);
    final subscription = monitor.states.listen((_) {});

    await subscription.cancel();
    await monitor.dispose();

    expect(monitor.listenCount, 1);
    expect(monitor.cancelCount, 1);
    expect(monitor.hasListener, isFalse);
  });

  test('diagnostic A: start and dispose without lifecycle dispatch', () async {
    final monitor = _FakeConnectivityMonitor(SyncConnectivityState.available);
    final service = SyncLifecycleService(
      connectivity: monitor,
      initialIdentity: const SyncIdentity('user-a', canSyncRemotely: true),
      remoteSyncEnabled: true,
      requestSync: () async {},
    );
    var disposed = false;
    try {
      print('[diagnostic-A] before start');
      await service.start();
      print('[diagnostic-A] after start; no lifecycle dispatch');
      await service.dispose().timeout(const Duration(seconds: 3));
      disposed = true;
      print('[diagnostic-A] after service.dispose');
      await monitor.dispose().timeout(const Duration(seconds: 3));
      print('[diagnostic-A] after monitor.dispose');
      expect(monitor.cancelCount, 1);
      expect(monitor.hasListener, isFalse);
    } finally {
      if (!disposed) await service.dispose();
    }
  });

  test('diagnostic B: lifecycle dispatch with remote sync disabled', () async {
    final monitor = _FakeConnectivityMonitor(SyncConnectivityState.available);
    var requests = 0;
    final service = SyncLifecycleService(
      connectivity: monitor,
      initialIdentity: const SyncIdentity('user-b', canSyncRemotely: true),
      remoteSyncEnabled: false,
      requestSync: () async => requests++,
    );
    var disposed = false;
    try {
      await service.start();
      print('[diagnostic-B] before resumed; remoteSyncEnabled=false');
      service.handleLifecycleState(AppLifecycleState.resumed);
      print('[diagnostic-B] after resumed; requests=$requests');
      await service.dispose().timeout(const Duration(seconds: 3));
      disposed = true;
      print('[diagnostic-B] after service.dispose');
      await monitor.dispose().timeout(const Duration(seconds: 3));
      print('[diagnostic-B] after monitor.dispose');
      expect(requests, 0);
      expect(monitor.cancelCount, 1);
      expect(monitor.hasListener, isFalse);
    } finally {
      if (!disposed) await service.dispose();
    }
  });

  test('diagnostic C: lifecycle request completes before dispose', () async {
    final monitor = _FakeConnectivityMonitor(SyncConnectivityState.available);
    var requestStarted = false;
    final requestCompleted = Completer<void>();
    final service = SyncLifecycleService(
      connectivity: monitor,
      initialIdentity: const SyncIdentity('user-c', canSyncRemotely: true),
      remoteSyncEnabled: true,
      requestSync: () async {
        requestStarted = true;
        await Future<void>.value();
        requestCompleted.complete();
      },
    );
    var disposed = false;
    try {
      await service.start();
      service.handleLifecycleState(AppLifecycleState.resumed);
      expect(requestStarted, isTrue);
      await requestCompleted.future.timeout(const Duration(seconds: 3));
      print('[diagnostic-C] requestSync completed before dispose');
      await service.dispose().timeout(const Duration(seconds: 3));
      disposed = true;
      print('[diagnostic-C] after service.dispose');
      await monitor.dispose().timeout(const Duration(seconds: 3));
      print('[diagnostic-C] after monitor.dispose');
      expect(monitor.cancelCount, 1);
      expect(monitor.hasListener, isFalse);
    } finally {
      if (!disposed) await service.dispose();
    }
  });

  test('diagnostic D: pending request across dispose versus completed first',
      () async {
    Future<List<bool>> runScenario(
        {required bool completeBeforeDispose}) async {
      final monitor = _FakeConnectivityMonitor(SyncConnectivityState.available);
      final requestStarted = Completer<void>();
      final requestRelease = Completer<void>();
      final requestCompleted = Completer<void>();
      final service = SyncLifecycleService(
        connectivity: monitor,
        initialIdentity: const SyncIdentity('user-d', canSyncRemotely: true),
        remoteSyncEnabled: true,
        requestSync: () async {
          requestStarted.complete();
          await requestRelease.future;
          requestCompleted.complete();
        },
      );

      await service.start();
      service.handleLifecycleState(AppLifecycleState.resumed);
      await requestStarted.future.timeout(const Duration(seconds: 3));
      print(
        '[diagnostic-D] request started; '
        'completeBeforeDispose=$completeBeforeDispose',
      );

      if (completeBeforeDispose) {
        requestRelease.complete();
        await requestCompleted.future.timeout(const Duration(seconds: 3));
      }

      await service.dispose().timeout(const Duration(seconds: 3));
      final cancelObserved = monitor.cancelCount == 1 && !monitor.hasListener;

      if (!completeBeforeDispose) {
        requestRelease.complete();
        await requestCompleted.future.timeout(const Duration(seconds: 3));
      }

      await monitor.dispose().timeout(const Duration(seconds: 3));
      final closeScenarioCompleted = !monitor.hasListener;
      print(
        '[diagnostic-D] scenario complete: '
        'completeBeforeDispose=$completeBeforeDispose, '
        'cancelObserved=$cancelObserved, '
        'closeScenarioCompleted=$closeScenarioCompleted',
      );
      expect(cancelObserved, isTrue);
      expect(closeScenarioCompleted, isTrue);
      return [cancelObserved, closeScenarioCompleted];
    }

    final pendingAfterDispose = await runScenario(completeBeforeDispose: false);
    final completedBeforeDispose =
        await runScenario(completeBeforeDispose: true);
    expect(pendingAfterDispose, [true, true]);
    expect(completedBeforeDispose, [true, true]);
  });

  test('binding diagnostic: request completes before dispose', () async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    final monitor = _FakeConnectivityMonitor(SyncConnectivityState.available);
    final requestStarted = Completer<void>();
    final requestRelease = Completer<void>();
    final requestCompleted = Completer<void>();
    var requests = 0;
    final service = SyncLifecycleService(
      connectivity: monitor,
      initialIdentity:
          const SyncIdentity('binding-before', canSyncRemotely: true),
      remoteSyncEnabled: true,
      requestSync: () async {
        requests++;
        print('[binding-before] requestSync started');
        requestStarted.complete();
        await requestRelease.future;
        requestCompleted.complete();
        print('[binding-before] requestSync completed');
      },
    );

    var disposed = false;
    try {
      print('[binding-before] before service.start');
      await service.start();
      print('[binding-before] after service.start');
      print('[binding-before] before lifecycle dispatch');
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      print('[binding-before] after lifecycle dispatch');
      await requestStarted.future.timeout(const Duration(seconds: 3));
      expect(requests, 1);

      requestRelease.complete();
      await requestCompleted.future.timeout(const Duration(seconds: 3));
      print('[binding-before] request completed before dispose');

      print('[binding-before] before service.dispose');
      await service.dispose().timeout(const Duration(seconds: 3));
      disposed = true;
      print('[binding-before] after service.dispose');
      print('[binding-before] before monitor.dispose');
      await monitor.dispose();
      print('[binding-before] after monitor.dispose');

      print('[binding-before] before first expect after monitor.dispose');
      expect(monitor.cancelCount, 1);
      expect(monitor.hasListener, isFalse);
      print('[binding-before] test body completed');
    } finally {
      if (!disposed) await service.dispose();
    }
  });

  test('binding diagnostic: request completes after dispose', () async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    final monitor = _FakeConnectivityMonitor(SyncConnectivityState.available);
    final requestStarted = Completer<void>();
    final requestRelease = Completer<void>();
    final requestCompleted = Completer<void>();
    var requests = 0;
    final service = SyncLifecycleService(
      connectivity: monitor,
      initialIdentity:
          const SyncIdentity('binding-after', canSyncRemotely: true),
      remoteSyncEnabled: true,
      requestSync: () async {
        requests++;
        print('[binding-after] requestSync started');
        requestStarted.complete();
        await requestRelease.future;
        requestCompleted.complete();
        print('[binding-after] requestSync completed');
      },
    );

    var disposed = false;
    try {
      print('[binding-after] before service.start');
      await service.start();
      print('[binding-after] after service.start');
      print('[binding-after] before lifecycle dispatch');
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      print('[binding-after] after lifecycle dispatch');
      await requestStarted.future.timeout(const Duration(seconds: 3));
      expect(requests, 1);

      print('[binding-after] before service.dispose');
      await service.dispose().timeout(const Duration(seconds: 3));
      disposed = true;
      print('[binding-after] after service.dispose');

      requestRelease.complete();
      await requestCompleted.future.timeout(const Duration(seconds: 3));
      print('[binding-after] request completed after dispose');

      print('[binding-after] before monitor.dispose');
      await monitor.dispose();
      print('[binding-after] after monitor.dispose');

      expect(monitor.cancelCount, 1);
      expect(monitor.hasListener, isFalse);
      print('[binding-after] test body completed');
    } finally {
      if (!disposed) await service.dispose();
    }
  });

  test('remote sync gate is closed by default', () async {
    final monitor = _FakeConnectivityMonitor(SyncConnectivityState.available);
    var requests = 0;
    final service = SyncLifecycleService(
      connectivity: monitor,
      initialIdentity: const SyncIdentity('user-1', canSyncRemotely: true),
      requestSync: () async => requests++,
    );
    addTearDown(() async {
      await service.dispose();
      await monitor.dispose();
    });

    await service.start();
    service.notifyAuthRestored();
    service.handleLifecycleState(AppLifecycleState.resumed);
    monitor.emit(SyncConnectivityState.none);
    monitor.emit(SyncConnectivityState.available);

    expect(requests, 0);
  });

  test('an older initial connectivity result cannot overwrite a stream event',
      () async {
    final monitor = _FakeConnectivityMonitor(
      SyncConnectivityState.none,
      waitForCurrentState: true,
    );
    var requests = 0;
    final service = SyncLifecycleService(
      connectivity: monitor,
      initialIdentity: const SyncIdentity('user-1', canSyncRemotely: true),
      remoteSyncEnabled: true,
      requestSync: () {
        requests++;
        return Future<void>.value();
      },
      observeWidgets: false,
    );
    addTearDown(() async {
      await service.dispose();
      await monitor.dispose();
    });

    final start = service.start();
    monitor.emit(SyncConnectivityState.available);
    monitor.completeCurrentState(SyncConnectivityState.none);
    await start;

    expect(service.connectivityState, SyncConnectivityState.available);
    expect(requests, 1);
  });

  test('a stream event emitted during listen wins over the initial read',
      () async {
    final monitor = _FakeConnectivityMonitor(
      SyncConnectivityState.none,
      waitForCurrentState: true,
      emitDuringListen: true,
    );
    var requests = 0;
    final service = SyncLifecycleService(
      connectivity: monitor,
      initialIdentity: const SyncIdentity('user-1', canSyncRemotely: true),
      remoteSyncEnabled: true,
      requestSync: () async => requests++,
      observeWidgets: false,
    );
    addTearDown(() async {
      await service.dispose();
      await monitor.dispose();
    });

    final start = service.start();
    monitor.completeCurrentState(SyncConnectivityState.none);
    await start;

    expect(service.connectivityState, SyncConnectivityState.available);
    expect(requests, 1);
  });

  test('repeated events during a request do not create a trailing request',
      () async {
    final monitor = _FakeConnectivityMonitor(SyncConnectivityState.available);
    final requestCompleter = Completer<void>();
    var requests = 0;
    final service = SyncLifecycleService(
      connectivity: monitor,
      initialIdentity: const SyncIdentity('user-1', canSyncRemotely: true),
      remoteSyncEnabled: true,
      requestSync: () {
        requests++;
        return requestCompleter.future;
      },
      observeWidgets: false,
    );
    addTearDown(() async {
      await service.dispose();
      await monitor.dispose();
    });

    await service.start();
    service.notifyAuthRestored();
    service.notifyAuthRestored();
    service.handleLifecycleState(AppLifecycleState.resumed);
    service.handleLifecycleState(AppLifecycleState.resumed);
    monitor.emit(SyncConnectivityState.available);
    expect(requests, 1);

    requestCompleter.complete();
    await Future<void>.value();
    expect(requests, 1);
  });

  test('requestSync failure is handled and a later explicit evaluation works',
      () async {
    final monitor = _FakeConnectivityMonitor(SyncConnectivityState.available);
    final error = StateError('sync request failed');
    Object? capturedError;
    var requests = 0;
    final service = SyncLifecycleService(
      connectivity: monitor,
      initialIdentity: const SyncIdentity('user-1', canSyncRemotely: true),
      remoteSyncEnabled: true,
      requestSync: () async {
        requests++;
        if (requests == 1) throw error;
      },
      onSyncRequestError: (received, _) => capturedError = received,
      observeWidgets: false,
    );
    addTearDown(() async {
      await service.dispose();
      await monitor.dispose();
    });

    await service.start();
    service.notifyAuthRestored();
    await Future<void>.value();
    service.notifyAuthRestored();
    await Future<void>.value();

    expect(capturedError, same(error));
    expect(requests, 2);
  });

  test('requestSync failure does not create an automatic trailing retry',
      () async {
    final monitor = _FakeConnectivityMonitor(SyncConnectivityState.available);
    var requests = 0;
    final service = SyncLifecycleService(
      connectivity: monitor,
      initialIdentity: const SyncIdentity('user-1', canSyncRemotely: true),
      remoteSyncEnabled: true,
      requestSync: () async {
        requests++;
        throw StateError('sync request failed');
      },
      observeWidgets: false,
    );
    addTearDown(() async {
      await service.dispose();
      await monitor.dispose();
    });

    await service.start();
    service.notifyAuthRestored();
    await Future<void>.value();
    await Future<void>.value();

    expect(requests, 1);
  });

  test(
      'identity change during a request schedules one request for the new identity',
      () async {
    final monitor = _FakeConnectivityMonitor(SyncConnectivityState.available);
    final firstRequest = Completer<void>();
    final identities = <String?>[];
    late SyncLifecycleService service;
    service = SyncLifecycleService(
      connectivity: monitor,
      initialIdentity: const SyncIdentity('user-a', canSyncRemotely: true),
      remoteSyncEnabled: true,
      requestSync: () {
        identities.add(service.identity.currentUserId);
        if (identities.length == 1) return firstRequest.future;
        return Future<void>.value();
      },
      observeWidgets: false,
    );
    addTearDown(() async {
      await service.dispose();
      await monitor.dispose();
    });

    await service.start();
    service.notifyAuthRestored();
    service.updateIdentity(
      const SyncIdentity('user-b', canSyncRemotely: true),
    );
    expect(identities, ['user-a']);

    firstRequest.complete();
    await Future<void>.value();
    await Future<void>.value();
    expect(identities, ['user-a', 'user-b']);
  });

  test('WidgetsBindingObserver receives resumed and is removed on dispose',
      () async {
    print('[lifecycle-test] test body started');
    print('[lifecycle-test] before TestWidgetsFlutterBinding.ensureInitialized');
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    print('[lifecycle-test] after TestWidgetsFlutterBinding.ensureInitialized');
    final monitor = _FakeConnectivityMonitor(SyncConnectivityState.available);
    var requests = 0;
    final service = SyncLifecycleService(
      connectivity: monitor,
      initialIdentity: const SyncIdentity('user-1', canSyncRemotely: true),
      remoteSyncEnabled: true,
      requestSync: () {
        requests++;
        return Future<void>.value();
      },
    );

    var serviceDisposeStarted = false;
    var monitorDisposeStarted = false;
    try {
      print('[lifecycle-test] before service.start / observer registration');
      print('[lifecycle-test] before service.start');
      await service.start();
      print('[lifecycle-test] after service.start');
      print('[lifecycle-test] observer registered through service.start');

      print('[lifecycle-test] before resumed dispatch');
      binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      );
      print('[lifecycle-test] after resumed dispatch');
      print('[lifecycle-test] before request count assertion');
      expect(requests, 1);
      print('[lifecycle-test] after request count assertion');

      print('[lifecycle-test] before service.dispose');
      serviceDisposeStarted = true;
      await service.dispose();
      print('[lifecycle-test] after service.dispose');
      print(
        '[lifecycle-test] monitor after service.dispose: '
        'listenCount=${monitor.listenCount}, '
        'cancelCount=${monitor.cancelCount}, '
        'hasListener=${monitor.hasListener}',
      );

      print('[lifecycle-test] before resumed dispatch after dispose');
      binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      );
      print('[lifecycle-test] after resumed dispatch after dispose');
      print('[lifecycle-test] before post-dispose request count assertion');
      expect(requests, 1);
      print('[lifecycle-test] after post-dispose request count assertion');
    } finally {
      print('[lifecycle-test] entered finally');
      if (!serviceDisposeStarted) {
        print('[lifecycle-test] cleanup before service.dispose');
        serviceDisposeStarted = true;
        await service.dispose();
        print('[lifecycle-test] cleanup after service.dispose');
      }

      if (!monitorDisposeStarted) {
        print('[lifecycle-test] before monitor.dispose');
        monitorDisposeStarted = true;
        await monitor.dispose();
        print('[lifecycle-test] after monitor.dispose');
      }
      print('[lifecycle-test] exited finally');
    }
    print('[lifecycle-test] test body completed');
  });

  test('offline or mismatched identity never requests sync', () async {
    final monitor = _FakeConnectivityMonitor(SyncConnectivityState.available);
    var requests = 0;
    final service = SyncLifecycleService(
      connectivity: monitor,
      initialIdentity: const SyncIdentity('user-1'),
      remoteSyncEnabled: true,
      requestSync: () async => requests++,
    );
    addTearDown(() async {
      await service.dispose();
      await monitor.dispose();
    });

    await service.start();
    service.notifyAuthRestored();
    service
        .updateIdentity(const SyncIdentity('user-2', canSyncRemotely: false));
    service.handleLifecycleState(AppLifecycleState.resumed);

    expect(requests, 0);
  });

  test(
      'none connectivity blocks triggers and returning connectivity requests once',
      () async {
    final monitor = _FakeConnectivityMonitor(SyncConnectivityState.none);
    var requests = 0;
    final service = SyncLifecycleService(
      connectivity: monitor,
      initialIdentity: const SyncIdentity('user-1', canSyncRemotely: true),
      remoteSyncEnabled: true,
      requestSync: () async => requests++,
    );
    addTearDown(() async {
      await service.dispose();
      await monitor.dispose();
    });

    await service.start();
    service.notifyAuthRestored();
    expect(requests, 0);

    monitor.emit(SyncConnectivityState.available);
    expect(requests, 1);
    monitor.emit(SyncConnectivityState.available);
    expect(requests, 1);
  });

  test('resumed requests sync but background does not', () async {
    final monitor = _FakeConnectivityMonitor(SyncConnectivityState.available);
    var requests = 0;
    final service = SyncLifecycleService(
      connectivity: monitor,
      initialIdentity: const SyncIdentity('user-1', canSyncRemotely: true),
      remoteSyncEnabled: true,
      requestSync: () async => requests++,
      observeWidgets: false,
    );
    addTearDown(() async {
      await service.dispose();
      await monitor.dispose();
    });

    await service.start();
    service.handleLifecycleState(AppLifecycleState.paused);
    expect(requests, 0);
    service.handleLifecycleState(AppLifecycleState.resumed);
    expect(requests, 1);
  });

  test('disposal cancels connectivity handling', () async {
    final monitor = _FakeConnectivityMonitor(SyncConnectivityState.none);
    var requests = 0;
    final service = SyncLifecycleService(
      connectivity: monitor,
      initialIdentity: const SyncIdentity('user-1', canSyncRemotely: true),
      remoteSyncEnabled: true,
      requestSync: () async => requests++,
      observeWidgets: false,
    );

    await service.start();
    await service.dispose();
    monitor.emit(SyncConnectivityState.available);

    expect(requests, 0);
    await monitor.dispose();
  });

  test('lifecycle provider returns one service instance', () async {
    final monitor = _FakeConnectivityMonitor(SyncConnectivityState.none);
    final authDatabase = LocalDatabase.testing(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final container = ProviderContainer(
      overrides: [
        syncConnectivityMonitorProvider.overrideWithValue(monitor),
        syncIdentityProvider.overrideWithValue(
          const SyncIdentity('user-1'),
        ),
        authControllerProvider.overrideWith((ref) {
          final controller = AuthController(_TestAuthRepository(authDatabase));
          controller.state = const AuthState.unauthenticated();
          return controller;
        }),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await monitor.dispose();
      await authDatabase.close();
    });

    final first = container.read(syncLifecycleServiceProvider);
    final second = container.read(syncLifecycleServiceProvider);

    expect(identical(first, second), isTrue);
  });

  test('closed provider gate never invokes the injected Coordinator request',
      () async {
    final monitor = _FakeConnectivityMonitor(SyncConnectivityState.available);
    final authDatabase = LocalDatabase.testing(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    var coordinatorRuns = 0;
    final container = ProviderContainer(
      overrides: [
        syncConnectivityMonitorProvider.overrideWithValue(monitor),
        syncIdentityProvider.overrideWithValue(
          const SyncIdentity('user-1', canSyncRemotely: true),
        ),
        authControllerProvider.overrideWith((ref) {
          final controller = AuthController(_TestAuthRepository(authDatabase));
          controller.state = const AuthState.unauthenticated();
          return controller;
        }),
        syncRemoteSyncEnabledProvider.overrideWithValue(false),
        syncRunRequestProvider.overrideWithValue(() async {
          coordinatorRuns++;
        }),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await monitor.dispose();
      await authDatabase.close();
    });

    container.read(syncLifecycleServiceProvider);
    expect(coordinatorRuns, 0);
  });

  test('unauthenticated provider state does not request remote sync', () async {
    final monitor = _FakeConnectivityMonitor(SyncConnectivityState.available);
    final authDatabase = LocalDatabase.testing(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    var coordinatorRuns = 0;
    final container = ProviderContainer(
      overrides: [
        syncConnectivityMonitorProvider.overrideWithValue(monitor),
        syncIdentityProvider.overrideWithValue(
          const SyncIdentity('user-1', canSyncRemotely: true),
        ),
        authControllerProvider.overrideWith((ref) {
          final controller = AuthController(_TestAuthRepository(authDatabase));
          controller.state = const AuthState.unauthenticated();
          return controller;
        }),
        syncRemoteSyncEnabledProvider.overrideWithValue(true),
        syncRunRequestProvider.overrideWithValue(() async {
          coordinatorRuns++;
        }),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await monitor.dispose();
      await authDatabase.close();
    });

    container.read(syncLifecycleServiceProvider);
    await Future<void>.value();
    await Future<void>.value();

    expect(coordinatorRuns, 0);
  });

  test('authenticated provider state notifies lifecycle after restoration',
      () async {
    final monitor = _FakeConnectivityMonitor(SyncConnectivityState.available);
    final authDatabase = LocalDatabase.testing(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    var coordinatorRuns = 0;
    final container = ProviderContainer(
      overrides: [
        syncConnectivityMonitorProvider.overrideWithValue(monitor),
        syncIdentityProvider.overrideWithValue(
          const SyncIdentity('user-1', canSyncRemotely: true),
        ),
        authControllerProvider.overrideWith((ref) {
          final controller = AuthController(_TestAuthRepository(authDatabase));
          controller.state = AuthState.authenticated(_testProfile);
          return controller;
        }),
        syncRemoteSyncEnabledProvider.overrideWithValue(true),
        syncRunRequestProvider.overrideWithValue(() async {
          coordinatorRuns++;
        }),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await monitor.dispose();
      await authDatabase.close();
    });

    container.read(syncLifecycleServiceProvider);
    await Future<void>.value();
    await Future<void>.value();

    expect(coordinatorRuns, 1);
  });
}

final _testProfile = UserProfile(
  id: 'user-1',
  username: 'test-user',
  fullName: 'Test User',
  role: UserRole.instructor,
  isActive: true,
  sessionVersion: 1,
  updatedAt: DateTime.utc(2026, 1, 1),
);

class _FakeConnectivityMonitor implements SyncConnectivityMonitor {
  _FakeConnectivityMonitor(
    this.initial, {
    this.waitForCurrentState = false,
    this.emitDuringListen = false,
  });

  final SyncConnectivityState initial;
  final bool waitForCurrentState;
  final bool emitDuringListen;
  int listenCount = 0;
  int cancelCount = 0;
  late final StreamController<SyncConnectivityState> _controller =
      StreamController<SyncConnectivityState>.broadcast(
    sync: true,
    onListen: () {
      listenCount++;
      print(
        '[fake-monitor] onListen: count=$listenCount, '
        'hasListener=${_controller.hasListener}',
      );
      if (emitDuringListen) {
        _controller.add(SyncConnectivityState.available);
      }
    },
    onCancel: () {
      cancelCount++;
      print(
        '[fake-monitor] onCancel: count=$cancelCount, '
        'hasListener=${_controller.hasListener}',
      );
    },
  );
  Completer<SyncConnectivityState>? _currentStateCompleter;

  @override
  Future<SyncConnectivityState> currentState() {
    if (!waitForCurrentState) return Future.value(initial);
    return (_currentStateCompleter ??= Completer<SyncConnectivityState>())
        .future;
  }

  @override
  Stream<SyncConnectivityState> get states => _controller.stream;

  bool get hasListener => _controller.hasListener;

  void emit(SyncConnectivityState state) => _controller.add(state);

  void completeCurrentState(SyncConnectivityState state) {
    _currentStateCompleter!.complete(state);
  }

  Future<void> dispose() async {
    print(
      '[fake-monitor] dispose started: '
      'listenCount=$listenCount, cancelCount=$cancelCount, '
      'hasListener=${_controller.hasListener}',
    );
    final closeFuture = _controller.close();
    print(
      '[fake-monitor] close started: '
      'hasListener=${_controller.hasListener}',
    );
    await closeFuture;
    print(
      '[fake-monitor] close completed: '
      'hasListener=${_controller.hasListener}',
    );
    print('[fake-monitor] dispose completed');
  }
}

class _TestAuthRepository extends AuthRepository {
  _TestAuthRepository(LocalDatabase database)
      : super(
          supabase: null,
          localDatabase: database,
        );
}
