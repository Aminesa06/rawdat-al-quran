import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/app/app.dart';
import 'support/test_app_update_override.dart';
import 'package:rawdat_al_quran/core/constants/app_constants.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  testWidgets('RawdatAlQuranApp renders foundation screen with school name', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appUpdateServiceOverride()],
        child: RawdatAlQuranApp(),
      ),
    );
    await tester.pump();

    expect(find.text(AppConstants.schoolName), findsWidgets);
  });
}
