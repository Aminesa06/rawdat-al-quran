import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../reports/data/monthly_report_pdf_service.dart';
import '../../students/domain/student.dart';

class GroupStudentListPdfService {
  static final _navy = PdfColor.fromInt(0xFF1A3A52);
  static final _sage = PdfColor.fromInt(0xFF5C8D89);
  static final _gold = PdfColor.fromInt(0xFFC8A96A);
  static final _tableHeader = PdfColor.fromInt(0xFF3C5E73);
  static final _softBackground = PdfColor.fromInt(0xFFF4F7F6);
  static final _borderGray = PdfColor.fromInt(0xFFD5DDE0);
  static final _textDark = PdfColor.fromInt(0xFF1E293B);
  static final _textMuted = PdfColor.fromInt(0xFF64748B);

  Future<Uint8List> generate({
    required String groupName,
    required List<Student> students,
  }) async {
    final regular = pw.Font.ttf(await rootBundle.load(
      MonthlyReportPdfService.regularFontAsset,
    ));
    final bold = pw.Font.ttf(await rootBundle.load(
      MonthlyReportPdfService.boldFontAsset,
    ));
    final logoBytes =
        (await rootBundle.load('assets/images/logo.jpg')).buffer.asUint8List();
    final logo = pw.MemoryImage(logoBytes);
    final theme = pw.ThemeData.withFont(base: regular, bold: bold);
    final document = pw.Document(theme: theme);

    document.addPage(
      pw.MultiPage(
        pageTheme: pw.PageTheme(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(24),
          theme: theme,
          textDirection: pw.TextDirection.rtl,
        ),
        header: (_) => _buildHeader(
          logo: logo,
          studentCount: students.length,
          regular: regular,
          bold: bold,
        ),
        footer: (context) => _buildFooter(
          context,
          regular: regular,
        ),
        build: (_) => [
          pw.SizedBox(height: 4),
          _buildTitle(
            groupName: groupName,
            regular: regular,
            bold: bold,
          ),
          pw.SizedBox(height: 14),
          _buildStudentsTable(
            students: students,
            regular: regular,
            bold: bold,
          ),
        ],
      ),
    );
    return document.save();
  }

  pw.Widget _buildHeader({
    required pw.MemoryImage logo,
    required int studentCount,
    required pw.Font regular,
    required pw.Font bold,
  }) {
    final now = DateTime.now();
    final date = '${now.year.toString().padLeft(4, '0')}/'
        '${now.month.toString().padLeft(2, '0')}/'
        '${now.day.toString().padLeft(2, '0')}';

    return pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 10),
      margin: const pw.EdgeInsets.only(bottom: 10),
      decoration: pw.BoxDecoration(
        border: pw.Border(
          bottom: pw.BorderSide(color: _navy, width: 1.2),
        ),
      ),
      child: pw.Column(
        children: [
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Image(logo, width: 48, height: 48),
              pw.SizedBox(width: 9),
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'مدرسة روضة القرآن',
                      textDirection: pw.TextDirection.rtl,
                      style: pw.TextStyle(
                        font: bold,
                        fontSize: 15,
                        color: _navy,
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      'التابعة لمسجد مصعب بن عمير',
                      textDirection: pw.TextDirection.rtl,
                      style: pw.TextStyle(
                        font: regular,
                        fontSize: 8.5,
                        color: _sage,
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(width: 12),
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'تاريخ الاستخراج: $date',
                      textDirection: pw.TextDirection.rtl,
                      style: pw.TextStyle(
                        font: regular,
                        fontSize: 9,
                        color: _textMuted,
                      ),
                    ),
                    pw.SizedBox(height: 3),
                    pw.Text(
                      'العدد الإجمالي: $studentCount طالباً',
                      textDirection: pw.TextDirection.rtl,
                      style: pw.TextStyle(
                        font: regular,
                        fontSize: 9,
                        color: _textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Row(
            children: [
              pw.Expanded(
                child: pw.Container(height: 2, color: _navy),
              ),
              pw.SizedBox(width: 8),
              pw.Container(width: 36, height: 2, color: _gold),
            ],
          ),
        ],
      ),
    );
  }

  pw.Widget _buildTitle({
    required String groupName,
    required pw.Font regular,
    required pw.Font bold,
  }) {
    return pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          pw.Text(
            'قائمة طلبة $groupName',
            textDirection: pw.TextDirection.rtl,
            style: pw.TextStyle(
              font: bold,
              fontSize: 18,
              color: _navy,
            ),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            'الفوج: $groupName',
            textDirection: pw.TextDirection.rtl,
            style: pw.TextStyle(
              font: regular,
              fontSize: 11,
              color: _textMuted,
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildStudentsTable({
    required List<Student> students,
    required pw.Font regular,
    required pw.Font bold,
  }) {
    return pw.TableHelper.fromTextArray(
      headerDirection: pw.TextDirection.rtl,
      tableDirection: pw.TextDirection.rtl,
      headers: const ['رقم الطالب', 'الاسم', '#'],
      data: [
        for (var index = 0; index < students.length; index++)
          [
            pw.Directionality(
              textDirection: pw.TextDirection.ltr,
              child: pw.Text(
                students[index].studentCode,
                maxLines: 1,
                style: pw.TextStyle(
                  font: regular,
                  fontSize: 9,
                  color: _textDark,
                ),
              ),
            ),
            students[index].fullName,
            '${index + 1}',
          ],
      ],
      headerStyle: pw.TextStyle(
        font: bold,
        fontSize: 9,
        color: PdfColors.white,
      ),
      cellStyle: pw.TextStyle(
        font: regular,
        fontSize: 9,
        color: _textDark,
      ),
      oddCellStyle: pw.TextStyle(
        font: regular,
        fontSize: 9,
        color: _textDark,
      ),
      headerDecoration: pw.BoxDecoration(color: _tableHeader),
      rowDecoration: const pw.BoxDecoration(color: PdfColors.white),
      oddRowDecoration: pw.BoxDecoration(color: _softBackground),
      border: pw.TableBorder.all(color: _borderGray, width: 0.6),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      headerPadding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      cellAlignments: const {
        0: pw.Alignment.center,
        1: pw.Alignment.centerRight,
        2: pw.Alignment.center,
      },
      headerAlignments: const {
        0: pw.Alignment.center,
        1: pw.Alignment.centerRight,
        2: pw.Alignment.center,
      },
      columnWidths: const {
        // With tableDirection: rtl, index 2 is the rightmost '#' column.
        0: pw.FlexColumnWidth(1.8),
        1: pw.FlexColumnWidth(4),
        2: pw.FlexColumnWidth(0.6),
      },
    );
  }

  pw.Widget _buildFooter(
    pw.Context context, {
    required pw.Font regular,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(top: 7),
      decoration: pw.BoxDecoration(
        border: pw.Border(
          top: pw.BorderSide(color: _borderGray, width: 0.8),
        ),
      ),
      child: pw.Row(
        children: [
          pw.Text(
            'مدرسة روضة القرآن • مسجد مصعب بن عمير',
            textDirection: pw.TextDirection.rtl,
            style: pw.TextStyle(
              font: regular,
              fontSize: 7.5,
              color: _textMuted,
            ),
          ),
          pw.Spacer(),
          pw.Text(
            'صفحة ${context.pageNumber} من ${context.pagesCount}',
            textDirection: pw.TextDirection.rtl,
            style: pw.TextStyle(
              font: regular,
              fontSize: 7.5,
              color: _textMuted,
            ),
          ),
        ],
      ),
    );
  }
}
