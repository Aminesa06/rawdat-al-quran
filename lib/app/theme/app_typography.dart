import 'package:flutter/material.dart';
import 'app_colors.dart';

/// أنماط النصوص المعتمدة بخط IBM Plex Sans Arabic من مرجع تصميم Figma.
abstract final class AppTypography {
  @visibleForTesting
  static bool useSystemFontForTesting = false;

  static TextStyle _base(double size, double height, FontWeight weight, Color color) {
    if (useSystemFontForTesting) {
      return TextStyle(
        fontSize: size,
        height: height / size,
        fontWeight: weight,
        color: color,
      );
    }
   return TextStyle(
     fontFamily: 'IBMPlexSansArabic',
      fontSize: size,
      height: height / size,
      fontWeight: weight,
      color: color,
    );
  }

  /// عنوان بارز: 24 / 32
  static TextStyle get display => _base(24, 32, FontWeight.w700, AppColors.textPrimary);

  /// عنوان شاشة: 22 / 30
  static TextStyle get screenTitle => _base(22, 30, FontWeight.w700, AppColors.textPrimary);

  /// عنوان شريط: 20 / 28
  static TextStyle get appBarTitle => _base(20, 28, FontWeight.w700, AppColors.textPrimary);

  /// عنوان قسم: 18 / 26
  static TextStyle get sectionTitle => _base(18, 26, FontWeight.w600, AppColors.textPrimary);

  /// متن: 16 / 24
  static TextStyle get body => _base(16, 24, FontWeight.w400, AppColors.textPrimary);

  /// متن متوسط: 16 / 24
  static TextStyle get bodyMedium => _base(16, 24, FontWeight.w500, AppColors.textPrimary);

  /// متن مؤكّد: 16 / 24
  static TextStyle get bodyBold => _base(16, 24, FontWeight.w700, AppColors.textPrimary);

  /// ثانوي: 14 / 22
  static TextStyle get secondary => _base(14, 22, FontWeight.w400, AppColors.textSecondary);

  /// تسمية: 14 / 22
  static TextStyle get label => _base(14, 22, FontWeight.w500, AppColors.textPrimary);

  /// تسمية مؤكّدة: 14 / 22
  static TextStyle get labelBold => _base(14, 22, FontWeight.w700, AppColors.textPrimary);
}
