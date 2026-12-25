import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../network/supabase_provider.dart';

enum AppUpdateKind { none, optional, required }

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.kind,
    required this.currentVersionCode,
    required this.minVersionCode,
    required this.latestVersionCode,
    required this.latestVersionName,
    required this.updateUrl,
    this.releaseNotes = '',
  });

  const AppUpdateInfo.none(int current)
      : this(
          kind: AppUpdateKind.none,
          currentVersionCode: current,
          minVersionCode: 0,
          latestVersionCode: 0,
          latestVersionName: '',
          updateUrl: '',
        );

  final AppUpdateKind kind;
  final int currentVersionCode;
  final int minVersionCode;
  final int latestVersionCode;
  final String latestVersionName;
  final String updateUrl;
  final String releaseNotes;

  bool get hasUsableUpdateUrl {
    final uri = Uri.tryParse(updateUrl);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
  }

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'current_version_code': currentVersionCode,
        'min_version_code': minVersionCode,
        'latest_version_code': latestVersionCode,
        'latest_version_name': latestVersionName,
        'update_url': updateUrl,
        'release_notes': releaseNotes,
      };

  factory AppUpdateInfo.fromJson(Map<String, dynamic> json) => AppUpdateInfo(
        kind: AppUpdateKind.values.firstWhere(
          (kind) => kind.name == json['kind'],
          orElse: () => AppUpdateKind.none,
        ),
        currentVersionCode: json['current_version_code'] as int? ?? 0,
        minVersionCode: json['min_version_code'] as int? ?? 0,
        latestVersionCode: json['latest_version_code'] as int? ?? 0,
        latestVersionName: json['latest_version_name'] as String? ?? '',
        updateUrl: json['update_url'] as String? ?? '',
        releaseNotes: json['release_notes'] as String? ?? '',
      );
}

class AppUpdateService {
  AppUpdateService({
    required SupabaseClient? supabase,
    FlutterSecureStorage? storage,
    Future<int> Function()? versionCodeReader,
  })  : _supabase = supabase,
        _storage = storage ?? const FlutterSecureStorage(),
        _versionCodeReader = versionCodeReader;

  static const _cacheKey = 'app_update_info';
  final SupabaseClient? _supabase;
  final FlutterSecureStorage _storage;
  final Future<int> Function()? _versionCodeReader;

  Future<int> currentVersionCode() async {
    final reader = _versionCodeReader;
    if (reader != null) return reader();
    final info = await PackageInfo.fromPlatform();
    return int.tryParse(info.buildNumber) ?? 0;
  }

  Future<AppUpdateInfo> check({bool allowRemote = true}) async {
    final current = await _readCurrentVersion();
    if (allowRemote) {
      try {
        final row = await _supabase
            ?.from('app_settings')
            .select('value')
            .eq('key', 'app_release')
            .maybeSingle()
            .timeout(const Duration(seconds: 3));
        final value = row?['value'];
        if (value is Map<String, dynamic>) {
          final info = _fromRelease(value, current);
          try {
            await _storage
                .write(key: _cacheKey, value: jsonEncode(info.toJson()))
                .timeout(const Duration(milliseconds: 500));
          } catch (_) {
            // A cache write failure must not discard a valid server result.
          }
          return info;
        }
      } catch (_) {
        // Fall through to the last known result.
      }
    }

    return await _readCachedForVersion(current) ?? AppUpdateInfo.none(current);
  }

  Future<int> _readCurrentVersion() async {
    try {
      return await currentVersionCode().timeout(const Duration(seconds: 1));
    } catch (_) {
      return 0;
    }
  }

  Future<AppUpdateInfo?> _readCachedForVersion(int current) async {
    try {
      final cached = await _storage
          .read(key: _cacheKey)
          .timeout(const Duration(milliseconds: 500));
      if (cached == null) return null;
      final info = AppUpdateInfo.fromJson(
        jsonDecode(cached) as Map<String, dynamic>,
      );
      return _withCurrentVersion(info, current);
    } catch (_) {
      return null;
    }
  }

