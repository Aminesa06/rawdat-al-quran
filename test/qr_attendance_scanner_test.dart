import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/features/attendance/presentation/qr_attendance_scanner_screen.dart';

void main() {
  test('accepts only the current 64-character hexadecimal QR token format', () {
    expect(QrAttendanceTokenValidator.isValid('a' * 64), isTrue);
    expect(QrAttendanceTokenValidator.isValid('A1' * 32), isTrue);
    expect(QrAttendanceTokenValidator.isValid('a' * 63), isFalse);
    expect(QrAttendanceTokenValidator.isValid('g' * 64), isFalse);
    expect(QrAttendanceTokenValidator.isValid('student-id'), isFalse);
  });
}
