import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/security/direct_write_guard.dart';
import '../../attendance/domain/attendance_record.dart';
import '../../auth/domain/user_profile.dart';
import '../../groups/data/supabase_groups_repository.dart';
import '../../groups/domain/school_group.dart';
import '../../memorization/data/quran_warsh_service.dart';
import '../../memorization/domain/memorization_progress_service.dart';
import '../../memorization/domain/memorization_record.dart';
import '../../students/domain/student.dart';
import '../domain/group_statistics.dart';
import '../domain/reports_repository.dart';
import '../domain/school_report.dart';

class UnauthorizedReportActionException implements Exception {
  const UnauthorizedReportActionException(this.message);
  final String message;

  @override
  String toString() => message;
}

class DuplicateReportArchiveException implements Exception {
  const DuplicateReportArchiveException(this.message);
  final String message;

  @override
  String toString() => message;
}

class ReportArchiveException implements Exception {
  const ReportArchiveException(this.message);
  final String message;

  @override
  String toString() => message;
}

class SupabaseReportsRepository implements ReportsRepository {
  SupabaseReportsRepository({
    required SupabaseClient? supabase,
    required QuranWarshService quranService,
    DirectWriteGuard? directWriteGuard,
    Future<bool> Function(String startStr, String endStr, String? groupId)?
        duplicateChecker,
    Future<void> Function(String path, Uint8List bytes)? storageUploader,
    Future<Uint8List> Function(String path)? storageDownloader,
    Future<void> Function(String path)? storageRemover,
    Future<Map<String, dynamic>> Function(Map<String, dynamic> row)?
        reportInserter,
  })  : _supabase = supabase,
        _quranService = quranService,
        _directWriteGuard = directWriteGuard,
        _duplicateChecker = duplicateChecker,
        _storageUploader = storageUploader,
        _storageDownloader = storageDownloader,
        _storageRemover = storageRemover,
        _reportInserter = reportInserter;

