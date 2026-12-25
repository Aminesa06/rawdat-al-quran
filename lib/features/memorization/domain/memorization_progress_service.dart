import '../data/quran_warsh_service.dart';
import 'memorization_record.dart';

class QuranPosition {
  const QuranPosition({
    required this.surahNumber,
    required this.surahName,
    required this.ayahNumber,
    required this.pageNumber,
  });

  final int surahNumber;
  final String surahName;
  final int ayahNumber;
  final int pageNumber;
}

class MemorizationProgress {
  const MemorizationProgress({
    required this.memorizedAyahs,
    required this.totalAyahs,
    required this.progressRatio,
    this.memorizedPages = 0,
    this.totalPages = 604,
    this.memorizedHizbs = 0,
    this.memorizedJuzs = 0,
    this.farthestPosition,
  });

  final int memorizedAyahs;
  final int totalAyahs;
  final double progressRatio;
  final int memorizedPages;
  final int totalPages;
  final int memorizedHizbs;
  final int memorizedJuzs;
  final QuranPosition? farthestPosition;

  double get progressPercentage => progressRatio * 100.0;
}

class MemorizationProgressService {
  const MemorizationProgressService();

  /// حساب التقدم القرآني الإجمالي للطالب انطلاقاً من سجلات الحفظ وبيانات القرآن.
  MemorizationProgress calculate({
    required List<MemorizationRecord> records,
    required QuranWarshData quranData,
  }) {
    final totalAyahs = quranData.surahs.fold<int>(
      0,
      (sum, surah) => sum + surah.ayahCount,
    );

    if (records.isEmpty || totalAyahs == 0) {
      return MemorizationProgress(
        memorizedAyahs: 0,
        totalAyahs: totalAyahs,
        progressRatio: 0.0,
        totalPages: quranData.totalPages,
      );
    }

    QuranPosition? farthestPosition;
    QuranSurahInfo? farthestSurah;
    var farthestAyah = 0;

    for (final record in records) {
      final surah = quranData.getSurahByNumber(record.surahNumber);
      if (surah == null || surah.number < 2) continue;
      if (record.ayahFrom < 1 || record.ayahTo < record.ayahFrom) continue;

      final clampedTo =
          record.ayahTo > surah.ayahCount ? surah.ayahCount : record.ayahTo;
      if (record.ayahFrom > clampedTo) continue;

      final isFarther = farthestSurah == null ||
          surah.number < farthestSurah.number ||
          (surah.number == farthestSurah.number && clampedTo > farthestAyah);
      if (!isFarther) continue;
      farthestSurah = surah;
      farthestAyah = clampedTo;
      final posPage = quranData.getPageForAyah(surah.number, clampedTo) ??
          record.pageNumber;
      farthestPosition = QuranPosition(
        surahNumber: surah.number,
        surahName: surah.nameAr,
        ayahNumber: clampedTo,
        pageNumber: posPage,
      );
    }

    if (farthestSurah == null) {
      return MemorizationProgress(
        memorizedAyahs: 0,
        totalAyahs: totalAyahs,
        progressRatio: 0.0,
        totalPages: quranData.totalPages,
      );
    }

    final memorizedPages = <int>{};
    final memorizedHizbs = <int>{};
    final memorizedJuzs = <int>{};
    var memorizedAyahs = 0;

    void addRange(QuranSurahInfo surah, int from, int to) {
      for (var ayah = from; ayah <= to; ayah++) {
        memorizedAyahs++;
        final page = quranData.getPageForAyah(surah.number, ayah);
        if (page == null) continue;
        memorizedPages.add(page);
        final pageInfo = quranData.getPageInfo(page);
        if (pageInfo != null) {
          memorizedHizbs.add(pageInfo.hizb);
          memorizedJuzs.add(pageInfo.juz);
        }
      }
    }

    for (final surah in quranData.surahs) {
      if (surah.number > farthestSurah.number) {
        addRange(surah, 1, surah.ayahCount);
      } else if (surah.number == farthestSurah.number) {
        addRange(surah, 1, farthestAyah);
      }
    }

    final ratio = (memorizedAyahs / totalAyahs).clamp(0.0, 1.0);

    return MemorizationProgress(
      memorizedAyahs: memorizedAyahs,
      totalAyahs: totalAyahs,
      progressRatio: ratio,
      memorizedPages: memorizedPages.length,
      totalPages: quranData.totalPages,
      memorizedHizbs: memorizedHizbs.length,
      memorizedJuzs: memorizedJuzs.length,
      farthestPosition: farthestPosition,
    );
  }
}