  Future<AppUpdateInfo?> readCached() async {
    return _readCachedForVersion(await _readCurrentVersion());
  }

  AppUpdateInfo _fromRelease(Map<String, dynamic> value, int current) {
    final min = value['min_version_code'] as int? ?? 0;
    final latest = value['latest_version_code'] as int? ?? min;
    return evaluate(
      current: current,
      min: min,
      latest: latest,
      latestName: value['latest_version_name'] as String? ?? '',
      updateUrl: value['update_url'] as String? ?? '',
      releaseNotes: value['release_notes'] as String? ?? '',
    );
  }

  static AppUpdateInfo evaluate({
    required int current,
    required int min,
    required int latest,
    required String latestName,
    required String updateUrl,
    String releaseNotes = '',
  }) {
    final hasUrl = Uri.tryParse(updateUrl)?.scheme == 'https' &&
        (Uri.tryParse(updateUrl)?.host.isNotEmpty ?? false);
    final kind = current < min && hasUrl
        ? AppUpdateKind.required
        : current < latest && hasUrl
            ? AppUpdateKind.optional
            : AppUpdateKind.none;
    return AppUpdateInfo(
      kind: kind,
      currentVersionCode: current,
      minVersionCode: min,
      latestVersionCode: latest,
      latestVersionName: latestName,
      updateUrl: updateUrl,
      releaseNotes: releaseNotes,
    );
  }

  AppUpdateInfo _withCurrentVersion(AppUpdateInfo cached, int current) =>
      _fromRelease({
        'min_version_code': cached.minVersionCode,
        'latest_version_code': cached.latestVersionCode,
        'latest_version_name': cached.latestVersionName,
        'update_url': cached.updateUrl,
        'release_notes': cached.releaseNotes,
      }, current);
}

class AppUpdateController extends StateNotifier<AppUpdateInfo> {
  AppUpdateController(this._service) : super(const AppUpdateInfo.none(0));
  final AppUpdateService _service;
  Future<void>? _refreshInFlight;
  Timer? _timeoutTimer;
  Completer<AppUpdateInfo>? _pendingResult;
  bool _disposed = false;

  Future<void> refresh({bool allowRemote = true}) async {
    final running = _refreshInFlight;
    if (running != null) return running;

    final operation = _refresh(allowRemote: allowRemote);
    _refreshInFlight = operation;
    try {
      await operation;
    } finally {
      if (identical(_refreshInFlight, operation)) _refreshInFlight = null;
    }
  }

  Future<void> _refresh({required bool allowRemote}) async {
    final result = Completer<AppUpdateInfo>();
    AppUpdateInfo? fallback;
    _service.check(allowRemote: false).then((value) => fallback = value);
    _pendingResult = result;
    _timeoutTimer = Timer(const Duration(seconds: 4), () {
      if (!result.isCompleted) {
        result.complete(fallback ?? const AppUpdateInfo.none(0));
      }
    });

    _service.check(allowRemote: allowRemote).then(
      (value) {
        if (!result.isCompleted) result.complete(value);
      },
      onError: (_, __) {
        if (!result.isCompleted) {
          result.complete(const AppUpdateInfo.none(0));
        }
      },
    );

    try {
      final next = await result.future;
      if (!_disposed && mounted) state = next;
    } finally {
      _timeoutTimer?.cancel();
      _timeoutTimer = null;
      if (identical(_pendingResult, result)) _pendingResult = null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timeoutTimer?.cancel();
    _timeoutTimer = null;
    final pending = _pendingResult;
    if (pending != null && !pending.isCompleted) {
      pending.complete(const AppUpdateInfo.none(0));
    }
    _pendingResult = null;
    super.dispose();
  }
}

final appUpdateServiceProvider = Provider<AppUpdateService>(
  (ref) => AppUpdateService(supabase: ref.watch(supabaseClientProvider)),
);

final appUpdateProvider = StateNotifierProvider<AppUpdateController, AppUpdateInfo>(
  (ref) => AppUpdateController(ref.watch(appUpdateServiceProvider)),
);
