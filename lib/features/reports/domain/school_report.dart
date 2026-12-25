enum ReportPeriodType {
  monthly('monthly', 'شهري'),
  annual('annual', 'سنوي'),
  custom('custom', 'فترة مخصصة');

  const ReportPeriodType(this.dbValue, this.labelAr);
  final String dbValue;
  final String labelAr;

  static ReportPeriodType fromDb(String value) {
    return ReportPeriodType.values.firstWhere(
      (t) => t.dbValue == value,
      orElse: () => ReportPeriodType.monthly,
    );
  }
}

class SchoolReport {
  const SchoolReport({
    required this.id,
    required this.reportType,
    required this.periodStart,
    required this.periodEnd,
    this.groupId,
    this.storagePath,
    this.summaryData = const {},
    this.generatedBy,
    this.isAuto = false,
    required this.createdAt,
  });

  final String id;
  final ReportPeriodType reportType;
  final DateTime periodStart;
  final DateTime periodEnd;
  final String? groupId;
  final String? storagePath;
  final Map<String, dynamic> summaryData;
  final String? generatedBy;
  final bool isAuto;
  final DateTime createdAt;

  factory SchoolReport.fromJson(Map<String, dynamic> json) {
    final rawSummary = json['summary_data'];
    return SchoolReport(
      id: json['id'] as String,
      reportType: ReportPeriodType.fromDb(json['report_type'] as String),
      periodStart: DateTime.parse(json['period_start'] as String),
      periodEnd: DateTime.parse(json['period_end'] as String),
      groupId: json['group_id'] as String?,
      storagePath: json['storage_path'] as String?,
      summaryData: rawSummary is Map<String, dynamic>
          ? Map<String, dynamic>.from(rawSummary)
          : const {},
      generatedBy: json['generated_by'] as String?,
      isAuto: json['is_auto'] as bool? ?? false,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'report_type': reportType.dbValue,
      'period_start': periodStart.toIso8601String().split('T').first,
      'period_end': periodEnd.toIso8601String().split('T').first,
      'group_id': groupId,
      'storage_path': storagePath,
      'summary_data': summaryData,
      'generated_by': generatedBy,
      'is_auto': isAuto,
      'created_at': createdAt.toIso8601String(),
    };
  }
}
