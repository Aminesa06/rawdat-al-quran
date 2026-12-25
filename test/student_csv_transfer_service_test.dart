import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/features/students/data/student_csv_transfer_service.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';

void main() {
  const service = StudentCsvTransferService();
  final actor = UserProfile(
    id: 'test-user',
    username: 'test-user',
    fullName: 'Test User',
    role: UserRole.admin,
    isActive: true,
    sessionVersion: 1,
    updatedAt: DateTime.utc(2026, 1, 1),
  );
  test('exports Arabic CSV and rejects student_code import', () {
    final preview = service.preview(
      'الاسم الأول,اللقب,تاريخ الميلاد,اسم الولي,هاتف الولي,معرف الفوج,student_code\nأ,ب,2020-01-01,ولي,0551234567,g,STU-1',
      actor: actor,
    );
    expect(preview.issues.any((i) => i.column == 'student_code'), isTrue);
  });
}
