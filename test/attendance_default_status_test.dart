import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/features/attendance/domain/attendance_record.dart';
import 'package:rawdat_al_quran/features/attendance/presentation/attendance_screen.dart';

void main() {
  test('new students default to absent', () {
    expect(
      attendanceStatusForStudent(
        draftStatuses: const {},
        existingRecords: const {},
        studentId: 'student-1',
      ),
      AttendanceStatus.absent,
    );
  });

  test('an existing saved status is preserved when no draft overrides it', () {
    final existing = AttendanceRecord(
      id: 'attendance-1',
      sessionId: 'session-1',
      studentId: 'student-1',
      status: AttendanceStatus.present,
      source: AttendanceSource.manual,
      recordedBy: 'user-1',
      recordedAtDevice: DateTime(2025),
    );

    expect(
      attendanceStatusForStudent(
        draftStatuses: const {},
        existingRecords: {'student-1': existing},
        studentId: 'student-1',
      ),
      AttendanceStatus.present,
    );
  });

  test('an explicit draft status takes precedence over the saved status', () {
    final existing = AttendanceRecord(
      id: 'attendance-1',
      sessionId: 'session-1',
      studentId: 'student-1',
      status: AttendanceStatus.present,
      source: AttendanceSource.manual,
      recordedBy: 'user-1',
      recordedAtDevice: DateTime(2025),
    );

    expect(
      attendanceStatusForStudent(
        draftStatuses: const {'student-1': AttendanceStatus.absent},
        existingRecords: {'student-1': existing},
        studentId: 'student-1',
      ),
      AttendanceStatus.absent,
    );
  });
}
