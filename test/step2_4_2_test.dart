import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_common_ffi.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/services/contact_links_service.dart';
import 'package:rawdat_al_quran/features/account/presentation/change_password_screen.dart';
import 'package:rawdat_al_quran/features/account/presentation/contact_us_screen.dart';
import 'package:rawdat_al_quran/features/account/presentation/my_account_screen.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';

class _FakeAccountAuthRepo extends AuthRepository {
  _FakeAccountAuthRepo({this.changePasswordResult})
      : super(supabase: null, localDatabase: LocalDatabase.instance);

  final String? changePasswordResult;
  int changePasswordCalls = 0;

  @override
  Future<AuthState> restoreSession() async {
    return AuthState.authenticated(
      UserProfile(
        id: 'a0000001-0000-0000-0000-000000000001',
        username: 'test_admin',
        fullName: 'أدمن المدرسة',
        role: UserRole.admin,
        isActive: true,
        sessionVersion: 1,
        updatedAt: DateTime.utc(2026, 12, 18),
      ),
    );
  }

  @override
  Future<String?> changePassword(String newPassword) async {
    changePasswordCalls++;
    return changePasswordResult;
  }
}

class _FakeContactService extends ContactLinksService {
  _FakeContactService(this._result)
      : super(supabase: null, localDatabase: LocalDatabase.instance);

  final ContactLinksData _result;

  @override
  Future<ContactLinksData> fetchContactLinks() async => _result;
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Step 2.4.2 Account & Contact Screens', () {
    testWidgets('MyAccountScreen displays read-only profile fields',
        (tester) async {
      final repo = _FakeAccountAuthRepo();
      final container = ProviderContainer(
        overrides: [authRepositoryProvider.overrideWithValue(repo)],
      );
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Directionality(
                textDirection: TextDirection.rtl, child: MyAccountScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('أدمن المدرسة'), findsOneWidget);
      expect(find.text('test_admin'), findsOneWidget);
      expect(find.text('نشط'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets(
        'ChangePasswordScreen validates mismatch and calls changePassword',
        (tester) async {
      final repo = _FakeAccountAuthRepo(changePasswordResult: null);
      final container = ProviderContainer(
        overrides: [authRepositoryProvider.overrideWithValue(repo)],
      );
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Directionality(
                textDirection: TextDirection.rtl,
                child: ChangePasswordScreen()),
          ),
        ),
      );

      await tester.enterText(find.byType(TextFormField).at(0), '123456');
      await tester.enterText(find.byType(TextFormField).at(1), '654321');
      await tester.tap(find.text('حفظ كلمة المرور'));
      await tester.pump();
      expect(find.text('كلمتا المرور غير متطابقتين'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).at(1), '123456');
      await tester.tap(find.text('حفظ كلمة المرور'));
      await tester.pumpAndSettle();
      expect(repo.changePasswordCalls, 1);
      expect(find.text('تم تغيير كلمة المرور بنجاح.'), findsOneWidget);
    });

    testWidgets('ContactUsScreen displays cached banner and opens valid URL',
        (tester) async {
      String? openedUrl;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            contactLinksServiceProvider.overrideWithValue(
              _FakeContactService(
                const ContactLinksData(
                  mosquePageUrl: 'https://mosque.example.com',
                  mosqueLabel: 'صفحة المسجد',
                  developerLinks: [
                    DeveloperLink(
                        label: 'المطور', url: 'https://dev.example.com')
                  ],
                  isFromCache: true,
                ),
              ),
            ),
          ],
          child: MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: ContactUsScreen(
                onOpenUrl: (u) async => openedUrl = u,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('يتم عرض نسخة محفوظة محلياً لعدم توفر اتصال بالخادم.'),
          findsOneWidget);
      await tester.tap(find.text('صفحة المسجد'));
      expect(openedUrl, 'https://mosque.example.com');
    });

    testWidgets('ContactUsScreen rejects non-HTTP/HTTPS URLs', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            contactLinksServiceProvider.overrideWithValue(
              _FakeContactService(
                const ContactLinksData(
                  mosquePageUrl: 'javascript:alert(1)',
                  mosqueLabel: 'رابط غير صالح',
                  developerLinks: [],
                ),
              ),
            ),
          ],
          child: MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: ContactUsScreen(onOpenUrl: (_) async {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('رابط غير صالح'));
      await tester.pump();
      expect(find.text('الرابط غير صالح.'), findsOneWidget);
      expect(find.text('نسخ الرابط'), findsOneWidget);
    });

    testWidgets(
        'ContactUsScreen shows error message and copy option when launch fails',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            contactLinksServiceProvider.overrideWithValue(
              _FakeContactService(
                const ContactLinksData(
                  mosquePageUrl: 'https://fail.example.com',
                  mosqueLabel: 'رابط يفشل',
                  developerLinks: [],
                ),
              ),
            ),
          ],
          child: MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: ContactUsScreen(
                onOpenUrl: (_) async => throw Exception('launch failed'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('رابط يفشل'));
      await tester.pump();
      expect(find.text('تعذر فتح الرابط في المتصفح.'), findsOneWidget);
      expect(find.text('نسخ الرابط'), findsOneWidget);
    });

    testWidgets('ContactUsScreen displays error state with retry button',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            contactLinksServiceProvider.overrideWithValue(
              _FakeContactService(const ContactLinksData.error()),
            ),
          ],
          child: const MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: ContactUsScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('إعادة المحاولة'), findsOneWidget);
    });
  });
}
