import 'package:flutter/material.dart';

/// ألوان التطبيق الثابتة المستخرجة من الشعار الرسمي ومرجع تصميم Figma (القسم 41.3).
abstract final class AppColors {
  static const Color primary = Color(0xFF1B3B4B);
  static const Color secondary = Color(0xFF5F8A81);
  static const Color secondaryLight = Color(0xFF8AAFA4);
  static const Color accent = Color(0xFFC4A661);

  static const Color background = Color(0xFFF6F6F2);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFE3E5DF);

  static const Color textPrimary = Color(0xFF1B3B4B);
  static const Color textSecondary = Color(0xFF5C6F6B);

  static const Color success = Color(0xFF3D8B68);
  static const Color error = Color(0xFFC04A4A);
  static const Color warning = Color(0xFFD49538);
}
