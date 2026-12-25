import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/supabase_provider.dart';
import '../../auth/presentation/auth_controller.dart';

final announcementsProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final profile = ref.watch(authControllerProvider).profile;
  if (profile == null) return const [];
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return const [];
  final rows = await client
      .from('announcements')
      .select(
          'id,title,body,is_pinned,publish_at,expires_at,target_scope,target_ids')
      .order('is_pinned', ascending: false)
      .order('publish_at', ascending: false);
  return (rows as List).cast<Map<String, dynamic>>();
});

class AnnouncementsScreen extends ConsumerWidget {
  const AnnouncementsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final announcements = ref.watch(announcementsProvider);
    return announcements.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => const Center(
        child: Text('تعذر تحميل الإعلانات. حاول مرة أخرى.',
            textAlign: TextAlign.center),
      ),
      data: (items) {
        if (items.isEmpty) {
          return const Center(child: Text('لا توجد إعلانات متاحة حاليًا.'));
        }
        return RefreshIndicator(
          onRefresh: () => ref.refresh(announcementsProvider.future),
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final item = items[index];
              return Card(
                child: ListTile(
                  leading: Icon(item['is_pinned'] == true
                      ? Icons.push_pin
                      : Icons.campaign),
                  title: Text(item['title'] as String? ?? ''),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(item['body'] as String? ?? ''),
                  ),
                  isThreeLine: true,
                ),
              );
            },
          ),
        );
      },
    );
  }
}