  final SupabaseClient? _supabase;
  final QuranWarshService _quranService;
  final DirectWriteGuard? _directWriteGuard;
  final Future<bool> Function(String startStr, String endStr, String? groupId)?
      _duplicateChecker;
  final Future<void> Function(String path, Uint8List bytes)? _storageUploader;
  final Future<Uint8List> Function(String path)? _storageDownloader;
  final Future<void> Function(String path)? _storageRemover;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> row)?
      _reportInserter;

  SupabaseClient _requireClient(String message) {
    final client = _supabase;
    if (client == null) {
      throw OfflineOperationException(message);
    }
    return client;
  }

  String _formatDate(DateTime d) => d.toIso8601String().split('T').first;

  void _validatePeriod(DateTime start, DateTime end) {
    if (start.isAfter(end)) {
      throw const ReportArchiveException(
        'بداية الفترة لا يمكن أن تكون بعد نهايتها.',
      );
    }
  }

  Future<Set<String>?> _resolveAllowedGroupIds(
    SupabaseClient client,
    UserProfile user,
  ) async {
    if (user.role == UserRole.instructor) {
      throw const UnauthorizedReportActionException(
        'ليس لديك صلاحية الاطلاع على التقارير.',
      );
    }
    if (user.role != UserRole.secondarySupervisor) return null;

    final rows = await client
        .from('groups')
        .select('id')
        .eq('secondary_supervisor_id', user.id);
    return (rows as List<dynamic>)
        .map((row) => (row as Map<String, dynamic>)['id'] as String)
        .toSet();
  }

  void _validateRequestedGroup(String? groupId, Set<String>? allowedGroupIds) {
    if (allowedGroupIds == null) return;
    if (groupId == null || !allowedGroupIds.contains(groupId)) {
      throw const UnauthorizedReportActionException(
        'لا تملك صلاحية الاطلاع على هذا الفوج.',
      );
    }
  }

  void _validateArchiveMutation(String actorId) {
    final guard = _directWriteGuard;
    if (guard == null) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.missingIdentity,
        'لا يمكن تنفيذ الكتابة البعيدة دون حارس كتابة موثوق.',
      );
    }
    guard.validateRemote(
      actorId: actorId,
      operation: DirectWriteOperation.reports,
      allowedRoles: const {UserRole.admin},
    );
  }

  @override
  Future<List<SchoolReport>> fetchSavedReports({
    required UserProfile user,
    ReportPeriodType? reportType,
    String? groupId,
  }) async {
    final client =
        _requireClient('يتطلب جلب التقارير المحفوظة اتصالاً بالإنترنت.');
    try {
      final allowedGroupIds = await _resolveAllowedGroupIds(client, user);
      _validateRequestedGroup(groupId, allowedGroupIds);
      var query = client.from('reports').select();
      if (reportType != null) {
        query = query.eq('report_type', reportType.dbValue);
      }
      if (groupId != null && groupId.isNotEmpty) {
        query = query.eq('group_id', groupId);
      } else if (allowedGroupIds != null) {
        if (allowedGroupIds.isEmpty) return const [];
        query = query.inFilter('group_id', allowedGroupIds.toList());
      }
      final rows = await query.order('created_at', ascending: false);
      return (rows as List<dynamic>)
          .map((e) => SchoolReport.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
    } on PostgrestException catch (e) {
      if (e.code == '42501') {
        throw const UnauthorizedReportActionException(
          'ليس لديك صلاحية الاطلاع على التقارير.',
        );
      }
      rethrow;
    }
  }

  @override
  Future<ReportsStatisticsResult> fetchStatistics({
    required UserProfile user,
    required DateTime periodStart,
    required DateTime periodEnd,
    String? groupId,
  }) async {
    final client = _requireClient('يتطلب جلب الإحصائيات اتصالاً بالإنترنت.');
    _validatePeriod(periodStart, periodEnd);
    final startStr = _formatDate(periodStart);
    final endStr = _formatDate(periodEnd);

    try {
      final allowedGroupIds = await _resolveAllowedGroupIds(client, user);
      _validateRequestedGroup(groupId, allowedGroupIds);
      if (allowedGroupIds != null && allowedGroupIds.isEmpty) {
        return computeStatistics(
          groups: const [],
          students: const [],
          attendanceRows: const [],
          memorizationRows: const [],
          ratingRows: const [],
          quranData: await _quranService.load(),
        );
      }
      var groupsQuery = client.from('groups').select();
      if (groupId != null && groupId.isNotEmpty) {
        groupsQuery = groupsQuery.eq('id', groupId);
      } else if (allowedGroupIds != null) {
        groupsQuery = groupsQuery.inFilter('id', allowedGroupIds.toList());
      }
      final groupRows = await groupsQuery;
      final groups = (groupRows as List<dynamic>)
          .map((e) => SchoolGroup.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);

      var studentsQuery =
          client.from('students').select().isFilter('deleted_at', null);
      if (groupId != null && groupId.isNotEmpty) {
        studentsQuery = studentsQuery.eq('group_id', groupId);
      } else if (allowedGroupIds != null) {
        studentsQuery =
            studentsQuery.inFilter('group_id', allowedGroupIds.toList());
      }
      final studentRows = await studentsQuery;
      final students = (studentRows as List<dynamic>)
          .map((e) => Student.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);

      var attQuery = client
          .from('attendance')
          .select(
              'student_id, status, sessions!inner(group_id, session_date, allowed_ops)')
          .gte('sessions.session_date', startStr)
          .lte('sessions.session_date', endStr);
      if (groupId != null && groupId.isNotEmpty) {
        attQuery = attQuery.eq('sessions.group_id', groupId);
      } else if (allowedGroupIds != null) {
        attQuery = attQuery.inFilter(
          'sessions.group_id',
          allowedGroupIds.toList(),
        );
      }
      final attRows = await _fetchAll(
        (from, to) => attQuery.order('id').range(from, to),
      );

      var memQuery = client
          .from('memorization_records')
          .select('*, sessions!inner(group_id, session_date)')
          .gte('sessions.session_date', startStr)
          .lte('sessions.session_date', endStr);
      if (groupId != null && groupId.isNotEmpty) {
        memQuery = memQuery.eq('sessions.group_id', groupId);
      } else if (allowedGroupIds != null) {
        memQuery = memQuery.inFilter(
          'sessions.group_id',
          allowedGroupIds.toList(),
        );
      }
      final memRows = await _fetchAll(
        (from, to) => memQuery.order('id').range(from, to),
      );

      // سجلات ما قبل الفترة: لازمة لحساب الحفظ الجديد خلال الفترة.
      // تُجلب على دفعات من الطلبة لتفادي طول رابط الطلب.
      final priorMemRows = <Map<String, dynamic>>[];
      final studentIds = students.map((s) => s.id).toList();
      for (var i = 0; i < studentIds.length; i += 100) {
        final chunk = studentIds.skip(i).take(100).toList();
        priorMemRows.addAll(await _fetchAll(
          (from, to) => client
              .from('memorization_records')
              .select('*, sessions!inner(session_date)')
              .inFilter('student_id', chunk)
              .lt('sessions.session_date', startStr)
              .order('id')
              .range(from, to),
        ));
      }

      var ratQuery = client
          .from('student_ratings')
          .select('student_id, stars, sessions!inner(group_id, session_date)')
          .gte('sessions.session_date', startStr)
          .lte('sessions.session_date', endStr);
      if (groupId != null && groupId.isNotEmpty) {
        ratQuery = ratQuery.eq('sessions.group_id', groupId);
      } else if (allowedGroupIds != null) {
        ratQuery = ratQuery.inFilter(
          'sessions.group_id',
          allowedGroupIds.toList(),
        );
      }
      final ratRows = await _fetchAll(
        (from, to) => ratQuery.order('id').range(from, to),
      );

      final previous = previousPeriod(periodStart, periodEnd);
      final groupIds = groups.map((g) => g.id).toList();
      final previousAttRows = groupIds.isEmpty
          ? <Map<String, dynamic>>[]
          : await _fetchAll(
              (from, to) => client
                  .from('attendance')
                  .select(
                      'student_id, status, sessions!inner(group_id, session_date, allowed_ops)')
                  .gte('sessions.session_date', _formatDate(previous.start))
                  .lte('sessions.session_date', _formatDate(previous.end))
                  .inFilter('sessions.group_id', groupIds)
                  .order('id')
                  .range(from, to),
            );

      final quranData = await _quranService.load();

      return computeStatistics(
        groups: groups,
        students: students,
        attendanceRows: attRows,
        memorizationRows: memRows,
        ratingRows: ratRows,
        priorMemorizationRows: priorMemRows,
        previousAttendanceRows: previousAttRows,
        previousStart: previous.start,
        quranData: quranData,
      );
    } on PostgrestException catch (e) {
      if (e.code == '42501') {
        throw const UnauthorizedReportActionException(
          'ليس لديك صلاحية الاطلاع على الإحصائيات.',
        );
      }
      rethrow;
    }
  }

  /// Supabase يقتطع النتائج (1000 سطر افتراضياً)، لذا نجلبها على صفحات.
  static Future<List<Map<String, dynamic>>> _fetchAll(
    Future<List<Map<String, dynamic>>> Function(int from, int to) fetch,
  ) async {
    const pageSize = 1000;
    final all = <Map<String, dynamic>>[];
    while (true) {
      final rows = await fetch(all.length, all.length + pageSize - 1);
      all.addAll(rows);
      if (rows.isEmpty) return all;
    }
  }

  /// الصفحات التي تغطيها نطاقات الآيات المسجلة فعلياً.
  static int _recordedPages(
    List<MemorizationRecord> records,
    QuranWarshData quranData,
  ) {
    final pages = <int>{};
    for (final r in records) {
      for (var ayah = r.ayahFrom; ayah <= r.ayahTo; ayah++) {
        final page = quranData.getPageForAyah(r.surahNumber, ayah);
        if (page != null) pages.add(page);
      }
    }
    return pages.length;
  }

  /// الشهر السابق للفترة الشهرية، وإلا فترة بنفس الطول قبلها.
  static ({DateTime start, DateTime end}) previousPeriod(
      DateTime start, DateTime end) {
    final s = DateTime.utc(start.year, start.month, start.day);
    final e = DateTime.utc(end.year, end.month, end.day);
    final prevEnd = s.subtract(const Duration(days: 1));
    final fullMonth =
        s.day == 1 && e == DateTime.utc(s.year, s.month + 1, 0);
    return (
      start: fullMonth
          ? DateTime.utc(s.year, s.month - 1, 1)
          : prevEnd.subtract(e.difference(s)),
      end: prevEnd,
    );
  }

  static int _newPages(
    List<MemorizationRecord> prior,
    List<MemorizationRecord> current,
    QuranWarshData quranData,
  ) {
    if (prior.isEmpty) return _recordedPages(current, quranData);
    const service = MemorizationProgressService();
    int pages(List<MemorizationRecord> r) =>
        service.calculate(records: r, quranData: quranData).memorizedPages;
    return pages([...prior, ...current]) - pages(prior);
  }

  /// سطور الحضور المحتسبة فقط، مجمعة حسب الفوج.
  static Map<String, double> _groupAttendance(
      List<Map<String, dynamic>> rows) {
    final counts = <String, ({int present, int total})>{};
    for (final row in rows) {
      final session = row['sessions'] as Map<String, dynamic>?;
      final raw = session?['allowed_ops'];
      final ops = raw is String ? jsonDecode(raw) : raw;
      if (ops is! Map || ops['attendance'] != true) continue;
      final id = session?['group_id'] as String? ?? '';
      final prev = counts[id] ?? (present: 0, total: 0);
      final present = row['status'] == AttendanceStatus.present.dbValue;
      counts[id] = (
        present: prev.present + (present ? 1 : 0),
        total: prev.total + 1,
      );
    }
    return counts.map((k, v) => MapEntry(k, v.present / v.total));
  }

  static ReportsStatisticsResult computeStatistics({
    required List<SchoolGroup> groups,
    required List<Student> students,
    required List<Map<String, dynamic>> attendanceRows,
    required List<Map<String, dynamic>> memorizationRows,
    required List<Map<String, dynamic>> ratingRows,
    required QuranWarshData quranData,
    List<Map<String, dynamic>> priorMemorizationRows = const [],
    List<Map<String, dynamic>> previousAttendanceRows = const [],
    DateTime? previousStart,
  }) {
    const progressService = MemorizationProgressService();

    // Filter attendance to sessions where allowed_ops.attendance == true
    final eligibleAttByStudent = <String, ({int present, int total})>{};
    final eligibleAttByGroup = <String, ({int present, int total})>{};
    var overallPresent = 0;
    var overallAttTotal = 0;

    for (final row in attendanceRows) {
      final session = row['sessions'] as Map<String, dynamic>?;
      final rawOps = session?['allowed_ops'];
      final Map<String, dynamic> opsMap;
      if (rawOps is Map<String, dynamic>) {
        opsMap = rawOps;
      } else if (rawOps is String) {
        opsMap = jsonDecode(rawOps) as Map<String, dynamic>;
      } else {
        opsMap = const <String, dynamic>{};
      }
      if (opsMap['attendance'] != true) continue;

      final studentId = row['student_id'] as String;
      final groupId = session?['group_id'] as String? ?? '';
      final isPresent = row['status'] == AttendanceStatus.present.dbValue;

      overallAttTotal++;
      if (isPresent) overallPresent++;

      final prevStu = eligibleAttByStudent[studentId] ?? (present: 0, total: 0);
      eligibleAttByStudent[studentId] = (
        present: prevStu.present + (isPresent ? 1 : 0),
        total: prevStu.total + 1,
      );

      final prevGrp = eligibleAttByGroup[groupId] ?? (present: 0, total: 0);
      eligibleAttByGroup[groupId] = (
        present: prevGrp.present + (isPresent ? 1 : 0),
        total: prevGrp.total + 1,
      );
    }

    // Group memorization records by student & group
    final memByStudent = <String, List<MemorizationRecord>>{};
    final memByGroup = <String, List<MemorizationRecord>>{};
    final allMem = <MemorizationRecord>[];

    for (final row in memorizationRows) {
      final record = MemorizationRecord.fromJson(row);
      final session = row['sessions'] as Map<String, dynamic>?;
      final groupId = session?['group_id'] as String? ?? '';
      allMem.add(record);
      memByStudent.putIfAbsent(record.studentId, () => []).add(record);
      memByGroup.putIfAbsent(groupId, () => []).add(record);
    }

    final priorByStudent = <String, List<MemorizationRecord>>{};
    for (final row in priorMemorizationRows) {
      final record = MemorizationRecord.fromJson(row);
      priorByStudent.putIfAbsent(record.studentId, () => []).add(record);
    }

    final previousStartStr =
        previousStart?.toIso8601String().split('T').first;
    final previousAtt = _groupAttendance(previousAttendanceRows);
    final previousPagesByStudent = <String, int>{};
    if (previousStartStr != null) {
      final before = <String, List<MemorizationRecord>>{};
      final within = <String, List<MemorizationRecord>>{};
      for (final row in priorMemorizationRows) {
        final date = (row['sessions'] as Map)['session_date'] as String;
        final record = MemorizationRecord.fromJson(row);
        final target =
            date.compareTo(previousStartStr) < 0 ? before : within;
        target.putIfAbsent(record.studentId, () => []).add(record);
      }
      for (final entry in within.entries) {
        previousPagesByStudent[entry.key] =
            _newPages(before[entry.key] ?? const [], entry.value, quranData);
      }
    }

    // Group ratings by student & group
    final starsByStudent = <String, List<int>>{};
    final starsByGroup = <String, List<int>>{};
    final allStars = <int>[];

    for (final row in ratingRows) {
      final stars = row['stars'] as int;
      final studentId = row['student_id'] as String;
      final session = row['sessions'] as Map<String, dynamic>?;
      final groupId = session?['group_id'] as String? ?? '';
      allStars.add(stars);
      starsByStudent.putIfAbsent(studentId, () => []).add(stars);
      starsByGroup.putIfAbsent(groupId, () => []).add(stars);
    }

    final progressByStudent = <String, MemorizationProgress>{};
    final studentSummaries = students.map((s) {
      final sProgress = progressService.calculate(
        records: memByStudent[s.id] ?? const [],
        quranData: quranData,
      );
      progressByStudent[s.id] = sProgress;

      final current = memByStudent[s.id] ?? const <MemorizationRecord>[];
      final prior = priorByStudent[s.id] ?? const <MemorizationRecord>[];
      final endPages = progressService.calculate(
        records: [...prior, ...current],
        quranData: quranData,
      ).memorizedPages;
      final periodPages = _newPages(prior, current, quranData);
      final sAtt = eligibleAttByStudent[s.id];
      final sStars = starsByStudent[s.id] ?? const <int>[];
      return StudentProgressSummary(
        studentId: s.id,
        studentName: s.fullName,
        groupId: s.groupId,
        memorizedAyahs: sProgress.memorizedAyahs,
        memorizedPages: sProgress.memorizedPages,
        periodPages: periodPages,
        totalPages: endPages,
        isActive: s.isActive,
        attendanceRate:
            (sAtt != null && sAtt.total > 0) ? sAtt.present / sAtt.total : null,
        averageStars: sStars.isEmpty
            ? null
            : sStars.reduce((a, b) => a + b) / sStars.length,
      );
    }).toList()
      ..sort((a, b) => a.studentName.compareTo(b.studentName));

    final totalById = {
      for (final s in studentSummaries) s.studentId: s.totalPages
    };
    final periodById = {
      for (final s in studentSummaries) s.studentId: s.periodPages
    };

    final groupStats = groups.map((g) {
      final gStudents = students.where((s) => s.groupId == g.id).toList();
      final gActive = gStudents.where((s) => s.isActive).length;
      final gAtt = eligibleAttByGroup[g.id];
      final attRate =
          (gAtt != null && gAtt.total > 0) ? gAtt.present / gAtt.total : 0.0;
      final gStars = starsByGroup[g.id] ?? const <int>[];
      final avgStars =
          gStars.isEmpty ? 0.0 : gStars.reduce((a, b) => a + b) / gStars.length;
      final gProgress = progressService.calculate(
        records: memByGroup[g.id] ?? const [],
        quranData: quranData,
      );
      final groupMemorizedPages = gStudents.fold<int>(
        0,
        (sum, student) =>
            sum + (totalById[student.id] ?? 0),
      );

      return GroupStatistics(
        groupId: g.id,
        groupName: g.name,
        totalStudents: gStudents.length,
        activeStudents: gActive,
        attendanceRate: attRate,
        averageStars: avgStars,
        totalMemorizedAyahs: gProgress.memorizedAyahs,
        totalMemorizedPages: groupMemorizedPages,
        periodPages: gStudents.fold<int>(
            0, (sum, st) => sum + (periodById[st.id] ?? 0)),
        hasAttendance: gAtt != null && gAtt.total > 0,
        previousAttendanceRate: previousAtt[g.id],
        previousPeriodPages:
            gStudents.any((st) => previousPagesByStudent.containsKey(st.id))
                ? gStudents.fold<int>(0,
                    (sum, st) => sum + (previousPagesByStudent[st.id] ?? 0))
                : null,
      );
    }).toList()
      ..sort((a, b) {
        final memCmp = b.totalMemorizedAyahs.compareTo(a.totalMemorizedAyahs);
        if (memCmp != 0) return memCmp;
        return b.attendanceRate.compareTo(a.attendanceRate);
      });

    final overallProgress = progressService.calculate(
      records: allMem,
      quranData: quranData,
    );

    return ReportsStatisticsResult(
      groups: groupStats,
      totalStudents: students.length,
      activeStudents: students.where((s) => s.isActive).length,
      overallAttendanceRate:
          overallAttTotal > 0 ? overallPresent / overallAttTotal : null,
      overallAverageStars: allStars.isEmpty
          ? null
          : allStars.reduce((a, b) => a + b) / allStars.length,
      totalMemorizedAyahs: overallProgress.memorizedAyahs,
      totalMemorizedPages: studentSummaries.fold<int>(
        0,
        (sum, student) => sum + student.totalPages,
      ),
      periodPages: studentSummaries.fold<int>(
          0, (sum, student) => sum + student.periodPages),
      studentsByProgress: studentSummaries,
    );
  }

  @override
  Future<SchoolReport> archiveMonthlyReport({
    required UserProfile actor,
    required DateTime periodStart,
    required DateTime periodEnd,
    required Uint8List pdfBytes,
    required Map<String, dynamic> summaryData,
    ReportPeriodType reportType = ReportPeriodType.monthly,
    String? groupId,
  }) async {
    if (actor.role != UserRole.admin) {
      throw const UnauthorizedReportActionException(
        'أرشفة التقارير متاحة للأدمن فقط.',
      );
    }
    _validateArchiveMutation(actor.id);

    final hasCustomCallbacks =
        _storageUploader != null && _reportInserter != null;
    final client = hasCustomCallbacks
        ? _supabase
        : _requireClient('يتطلب أرشفة التقرير اتصالاً بالإنترنت.');

    final startStr = _formatDate(periodStart);
    final endStr = _formatDate(periodEnd);

    final isDuplicate = await _checkDuplicateMonthlyReport(
      client: client,
      startStr: startStr,
      endStr: endStr,
      groupId: groupId,
    );
    if (isDuplicate) {
      throw const DuplicateReportArchiveException(
        'يوجد تقرير شهري مؤرشف مسبقاً لهذه الفترة وهذا الفوج.',
      );
    }

    final scope = (groupId != null && groupId.isNotEmpty) ? groupId : 'school';
    final storagePath =
        '${reportType.dbValue}/$scope/${startStr}_$endStr\_${DateTime.now().microsecondsSinceEpoch}.pdf';

    try {
      if (_storageUploader != null) {
        await _storageUploader(storagePath, pdfBytes);
      } else {
        await client!.storage.from('reports').uploadBinary(
              storagePath,
              pdfBytes,
              fileOptions: const FileOptions(contentType: 'application/pdf'),
            );
      }
    } on StorageException catch (e) {
      throw ReportArchiveException('تعذر رفع ملف التقرير: ${e.message}');
    }

    try {
      final payload = <String, dynamic>{
        'report_type': reportType.dbValue,
        'period_start': startStr,
        'period_end': endStr,
        'group_id': groupId,
        'storage_path': storagePath,
        'summary_data': summaryData,
        'generated_by': actor.id,
        'is_auto': false,
      };
      final Map<String, dynamic> row;
      if (_reportInserter != null) {
        row = await _reportInserter(payload);
      } else {
        row = await client!.from('reports').insert(payload).select().single();
      }
      return SchoolReport.fromJson(row);
    } on PostgrestException catch (e) {
      await _cleanupUploadedFile(
        client,
        storagePath,
        actorId: actor.id,
      );
      if (e.code == '42501') {
        throw const UnauthorizedReportActionException(
          'ليس لديك صلاحية حفظ سجل التقرير.',
        );
      }
      rethrow;
    } catch (_) {
      await _cleanupUploadedFile(
        client,
        storagePath,
        actorId: actor.id,
      );
      rethrow;
    }
  }

  Future<bool> _checkDuplicateMonthlyReport({
    required SupabaseClient? client,
    required String startStr,
    required String endStr,
    required String? groupId,
  }) async {
    if (_duplicateChecker != null) {
      return _duplicateChecker(startStr, endStr, groupId);
    }
    var query = client!
        .from('reports')
        .select('id')
        .eq('report_type', ReportPeriodType.monthly.dbValue)
        .eq('period_start', startStr)
        .eq('period_end', endStr);
    if (groupId != null && groupId.isNotEmpty) {
      query = query.eq('group_id', groupId);
    } else {
      query = query.isFilter('group_id', null);
    }
    final existing = await query.limit(1);
    return (existing as List<dynamic>).isNotEmpty;
  }

  Future<void> _cleanupUploadedFile(SupabaseClient? client, String storagePath,
      {required String actorId}) async {
    try {
      _validateArchiveMutation(actorId);
      if (_storageRemover != null) {
        await _storageRemover(storagePath);
      } else if (client != null) {
        await client.storage.from('reports').remove([storagePath]);
      }
    } catch (e) {
      debugPrint('Report storage cleanup failed: $e');
    }
  }

  @override
  Future<Uint8List> downloadReportPdf({
    required UserProfile user,
    required SchoolReport report,
  }) async {
    if (user.role == UserRole.instructor) {
      throw const UnauthorizedReportActionException(
        'ليس لديك صلاحية تنزيل التقارير.',
      );
    }
    final client = _supabase;
    if (user.role == UserRole.secondarySupervisor) {
      if (client == null) {
        throw const OfflineOperationException(
          'يتطلب التحقق من نطاق التقرير اتصالاً بالإنترنت.',
        );
      }
      final allowedGroupIds = await _resolveAllowedGroupIds(client, user);
      _validateRequestedGroup(report.groupId, allowedGroupIds);
    }
    final path = report.storagePath;
    if (path == null || path.isEmpty) {
      throw const ReportArchiveException(
        'لا يوجد ملف PDF مؤرشف لهذا التقرير.',
      );
    }
    if (_storageDownloader != null) {
      return _storageDownloader(path);
    }
    final downloadClient =
        _requireClient('يتطلب تنزيل التقرير اتصالاً بالإنترنت.');
    try {
      return await downloadClient.storage.from('reports').download(path);
    } on StorageException catch (e) {
      throw ReportArchiveException('تعذر تنزيل ملف التقرير: ${e.message}');
    }
  }
}
