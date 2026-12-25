import '../config/supabase_config.dart';

/// ثوابت التطبيق الرسمية لمدرسة روضة القرآن.
abstract final class AppConstants {
  static const String schoolName = 'مدرسة روضة القرآن';
  static const String schoolSubtitle = 'التابعة لمسجد مصعب بن عمير';
  static const String dedication = 'صدقة جارية للشيخ موسى عڨاڨنة رحمه الله';
  static const String fullSchoolTitle = '$schoolName ($dedication)';

  static const int quranTotalPages = 604;
  static const String quranRiwaya = 'ورش عن نافع';

  static const String supabaseUrl = SupabaseConfig.url;
  static const String supabaseAnonKey = SupabaseConfig.anonKey;
}
