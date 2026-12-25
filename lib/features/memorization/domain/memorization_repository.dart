import '../../auth/domain/user_profile.dart';
import '../../ratings/domain/student_rating.dart';
import 'memorization_record.dart';

class MemorizationWithRatingResult {
  const MemorizationWithRatingResult({
    required this.memorization,
    required this.rating,
  });

  final MemorizationRecord memorization;
  final StudentRating rating;
}

class MemorizationRatingContractException implements Exception {
  const MemorizationRatingContractException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract class MemorizationRepository {
  /// جلب سجلات الحفظ لحصة محددة.
  Future<List<MemorizationRecord>> fetchMemorizationForSession({
    required UserProfile user,
    required String sessionId,
  });

  /// جلب سجلات الحفظ لطالب معين.
  Future<List<MemorizationRecord>> fetchMemorizationForStudent({
    required UserProfile user,
    required String studentId,
  });

  /// حفظ سجل حفظ جديد (يدعم العمل دون اتصال وطابور المزامنة).
  Future<MemorizationRecord> saveMemorization({
    required UserProfile actor,
    required MemorizationRecord record,
  });

  /// تحديث سجل حفظ موجود.
  Future<MemorizationRecord> updateMemorization({
    required UserProfile actor,
    required MemorizationRecord record,
  });

  /// حفظ سجل حفظ مع التقييم الإجباري (1–5 نجوم) ذرياً.
  Future<MemorizationWithRatingResult> saveMemorizationWithRating({
    required UserProfile actor,
    required MemorizationRecord memorization,
    required StudentRating rating,
  });

  /// Updates the existing memorization/rating pair in one local transaction.
  /// Independent edits are intentionally not part of the product contract.
  Future<MemorizationWithRatingResult> updateMemorizationWithRating({
    required UserProfile actor,
    required MemorizationRecord memorization,
    required StudentRating rating,
  }) =>
      throw const MemorizationRatingContractException(
        'تحديث الحفظ والتقييم يجب أن يتم كعملية مركبة.',
      );
}
