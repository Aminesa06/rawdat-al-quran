import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/features/memorization/data/quran_warsh_service.dart';
import 'package:rawdat_al_quran/features/memorization/domain/memorization_progress_service.dart';
import 'package:rawdat_al_quran/features/memorization/domain/memorization_record.dart';

MemorizationRecord _rec({
  required String id,
  required int surah,
  required int from,
  required int to,
}) =>
    MemorizationRecord(
      id: id,
      sessionId: 'sess-1',
      studentId: 'stu-1',
      surahNumber: surah,
      ayahFrom: from,
      ayahTo: to,
      pageNumber: 604,
      recordedBy: 'u-1',
      recordedAtDevice: DateTime.utc(2026, 12, 18, 9, 0),
    );

void main() {
  late QuranWarshData quranData;
  const service = MemorizationProgressService();

  setUpAll(() async {
    final quranService = QuranWarshService(
      assetLoader: () =>
          File('assets/quran/quran_warsh_604.json').readAsString(),
    );
    quranData = await quranService.load();
  });

  group('Step 5.2-G MemorizationProgressService', () {
    test('returns 0 progress for empty records', () {
      final result = service.calculate(records: const [], quranData: quranData);

      expect(result.memorizedAyahs, 0);
      expect(result.totalAyahs, greaterThan(6000));
      expect(result.progressRatio, 0.0);
      expect(result.progressPercentage, 0.0);
    });

    test('deduplicates overlapping and repeated ayah ranges', () {
      final records = [
        _rec(id: 'm1', surah: 114, from: 1, to: 4),
        _rec(id: 'm2', surah: 114, from: 3, to: 6), // overlaps 3, 4
        _rec(id: 'm3', surah: 114, from: 1, to: 6), // duplicate
      ];

      final result = service.calculate(records: records, quranData: quranData);

      expect(result.memorizedAyahs, 6);
      expect(
        result.progressRatio,
        closeTo(6 / result.totalAyahs, 1e-9),
      );
    });

    test('counts all surahs before the farthest recorded surah', () {
      final records = [
        _rec(id: 'm1', surah: 114, from: 1, to: 6), // 6 ayahs
        _rec(id: 'm2', surah: 112, from: 1, to: 4), // 4 ayahs
      ];

      final result = service.calculate(records: records, quranData: quranData);

      final expected = quranData.surahs
          .where((surah) => surah.number > 112)
          .fold<int>(4, (sum, surah) => sum + surah.ayahCount);
      expect(result.memorizedAyahs, expected);
      expect(result.progressPercentage,
          closeTo((expected / result.totalAyahs) * 100, 1e-6));
    });

    test('safely ignores invalid surah numbers and invalid ayah ranges', () {
      final records = [
        _rec(id: 'm-invalid-surah', surah: 999, from: 1, to: 5),
        _rec(id: 'm-fatiha', surah: 1, from: 1, to: 7),
        _rec(id: 'm-reversed', surah: 114, from: 5, to: 2),
        _rec(id: 'm-valid', surah: 112, from: 1, to: 4),
      ];

      final result = service.calculate(records: records, quranData: quranData);

      final expected = quranData.surahs
          .where((surah) => surah.number > 112)
          .fold<int>(4, (sum, surah) => sum + surah.ayahCount);
      expect(result.memorizedAyahs, expected);
    });

    test(
        'totalAyahs includes all 114 surahs including Al-Fatiha while memorizationOrderSurahs keeps 114..2',
        () {
      final result = service.calculate(records: const [], quranData: quranData);
      final expectedTotal =
          quranData.surahs.fold<int>(0, (sum, s) => sum + s.ayahCount);

      expect(result.totalAyahs, expectedTotal);
      expect(result.totalAyahs, quranData.totalAyahs);
      expect(quranData.memorizationOrderSurahs.first.number, 114);
      expect(quranData.memorizationOrderSurahs.last.number, 2);
      expect(
          quranData.memorizationOrderSurahs.any((s) => s.number == 1), isFalse);
      expect(result.memorizedPages, 0);
      expect(result.memorizedHizbs, 0);
      expect(result.memorizedJuzs, 0);
      expect(result.farthestPosition, isNull);
    });

    test(
        'calculates unique pages, hizbs, juzs, and farthest position in descending order',
        () {
      final records = [
        _rec(id: 'm1', surah: 114, from: 1, to: 6), // page 604, juz 30, hizb 60
        _rec(id: 'm2', surah: 112, from: 1, to: 4), // page 604, juz 30, hizb 60
        _rec(
            id: 'm3', surah: 78, from: 1, to: 10), // farther towards Al-Baqarah
      ];

      final result = service.calculate(records: records, quranData: quranData);

      final expected = quranData.surahs
          .where((surah) => surah.number > 78)
          .fold<int>(10, (sum, surah) => sum + surah.ayahCount);
      expect(result.memorizedAyahs, expected);
      expect(result.memorizedPages, greaterThan(2));
      expect(result.totalPages, 604);
      expect(result.memorizedHizbs, greaterThan(1));
      expect(result.memorizedJuzs, 1);
      expect(result.farthestPosition, isNotNull);
      expect(result.farthestPosition!.surahNumber, 78);
      expect(result.farthestPosition!.ayahNumber, 10);
    });
  });
}
