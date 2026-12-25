/// ثوابت التطبيق الرسمية لمدرسة روضة القرآن.
abstract final class AppConstants {
  static const String schoolName = 'مدرسة روضة القرآن';
  static const String schoolSubtitle = 'التابعة لمسجد مصعب بن عمير';
  static const String dedication = 'صدقة جارية للشيخ موسى عڨاڨنة رحمه الله';
  static const String fullSchoolTitle = '$schoolName ($dedication)';

  static const int quranTotalPages = 604;
  static const String quranRiwaya = 'ورش عن نافع';

  /// تُمرّر عبر --dart-define عند البناء ولا تُخزّن أي مفاتيح سرية (Service Role) في التطبيق.
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
}
