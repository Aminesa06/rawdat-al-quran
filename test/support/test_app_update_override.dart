import 'package:rawdat_al_quran/core/services/app_update_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class FakeAppUpdateService extends AppUpdateService {
  FakeAppUpdateService() : super(supabase: null);

  @override
  Future<AppUpdateInfo> check({bool allowRemote = true}) async =>
      const AppUpdateInfo.none(1);
}

Override appUpdateServiceOverride() =>
    appUpdateServiceProvider.overrideWithValue(FakeAppUpdateService());
