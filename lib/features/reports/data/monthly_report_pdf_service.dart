import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../domain/group_statistics.dart';
import '../domain/reports_repository.dart';
import '../domain/school_report.dart';

class MonthlyReportPdfFontException implements Exception {
  const MonthlyReportPdfFontException(this.message);
  final String message;
  @override
  String toString() => message;
}

class MonthlyReportPdfLogoException implements Exception {
  const MonthlyReportPdfLogoException(this.message);
  final String message;
  @override
  String toString() => message;
}

class MonthlyReportPdfService {
  const MonthlyReportPdfService(
      {Future<ByteData> Function(String path)? assetLoader,
      Future<ByteData> Function(String path)? logoLoader})
      : _assetLoader = assetLoader,
        _logoLoader = logoLoader;

  static const regularFontAsset = 'assets/fonts/IBMPlexSansArabic-Regular.ttf';
  static const boldFontAsset = 'assets/fonts/IBMPlexSansArabic-Bold.ttf';
  static const logoAsset = 'assets/images/logo.jpg';
  final Future<ByteData> Function(String path)? _assetLoader;
  final Future<ByteData> Function(String path)? _logoLoader;

  String _formatDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  String _title(ReportPeriodType type) => switch (type) {
        ReportPeriodType.monthly => 'التقرير الشهري للإحصائيات',
        ReportPeriodType.annual => 'التقرير السنوي للإحصائيات',
        ReportPeriodType.custom => 'تقرير إحصائيات لفترة مخصصة',
      };

  Future<({pw.Font regular, pw.Font bold})> _loadArabicFonts() async {
    try {
      final loader = _assetLoader ?? rootBundle.load;
      return (
        regular: pw.Font.ttf(await loader(regularFontAsset)),
        bold: pw.Font.ttf(await loader(boldFontAsset))
      );
    } catch (e) {
      throw MonthlyReportPdfFontException(
          'تعذر تحميل الخط العربي لتوليد ملف PDF: $e');
    }
  }

  Future<Uint8List> _loadLogo() async {
    try {
      final loader = _logoLoader ?? rootBundle.load;
      return (await loader(logoAsset)).buffer.asUint8List();
    } catch (e) {
      throw MonthlyReportPdfLogoException(
          'تعذر تحميل شعار المدرسة لتوليد ملف PDF: $e');
    }
  }

  /// الأكثر صفحاتٍ خلال الفترة، وعند التساوي الأعلى تقييماً.
  static List<StudentProgressSummary> topByProgress(
      List<StudentProgressSummary> students) {
    final list = students.where((s) => s.periodPages > 0).toList()
      ..sort((a, b) {
        var c = b.periodPages.compareTo(a.periodPages);
        if (c == 0) c = (b.averageStars ?? 0).compareTo(a.averageStars ?? 0);
        return c != 0 ? c : a.studentName.compareTo(b.studentName);
      });
    return list.take(10).toList();
  }

  /// الأعلى حضوراً، وعند التساوي الأكثر حفظاً خلال الفترة.
  static List<StudentProgressSummary> topByAttendance(
      List<StudentProgressSummary> students) {
    final list = students.where((s) => (s.attendanceRate ?? 0) > 0).toList()
      ..sort((a, b) {
        var c = b.attendanceRate!.compareTo(a.attendanceRate!);
        if (c == 0) c = b.periodPages.compareTo(a.periodPages);
        return c != 0 ? c : a.studentName.compareTo(b.studentName);
      });
    return list.take(10).toList();
  }

