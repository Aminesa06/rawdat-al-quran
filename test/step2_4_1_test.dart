import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/services/contact_links_service.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';

class _FakePasswordAuthRepo extends AuthRepository {
  _FakePasswordAuthRepo({required this.onChangePassword})
      : super(supabase: null, localDatabase: LocalDatabase.instance);

  final Future<String?> Function(String newPassword) onChangePassword;

  @override
  Future<AuthState> restoreSession() async {
    return AuthState.authenticated(
      UserProfile(
        id: 'a0000001-0000-0000-0000-000000000001',
        username: 'admin',
        fullName: 'الأدمن',
        role: UserRole.admin,
        isActive: true,
        sessionVersion: 1,
        updatedAt: DateTime.utc(2026, 12, 18),
      ),
    );
  }

  @override
  Future<String?> changePassword(String newPassword) =>
      onChangePassword(newPassword);
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Step 2.4.1 changePassword', () {
    test('succeeds and preserves authenticated session', () async {
      final repo = _FakePasswordAuthRepo(onChangePassword: (_) async => null);
      final controller = AuthController(repo);
      await controller.restoreSession();
      expect(controller.state.status, AuthStatus.authenticated);

      final err = await controller.changePassword('NewStrongPass123');
      expect(err, isNull);
      expect(controller.state.status, AuthStatus.authenticated);
    });

    test('returns offline error without leaking password', () async {
      const secret = 'SuperSecretPass999';
      final repo = _FakePasswordAuthRepo(
        onChangePassword: (_) async =>
            'لا يوجد اتصال بالإنترنت لتغيير كلمة المرور.',
      );
      final controller = AuthController(repo);
      await controller.restoreSession();

      final err = await controller.changePassword(secret);
      expect(err, isNotNull);
      expect(err, isNot(contains(secret)));
      expect(controller.state.status, AuthStatus.authenticated);
    });
  });

  group('Step 2.4.1 ContactLinksService', () {
    test('fetches remote links and caches them', () async {
      ContactLinksData? cached;
      final service = ContactLinksService(
        supabase: null,
        localDatabase: LocalDatabase.instance,
        remoteFetcher: () async => {
          'mosque_page_url': 'https://example.com/mosque',
          'mosque_label': 'صفحة المسجد',
          'developer_links': [
            {'label': 'المطور', 'url': 'https://example.com/dev'},
          ],
        },
        cacheWriter: (d) async => cached = d,
        cacheReader: () async => cached,
      );

      final res = await service.fetchContactLinks();
      expect(res.hasError, isFalse);
      expect(res.isFromCache, isFalse);
      expect(res.mosquePageUrl, 'https://example.com/mosque');
      expect(res.developerLinks.length, 1);
      expect(cached, isNotNull);
    });

    test('returns cached data on timeout or server failure', () async {
      const cachedData = ContactLinksData(
        mosquePageUrl: 'https://cached.example.com',
        mosqueLabel: 'المسجد',
        developerLinks: [],
        isFromCache: true,
      );

      final timeoutService = ContactLinksService(
        supabase: null,
        localDatabase: LocalDatabase.instance,
        remoteFetcher: () =>
            Future.delayed(const Duration(seconds: 6), () => null),
        cacheWriter: (_) async {},
        cacheReader: () async => cachedData,
      );

      final resTimeout = await timeoutService.fetchContactLinks();
      expect(resTimeout.hasError, isFalse);
      expect(resTimeout.isFromCache, isTrue);
      expect(resTimeout.mosquePageUrl, 'https://cached.example.com');

      final failService = ContactLinksService(
        supabase: null,
        localDatabase: LocalDatabase.instance,
        remoteFetcher: () => throw const SocketException('offline'),
        cacheWriter: (_) async {},
        cacheReader: () async => cachedData,
      );

      final resFail = await failService.fetchContactLinks();
      expect(resFail.hasError, isFalse);
      expect(resFail.isFromCache, isTrue);
    });

    test('returns error when remote fails/times out and no cache exists',
        () async {
      final service = ContactLinksService(
        supabase: null,
        localDatabase: LocalDatabase.instance,
        remoteFetcher: () => throw TimeoutException('timeout'),
        cacheWriter: (_) async {},
        cacheReader: () async => null,
      );

      final res = await service.fetchContactLinks();
      expect(res.hasError, isTrue);
    });
  });
}
