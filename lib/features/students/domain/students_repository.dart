import '../../auth/domain/user_profile.dart';
import 'student.dart';
import 'student_history_entry.dart';
import 'student_note.dart';
import 'student_transfer.dart';

abstract class StudentsRepository {
  /// جلب قائمة الطلبة حسب صلاحيات المستخدم مع دعم البحث الموحد والتصفية.
  Future<List<Student>> fetchStudents({
    required UserProfile user,
    String query = '',
    String? groupId,
    bool? isActive,
  });

  /// إضافة طالب جديد (يتطلب اتصالاً بالإنترنت؛ يولّد student_code في قاعدة البيانات).
  Future<Student> createStudent({
    required UserProfile actor,
    required String firstName,
    required String lastName,
    required DateTime birthDate,
    required String guardianName,
    required String guardianPhone,
    required String groupId,
  });

  /// تعديل بيانات طالب (لا يُغيّر الفوج من هنا؛ التغيير عبر transferStudent فقط).
  Future<Student> updateStudent({
    required UserProfile actor,
    required String studentId,
    required String firstName,
    required String lastName,
    required DateTime birthDate,
    required String guardianName,
    required String guardianPhone,
  });

  /// تعطيل أو إعادة تفعيل طالب دون حذف سجله التاريخي.
  Future<Student> setStudentActive({
    required UserProfile actor,
    required String studentId,
    required bool isActive,
  });

  /// نقل الطالب إلى فوج آخر مع توثيق عملية النقل (للأدمن والمشرف الرئيسي).
  Future<Student> transferStudent({
    required UserProfile actor,
    required String studentId,
    required String toGroupId,
    String? notes,
  });

  /// الحذف النهائي للطالب (للأدمن فقط).
  Future<void> deleteStudentPermanently({
    required UserProfile actor,
    required String studentId,
  });

  /// جلب سجل انتقالات الطالب بين الأفواج.
  Future<List<StudentTransfer>> fetchStudentTransfers(String studentId);

  /// جلب سجل التعديلات على بيانات الطالب (للأدمن والمشرف الرئيسي فقط).
  Future<List<StudentHistoryEntry>> fetchStudentHistory(String studentId);

  /// جلب ملاحظات الطالب مرتبة من الأحدث إلى الأقدم.
  Future<List<StudentNote>> fetchStudentNotes(String studentId);

  /// إضافة ملاحظة جديدة للطالب (تتطلب اتصالاً بالإنترنت).
  Future<StudentNote> addStudentNote({
    required String studentId,
    required String content,
  });

  /// تعديل محتوى ملاحظة موجودة (تتطلب اتصالاً بالإنترنت).
  Future<StudentNote> updateStudentNote({
    required String noteId,
    required String content,
  });

  /// حذف ملاحظة (للأدمن فقط وفق RLS).
  Future<void> deleteStudentNote(String noteId);
}
