import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/app/theme/app_colors.dart';
import 'package:rawdat_al_quran/app/theme/app_spacing.dart';
import 'package:rawdat_al_quran/core/constants/app_constants.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/services/quran_metadata_service.dart';

void main() {
  group('Phase 1 Foundation Verification', () {
    test('Design Tokens match Figma & Section 41.3', () {
      expect(AppColors.primary.toARGB32(), 0xFF1B3B4B);
      expect(AppColors.secondary.toARGB32(), 0xFF5F8A81);
      expect(AppColors.secondaryLight.toARGB32(), 0xFF8AAFA4);
      expect(AppColors.accent.toARGB32(), 0xFFC4A661);
      expect(AppColors.background.toARGB32(), 0xFFF6F6F2);
      expect(AppColors.surface.toARGB32(), 0xFFFFFFFF);
      expect(AppColors.border.toARGB32(), 0xFFE3E5DF);
      expect(AppColors.success.toARGB32(), 0xFF3D8B68);
      expect(AppColors.error.toARGB32(), 0xFFC04A4A);
      expect(AppColors.warning.toARGB32(), 0xFFD49538);

      expect(AppSpacing.minTouchTarget, 48.0);
      expect(AppSpacing.cardRadius, 12.0);
      expect(AppSpacing.screenMargin, 16.0);
    });

    test('SQLite initial schema includes sync_queue and core tables', () {
      final joined = LocalDatabase.initialSchemaStatements.join('\n');
      expect(joined, contains('CREATE TABLE IF NOT EXISTS sync_queue'));
      expect(joined, contains('CREATE TABLE IF NOT EXISTS local_students'));
      expect(joined, contains('CREATE TABLE IF NOT EXISTS local_attendance'));
      expect(joined, contains('CREATE TABLE IF NOT EXISTS local_memorization'));
      expect(joined, contains('CREATE TABLE IF NOT EXISTS local_ratings'));
    });

    test('Quran Warsh dataset has 114 surahs and 604 pages', () {
      final file = File(QuranMetadataService.assetPath);
      expect(file.existsSync(), isTrue);
      final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final dataset = QuranDataset.fromJson(json);

      expect(dataset.totalPages, AppConstants.quranTotalPages);
      expect(dataset.surahs.length, 114);
      expect(dataset.surahs.first.number, 1);
      expect(dataset.surahs.last.number, 114);
      expect(dataset.surahs.last.endPage, 604);
      expect(dataset.calculateProgressPercentage({1, 604}),
          closeTo(2 / 604 * 100, 0.001));
    });
  });
}
