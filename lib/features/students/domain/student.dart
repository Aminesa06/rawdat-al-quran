class Student {
  const Student({
    required this.id,
    required this.studentCode,
    required this.firstName,
    required this.lastName,
    required this.birthDate,
    required this.guardianName,
    required this.guardianPhone,
    required this.groupId,
    required this.isActive,
    required this.updatedAt,
    this.isFromCache = false,
  });

  final String id;
  final String studentCode;
  final String firstName;
  final String lastName;
  final DateTime birthDate;
  final String guardianName;
  final String? guardianPhone;
  final String groupId;
  final bool isActive;
  final DateTime updatedAt;
  final bool isFromCache;

  String get fullName => '$firstName $lastName'.trim();

  /// حساب العمر آلياً بالسنوات انطلاقاً من تاريخ الميلاد (القسم 38.1).
  int calculateAgeAt(DateTime referenceDate) {
    var age = referenceDate.year - birthDate.year;
    if (referenceDate.month < birthDate.month ||
        (referenceDate.month == birthDate.month &&
            referenceDate.day < birthDate.day)) {
      age--;
    }
    return age < 0 ? 0 : age;
  }

  int get age => calculateAgeAt(DateTime.now());

  factory Student.fromJson(
    Map<String, dynamic> json, {
    bool isFromCache = false,
  }) {
    return Student(
      id: json['id'] as String,
      studentCode: json['student_code'] as String,
      firstName: json['first_name'] as String,
      lastName: json['last_name'] as String,
      birthDate: DateTime.parse(json['birth_date'] as String),
      guardianName: json['guardian_name'] as String,
      guardianPhone: json['guardian_phone'] as String?,
      groupId: json['group_id'] as String,
      isActive: json['is_active'] as bool? ?? true,
      updatedAt: DateTime.parse(json['updated_at'] as String),
      isFromCache: isFromCache,
    );
  }

  Map<String, dynamic> toSqliteMap() {
    return {
      'id': id,
      'student_code': studentCode,
      'first_name': firstName,
      'last_name': lastName,
      'birth_date': birthDate.toIso8601String().split('T').first,
      'guardian_name': guardianName,
      'guardian_phone': guardianPhone,
      'group_id': groupId,
      'is_active': isActive ? 1 : 0,
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  factory Student.fromSqliteMap(Map<String, dynamic> map) {
    return Student(
      id: map['id'] as String,
      studentCode: map['student_code'] as String,
      firstName: map['first_name'] as String,
      lastName: map['last_name'] as String,
      birthDate: DateTime.parse(map['birth_date'] as String),
      guardianName: map['guardian_name'] as String,
      guardianPhone: map['guardian_phone'] as String?,
      groupId: map['group_id'] as String,
      isActive: (map['is_active'] as int? ?? 1) == 1,
      updatedAt: DateTime.parse(map['updated_at'] as String),
      isFromCache: true,
    );
  }
}
