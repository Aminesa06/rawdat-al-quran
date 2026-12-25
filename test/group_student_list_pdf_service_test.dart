import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/features/groups/data/group_student_list_pdf_service.dart';
import 'package:rawdat_al_quran/features/students/domain/student.dart';

void main() {
  test('generates a multi-page list with long Arabic names and student codes',
      () async {
    final students = List<Student>.generate(
      41,
      (index) => Student(
        id: 'student-$index',
        studentCode: 'STU-${(index + 1).toString().padLeft(6, '0')}',
        firstName: 'محمد عبد الرحمن صاحب الاسم الطويل',
        lastName: 'القرآني التجريبي رقم ${index + 1}',
        birthDate: DateTime(2015, 1, 1),
        guardianName: 'ولي تجريبي',
        guardianPhone: null,
        groupId: 'group-1',
        isActive: true,
        updatedAt: DateTime(2026, 1, 1),
      ),
    );

    final bytes = await GroupStudentListPdfService().generate(
      groupName: 'الفوج التجريبي',
      students: students,
    );

    expect(bytes, isNotEmpty);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });
}
