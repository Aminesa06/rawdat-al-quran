import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/local_database.dart';
import '../../../features/auth/presentation/auth_controller.dart';
import '../application/sync_queue_providers.dart';
import '../domain/sync_queue_operation.dart';

class SyncBlockedScreen extends ConsumerStatefulWidget {
  const SyncBlockedScreen({super.key});

  @override
  ConsumerState<SyncBlockedScreen> createState() => _SyncBlockedScreenState();
}

class _SyncBlockedScreenState extends ConsumerState<SyncBlockedScreen> {
  List<_BlockedItem> _items = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final userId = ref.read(authControllerProvider).profile?.id;
    if (userId == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final operations = await ref.read(localDatabaseProvider).readSyncQueue(
          statuses: [SyncQueueStatus.blocked.dbValue],
          sessionUserId: userId,
        );
    final items = <_BlockedItem>[];
    for (final operation in operations) {
      items.add(_BlockedItem(
        operation: operation,
        studentName: await _studentName(operation, userId),
      ));
    }
    if (mounted) setState(() { _items = items; _loading = false; });
  }

  Future<String> _studentName(SyncQueueOperation operation, String userId) async {
    try {
      final payload = jsonDecode(operation.payload) as Map<String, dynamic>;
      final studentId = payload['student_id']?.toString();
      if (studentId == null || studentId.isEmpty) return 'غير معروف';
      final database = await ref.read(localDatabaseProvider).database;
      final rows = await database.query(
        'local_students',
        where: 'id = ? AND owner_user_id = ?',
        whereArgs: [studentId, userId],
        limit: 1,
      );
      if (rows.isEmpty) return 'غير معروف';
      final row = rows.first;
      return [row['first_name'], row['last_name']]
          .whereType<String>()
          .where((value) => value.trim().isNotEmpty)
          .join(' ');
    } catch (_) {
      return 'غير معروف';
    }
  }

  String _type(SyncQueueOperation operation) {
    switch (operation.entityType) {
      case 'attendance': return 'الحضور';
      case 'memorization': return 'الحفظ';
      case 'rating': return 'التقييم';
      default: return operation.entityType;
    }
  }

  String _reason(SyncQueueOperation operation) =>
      operation.lastError?.trim().isNotEmpty == true
          ? operation.lastError!
          : 'تعذر إرسال العملية إلى الخادم';

  Future<void> _retry(SyncQueueOperation operation) async {
    final userId = ref.read(authControllerProvider).profile?.id;
    if (userId == null) return;
    await ref.read(syncQueueRepositoryProvider).retryBlocked(
          operationId: operation.operationId,
          sessionUserId: userId,
        );
    await ref.read(syncQueueCoordinatorProvider).run();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('عمليات المزامنة المتوقفة')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
              ? const Center(child: Text('لا توجد عمليات متوقفة'))
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final item = _items[index];
                    final operation = item.operation;
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('${_type(operation)} — ${item.studentName}',
                                style: const TextStyle(fontWeight: FontWeight.bold)),
                            const SizedBox(height: 6),
                            Text('التاريخ: ${operation.recordedAtDevice.toLocal()}'),
                            const SizedBox(height: 6),
                            Text('السبب: ${_reason(operation)}'),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: () => _retry(operation),
                                icon: const Icon(Icons.refresh),
                                label: const Text('إعادة المحاولة'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}

class _BlockedItem {
  const _BlockedItem({required this.operation, required this.studentName});
  final SyncQueueOperation operation;
  final String studentName;
}
