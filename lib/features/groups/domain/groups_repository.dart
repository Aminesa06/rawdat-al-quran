import 'group_instructor.dart';
import 'school_group.dart';
import '../../auth/domain/user_profile.dart';

abstract class GroupsRepository {
  /// جلب الأفواج المتاحة للمستخدم الحالي حسب دوره (Online-only).
  Future<List<SchoolGroup>> fetchGroupsForUser(UserProfile user);

  /// جلب الأفواج المسندة للمشرف الثانوي أو المؤطر فقط.
  Future<List<SchoolGroup>> fetchAssignedGroups(UserProfile user);

  /// إنشاء فوج جديد (يتطلب اتصالاً بالإنترنت).
  Future<SchoolGroup> createGroup({
    required String name,
    required GroupGender gender,
    String? secondarySupervisorId,
  });

  /// تعديل بيانات فوج (يتطلب اتصالاً بالإنترنت).
  Future<SchoolGroup> updateGroup({
    required String groupId,
    required String name,
    required GroupGender gender,
    String? secondarySupervisorId,
  });

  /// البحث عن مؤطرين نشطين غير مسندين للفوج عبر RPC الآمنة.
  Future<List<AssignableInstructor>> searchAssignableInstructors({
    required String groupId,
    String query = '',
  });

  /// إسناد مؤطر موجود إلى فوج (يتطلب اتصالاً بالإنترنت).
  Future<void> assignInstructor({
    required String groupId,
    required String instructorId,
    InstructorRoleType roleType = InstructorRoleType.primary,
  });

  /// إزالة إسناد مؤطر من فوج (يتطلب اتصالاً بالإنترنت).
  Future<void> removeInstructor({
    required String groupId,
    required String instructorId,
  });

  /// جلب المؤطرين المسندين إلى فوج محدد (Online-only).
  Future<List<GroupInstructorDetail>> fetchGroupInstructors(String groupId);

  /// جلب المشرفين الثانويين النشطين (للأدمن والمشرف الرئيسي).
  Future<List<SecondarySupervisorOption>> fetchActiveSecondarySupervisors();
}
