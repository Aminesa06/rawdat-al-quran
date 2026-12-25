import 'dart:convert';
import 'package:flutter/services.dart';

class QuranWarshDataException implements Exception {
  const QuranWarshDataException(this.message);
  final String message;

  @override
  String toString() => message;
}

class QuranSurahInfo {
  const QuranSurahInfo({
    required this.number,
    required this.nameAr,
    required this.nameArTashkeel,
    required this.ayahCount,
    required this.startPage,
    required this.endPage,
  });

  final int number;
  final String nameAr;
  final String nameArTashkeel;
  final int ayahCount;
  final int startPage;
  final int endPage;

  factory QuranSurahInfo.fromJson(Map<String, dynamic> json) {
    return QuranSurahInfo(
      number: json['number'] as int,
      nameAr: json['name_ar'] as String,
      nameArTashkeel: json['name_ar_tashkeel'] as String,
      ayahCount: json['ayah_count'] as int,
      startPage: json['start_page'] as int,
      endPage: json['end_page'] as int,
    );
  }
}

class QuranPageInfo {
  const QuranPageInfo({
    required this.page,
    required this.firstSurah,
    required this.firstAyah,
    required this.lastSurah,
    required this.lastAyah,
    required this.juz,
    required this.hizb,
  });

  final int page;
  final int firstSurah;
  final int firstAyah;
  final int lastSurah;
  final int lastAyah;
  final int juz;
  final int hizb;

  factory QuranPageInfo.fromJson(Map<String, dynamic> json) {
    return QuranPageInfo(
      page: json['page'] as int,
      firstSurah: json['first_surah'] as int,
      firstAyah: json['first_ayah'] as int,
      lastSurah: json['last_surah'] as int,
      lastAyah: json['last_ayah'] as int,
      juz: json['juz'] as int,
      hizb: json['hizb'] as int,
    );
  }

  bool containsAyah(int surahNumber, int ayahNumber) {
    final afterStart = surahNumber > firstSurah ||
        (surahNumber == firstSurah && ayahNumber >= firstAyah);
    final beforeEnd = surahNumber < lastSurah ||
        (surahNumber == lastSurah && ayahNumber <= lastAyah);
    return afterStart && beforeEnd;
  }
}

class QuranWarshData {
  QuranWarshData({
    required this.riwaya,
    required this.totalPages,
    required this.totalAyahs,
    required this.totalSurahs,
    required List<QuranSurahInfo> surahs,
    required List<QuranPageInfo> pages,
  })  : surahs = List.unmodifiable(surahs),
        pages = List.unmodifiable(pages),
        _surahByNumber = {for (final s in surahs) s.number: s},
        _pageByNumber = {for (final p in pages) p.page: p};

  final String riwaya;
  final int totalPages;
  final int totalAyahs;
  final int totalSurahs;
  final List<QuranSurahInfo> surahs;
  final List<QuranPageInfo> pages;
  final Map<int, QuranSurahInfo> _surahByNumber;
  final Map<int, QuranPageInfo> _pageByNumber;

  /// ترتيب الحفظ التنازلي المعتمد من سورة الناس (114) إلى سورة البقرة (2).
  List<QuranSurahInfo> get memorizationOrderSurahs {
    final list = surahs.where((s) => s.number >= 2).toList()
      ..sort((a, b) => b.number.compareTo(a.number));
    return List.unmodifiable(list);
  }

  QuranSurahInfo? getSurahByNumber(int surahNumber) =>
      _surahByNumber[surahNumber];

  QuranPageInfo? getPageInfo(int pageNumber) => _pageByNumber[pageNumber];

  /// إرجاع رقم الصفحة لآية محددة، أو null إذا كان رقم السورة أو الآية غير صالح.
  int? getPageForAyah(int surahNumber, int ayahNumber) {
    final surah = _surahByNumber[surahNumber];
    if (surah == null || ayahNumber < 1 || ayahNumber > surah.ayahCount) {
      return null;
    }
    for (final page in pages) {
      if (page.containsAyah(surahNumber, ayahNumber)) {
        return page.page;
      }
    }
    return null;
  }
}

class QuranWarshService {
  QuranWarshService({
    Future<String> Function()? assetLoader,
  }) : _assetLoader = assetLoader;

  static const String assetPath = 'assets/quran/quran_warsh_604.json';
  final Future<String> Function()? _assetLoader;
  QuranWarshData? _cached;

  Future<QuranWarshData> load() async {
    if (_cached != null) return _cached!;

    final String raw;
    try {
      raw = _assetLoader != null
          ? await _assetLoader()
          : await rootBundle.loadString(assetPath);
    } catch (e) {
      throw QuranWarshDataException('تعذر تحميل ملف بيانات القرآن الكريم: $e');
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const QuranWarshDataException('بنية ملف القرآن غير صالحة.');
      }

      final rawSurahs = decoded['surahs'];
      final rawPages = decoded['pages'];
      if (rawSurahs is! List || rawPages is! List) {
        throw const QuranWarshDataException(
          'بيانات السور أو الصفحات مفقودة في ملف القرآن.',
        );
      }

      final surahs = rawSurahs
          .map((e) => QuranSurahInfo.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
      final pages = rawPages
          .map((e) => QuranPageInfo.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);

      final data = QuranWarshData(
        riwaya: decoded['riwaya'] as String? ?? 'Warsh',
        totalPages: decoded['total_pages'] as int? ?? pages.length,
        totalAyahs: decoded['total_ayahs'] as int? ?? 0,
        totalSurahs: decoded['total_surahs'] as int? ?? surahs.length,
        surahs: surahs,
        pages: pages,
      );
      _cached = data;
      return data;
    } on QuranWarshDataException {
      rethrow;
    } catch (e) {
      throw QuranWarshDataException('تعذر قراءة بيانات القرآن الكريم: $e');
    }
  }
}
