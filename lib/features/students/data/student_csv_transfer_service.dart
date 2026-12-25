import 'dart:convert';
import '../../auth/domain/user_profile.dart';
import '../domain/student.dart';

class StudentImportIssue {
  const StudentImportIssue(this.row, this.column, this.message);
  final int row;
  final String column;
  final String message;
}

class StudentImportPreview {
  const StudentImportPreview(this.validRows, this.issues, this.duplicateRows);
  final List<Map<String, String>> validRows;
  final List<StudentImportIssue> issues;
  final Set<int> duplicateRows;
  bool get canImport =>
      issues.isEmpty && duplicateRows.isEmpty && validRows.isNotEmpty;
}

class StudentCsvTransferService {
  const StudentCsvTransferService();

  static const headers = <String>[
    'الاسم الأول',
    'اللقب',
    'تاريخ الميلاد',
    'اسم الولي',
    'هاتف الولي',
    'معرف الفوج',
  ];
  static final _phone = RegExp(r'^0[567][0-9]{8}$');

  String exportCsv(Iterable<Student> students) {
    final rows = <List<String>>[headers];
    for (final s in students) {
      rows.add([
        s.firstName,
        s.lastName,
        _date(s.birthDate),
        s.guardianName,
        s.guardianPhone ?? '',
        s.groupId
      ]);
    }
    return '\uFEFF${rows.map(_encodeRow).join('\r\n')}\r\n';
  }

  StudentImportPreview preview(String csv, {required UserProfile actor}) {
    final rows = _parse(csv);
    if (rows.isEmpty)
      return const StudentImportPreview(
          [], [StudentImportIssue(1, 'file', 'الملف فارغ.')], {});
    final header = rows.first;
    final issues = <StudentImportIssue>[];
    for (final required in headers) {
      if (!header.contains(required))
        issues.add(StudentImportIssue(1, required, 'العمود مطلوب.'));
    }
    for (final extra in header.where((h) => !headers.contains(h))) {
      issues.add(StudentImportIssue(1, extra, 'عمود غير متوقع.'));
    }
    if (issues.isNotEmpty) return StudentImportPreview([], issues, {});
    final indexes = {for (var i = 0; i < header.length; i++) header[i]: i};
    final valid = <Map<String, String>>[];
    final duplicateRows = <int>{};
    final seen = <String>{};
    for (var i = 1; i < rows.length; i++) {
      final row = rows[i];
      String value(String key) =>
          indexes[key]! < row.length ? row[indexes[key]!].trim() : '';
      final data = {for (final h in headers) h: value(h)};
      final rowNo = i + 1;
      for (final field in ['الاسم الأول', 'اللقب', 'اسم الولي', 'معرف الفوج']) {
        if (data[field]!.isEmpty)
          issues.add(StudentImportIssue(rowNo, field, 'الحقل مطلوب.'));
      }
      final date = DateTime.tryParse(data['تاريخ الميلاد']!);
      if (date == null)
        issues.add(
            StudentImportIssue(rowNo, 'تاريخ الميلاد', 'التاريخ غير صالح.'));
      final phone = data['هاتف الولي']!;
      if (phone.isNotEmpty && !_phone.hasMatch(phone))
        issues.add(
            StudentImportIssue(rowNo, 'هاتف الولي', 'رقم الولي غير صالح.'));
      // The schema has no unique guardian-phone rule. Only an exact repeated
      // input row is rejected before the atomic backend insert.
      final key = headers.map((field) => data[field]).join('\u001f');
      if (!seen.add(key)) duplicateRows.add(rowNo);
      valid.add(data);
    }
    return StudentImportPreview(valid, issues, duplicateRows);
  }

  String _encodeRow(List<String> row) =>
      row.map((v) => '"${v.replaceAll('"', '""')}"').join(',');
  List<List<String>> _parse(String input) => const LineSplitter()
      .convert(input.replaceFirst('\uFEFF', ''))
      .where((l) => l.trim().isNotEmpty)
      .map(_parseLine)
      .toList();
  List<String> _parseLine(String line) {
    final out = <String>[];
    var current = StringBuffer();
    var quoted = false;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (c == '"') {
        if (quoted && i + 1 < line.length && line[i + 1] == '"') {
          current.write('"');
          i++;
        } else {
          quoted = !quoted;
        }
      } else if (c == ',' && !quoted) {
        out.add(current.toString());
        current = StringBuffer();
      } else {
        current.write(c);
      }
    }
    out.add(current.toString());
    return out;
  }

  String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
