/// Supabase client configuration for local builds.
/// Replace these placeholders with the publishable project values, or override
/// them with --dart-define=SUPABASE_URL=... and --dart-define=SUPABASE_ANON_KEY=....
abstract final class SupabaseConfig {
  static const String url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://qsjuyntdeleftzbbrzhu.supabase.co',
  );

  static const String anonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_7o5wUtTy1BTt6toYzUcO_w_W1_0iJBZ',
  );
}
