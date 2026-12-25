import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/database/scoped_local_database_provider.dart';
import '../../../core/network/supabase_provider.dart';
import '../../../core/security/direct_write_guard_provider.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/supabase_students_repository.dart';
import '../domain/student.dart';
import '../domain/student_history_entry.dart';
import '../domain/student_note.dart';
import '../domain/student_transfer.dart';
import '../domain/students_repository.dart';

final studentsRepositoryProvider = Provider<StudentsRepository>((ref) {
  return SupabaseStudentsRepository(
    supabase: ref.watch(supabaseClientProvider),
    localDatabase: ref.watch(scopedLocalDatabaseProvider),
    directWriteGuard: ref.watch(directWriteGuardProvider),
  );
});

final studentsSearchQueryProvider = StateProvider<String>((ref) => '');
final studentsGroupFilterProvider = StateProvider<String?>((ref) => null);
final studentsActiveFilterProvider = StateProvider<bool?>((ref) => null);

final studentsListProvider =
    FutureProvider.autoDispose<List<Student>>((ref) async {
  final profile = ref.watch(authControllerProvider).profile;
  if (profile == null) return const [];

  final query = ref.watch(studentsSearchQueryProvider);
  final groupId = ref.watch(studentsGroupFilterProvider);
  final isActive = ref.watch(studentsActiveFilterProvider);

  return ref.watch(studentsRepositoryProvider).fetchStudents(
        user: profile,
        query: query,
        groupId: groupId,
        isActive: isActive,
      );
});

final studentsForGroupProvider = FutureProvider.autoDispose
    .family<List<Student>, String>((ref, groupId) async {
  final profile = ref.watch(authControllerProvider).profile;
  if (profile == null) return const [];
  return ref.watch(studentsRepositoryProvider).fetchStudents(
        user: profile,
        groupId: groupId,
      );
});

final studentTransfersProvider = FutureProvider.autoDispose
    .family<List<StudentTransfer>, String>((ref, studentId) async {
  return ref.watch(studentsRepositoryProvider).fetchStudentTransfers(studentId);
});

final studentHistoryProvider = FutureProvider.autoDispose
    .family<List<StudentHistoryEntry>, String>((ref, studentId) async {
  return ref.watch(studentsRepositoryProvider).fetchStudentHistory(studentId);
});

final studentNotesProvider = FutureProvider.autoDispose
    .family<List<StudentNote>, String>((ref, studentId) async {
  final profile = ref.watch(authControllerProvider).profile;
  if (profile == null) return const [];

  return ref.watch(studentsRepositoryProvider).fetchStudentNotes(studentId);
});
