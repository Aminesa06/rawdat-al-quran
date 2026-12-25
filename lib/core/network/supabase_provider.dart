import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../constants/app_constants.dart';

/// تهيئة Supabase باستخدام المفتاح العام (Anon Key) فقط.
/// لا يُسمح مطلقاً بتضمين Service Role Key داخل تطبيق Flutter.
Future<void> initSupabase() async {
  if (AppConstants.supabaseUrl.isEmpty || AppConstants.supabaseAnonKey.isEmpty) {
    return;
  }
  await Supabase.initialize(
    url: AppConstants.supabaseUrl,
    anonKey: AppConstants.supabaseAnonKey,
    authOptions: const FlutterAuthClientOptions(
      authFlowType: AuthFlowType.pkce,
    ),
  );
}

final isSupabaseConfiguredProvider = Provider<bool>((ref) {
  return AppConstants.supabaseUrl.isNotEmpty && AppConstants.supabaseAnonKey.isNotEmpty;
});

final supabaseClientProvider = Provider<SupabaseClient?>((ref) {
  final configured = ref.watch(isSupabaseConfiguredProvider);
  if (!configured) return null;
  return Supabase.instance.client;
});
