import 'package:supabase_flutter/supabase_flutter.dart';
import '../../auth/domain/user_profile.dart';
import '../domain/school_activity.dart';

class SchoolActivitiesRepository {
  SchoolActivitiesRepository(this._client);
  final SupabaseClient? _client;

  Future<List<SchoolActivity>> fetch() async {
    final client = _requireClient();
    final rows = await client.from('school_activities').select().order('activity_date');
    return (rows as List).map((e) => SchoolActivity.fromJson(e)).toList(growable: false);
  }

  Future<SchoolActivity> create({
    required UserProfile actor,
    required String title,
    required String activityType,
    required DateTime date,
    String? startTime,
    String? endTime,
    String? location,
    List<String> targetGroupIds = const [],
  }) async {
    final client = _requireClient();
    _validateText(title, 'العنوان');
    _validateText(activityType, 'نوع النشاط');
    final row = await client.from('school_activities').insert({
      'title': title.trim(),
      'activity_type': activityType.trim(),
      'activity_date': _date(date),
      'start_time': startTime,
      'end_time': endTime,
      'location': location?.trim(),
      'target_group_ids': targetGroupIds,
      'created_by': actor.id,
    }).select().single();
    return SchoolActivity.fromJson(row);
  }

  Future<void> update({required String id, required Map<String, dynamic> values}) async {
    if (id.trim().isEmpty || values.isEmpty) throw const FormatException('بيانات التعديل غير صالحة.');
    final allowed = <String>{'title', 'activity_type', 'activity_date', 'start_time', 'end_time', 'location', 'target_group_ids'};
    if (values.keys.any((key) => !allowed.contains(key))) throw const FormatException('حقل تعديل غير مسموح.');
    await _requireClient().from('school_activities').update(values).eq('id', id);
  }

  Future<void> delete(String id) async {
    await _requireClient().from('school_activities').delete().eq('id', id);
  }

  SupabaseClient _requireClient() => _client ?? (throw StateError('يتطلب إدارة الأنشطة اتصالاً بالإنترنت.'));
  void _validateText(String value, String label) {
    if (value.trim().isEmpty) throw FormatException('$label مطلوب.');
    if (value.trim().length > 160) throw FormatException('$label طويل جدًا.');
  }
  String _date(DateTime value) => '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
}
