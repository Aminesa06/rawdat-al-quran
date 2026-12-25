import 'dart:convert';
import 'package:flutter/services.dart';
import '../constants/app_constants.dart';

class QuranSurahMeta {
  const QuranSurahMeta({
    required this.number,
    required this.nameAr,
    required this.ayahCount,
    required this.startPage,
    required this.endPage,
  });

  final int number;
  final String nameAr;
  final int ayahCount;
  final int startPage;
  final int endPage;

  factory QuranSurahMeta.fromJson(Map<String, dynamic> json) {
    return QuranSurahMeta(
      number: json['number'] as int,
      nameAr: json['name_ar'] as String,
      ayahCount: json['ayah_count'] as int,
      startPage: json['start_page'] as int,
      endPage: json['end_page'] as int,
    );
  }
}

class QuranDataset {
  const QuranDataset({
    required this.source,
    required this.version,
    required this.riwaya,
    required this.totalPages,
    required this.surahs,
  });

  final String source;
  final String version;
  final String riwaya;
  final int totalPages;
  final List<QuranSurahMeta> surahs;

  factory QuranDataset.fromJson(Map<String, dynamic> json) {
    final surahList = (json['surahs'] as List<dynamic>)
        .map((e) => QuranSurahMeta.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);

    return QuranDataset(
      source: json['source'] as String,
      version: json['version'] as String,
      riwaya: json['riwaya'] as String,
      totalPages: json['total_pages'] as int,
      surahs: surahList,
    );
  }

  /// يحسب نسبة التقدم من كامل المصحف (604 صفحات) مع احتساب الفاتحة،
  /// وترتيب الحفظ التنازلي من سورة الناس إلى سورة البقرة (القسم 40.2).
  double calculateProgressPercentage(Set<int> memorizedPages) {
    if (memorizedPages.isEmpty) return 0.0;
    final validPages = memorizedPages.where((p) => p >= 1 && p <= totalPages).length;
    return (validPages / AppConstants.quranTotalPages) * 100.0;
  }
}

class QuranMetadataService {
  static const String assetPath = 'assets/quran/quran_warsh_604.json';

  Future<QuranDataset> loadDataset() async {
    final raw = await rootBundle.loadString(assetPath);
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return QuranDataset.fromJson(decoded);
  }
}
