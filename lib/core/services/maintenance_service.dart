import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../database/local_database.dart';
import '../network/supabase_provider.dart';

class MaintenanceConfig {
  const MaintenanceConfig({
    required this.enabled,
    this.message = '',
    this.reason = '',
    this.expectedReturn,
    this.isFromCache = false,
    this.isKnown = true,
  });

  const MaintenanceConfig.unknownOffline()
      : enabled = false,
        message = '',
        reason = '',
        expectedReturn = null,
        isFromCache = true,
        isKnown = false;

  final bool enabled;
  final String message;
  final String reason;
  final String? expectedReturn;
  final bool isFromCache;
  final bool isKnown;

  factory MaintenanceConfig.fromJson(
    Map<String, dynamic> json, {
    bool isFromCache = false,
  }) {
    return MaintenanceConfig(
      enabled: json['enabled'] as bool? ?? false,
      message: json['message'] as String? ?? '',
      reason: json['reason'] as String? ?? '',
      expectedReturn: json['expected_return'] as String?,
      isFromCache: isFromCache,
      isKnown: true,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'enabled': enabled,
      'message': message,
      'reason': reason,
      'expected_return': expectedReturn,
    };
  }
}

class MaintenanceService {
  MaintenanceService({
    required SupabaseClient? supabase,
    required LocalDatabase localDatabase,
  })  : _supabase = supabase,
        _localDatabase = localDatabase;

  final SupabaseClient? _supabase;
  final LocalDatabase _localDatabase;

  static const String _settingsKey = 'maintenance_mode';

  Future<MaintenanceConfig> fetchMaintenanceStatus() async {
    final client = _supabase;
    if (client != null) {
      try {
        final row = await client
            .from('app_settings')
            .select('value')
            .eq('key', _settingsKey)
            .maybeSingle()
            .timeout(const Duration(seconds: 5));

        if (row != null && row['value'] is Map<String, dynamic>) {
          final config = MaintenanceConfig.fromJson(
            row['value'] as Map<String, dynamic>,
          );
          await _cacheConfig(config);
          return config;
        }
      } catch (_) {
        // تعذر الاتصال بالخادم: ننتقل لقراءة النسخة المحلية المحفوظة
      }
    }

    final cached = await _loadCachedConfig();
    if (cached != null) {
      return cached;
    }

    // عند غياب الاتصال وعدم وجود نسخة محلية، لا نفترض تعطيل الصيانة تلقائياً
    return const MaintenanceConfig.unknownOffline();
  }

  Future<void> _cacheConfig(MaintenanceConfig config) async {
    final db = await _localDatabase.database;
    await db.insert(
      'local_app_settings',
      {
        'key': _settingsKey,
        'value': jsonEncode(config.toJson()),
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<MaintenanceConfig?> _loadCachedConfig() async {
    final db = await _localDatabase.database;
    final rows = await db.query(
      'local_app_settings',
      where: 'key = ?',
      whereArgs: [_settingsKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final raw = rows.first['value'] as String?;
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return MaintenanceConfig.fromJson(decoded, isFromCache: true);
  }
}

final maintenanceServiceProvider = Provider<MaintenanceService>((ref) {
  return MaintenanceService(
    supabase: ref.watch(supabaseClientProvider),
    localDatabase: ref.watch(localDatabaseProvider),
  );
});

/// حالة الصيانة الحالية التي يراقبها GoRouter.
final maintenanceConfigProvider = StateProvider<MaintenanceConfig>((ref) {
  return const MaintenanceConfig(enabled: false, isKnown: false);
});
