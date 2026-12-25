import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/database/scoped_local_database.dart';
import '../../../core/security/direct_write_guard.dart';
import '../../auth/domain/user_profile.dart';
import '../../groups/data/supabase_groups_repository.dart';
import '../domain/student.dart';
import '../domain/student_history_entry.dart';
import '../domain/student_note.dart';
import '../domain/student_transfer.dart';
import '../domain/students_repository.dart';

class UnauthorizedStudentActionException implements Exception {
  const UnauthorizedStudentActionException(this.message);
  final String message;

  @override
  String toString() => message;
}

class InvalidStudentDataException implements Exception {
  const InvalidStudentDataException(this.message);
  final String message;

  @override
  String toString() => message;
}

class SupabaseStudentsRepository implements StudentsRepository {
  SupabaseStudentsRepository({
    required SupabaseClient? supabase,
    required ScopedLocalDatabase localDatabase,
    DirectWriteGuard? directWriteGuard,
    Future<List<Map<String, dynamic>>> Function()? remoteStudentsFetcher,
    Future<List<Student>> Function({String? groupId, bool? isActive})?
        localStudentsReader,
    Future<void> Function(List<Student> students)? studentsCacheWriter,
    Future<Map<String, dynamic>> Function(
            String studentId, String toGroupId, String? notes)?
        transferRpcCaller,
  })  : _supabase = supabase,
        _localDatabase = localDatabase,
        _directWriteGuard = directWriteGuard,
        _remoteStudentsFetcher = remoteStudentsFetcher,
        _studentsCacheWriter = studentsCacheWriter,
        _transferRpcCaller = transferRpcCaller;

  final SupabaseClient? _supabase;
  final ScopedLocalDatabase _localDatabase;
  final DirectWriteGuard? _directWriteGuard;

  Future<List<Student>> appendStudentsFromCsv({
    required UserProfile actor,
    required List<Map<String, String>> rows,
  }) async {
    if (rows.isEmpty) return const [];
    _validateActorMutation(actor.id);
    final client = _supabase;
    if (client == null) {
      throw const OfflineOperationException(
        'يتطلب استيراد الطلبة اتصالاً بالإنترنت.',
      );
    }
    final payload = rows
        .map((row) => {
              'first_name': row['الاسم الأول'],
              'last_name': row['اللقب'],
              'birth_date': row['تاريخ الميلاد'],
              'guardian_name': row['اسم الولي'],
              'guardian_phone': row['هاتف الولي'] ?? '',
              'group_id': row['معرف الفوج'],
            })
        .toList(growable: false);
    final result = await client
        .rpc('append_students_from_csv', params: {'p_rows': payload});
    return (result as List)
        .map((row) => Student.fromJson(row as Map<String, dynamic>))
        .toList(growable: false);
  }

  final Future<List<Map<String, dynamic>>> Function()? _remoteStudentsFetcher;
  final Future<void> Function(List<Student> students)? _studentsCacheWriter;
  final Future<Map<String, dynamic>> Function(
      String studentId, String toGroupId, String? notes)? _transferRpcCaller;

