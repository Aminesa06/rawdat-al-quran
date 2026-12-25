import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../auth/domain/user_profile.dart';
import '../../../core/network/supabase_provider.dart';
import '../data/school_activities_repository.dart';
import '../domain/school_activity.dart';

final schoolActivitiesRepositoryProvider = Provider<SchoolActivitiesRepository>((ref) =>
    SchoolActivitiesRepository(ref.watch(supabaseClientProvider)));
final schoolActivitiesProvider = FutureProvider.autoDispose<List<SchoolActivity>>((ref) =>
    ref.watch(schoolActivitiesRepositoryProvider).fetch());

class SchoolActivitiesScreen extends ConsumerWidget {
  const SchoolActivitiesScreen({super.key});

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final actor = ref.read(authControllerProvider).profile;
    if (actor == null) return;
    final title = TextEditingController();
    final type = TextEditingController();
    final location = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إضافة نشاط مدرسي'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: title, decoration: const InputDecoration(labelText: 'العنوان')),
          TextField(controller: type, decoration: const InputDecoration(labelText: 'نوع النشاط')),
          TextField(controller: location, decoration: const InputDecoration(labelText: 'المكان')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true || title.text.trim().isEmpty || type.text.trim().isEmpty) return;
    try {
      await ref.read(schoolActivitiesRepositoryProvider).create(
        actor: actor,
        title: title.text,
        activityType: type.text,
        date: DateTime.now(),
        location: location.text,
      );
      ref.invalidate(schoolActivitiesProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم إنشاء النشاط.')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر حفظ النشاط. تحقق من الصلاحية والاتصال.')),
        );
      }
    }
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, SchoolActivity activity) async {
    final title = TextEditingController(text: activity.title);
    final type = TextEditingController(text: activity.activityType);
    final location = TextEditingController(text: activity.location ?? '');
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('تعديل النشاط'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: title, decoration: const InputDecoration(labelText: 'العنوان')),
        TextField(controller: type, decoration: const InputDecoration(labelText: 'نوع النشاط')),
        TextField(controller: location, decoration: const InputDecoration(labelText: 'المكان')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ'))],
    ));
    if (ok != true) return;
    try {
      await ref.read(schoolActivitiesRepositoryProvider).update(id: activity.id, values: {
        'title': title.text.trim(), 'activity_type': type.text.trim(), 'location': location.text.trim(),
      });
      ref.invalidate(schoolActivitiesProvider);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر تعديل النشاط. تحقق من الصلاحية والاتصال.')),
        );
      }
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, SchoolActivity activity) async {
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('حذف النشاط'),
      content: Text('هل تريد حذف «${activity.title}»؟'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف'))],
    ));
    if (ok != true) return;
    try {
      await ref.read(schoolActivitiesRepositoryProvider).delete(activity.id);
      ref.invalidate(schoolActivitiesProvider);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر حذف النشاط. تحقق من الصلاحية والاتصال.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(schoolActivitiesProvider);
    final role = ref.watch(authControllerProvider).profile?.role;
    final canManage = role == UserRole.admin || role == UserRole.mainSupervisor;
    return Scaffold(
      appBar: AppBar(title: const Text('الأنشطة المدرسية')),
      floatingActionButton: canManage ? FloatingActionButton(onPressed: () => _create(context, ref), child: const Icon(Icons.add)) : null,
      body: state.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => const Center(
          child: Text('تعذر تحميل الأنشطة. تحقق من الاتصال والصلاحية ثم أعد المحاولة.'),
        ),
        data: (items) => items.isEmpty
            ? const Center(child: Text('لا توجد أنشطة مدرسية.'))
            : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: items.length,
                itemBuilder: (_, index) {
                  final activity = items[index];
                  return Card(child: ListTile(
                    title: Text(activity.title),
                    subtitle: Text('${activity.activityType} • ${activity.activityDate.toLocal().toString().split(' ').first}${activity.location == null || activity.location!.isEmpty ? '' : ' • ${activity.location}'}'),
                    trailing: canManage ? PopupMenuButton<String>(
                      onSelected: (value) => value == 'edit'
                          ? _edit(context, ref, activity)
                          : _delete(context, ref, activity),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'edit', child: Text('تعديل')),
                        PopupMenuItem(value: 'delete', child: Text('حذف')),
                      ],
                    ) : null,
                  ));
                },
              ),
      ),
    );
  }
}
