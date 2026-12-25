import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/students/data/student_csv_transfer_service.dart';
import 'package:rawdat_al_quran/features/students/domain/student.dart';

void main() {
  final actor = UserProfile(
    id: 'actor-1',
    username: 'admin',
    fullName: 'اختبار',
    role: UserRole.admin,
    isActive: true,
    sessionVersion: 1,
    updatedAt: DateTime.utc(2024),
  );
  const service = StudentCsvTransferService();
  const header =
      'الاسم الأول,اللقب,تاريخ الميلاد,اسم الولي,هاتف الولي,معرف الفوج';

  test('blank guardian phone is accepted and exports as an empty field', () {
    final preview = service.preview(
      '$header\nأحمد,بن سالم,2015-01-02,ولي,,group-1',
      actor: actor,
    );
    expect(preview.canImport, isTrue);
    expect(preview.issues, isEmpty);

    final csv = service.exportCsv([
      Student(
        id: 'student-1',
        studentCode: 'S-1',
        firstName: 'أحمد',
        lastName: 'بن سالم',
        birthDate: DateTime.utc(2015, 1, 2),
        guardianName: 'ولي',
        guardianPhone: null,
        groupId: 'group-1',
        isActive: true,
        updatedAt: DateTime.utc(2024),
      ),
    ]);
    expect(csv, contains('"ولي","",'));
  });

  test('valid guardian phone remains accepted', () {
    final preview = service.preview(
      '$header\nأحمد,بن سالم,2015-01-02,ولي,0550123456,group-1',
      actor: actor,
    );
    expect(preview.canImport, isTrue);
    expect(preview.issues, isEmpty);
  });

  test('non-empty invalid guardian phone is rejected', () {
    final preview = service.preview(
      '$header\nأحمد,بن سالم,2015-01-02,ولي,123,group-1',
      actor: actor,
    );
    expect(preview.canImport, isFalse);
    expect(preview.issues.map((issue) => issue.column), contains('هاتف الولي'));
  });

  test('guardian name remains required when phone is blank', () {
    final preview = service.preview(
      '$header\nأحمد,بن سالم,2015-01-02,, ,group-1',
      actor: actor,
    );
    expect(preview.canImport, isFalse);
    expect(preview.issues.map((issue) => issue.column), contains('اسم الولي'));
  });
}
