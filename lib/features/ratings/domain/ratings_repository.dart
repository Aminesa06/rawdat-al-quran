import '../../auth/domain/user_profile.dart';
import 'student_rating.dart';

abstract class RatingsRepository {
  /// جلب تقييمات الطلبة لحصة محددة.
  Future<List<StudentRating>> fetchRatingsForSession({
    required UserProfile user,
    required String sessionId,
  });

  /// جلب تقييمات طالب معين عبر الحصص.
  Future<List<StudentRating>> fetchRatingsForStudent({
    required UserProfile user,
    required String studentId,
  });

  /// حفظ تقييم جديد (تقييم واحد لكل طالب في الحصة).
  Future<StudentRating> saveRating({
    required UserProfile actor,
    required StudentRating rating,
  });

  /// تحديث تقييم موجود.
  Future<StudentRating> updateRating({
    required UserProfile actor,
    required StudentRating rating,
  });
}
