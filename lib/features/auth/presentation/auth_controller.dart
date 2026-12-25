import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;
import '../../../core/database/local_database.dart';
import '../../../core/network/supabase_provider.dart';
import '../../../core/security/direct_write_guard.dart';
import '../../../core/sync/domain/sync_identity.dart';
import '../data/auth_repository.dart';
import '../domain/auth_state.dart';

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    supabase: ref.watch(supabaseClientProvider),
    localDatabase: ref.watch(localDatabaseProvider),
  );
});

class AuthController extends StateNotifier<AuthState> {
  AuthController(this._repository, {sb.SupabaseClient? supabase})
      : _supabase = supabase,
        super(const AuthState.initial()) {
    _authSubscription = _supabase?.auth.onAuthStateChange.listen(
      (event) => _handleAuthEvent(event.event),
      onError: _handleAuthStreamError,
    );
  }

  final AuthRepository _repository;
  final sb.SupabaseClient? _supabase;
  StreamSubscription<sb.AuthState>? _authSubscription;
  int _authGeneration = 0;
  // أثناء تسجيل الدخول، signIn وحدها هي التي تحدد الحالة.
  bool _signingIn = false;

  AuthState get currentState => state;

  Future<void> _handleAuthEvent(sb.AuthChangeEvent event) async {
    if (_signingIn) return;
    try {
      switch (event) {
        case sb.AuthChangeEvent.signedOut:
        case sb.AuthChangeEvent.userDeleted:
          _authGeneration++;
          state = const AuthState.unauthenticated();
        case sb.AuthChangeEvent.initialSession:
        case sb.AuthChangeEvent.signedIn:
        case sb.AuthChangeEvent.tokenRefreshed:
        case sb.AuthChangeEvent.userUpdated:
          await _restoreSession(++_authGeneration);
        case sb.AuthChangeEvent.passwordRecovery:
        case sb.AuthChangeEvent.mfaChallengeVerified:
          break;
      }
    } catch (_) {
      // Keep the current state until a later auth event or explicit restore.
    }
  }

  Future<void> restoreSession() async {
    final generation = ++_authGeneration;
    state = const AuthState.checking();
    await _restoreSession(generation);
  }

  /// يحاول تحويل الجلسة المحلية إلى جلسة متصلة دون إظهار شاشة التحقق.
  Future<void> refreshOfflineSession() async {
    if (_signingIn || !state.isOfflineSession) return;
    final generation = ++_authGeneration;
    try {
      final next = await _repository.restoreSession();
      // ما زلنا دون اتصال: لا نغير الحالة حتى لا تُعاد بناء الشاشات.
      if (next.isOfflineSession) return;
      if (generation == _authGeneration && mounted) state = next;
    } catch (_) {
      // نعيد المحاولة في الدورة القادمة.
    }
  }

  Future<void> signIn({
    required String username,
    required String password,
  }) async {
    final generation = ++_authGeneration;
    state = const AuthState.checking();
    _signingIn = true;
    try {
      final nextState =
          await _repository.signIn(username: username, password: password);
      if (generation == _authGeneration && mounted) state = nextState;
    } finally {
      _signingIn = false;
    }
  }

  Future<void> signOut() async {
    final generation = ++_authGeneration;
    await _repository.signOut();
    if (generation == _authGeneration && mounted) {
      state = const AuthState.unauthenticated();
    }
  }

  Future<void> _restoreSession(int generation) async {
    try {
      final nextState = await _repository.restoreSession();
      if (generation == _authGeneration && mounted) state = nextState;
    } catch (_) {
      if (generation == _authGeneration && mounted) {
        state = const AuthState.unauthenticated(
          errorMessage: 'تعذر استعادة الجلسة.',
        );
      }
    }
  }

  void _handleAuthStreamError(Object error, StackTrace stackTrace) {
    // Keep the subscription alive; the current AuthState remains authoritative
    // until a subsequent authentication event or explicit restore.
  }

  /// تغيير كلمة المرور مع الحفاظ على حالة المصادقة والجلسة الحالية.
  Future<String?> changePassword(String newPassword) {
    final client = _supabase;
    final profile = state.profile;
    if (client != null) {
      final actorId = profile?.id ?? '';
      final identity = SyncIdentity(
        profile?.id,
        canSyncRemotely: state.status == AuthStatus.authenticated &&
            !state.isOfflineSession &&
            actorId.isNotEmpty &&
            client.auth.currentUser?.id == actorId,
      );
      DirectWriteGuard(
        authState: state,
        supabase: client,
        syncIdentity: identity,
      ).validateRemote(
        actorId: actorId,
        operation: DirectWriteOperation.account,
      );
    }
    return _repository.changePassword(newPassword);
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }
}

final authControllerProvider =
    StateNotifierProvider<AuthController, AuthState>((ref) {
  return AuthController(
    ref.watch(authRepositoryProvider),
    supabase: ref.watch(supabaseClientProvider),
  );
});