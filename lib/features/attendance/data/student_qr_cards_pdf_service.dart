import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../reports/data/monthly_report_pdf_service.dart';
import '../../students/domain/student.dart';

class StudentQrCardData {
  const StudentQrCardData({required this.student, required this.token});

  final Student student;
  final String token;
}

class StudentQrCardsPdfService {
  static final _navy = PdfColor.fromInt(0xFF1A3A52);
  static final _sage = PdfColor.fromInt(0xFF5C8D89);
  static final _gold = PdfColor.fromInt(0xFFC8A96A);
  static final _softBackground = PdfColor.fromInt(0xFFF4F7F6);
  static final _borderGray = PdfColor.fromInt(0xFFD5DDE0);
  static final _textDark = PdfColor.fromInt(0xFF1E293B);
  static final _textMuted = PdfColor.fromInt(0xFF64748B);
  static final _softSage = PdfColor.fromInt(0xFFE8F1F0);

  Future<Uint8List> generate({
    required String groupName,
    required List<StudentQrCardData> cards,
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
          margin: const pw.EdgeInsets.fromLTRB(22, 20, 22, 22),
          theme: theme,
          textDirection: pw.TextDirection.rtl,
        ),
        header: (_) => _buildHeader(
          logo: logo,
          groupName: groupName,
          cardCount: cards.length,
          regular: regular,
          bold: bold,
        ),
        build: (_) => [
          pw.Wrap(
            spacing: 12,
            runSpacing: 12,
            children: cards
                .map(
                  (card) => _buildCutCell(
                    logo: logo,
                    card: card,
                    groupName: groupName,
                    regular: regular,
                    bold: bold,
                  ),
                )
                .toList(growable: false),
          ),
        ],
      ),
    );
    return document.save();
  }

  pw.Widget _buildHeader({
    required pw.MemoryImage logo,
    required String groupName,
    required int cardCount,
    required pw.Font regular,
    required pw.Font bold,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 9),
      margin: const pw.EdgeInsets.only(bottom: 12),
      decoration: pw.BoxDecoration(
        border: pw.Border(
          bottom: pw.BorderSide(color: _navy, width: 1.3),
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
                      'بطاقات QR للطلاب',
                      textDirection: pw.TextDirection.rtl,
                      style: pw.TextStyle(
                        font: bold,
                        fontSize: 12,
                        color: _navy,
                      ),
                    ),
                    pw.SizedBox(height: 3),
                    pw.Text(
                      'الفوج: $groupName',
                      textDirection: pw.TextDirection.rtl,
                      style: pw.TextStyle(
                        font: regular,
                        fontSize: 8.5,
                        color: _textMuted,
                      ),
                    ),
                    pw.Text(
                      'إجمالي البطاقات: $cardCount',
                      textDirection: pw.TextDirection.rtl,
                      style: pw.TextStyle(
                        font: regular,
                        fontSize: 8.5,
                        color: _textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 7),
          pw.Row(
            children: [
              pw.Expanded(
                child: pw.Container(height: 2, color: _navy),
              ),
              pw.SizedBox(width: 8),
              pw.Container(width: 34, height: 2, color: _gold),
            ],
          ),
        ],
      ),
    );
  }

  pw.Widget _buildCutCell({
    required pw.MemoryImage logo,
    required StudentQrCardData card,
    required String groupName,
    required pw.Font regular,
    required pw.Font bold,
  }) {
    return pw.Container(
      width: 270,
      padding: const pw.EdgeInsets.all(5),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(
          color: _borderGray,
          width: 0.7,
          style: pw.BorderStyle.dashed,
        ),
      ),
      child: _buildStudentCard(
        logo: logo,
        card: card,
        groupName: groupName,
        regular: regular,
        bold: bold,
      ),
    );
  }

  pw.Widget _buildStudentCard({
    required pw.MemoryImage logo,
    required StudentQrCardData card,
    required String groupName,
    required pw.Font regular,
    required pw.Font bold,
  }) {
    return pw.Container(
      decoration: pw.BoxDecoration(
        color: PdfColors.white,
        border: pw.Border.all(color: _borderGray, width: 0.8),
        borderRadius: pw.BorderRadius.circular(10),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: pw.BoxDecoration(
              color: _navy,
              borderRadius: const pw.BorderRadius.only(
                topLeft: pw.Radius.circular(10),
                topRight: pw.Radius.circular(10),
              ),
            ),
            child: pw.Row(
              children: [
                pw.Text(
                  'بطاقة طالب | Student ID',
                  textDirection: pw.TextDirection.rtl,
                  style: pw.TextStyle(
                    font: regular,
                    fontSize: 8.5,
                    color: PdfColors.white,
                  ),
                ),
                pw.Spacer(),
                pw.Container(
                  width: 22,
                  height: 22,
                  padding: const pw.EdgeInsets.all(2),
                  decoration: const pw.BoxDecoration(
                    color: PdfColors.white,
                    shape: pw.BoxShape.circle,
                  ),
                  child: pw.Image(logo),
                ),
              ],
            ),
          ),
          pw.Container(height: 2, color: _gold),
          pw.Padding(
            padding: const pw.EdgeInsets.fromLTRB(10, 10, 10, 8),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Container(
                  padding: const pw.EdgeInsets.all(7),
                  decoration: pw.BoxDecoration(
                    color: PdfColors.white,
                    border: pw.Border.all(color: _sage, width: 1),
                    borderRadius: pw.BorderRadius.circular(8),
                  ),
                  child: pw.Column(
                    children: [
                      pw.BarcodeWidget(
                        barcode: pw.Barcode.qrCode(),
                        data: card.token,
                        width: 100,
                        height: 100,
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        'امسح الرمز للتحقق',
                        textDirection: pw.TextDirection.rtl,
                        style: pw.TextStyle(
                          font: regular,
                          fontSize: 7.5,
                          color: _textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(height: 8),
                pw.Text(
                  card.student.fullName,
                  textAlign: pw.TextAlign.center,
                  textDirection: pw.TextDirection.rtl,
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: 13,
                    color: _navy,
                  ),
                ),
                pw.SizedBox(height: 7),
                pw.Row(
                  children: [
                    pw.Expanded(
                      child: _buildChip(
                        label: 'رقم الطالب: ${card.student.studentCode}',
                        regular: regular,
                      ),
                    ),
                    pw.SizedBox(width: 6),
                    pw.Expanded(
                      child: _buildChip(
                        label: 'الفوج: $groupName',
                        regular: regular,
                        color: _softSage,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: pw.BoxDecoration(
              color: _softBackground,
              borderRadius: const pw.BorderRadius.only(
                bottomLeft: pw.Radius.circular(10),
                bottomRight: pw.Radius.circular(10),
              ),
            ),
            child: pw.Text(
              'مدرسة روضة القرآن • مسجد مصعب بن عمير',
              textAlign: pw.TextAlign.center,
              textDirection: pw.TextDirection.rtl,
              style: pw.TextStyle(
                font: regular,
                fontSize: 7,
                color: _textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildChip({
    required String label,
    required pw.Font regular,
    PdfColor? color,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
      decoration: pw.BoxDecoration(
        color: color ?? _softBackground,
        borderRadius: pw.BorderRadius.circular(5),
      ),
      child: pw.Text(
        label,
        textAlign: pw.TextAlign.center,
        textDirection: pw.TextDirection.rtl,
        style: pw.TextStyle(
          font: regular,
          fontSize: 7.5,
          color: _textDark,
        ),
      ),
    );
  }
}