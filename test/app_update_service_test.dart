import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:rawdat_al_quran/core/services/app_update_service.dart';

class _NeverCompletesUpdateService extends AppUpdateService {
  _NeverCompletesUpdateService() : super(supabase: null);

  @override
  Future<AppUpdateInfo> check({bool allowRemote = true}) => allowRemote
      ? Completer<AppUpdateInfo>().future
      : super.check(allowRemote: false);
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('requires update below min_version_code', () {
    final result = AppUpdateService.evaluate(
      current: 2,
      min: 3,
      latest: 4,
      latestName: '1.0.3',
      updateUrl: 'https://example.com/app.apk',
    );
    expect(result.kind, AppUpdateKind.required);
    expect(result.hasUsableUpdateUrl, isTrue);
  });

  test('marks newer latest version as optional', () {
    final result = AppUpdateService.evaluate(
      current: 3,
      min: 2,
      latest: 4,
      latestName: '1.0.4',
      updateUrl: 'https://example.com/app.apk',
    );
    expect(result.kind, AppUpdateKind.optional);
  });

  test('does not block when update URL is empty', () {
    final result = AppUpdateService.evaluate(
      current: 2,
      min: 3,
      latest: 3,
      latestName: '1.0.3',
      updateUrl: '',
    );
    expect(result.kind, AppUpdateKind.none);
    expect(result.hasUsableUpdateUrl, isFalse);
  });

  test('offline without cached result allows the current version', () async {
    final service = AppUpdateService(
      supabase: null,
      versionCodeReader: () async => 1,
    );
    final result = await service.check(allowRemote: false);
    expect(result.kind, AppUpdateKind.none);
  });

  test('offline uses the cached result when available', () async {
    await const FlutterSecureStorage().write(
      key: 'app_update_info',
      value:
          '{"kind":"optional","current_version_code":1,"min_version_code":1,"latest_version_code":2,"latest_version_name":"1.0.1","update_url":"https://example.com/app.apk","release_notes":""}',
    );
    final service = AppUpdateService(
      supabase: null,
      versionCodeReader: () async => 1,
    );
    final result = await service.check(allowRemote: false);
    expect(result.kind, AppUpdateKind.optional);
    expect(result.latestVersionCode, 2);
  });

  test('server failure falls back to cached required update', () async {
    await const FlutterSecureStorage().write(
      key: 'app_update_info',
      value:
          '{"kind":"required","current_version_code":1,"min_version_code":2,"latest_version_code":3,"latest_version_name":"1.0.3","update_url":"https://example.com/app.apk","release_notes":""}',
    );
    final service = AppUpdateService(
      supabase: null,
      versionCodeReader: () async => 1,
    );

    final result = await service.check();

    expect(result.kind, AppUpdateKind.required);
  });

  test('cached required update is cleared when installed version is newer',
      () async {
    await const FlutterSecureStorage().write(
      key: 'app_update_info',
      value:
          '{"kind":"required","current_version_code":1,"min_version_code":2,"latest_version_code":3,"latest_version_name":"1.0.3","update_url":"https://example.com/app.apk","release_notes":""}',
    );
    final service = AppUpdateService(
      supabase: null,
      versionCodeReader: () async => 3,
    );

    final result = await service.check(allowRemote: false);

    expect(result.kind, AppUpdateKind.none);
  });

  test('controller releases a never-completing check after four seconds',
      () async {
    final controller = AppUpdateController(_NeverCompletesUpdateService());
    final refresh = controller.refresh();

    await Future<void>.delayed(const Duration(seconds: 4));
    await refresh;

    expect(controller.state.kind, AppUpdateKind.none);
    controller.dispose();
  });

  test('controller keeps cached required update when check never responds',
      () async {
    await const FlutterSecureStorage().write(
      key: 'app_update_info',
      value:
          '{"kind":"required","current_version_code":1,"min_version_code":2,"latest_version_code":3,"latest_version_name":"1.0.3","update_url":"https://example.com/app.apk","release_notes":""}',
    );
    final controller = AppUpdateController(_NeverCompletesUpdateService());
    final refresh = controller.refresh();

    await Future<void>.delayed(const Duration(seconds: 4));
    await refresh;

    expect(controller.state.kind, AppUpdateKind.required);
    controller.dispose();
  });
}
