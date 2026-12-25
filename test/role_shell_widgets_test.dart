import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/sync/application/sync_queue_providers.dart';
import 'package:rawdat_al_quran/core/widgets/role_shell_scaffold.dart';
import 'package:rawdat_al_quran/core/widgets/sync_status_badge.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';

Widget _wrapRtl(Widget child) {
  return ProviderScope(
    overrides: [
      syncBadgeStatusProvider.overrideWith(
        (ref) => Stream.value(SyncBadgeStatus.synced),
      ),
    ],
    child: MaterialApp(
      locale: const Locale('ar', 'DZ'),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: child,
      ),
    ),
  );
}

void main() {
  group('SyncStatusBadge', () {
    testWidgets('renders all three sync states', (tester) async {
      await tester.pumpWidget(
          _wrapRtl(const SyncStatusBadge(status: SyncBadgeStatus.synced)));
      expect(find.text('تمت'), findsOneWidget);

      await tester.pumpWidget(
          _wrapRtl(const SyncStatusBadge(status: SyncBadgeStatus.pending)));
      expect(find.text('انتظار'), findsOneWidget);

      await tester.pumpWidget(
          _wrapRtl(const SyncStatusBadge(status: SyncBadgeStatus.failed)));
      expect(find.text('تعذرت'), findsOneWidget);
    });
  });

  group('RoleShellScaffold', () {
    testWidgets('admin and main_supervisor have 5 exact destinations',
        (tester) async {
      for (final role in [UserRole.admin, UserRole.mainSupervisor]) {
        await tester.pumpWidget(
          _wrapRtl(
            RoleShellScaffold(
              role: role,
              title: 'الرئيسية',
              currentIndex: 0,
              onDestinationSelected: (_) {},
              body: const SizedBox(),
            ),
          ),
        );

        expect(find.byType(NavigationDestination), findsNWidgets(5));
        expect(find.text('الرئيسية'), findsWidgets);
        expect(find.text('الطلبة'), findsOneWidget);
        expect(find.text('الأفواج'), findsOneWidget);
        expect(find.text('المؤطرون والمشرفون'), findsOneWidget);
        expect(find.text('المزيد'), findsOneWidget);
      }
    });

    testWidgets('secondary_supervisor has 5 exact destinations',
        (tester) async {
      await tester.pumpWidget(
        _wrapRtl(
          RoleShellScaffold(
            role: UserRole.secondarySupervisor,
            title: 'الرئيسية',
            currentIndex: 3,
            onDestinationSelected: (_) {},
            body: const SizedBox(),
          ),
        ),
      );

      expect(find.byType(NavigationDestination), findsNWidgets(5));
      expect(find.text('الجدول'), findsOneWidget);
      expect(find.text('المؤطرون والمشرفون'), findsNothing);
    });

    testWidgets('instructor has 5 exact destinations and triggers selection',
        (tester) async {
      var selected = 0;
      await tester.pumpWidget(
        _wrapRtl(
          RoleShellScaffold(
            role: UserRole.instructor,
            title: 'الرئيسية',
            currentIndex: 0,
            onDestinationSelected: (i) => selected = i,
            body: const SizedBox(),
          ),
        ),
      );

      expect(find.byType(NavigationDestination), findsNWidgets(5));
      expect(find.text('أفواجي'), findsOneWidget);
      expect(find.text('الإعلانات'), findsOneWidget);
      expect(find.text('الطلبة'), findsNothing);

      await tester.tap(find.text('أفواجي'));
      expect(selected, 1);
    });
  });
}