  /// شهادات للثلاثة الأوائل تقدماً في كل فوج (صفحة لكل طالب).
  /// ترجع null إن لم يوجد مستحقون.
  Future<Uint8List?> generateCertificates({
    required ReportsStatisticsResult stats,
    required DateTime periodStart,
    required DateTime periodEnd,
    required String schoolName,
  }) async {
    final winners = [
      for (final g in stats.groups)
        for (final (i, s) in topByProgress(stats.studentsByProgress
                .where((s) => s.groupId == g.groupId && s.isActive)
                .toList())
            .take(3)
            .indexed)
          (group: g.groupName, rank: i, student: s)
    ];
    if (winners.isEmpty) return null;

    final fonts = await _loadArabicFonts();
    final logo = pw.MemoryImage(await _loadLogo());
    final primary = PdfColor.fromInt(0xFF1B3B4B);
    final secondary = PdfColor.fromInt(0xFF5F8A81);
    const ranks = ['الأولى', 'الثانية', 'الثالثة'];
    final doc = pw.Document(
        theme: pw.ThemeData.withFont(base: fonts.regular, bold: fonts.bold));

    pw.Widget line(String text, double size, PdfColor color,
            {bool bold = false}) =>
        pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 12),
            child: pw.Text(text,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                    fontSize: size,
                    color: color,
                    fontWeight: bold ? pw.FontWeight.bold : null)));

    for (final w in winners) {
      doc.addPage(pw.Page(
          pageFormat: PdfPageFormat.a4.landscape,
          textDirection: pw.TextDirection.rtl,
          margin: const pw.EdgeInsets.all(28),
          build: (_) => pw.Container(
              padding: const pw.EdgeInsets.all(28),
              decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: primary, width: 4)),
              child: pw.Center(
                  child: pw.Column(
                      mainAxisSize: pw.MainAxisSize.min,
                      children: [
                    pw.Image(logo, width: 80, height: 80),
                    pw.SizedBox(height: 10),
                    line(schoolName, 16, secondary, bold: true),
                    line('شهادة تقدير', 34, primary, bold: true),
                    line('تُمنح هذه الشهادة للطالب(ة)', 14, secondary),
                    line(w.student.studentName, 26, primary, bold: true),
                    line(
                        'لإحراز المرتبة ${ranks[w.rank]} في التقدم في الحفظ بفوج ${w.group}',
                        15,
                        primary),
                    line('صفحات الحفظ الجديدة: ${w.student.periodPages}', 13,
                        secondary),
                    line(
                        'من ${_formatDate(periodStart)} إلى ${_formatDate(periodEnd)}',
                        11,
                        secondary),
                    pw.SizedBox(height: 16),
                    line('توقيع الإدارة: ........................', 12,
                        primary),
                  ])))));
    }
    return doc.save();
  }

  Future<Uint8List> generate({
    required ReportsStatisticsResult stats,
    required DateTime periodStart,
    required DateTime periodEnd,
    required String schoolName,
    ReportPeriodType reportType = ReportPeriodType.monthly,
    pw.Font? arabicFont,
    pw.Font? arabicBoldFont,
    Uint8List? logoBytes,
  }) async {
    final fonts = arabicFont == null
        ? await _loadArabicFonts()
        : (regular: arabicFont, bold: arabicBoldFont ?? arabicFont);
    final logo = logoBytes ?? await _loadLogo();
    final primary = PdfColor.fromInt(0xFF1B3B4B);
    final secondary = PdfColor.fromInt(0xFF5F8A81);
    final light = PdfColor.fromInt(0xFFF6F6F2);
    final border = PdfColor.fromInt(0xFFE3E5DF);
    final doc = pw.Document(
        theme: pw.ThemeData.withFont(
            base: fonts.regular,
            bold: fonts.bold,
            fontFallback: [fonts.regular]));
    final periodStartText = _formatDate(periodStart);
    final periodEndText = _formatDate(periodEnd);
    final att = stats.overallAttendanceRate == null
        ? '-'
        : '${(stats.overallAttendanceRate! * 100).toStringAsFixed(1)}%';
    final rating = stats.overallAverageStars == null
        ? '-'
        : '${stats.overallAverageStars!.toStringAsFixed(1)} / 5';
    pw.Widget metric(String label, String value) => pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        decoration: pw.BoxDecoration(
            color: light,
            border: pw.Border.all(color: border),
            borderRadius: pw.BorderRadius.circular(7)),
        child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Text(label,
                  textAlign: pw.TextAlign.right,
                  style: pw.TextStyle(fontSize: 7, color: secondary)),
              pw.SizedBox(height: 1),
              pw.Text(value,
                  textAlign: pw.TextAlign.right,
                  style: pw.TextStyle(
                      fontSize: 11,
                      color: primary,
                      fontWeight: pw.FontWeight.bold))
            ]));
    pw.Widget section(String title) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 16, bottom: 7),
        child: pw.Row(children: [
          pw.Container(width: 4, height: 20, color: secondary),
          pw.SizedBox(width: 7),
          pw.Text(title,
              textAlign: pw.TextAlign.right,
              style: pw.TextStyle(
                  fontSize: 15, color: primary, fontWeight: pw.FontWeight.bold))
        ]));
    pw.Widget table(
            {required List<String> headers,
            required List<List<String>> rows,
            int nameColumn = 0,
            Map<int, pw.TableColumnWidth>? columnWidths,
            pw.TextDirection tableDirection = pw.TextDirection.rtl}) =>
         pw.Directionality(
           textDirection: tableDirection,
           child: pw.TableHelper.fromTextArray(
            headers: headers,
            columnWidths: columnWidths,
            headerDirection: pw.TextDirection.rtl,
            data: rows,
            tableDirection: tableDirection,
            headerDecoration: pw.BoxDecoration(color: primary),
            headerStyle: pw.TextStyle(
                color: PdfColors.white,
                fontSize: 9,
                fontWeight: pw.FontWeight.bold),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellPadding:
                const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            cellAlignments: {
              for (var i = 0; i < headers.length; i++)
                i: i == nameColumn
                    ? pw.Alignment.centerRight
                    : pw.Alignment.center
            },
            rowDecoration: pw.BoxDecoration(color: light),
            oddRowDecoration: const pw.BoxDecoration(color: PdfColors.white),
            border: pw.TableBorder.all(color: border, width: .5),
             headerAlignment: pw.Alignment.center));

    String percent(double? v) =>
        v == null ? '-' : '${(v * 100).toStringAsFixed(1)}%';
    String stars(double? v) => v?.toStringAsFixed(1) ?? '-';

    const rankWidths = <int, pw.TableColumnWidth>{
      0: pw.FlexColumnWidth(.6),
      1: pw.FlexColumnWidth(3),
      2: pw.FlexColumnWidth(1.3),
      3: pw.FlexColumnWidth(1.3),
      4: pw.FlexColumnWidth(1.3),
    };

    pw.Widget subTitle(String title) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 9, bottom: 5),
        child: pw.Text(title,
            style: pw.TextStyle(
                fontSize: 11,
                color: secondary,
                fontWeight: pw.FontWeight.bold)));

    pw.Widget ranking(List<String> headers, List<List<String>> rows) =>
        rows.isEmpty
            ? pw.Text('لا توجد بيانات خلال هذه الفترة',
                style: pw.TextStyle(fontSize: 9, color: secondary))
            : table(
                headers: headers,
                rows: rows,
                nameColumn: 1,
                tableDirection: pw.TextDirection.rtl,
                columnWidths: rankWidths);

    String change(num? now, num? before, {String unit = ''}) {
      if (now == null || before == null) return '-';
      final d = now - before;
      final text = d.abs().toStringAsFixed(unit.isEmpty ? 0 : 1);
      if (double.parse(text) == 0) return 'ثابت';
      return '${d > 0 ? 'زيادة' : 'نقص'} $text$unit';
    }

    List<String> comparisonRow(GroupStatistics g) {
      final now = g.hasAttendance ? g.attendanceRate : null;
      final before = g.previousAttendanceRate;
      return [
        g.groupName,
        percent(now),
        percent(before),
        change(now == null ? null : now * 100,
            before == null ? null : before * 100,
            unit: '%'),
        '${g.periodPages}',
        g.previousPeriodPages?.toString() ?? '-',
        change(g.periodPages, g.previousPeriodPages),
      ];
    }

    List<pw.Widget> honorBoard() {
      final names = {for (final g in stats.groups) g.groupId: g.groupName};
      final top = topByProgress(
              stats.studentsByProgress.where((s) => s.isActive).toList())
          .take(3)
          .toList();
      if (top.isEmpty) return const [];
      return [
        pw.NewPage(freeSpace: 130),
        section('لوحة الشرف'),
        table(
            nameColumn: 1,
            headers: const ['المرتبة', 'الطالب', 'الفوج', 'صفحات الفترة'],
            rows: [
              for (final (i, s) in top.indexed)
                [
                  '${i + 1}',
                  s.studentName,
                  names[s.groupId] ?? '-',
                  '${s.periodPages}'
                ]
            ]),
      ];
    }

    List<pw.Widget> followUp(List<StudentProgressSummary> students) {
      final rows = <List<String>>[];
      for (final s in students) {
        final reasons = [
          if (s.attendanceRate != null && s.attendanceRate! < .5) 'حضور ضعيف',
          if (s.periodPages == 0) 'لا حفظ جديد',
        ];
        if (reasons.isEmpty) continue;
        rows.add(
            [s.studentName, percent(s.attendanceRate), reasons.join('، ')]);
      }
      return [
        pw.NewPage(freeSpace: 90),
        subTitle('طلبة يحتاجون متابعة'),
        rows.isEmpty
            ? pw.Text('لا يوجد',
                style: pw.TextStyle(fontSize: 9, color: secondary))
            : table(
                headers: const ['الطالب', 'نسبة الحضور', 'السبب'],
                rows: rows),
      ];
    }

    List<pw.Widget> groupRanking(GroupStatistics g) {
      final students = stats.studentsByProgress
          .where((s) => s.groupId == g.groupId && s.isActive)
          .toList();
      return [
        pw.NewPage(freeSpace: 200),
        section('فوج: ${g.groupName}'),
        subTitle('أكثر 10 طلبة تقدماً في الحفظ'),
        ranking(const [
          '#',
          'الطالب',
          'صفحات الفترة',
          'إجمالي الصفحات',
          'التقييم'
        ], [
          for (final (i, s) in topByProgress(students).indexed)
            [
              '${i + 1}',
              s.studentName,
              '${s.periodPages}',
              '${s.totalPages}',
              stars(s.averageStars)
            ]
        ]),
        pw.NewPage(freeSpace: 90),
        subTitle('أكثر 10 طلبة مواظبة على الحضور'),
        ranking(const [
          '#',
          'الطالب',
          'نسبة الحضور',
          'صفحات الفترة',
          'التقييم'
        ], [
          for (final (i, s) in topByAttendance(students).indexed)
            [
              '${i + 1}',
              s.studentName,
              percent(s.attendanceRate),
              '${s.periodPages}',
              stars(s.averageStars)
            ]
        ]),
        ...followUp(students),
      ];
    }

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      textDirection: pw.TextDirection.rtl,
      margin: const pw.EdgeInsets.fromLTRB(36, 34, 36, 42),
      header: (_) => pw.Container(height: 3, color: primary),
      footer: (context) => pw.Container(
          padding: const pw.EdgeInsets.only(top: 8),
          decoration: pw.BoxDecoration(
              border: pw.Border(top: pw.BorderSide(color: border))),
          child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(schoolName,
                    style: pw.TextStyle(fontSize: 8, color: secondary)),
                pw.Text('صفحة ${context.pageNumber} من ${context.pagesCount}',
                    style: pw.TextStyle(fontSize: 8, color: secondary))
              ])),
      build: (_) => [
        pw.Container(
            padding: const pw.EdgeInsets.all(14),
            decoration: pw.BoxDecoration(
                color: light,
                border: pw.Border.all(color: border),
                borderRadius: pw.BorderRadius.circular(10)),
            child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.Expanded(
                      child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                          children: [
                        pw.Text(schoolName,
                            textAlign: pw.TextAlign.right,
                            style: pw.TextStyle(
                                fontSize: 20,
                                color: primary,
                                fontWeight: pw.FontWeight.bold)),
                        pw.SizedBox(height: 5),
                        pw.Text(_title(reportType),
                            textAlign: pw.TextAlign.right,
                            style: pw.TextStyle(
                                fontSize: 13,
                                color: secondary,
                                fontWeight: pw.FontWeight.bold)),
                        pw.SizedBox(height: 4),
                        pw.Row(
                          mainAxisAlignment: pw.MainAxisAlignment
                              .start, // في RTL تعني أقصى اليمين
                          mainAxisSize: pw.MainAxisSize.max,
                          children: [
                            pw.Text(
                              'الفترة: ',
                              textDirection: pw.TextDirection.rtl,
                              style: const pw.TextStyle(fontSize: 10),
                            ),
                            pw.SizedBox(width: 4),
                            pw.Directionality(
                              textDirection: pw.TextDirection.ltr,
                              child: pw.Text(
                                '$periodStartText - $periodEndText',
                                style: const pw.TextStyle(fontSize: 10),
                              ),
                            ),
                          ],
                        )
                      ])),
                  pw.SizedBox(width: 16),
                  pw.Container(
                      width: 72,
                      height: 72,
                      padding: const pw.EdgeInsets.all(4),
                      decoration: pw.BoxDecoration(
                          color: PdfColors.white,
                          border: pw.Border.all(color: border),
                          borderRadius: pw.BorderRadius.circular(8)),
                      child: pw.Image(pw.MemoryImage(logo),
                          fit: pw.BoxFit.contain))
                ])),
        // Keep the summary heading and its metric grid together whenever the
        // remaining page space is too small for both.
        pw.NewPage(freeSpace: 180),
        section('ملخص المدرسة'),
        pw.GridView(
            crossAxisCount: 3,
            crossAxisSpacing: 5,
            mainAxisSpacing: 5,
            childAspectRatio: 0.3,
            children: [
              metric('إجمالي الطلبة', '${stats.totalStudents}'),
              metric('الطلبة النشطون', '${stats.activeStudents}'),
              metric('نسبة الحضور', att),
              metric('متوسط التقييم', rating),
              metric('إجمالي الصفحات المحفوظة', '${stats.totalMemorizedPages}'),
              metric('صفحات الفترة', '${stats.periodPages}')
            ]),
        ...honorBoard(),
        section('إحصائيات الأفواج'),
        table(
            headers: const ['الفوج', 'الطلبة', 'الحضور', 'الصفحات المحفوظة'],
            rows: stats.groups
                .map((g) => [
                      g.groupName,
                      '${g.totalStudents}',
                      '${(g.attendanceRate * 100).toStringAsFixed(1)}%',
                      '${g.totalMemorizedPages}'
                    ])
                .toList()),
        pw.NewPage(freeSpace: 120),
        section('المقارنة بالفترة السابقة'),
        table(headers: const [
          'الفوج',
          'الحضور',
          'الحضور السابق',
          'الفرق',
          'صفحات الفترة',
          'الصفحات السابقة',
          'الفرق'
        ], rows: [
          for (final g in stats.groups) comparisonRow(g)
        ]),
        for (final g in stats.groups) ...groupRanking(g),
      ],
    ));
    return doc.save();
  }
}
