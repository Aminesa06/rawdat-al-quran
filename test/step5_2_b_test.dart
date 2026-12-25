import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/features/memorization/data/quran_warsh_service.dart';

void main() {
  Future<String> loadRealJson() =>
      File('assets/quran/quran_warsh_604.json').readAsString();

  group('Step 5.2-B QuranWarshService', () {
    test('loads real Quran Warsh JSON with 114 surahs and 604 pages', () async {
      final service = QuranWarshService(assetLoader: loadRealJson);
      final data = await service.load();

      expect(data.riwaya, 'Warsh');
      expect(data.totalSurahs, 114);
      expect(data.surahs, hasLength(114));
      expect(data.totalPages, 604);
      expect(data.pages, hasLength(604));
    });

    test('finds surah by number and retains Al-Fatiha in original data',
        () async {
      final service = QuranWarshService(assetLoader: loadRealJson);
      final data = await service.load();

      final fatiha = data.getSurahByNumber(1);
      expect(fatiha, isNotNull);
      expect(fatiha!.nameAr, 'الفاتحة');
      expect(fatiha.ayahCount, 7);

      final baqarah = data.getSurahByNumber(2);
      expect(baqarah, isNotNull);
      expect(baqarah!.nameAr, 'البقرة');
      expect(baqarah.ayahCount, 285);
    });

    test('resolves page number for valid surah and ayah', () async {
      final service = QuranWarshService(assetLoader: loadRealJson);
      final data = await service.load();

      expect(data.getPageForAyah(1, 1), 1);
      expect(data.getPageForAyah(2, 1), 2);
      expect(data.getPageForAyah(2, 5), 3);

      final page604 = data.getPageInfo(604);
      expect(page604, isNotNull);
      expect(page604!.lastSurah, 114);
    });

    test(
        'provides descending memorization order from An-Nas (114) to Al-Baqarah (2)',
        () async {
      final service = QuranWarshService(assetLoader: loadRealJson);
      final data = await service.load();

      final order = data.memorizationOrderSurahs;
      expect(order, hasLength(113));
      expect(order.first.number, 114);
      expect(order.last.number, 2);
      expect(order.any((s) => s.number == 1), isFalse);
    });

    test('returns null for invalid surah or ayah numbers', () async {
      final service = QuranWarshService(assetLoader: loadRealJson);
      final data = await service.load();

      expect(data.getSurahByNumber(0), isNull);
      expect(data.getSurahByNumber(115), isNull);
      expect(data.getPageForAyah(1, 0), isNull);
      expect(data.getPageForAyah(1, 8), isNull);
      expect(data.getPageForAyah(999, 1), isNull);
    });

    test('throws QuranWarshDataException on load or parse failure', () async {
      final failingLoaderService = QuranWarshService(
        assetLoader: () async => throw Exception('file missing'),
      );
      await expectLater(
        failingLoaderService.load(),
        throwsA(isA<QuranWarshDataException>()),
      );

      final invalidJsonService = QuranWarshService(
        assetLoader: () async => '{invalid-json',
      );
      await expectLater(
        invalidJsonService.load(),
        throwsA(isA<QuranWarshDataException>()),
      );
    });
  });
}
