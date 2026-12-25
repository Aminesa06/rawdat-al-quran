import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/database/scoped_local_database_provider.dart';
import '../../../core/network/supabase_provider.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/supabase_ratings_repository.dart';
import '../domain/ratings_repository.dart';
import '../domain/student_rating.dart';

final ratingsRepositoryProvider = Provider<RatingsRepository>((ref) {
  return SupabaseRatingsRepository(
    supabase: ref.watch(supabaseClientProvider),
    localDatabase: ref.watch(scopedLocalDatabaseProvider),
  );
});

final sessionRatingsProvider = FutureProvider.autoDispose
    .family<List<StudentRating>, String>((ref, sessionId) async {
  final profile = ref.watch(authControllerProvider).profile;
  if (profile == null) return const [];

  return ref.watch(ratingsRepositoryProvider).fetchRatingsForSession(
        user: profile,
        sessionId: sessionId,
      );
});

final studentRatingsProvider = FutureProvider.autoDispose
    .family<List<StudentRating>, String>((ref, studentId) async {
  final profile = ref.watch(authControllerProvider).profile;
  if (profile == null) return const [];

  return ref.watch(ratingsRepositoryProvider).fetchRatingsForStudent(
        user: profile,
        studentId: studentId,
      );
});
