import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/app/theme/app_typography.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  AppTypography.useSystemFontForTesting = true;
  await testMain();
}
