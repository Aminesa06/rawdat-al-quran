class GroupStatistics {
  const GroupStatistics({
    required this.groupId,
    required this.groupName,
    required this.totalStudents,
    required this.activeStudents,
    required this.attendanceRate,
    required this.averageStars,
    required this.totalMemorizedAyahs,
    this.totalMemorizedPages = 0,
    this.topStudentsCount = 0,
    this.needsFollowUpCount = 0,
    this.periodPages = 0,
    this.hasAttendance = false,
    this.previousAttendanceRate,
    this.previousPeriodPages,
  });

  final String groupId;
  final String groupName;
  final int totalStudents;
  final int activeStudents;
  final double attendanceRate;
  final double averageStars;
  final int totalMemorizedAyahs;
  final int totalMemorizedPages;
  final int topStudentsCount;
  final int needsFollowUpCount;
  final int periodPages;
  final bool hasAttendance;

  /// null عند عدم وجود بيانات في الفترة السابقة.
  final double? previousAttendanceRate;
  final int? previousPeriodPages;
}