  void _validateActorMutation(String actorId) {
    final guard = _directWriteGuard;
    if (guard == null) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.missingIdentity,
        'لا يمكن تنفيذ الكتابة البعيدة دون حارس كتابة موثوق.',
      );
    }
    guard.validateRemote(
      actorId: actorId,
      operation: DirectWriteOperation.students,
      allowedRoles: const {
        UserRole.admin,
        UserRole.mainSupervisor,
        UserRole.secondarySupervisor,
      },
    );
  }

  void _validateCurrentUserMutation() {
    final guard = _directWriteGuard;
    if (guard == null) {
      throw const DirectWriteGuardException(
        DirectWriteFailureCode.missingIdentity,
        'لا يمكن تنفيذ الكتابة البعيدة دون حارس كتابة موثوق.',
      );
    }
    guard.validateCurrentUserRemote(operation: DirectWriteOperation.students);
  }

  @override
  Future<List<Student>> fetchStudents({
    required UserProfile user,
    String query = '',
    String? groupId,
    bool? isActive,
  }) async {
    final remoteFetcher = _remoteStudentsFetcher;
    if (remoteFetcher != null) {
      final rows = await remoteFetcher();
      final all = rows.map((e) => Student.fromJson(e)).toList(growable: false);
      final visible = _scopeStudents(all, user);
      await _cacheStudents(visible);
      return _applyStudentFilters(
        visible,
        query: query,
        groupId: groupId,
        isActive: isActive,
      );
    }

    final client = _supabase;
    if (client != null) {
      try {
        Set<String>? allowedGroupIds;
        final isInstructor = user.role == UserRole.instructor;
        if (isInstructor || user.role == UserRole.secondarySupervisor) {
          final groupRows = await client
              .from(isInstructor ? 'group_instructors' : 'groups')
              .select(isInstructor ? 'group_id' : 'id')
              .eq(
                isInstructor ? 'instructor_id' : 'secondary_supervisor_id',
                user.id,
              )
              .timeout(const Duration(seconds: 8));
          allowedGroupIds = (groupRows as List<dynamic>)
              .map((e) =>
                  (e as Map<String, dynamic>)[isInstructor ? 'group_id' : 'id']
                      as String)
              .toSet();
          if (allowedGroupIds.isEmpty) return const [];
        }
        var req = client.from('students').select().isFilter('deleted_at', null);
        if (groupId != null && groupId.isNotEmpty) {
          req = req.eq('group_id', groupId);
        }
        if (allowedGroupIds != null) {
          req = req.inFilter('group_id', allowedGroupIds.toList());
        }
        if (isActive != null) {
          req = req.eq('is_active', isActive);
        }
        final rows =
            await req.order('first_name').timeout(const Duration(seconds: 8));
        final all = (rows as List<dynamic>)
            .map((e) => Student.fromJson(e as Map<String, dynamic>))
            .toList(growable: false);

        final visible = _scopeStudents(
          all,
          user,
          allowedGroupIds: allowedGroupIds,
        );
        await _cacheStudents(visible);
        return _applySearchFilter(
          visible,
          query: query,
          groupId: groupId,
          isActive: isActive,
        );
      } on PostgrestException {
        rethrow;
      } on AuthRetryableFetchException {
        return _readCachedStudents(user, query, groupId, isActive);
      } on AuthException {
        rethrow;
      } catch (_) {
        return _readCachedStudents(user, query, groupId, isActive);
      }
    }
    return _readCachedStudents(user, query, groupId, isActive);
  }

  Future<List<Student>> _readCachedStudents(
    UserProfile user,
    String query,
    String? groupId,
    bool? isActive,
  ) async {
    final rows = await _localDatabase.query(
      'local_students',
      orderBy: 'first_name',
    );
    var students = rows.map(Student.fromSqliteMap).toList(growable: false);
    Set<String>? allowed;
    if (user.role == UserRole.instructor) {
      final assigned = await _localDatabase.query(
        'local_group_instructors',
        where: 'instructor_id = ?',
        whereArgs: [user.id],
      );
      allowed = assigned.map((r) => r['group_id'] as String).toSet();
    } else if (user.role == UserRole.secondarySupervisor) {
      final groups = await _localDatabase.query(
        'local_groups',
        where: 'secondary_supervisor_id = ?',
        whereArgs: [user.id],
      );
      allowed = groups.map((g) => g['id'] as String).toSet();
    }
    students = _scopeStudents(students, user, allowedGroupIds: allowed);
    return _applyStudentFilters(
      students,
      query: query,
      groupId: groupId,
      isActive: isActive,
    );
  }

  List<Student> _scopeStudents(
    List<Student> students,
    UserProfile user, {
    Set<String>? allowedGroupIds,
  }) {
    if (user.role == UserRole.instructor ||
        user.role == UserRole.secondarySupervisor) {
      if (allowedGroupIds == null || allowedGroupIds.isEmpty) return const [];
      return students
          .where((student) => allowedGroupIds.contains(student.groupId))
          .toList(growable: false);
    }
    return students;
  }

  List<Student> _applySearchFilter(
    List<Student> students, {
    required String query,
    String? groupId,
    bool? isActive,
  }) {
    return _applyStudentFilters(
      students,
      query: query,
      groupId: groupId,
      isActive: isActive,
    );
  }

  List<Student> _applyStudentFilters(
    List<Student> students, {
    required String query,
    String? groupId,
    bool? isActive,
  }) {
    final q = query.trim().toLowerCase();
    return students.where((s) {
      if (groupId != null && groupId.isNotEmpty && s.groupId != groupId) {
        return false;
      }
      if (isActive != null && s.isActive != isActive) return false;
      if (q.isEmpty) return true;
      return s.fullName.toLowerCase().contains(q) ||
          s.studentCode.toLowerCase().contains(q);
    }).toList(growable: false);
  }

  @override
  Future<Student> createStudent({
    required UserProfile actor,
    required String firstName,
    required String lastName,
    required DateTime birthDate,
    required String guardianName,
    required String guardianPhone,
    required String groupId,
  }) async {
    _validateStudentFields(
      firstName: firstName,
      lastName: lastName,
      birthDate: birthDate,
      guardianName: guardianName,
      guardianPhone: guardianPhone,
      groupId: groupId,
    );
    if (actor.role == UserRole.instructor) {
      throw const UnauthorizedStudentActionException(
          'لا يملك المؤطّر صلاحية إضافة طالب.');
    }
    final client = _supabase;
    if (client == null) {
      throw const OfflineOperationException(
          'تتطلب إضافة الطالب اتصالاً بالإنترنت.');
    }
    _validateActorMutation(actor.id);

    final row = await client
        .from('students')
        .insert({
          'first_name': firstName.trim(),
          'last_name': lastName.trim(),
          'birth_date': birthDate.toIso8601String().split('T').first,
          'guardian_name': guardianName.trim(),
          'guardian_phone':
              guardianPhone.trim().isEmpty ? null : guardianPhone.trim(),
          'group_id': groupId,
        })
        .select()
        .single()
        .timeout(const Duration(seconds: 8));

    final created = Student.fromJson(row);
    await _cacheStudents([created]);
    return created;
  }

  @override
  Future<Student> updateStudent({
    required UserProfile actor,
    required String studentId,
    required String firstName,
    required String lastName,
    required DateTime birthDate,
    required String guardianName,
    required String guardianPhone,
  }) async {
    _validateStudentFields(
      firstName: firstName,
      lastName: lastName,
      birthDate: birthDate,
      guardianName: guardianName,
      guardianPhone: guardianPhone,
    );
    if (actor.role == UserRole.instructor) {
      throw const UnauthorizedStudentActionException(
          'لا يملك المؤطّر صلاحية تعديل بيانات الطالب.');
    }
    final client = _supabase;
    if (client == null) {
      throw const OfflineOperationException(
          'يتطلب تعديل بيانات الطالب اتصالاً بالإنترنت.');
    }
    _validateActorMutation(actor.id);

    final row = await client
        .from('students')
        .update({
          'first_name': firstName.trim(),
          'last_name': lastName.trim(),
          'birth_date': birthDate.toIso8601String().split('T').first,
          'guardian_name': guardianName.trim(),
          'guardian_phone':
              guardianPhone.trim().isEmpty ? null : guardianPhone.trim(),
        })
        .eq('id', studentId)
        .select()
        .single()
        .timeout(const Duration(seconds: 8));

    final updated = Student.fromJson(row);
    await _cacheStudents([updated]);
    return updated;
  }

  void _validateStudentFields({
    required String firstName,
    required String lastName,
    required DateTime birthDate,
    required String guardianName,
    required String guardianPhone,
    String? groupId,
  }) {
    if (firstName.trim().isEmpty || lastName.trim().isEmpty) {
      throw const InvalidStudentDataException(
        'الاسم واللقب مطلوبان.',
      );
    }
    if (guardianName.trim().isEmpty) {
      throw const InvalidStudentDataException(
        'اسم ولي الأمر مطلوب.',
      );
    }
    if (guardianPhone.trim().isNotEmpty &&
        !RegExp(r'^0[567][0-9]{8}$').hasMatch(guardianPhone.trim())) {
      throw const InvalidStudentDataException(
        'رقم هاتف ولي الأمر غير صالح.',
      );
    }
    final today = DateTime.now();
    if (birthDate.isAfter(DateTime(today.year, today.month, today.day))) {
      throw const InvalidStudentDataException(
        'تاريخ الميلاد لا يمكن أن يكون في المستقبل.',
      );
    }
    if (groupId != null && groupId.trim().isEmpty) {
      throw const InvalidStudentDataException('الفوج مطلوب.');
    }
  }

  @override
  Future<Student> setStudentActive({
    required UserProfile actor,
    required String studentId,
    required bool isActive,
  }) async {
    if (actor.role == UserRole.instructor) {
      throw const UnauthorizedStudentActionException(
          'لا يملك المؤطّر صلاحية تعطيل أو تفعيل الطالب.');
    }
    final client = _supabase;
    if (client == null) {
      throw const OfflineOperationException(
          'تتطلب هذه العملية اتصالاً بالإنترنت.');
    }
    _validateActorMutation(actor.id);

    final row = await client
        .from('students')
        .update({'is_active': isActive})
        .eq('id', studentId)
        .select()
        .single()
        .timeout(const Duration(seconds: 8));

    final updated = Student.fromJson(row);
    await _cacheStudents([updated]);
    return updated;
  }

  @override
  Future<Student> transferStudent({
    required UserProfile actor,
    required String studentId,
    required String toGroupId,
    String? notes,
  }) async {
    if (actor.role == UserRole.instructor) {
      throw const UnauthorizedStudentActionException(
        'لا يملك المؤطّر صلاحية نقل الطالب بين الأفواج.',
      );
    }
    final transferRpc = _transferRpcCaller;
    if (transferRpc != null) {
      _validateActorMutation(actor.id);
      final row = await transferRpc(studentId, toGroupId, notes);
      final updated = Student.fromJson(row);
      await _cacheStudents([updated]);
      return updated;
    }

    final client = _supabase;
    if (client == null) {
      throw const OfflineOperationException(
          'يتطلب نقل الطالب اتصالاً بالإنترنت.');
    }
    _validateActorMutation(actor.id);

    final row = await client
        .rpc(
          'transfer_student',
          params: {
            'p_student_id': studentId,
            'p_to_group_id': toGroupId,
            'p_notes': notes,
          },
        )
        .single()
        .timeout(const Duration(seconds: 8));

    final updated = Student.fromJson(row);
    await _cacheStudents([updated]);
    return updated;
  }

  @override
  Future<void> deleteStudentPermanently({
    required UserProfile actor,
    required String studentId,
  }) async {
    if (actor.role != UserRole.admin) {
      throw const UnauthorizedStudentActionException(
          'الحذف النهائي للطالب من صلاحيات الأدمن فقط.');
    }
    final client = _supabase;
    if (client == null) {
      throw const OfflineOperationException(
          'يتطلب الحذف النهائي اتصالاً بالإنترنت.');
    }
    _validateActorMutation(actor.id);

    await client
        .from('students')
        .delete()
        .eq('id', studentId)
        .timeout(const Duration(seconds: 8));

    final db = _localDatabase;
    await db.delete('local_students', where: 'id = ?', whereArgs: [studentId]);
  }

  @override
  Future<List<StudentTransfer>> fetchStudentTransfers(String studentId) async {
    final client = _supabase;
    if (client == null) {
      throw const OfflineOperationException(
          'يتطلب عرض سجل النقل اتصالاً بالإنترنت.');
    }

    final rows = await client
        .from('student_transfers')
        .select()
        .eq('student_id', studentId)
        .order('transferred_at', ascending: false)
        .timeout(const Duration(seconds: 8));

    return (rows as List<dynamic>)
        .map((e) => StudentTransfer.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  @override
  Future<List<StudentHistoryEntry>> fetchStudentHistory(
      String studentId) async {
    final client = _supabase;
    if (client == null) {
      throw const OfflineOperationException(
          'يتطلب عرض سجل التعديلات اتصالاً بالإنترنت.');
    }

    final rows = await client
        .from('student_history')
        .select()
        .eq('student_id', studentId)
        .order('changed_at', ascending: false)
        .timeout(const Duration(seconds: 8));

    return (rows as List<dynamic>)
        .map((e) => StudentHistoryEntry.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<void> _cacheStudents(List<Student> students) async {
    if (students.isEmpty) return;
    final cacheWriter = _studentsCacheWriter;
    if (cacheWriter != null) {
      await cacheWriter(students);
      return;
    }
    final db = _localDatabase;
    final batch = db.batch();
    for (final s in students) {
      batch.insert(
        'local_students',
        s.toSqliteMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  @override
  Future<List<StudentNote>> fetchStudentNotes(String studentId) async {
    final client = _supabase;
    if (client == null) {
      throw const OfflineOperationException(
          'يتطلب جلب ملاحظات الطالب اتصالاً بالإنترنت.');
    }
    final rows = await client
        .from('student_notes')
        .select()
        .eq('student_id', studentId)
        .order('created_at', ascending: false);

    return (rows as List<dynamic>)
        .map((e) => StudentNote.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  @override
  Future<StudentNote> addStudentNote({
    required String studentId,
    required String content,
  }) async {
    _validateCurrentUserMutation();
    final client = _supabase;
    if (client == null) {
      throw const OfflineOperationException(
          'يتطلب إضافة ملاحظة اتصالاً بالإنترنت.');
    }
    final authorId = client.auth.currentUser?.id;
    if (authorId == null) {
      throw const UnauthorizedStudentActionException(
          'المستخدم غير مصادق عليه.');
    }

    try {
      final row = await client
          .from('student_notes')
          .insert({
            'student_id': studentId,
            'author_id': authorId,
            'content': content.trim(),
          })
          .select()
          .single();
      return StudentNote.fromJson(row);
    } on PostgrestException catch (e) {
      if (e.code == '42501') {
        throw const UnauthorizedStudentActionException(
            'ليس لديك صلاحية إضافة ملاحظة لهذا الطالب.');
      }
      rethrow;
    }
  }

  @override
  Future<StudentNote> updateStudentNote({
    required String noteId,
    required String content,
  }) async {
    _validateCurrentUserMutation();
    final client = _supabase;
    if (client == null) {
      throw const OfflineOperationException(
          'يتطلب تعديل الملاحظة اتصالاً بالإنترنت.');
    }

    try {
      final row = await client
          .from('student_notes')
          .update({'content': content.trim()})
          .eq('id', noteId)
          .select()
          .single();
      return StudentNote.fromJson(row);
    } on PostgrestException catch (e) {
      if (e.code == '42501') {
        throw const UnauthorizedStudentActionException(
            'ليس لديك صلاحية تعديل هذه الملاحظة.');
      }
      rethrow;
    }
  }

  @override
  Future<void> deleteStudentNote(String noteId) async {
    _validateCurrentUserMutation();
    final client = _supabase;
    if (client == null) {
      throw const OfflineOperationException(
          'يتطلب حذف الملاحظة اتصالاً بالإنترنت.');
    }

    try {
      await client.from('student_notes').delete().eq('id', noteId);
    } on PostgrestException catch (e) {
      if (e.code == '42501') {
        throw const UnauthorizedStudentActionException(
            'ليس لديك صلاحية حذف هذه الملاحظة.');
      }
      rethrow;
    }
  }
}
