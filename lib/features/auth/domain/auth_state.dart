import 'user_profile.dart';

enum AuthStatus {
  initial,
  checking,
  unauthenticated,
  authenticated,
  disabled,
  sessionExpired,
}

class AuthState {
  const AuthState({
    required this.status,
    this.profile,
    this.errorMessage,
    this.isOfflineSession = false,
  });

  const AuthState.initial() : this(status: AuthStatus.initial);

  const AuthState.checking() : this(status: AuthStatus.checking);

  const AuthState.unauthenticated({String? errorMessage})
      : this(status: AuthStatus.unauthenticated, errorMessage: errorMessage);

  const AuthState.authenticated(
    UserProfile profile, {
    bool isOfflineSession = false,
  }) : this(
          status: AuthStatus.authenticated,
          profile: profile,
          isOfflineSession: isOfflineSession,
        );

  const AuthState.disabled({String? errorMessage})
      : this(
          status: AuthStatus.disabled,
          errorMessage: errorMessage ?? 'تم تعطيل هذا الحساب من قِبل الإدارة.',
        );

  const AuthState.sessionExpired({String? errorMessage})
      : this(
          status: AuthStatus.sessionExpired,
          errorMessage: errorMessage ?? 'انتهت صلاحية الجلسة، يرجى تسجيل الدخول مجدداً.',
        );

  final AuthStatus status;
  final UserProfile? profile;
  final String? errorMessage;
  final bool isOfflineSession;
}
