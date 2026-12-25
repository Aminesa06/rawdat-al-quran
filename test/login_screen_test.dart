import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';
import 'package:rawdat_al_quran/features/auth/presentation/login_screen.dart';

class _FakeAuthRepository extends AuthRepository {
  _FakeAuthRepository({required this.onSignIn})
      : super(supabase: null, localDatabase: LocalDatabase.instance);

  final Future<AuthState> Function(String username, String password) onSignIn;

  @override
  Future<AuthState> signIn({
    required String username,
    required String password,
  }) {
    return onSignIn(username, password);
  }
}

Widget _buildTestApp(AuthRepository repo) {
  return ProviderScope(
    overrides: [
      authRepositoryProvider.overrideWithValue(repo),
    ],
    child: const MaterialApp(
      locale: Locale('ar', 'DZ'),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: LoginScreen(),
      ),
    ),
  );
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('LoginScreen Step 2.2.2', () {
    testWidgets('renders required UI elements without self-registration',
        (tester) async {
      final repo = _FakeAuthRepository(
        onSignIn: (_, __) async => const AuthState.unauthenticated(),
      );
      await tester.pumpWidget(_buildTestApp(repo));

      expect(find.text('تسجيل الدخول'), findsWidgets);
      expect(find.text('اسم المستخدم'), findsOneWidget);
      expect(find.text('كلمة المرور'), findsOneWidget);
      expect(
        find.text('نسيت كلمة المرور؟ تواصل مع المعلم خالد غادة'),
        findsOneWidget,
      );
    });

    testWidgets('validates empty fields', (tester) async {
      final repo = _FakeAuthRepository(
        onSignIn: (_, __) async => const AuthState.unauthenticated(),
      );
      await tester.pumpWidget(_buildTestApp(repo));

      await tester.tap(find.widgetWithText(ElevatedButton, 'تسجيل الدخول'));
      await tester.pump();

      expect(find.text('يرجى إدخال اسم المستخدم'), findsOneWidget);
      expect(find.text('يرجى إدخال كلمة المرور'), findsOneWidget);
    });

    testWidgets('toggles password visibility', (tester) async {
      final repo = _FakeAuthRepository(
        onSignIn: (_, __) async => const AuthState.unauthenticated(),
      );
      await tester.pumpWidget(_buildTestApp(repo));

      expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);
      await tester.tap(find.byIcon(Icons.visibility_outlined));
      await tester.pump();
      expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
    });

    testWidgets('shows loading indicator and prevents duplicate taps',
        (tester) async {
      final completer = Completer<AuthState>();
      var calls = 0;
      final repo = _FakeAuthRepository(
        onSignIn: (_, __) {
          calls++;
          return completer.future;
        },
      );
      await tester.pumpWidget(_buildTestApp(repo));

      await tester.enterText(find.byType(TextFormField).at(0), 'ahmed');
      await tester.enterText(find.byType(TextFormField).at(1), 'secret123');

      debugPrint('DEBUG login: before login button tap');
      await tester.tap(find.byType(ElevatedButton));
      debugPrint('DEBUG login: after login button tap');
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      debugPrint('DEBUG login: before second login button tap');
      await tester.tap(find.byType(ElevatedButton));
      debugPrint('DEBUG login: after second login button tap');
      await tester.pump();
      expect(calls, 1);

      debugPrint('DEBUG login: before Completer.complete');
      completer.complete(const AuthState.unauthenticated(
          errorMessage: 'بيانات الدخول غير صحيحة.'));
      debugPrint('DEBUG login: after Completer.complete');
      debugPrint('DEBUG login test 4: before pumpAndSettle');
      await tester.pumpAndSettle();
      debugPrint('DEBUG login test 4: after pumpAndSettle');
      expect(find.text('بيانات الدخول غير صحيحة.'), findsOneWidget);
      expect(find.text('ahmed'), findsOneWidget);
    });

    testWidgets('shows disabled account and offline error messages',
        (tester) async {
      final repo = _FakeAuthRepository(
        onSignIn: (u, _) async {
          if (u == 'disabled_user') {
            return const AuthState.disabled();
          }
          return const AuthState.unauthenticated(
            errorMessage: 'لا يوجد اتصال بالإنترنت لتسجيل الدخول.',
          );
        },
      );
      await tester.pumpWidget(_buildTestApp(repo));

      await tester.enterText(find.byType(TextFormField).at(0), 'disabled_user');
      await tester.enterText(find.byType(TextFormField).at(1), 'pass');
      debugPrint('DEBUG login test 5: before disabled account button tap');
      await tester.tap(find.byType(ElevatedButton));
      debugPrint('DEBUG login test 5: after disabled account button tap');
      debugPrint('DEBUG login test 5: before first pumpAndSettle');
      await tester.pumpAndSettle();
      debugPrint('DEBUG login test 5: after first pumpAndSettle');
      expect(find.text('تم تعطيل هذا الحساب من قِبل الإدارة.'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).at(0), 'offline_user');
      debugPrint('DEBUG login test 5: before offline account button tap');
      await tester.tap(find.byType(ElevatedButton));
      debugPrint('DEBUG login test 5: after offline account button tap');
      debugPrint('DEBUG login test 5: before second pumpAndSettle');
      await tester.pumpAndSettle();
      debugPrint('DEBUG login test 5: after second pumpAndSettle');
      expect(
          find.text('لا يوجد اتصال بالإنترنت لتسجيل الدخول.'), findsOneWidget);
    });
  });
}
