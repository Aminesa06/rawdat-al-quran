enum GroupGender {
  male('male', 'ذكور'),
  female('female', 'بنات');

  const GroupGender(this.dbValue, this.labelAr);
  final String dbValue;
  final String labelAr;

  static GroupGender fromDb(String value) {
    return GroupGender.values.firstWhere(
      (g) => g.dbValue == value,
      orElse: () => GroupGender.male,
    );
  }
}

class SchoolGroup {
  const SchoolGroup({
    required this.id,
    required this.name,
    required this.gender,
    this.secondarySupervisorId,
    required this.updatedAt,
    this.isFromCache = false,
  });

  final String id;
  final String name;
  final GroupGender gender;
  final String? secondarySupervisorId;
  final DateTime updatedAt;
  final bool isFromCache;

  factory SchoolGroup.fromJson(
    Map<String, dynamic> json, {
    bool isFromCache = false,
  }) {
    return SchoolGroup(
      id: json['id'] as String,
      name: json['name'] as String,
      gender: GroupGender.fromDb(json['gender'] as String),
      secondarySupervisorId: json['secondary_supervisor_id'] as String?,
      updatedAt: DateTime.parse(json['updated_at'] as String),
      isFromCache: isFromCache,
    );
  }

  Map<String, dynamic> toSqliteMap() {
    return {
      'id': id,
      'name': name,
      'gender': gender.dbValue,
      'secondary_supervisor_id': secondarySupervisorId,
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  factory SchoolGroup.fromSqliteMap(Map<String, dynamic> map) {
    return SchoolGroup(
      id: map['id'] as String,
      name: map['name'] as String,
      gender: GroupGender.fromDb(map['gender'] as String),
      secondarySupervisorId: map['secondary_supervisor_id'] as String?,
      updatedAt: DateTime.parse(map['updated_at'] as String),
      isFromCache: true,
    );
  }
}
