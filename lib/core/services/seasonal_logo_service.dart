import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../network/supabase_provider.dart';

enum SeasonalLogo { normal, ramadan, eid }

extension SeasonalLogoAsset on SeasonalLogo {
  String get assetPath {
    switch (this) {
      case SeasonalLogo.normal:
        return 'assets/images/logo.jpg';
      case SeasonalLogo.ramadan:
        return 'assets/images/logo_ramadan.jpg';
      case SeasonalLogo.eid:
        return 'assets/images/logo_eid.jpg';
    }
  }

  static SeasonalLogo? parse(Object? value) {
    switch (value) {
      case 'normal': return SeasonalLogo.normal;
      case 'ramadan': return SeasonalLogo.ramadan;
      case 'eid': return SeasonalLogo.eid;
      default: return null;
    }
  }
}

class SeasonalLogoService {
  SeasonalLogoService({required SupabaseClient? supabase})
      : _supabase = supabase;

  static const _storageKey = 'seasonal_logo_name';
  final SupabaseClient? _supabase;
  final _storage = const FlutterSecureStorage();

  Future<SeasonalLogo> readCached() async {
    return SeasonalLogoAsset.parse(await _storage.read(key: _storageKey)) ??
        SeasonalLogo.normal;
  }

  Future<SeasonalLogo?> refreshFromRemote() async {
    final client = _supabase;
    if (client == null || client.auth.currentUser == null) return null;
    try {
      final row = await client
          .from('app_settings')
          .select('value')
          .eq('key', 'seasonal_logo')
          .maybeSingle()
          .timeout(const Duration(seconds: 5));
      final value = row?['value'];
      final logo = SeasonalLogoAsset.parse(
        value is String ? value : null,
      );
      if (logo == null) return null;
      await _storage.write(key: _storageKey, value: logo.name);
      return logo;
    } catch (_) {
      return null;
    }
  }
}

class SeasonalLogoController extends StateNotifier<SeasonalLogo> {
  SeasonalLogoController(this._service) : super(SeasonalLogo.normal);

  final SeasonalLogoService _service;

  void setLogo(SeasonalLogo logo) => state = logo;

  static const _iconChannel = MethodChannel('rawdat_al_quran/seasonal_icon');

  Future<void> loadCached() async {
    state = await _service.readCached();
    await applyCurrentIcon();
  }

  Future<void> refreshForAuthenticatedUser() async {
    final logo = await _service.refreshFromRemote();
    if (logo != null && logo != state) state = logo;
  }

  Future<void> applyCurrentIcon() async {
    try {
      await _iconChannel.invokeMethod('setSeasonalIcon', {'logo': state.name});
    } catch (_) {
      // Icon switching is best effort and must not block the app.
    }
  }
}

final seasonalLogoServiceProvider = Provider<SeasonalLogoService>(
  (ref) => SeasonalLogoService(supabase: ref.watch(supabaseClientProvider)),
);

final seasonalLogoProvider = StateNotifierProvider<SeasonalLogoController, SeasonalLogo>(
  (ref) => SeasonalLogoController(ref.watch(seasonalLogoServiceProvider)),
);
