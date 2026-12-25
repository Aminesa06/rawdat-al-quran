import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';
import 'package:rawdat_al_quran/features/students/data/supabase_students_repository.dart';
import 'package:rawdat_al_quran/features/students/domain/student.dart';
import 'package:rawdat_al_quran/features/students/domain/student_history_entry.dart';
import 'package:rawdat_al_quran/features/students/domain/student_note.dart';
import 'package:rawdat_al_quran/features/students/domain/student_transfer.dart';
import 'package:rawdat_al_quran/features/students/domain/students_repository.dart';
import 'package:rawdat_al_quran/features/students/presentation/students_providers.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeAuthRepo extends AuthRepository {
  _FakeAuthRepo(this._profile)
      : super(supabase: null, localDatabase: LocalDatabase.instance);

  final UserProfile? _profile;

  @override
  Future<AuthState> restoreSession() async {
    if (_profile == null) {
      return const AuthState.unauthenticated();
    }
    return AuthState.authenticated(_profile);
  }
}

class _FakeNotesStudentsRepo implements StudentsRepository {
  _FakeNotesStudentsRepo({
    this.notesByStudent = const {},
    this.error,
  });

  final Map<String, List<StudentNote>> notesByStudent;
  final Object? error;
  int calls = 0;
  String? lastStudentId;

  @override
  Future<List<StudentNote>> fetchStudentNotes(String studentId) async {
    calls++;
    lastStudentId = studentId;
    if (error != null) throw error!;
    return notesByStudent[studentId] ?? const [];
  }

  @override
  Future<List<Student>> fetchStudents(
          {required UserProfile user,
          String query = '',
          String? groupId,
          bool? isActive}) async =>
      const [];

  @override
  Future<Student> createStudent(
          {required UserProfile actor,
          required String firstName,
          required String lastName,
          required DateTime birthDate,
          required String guardianName,
          required String guardianPhone,
          required String groupId}) =>
      throw UnimplementedError();

  @override
  Future<Student> updateStudent(
          {required UserProfile actor,
          required String studentId,
          required String firstName,
          required String lastName,
          required DateTime birthDate,
          required String guardianName,
          required String guardianPhone}) =>
      throw UnimplementedError();

  @override
  Future<Student> setStudentActive(
          {required UserProfile actor,
          required String studentId,
          required bool isActive}) =>
      throw UnimplementedError();

  @override
  Future<Student> transferStudent(
          {required UserProfile actor,
          required String studentId,
          required String toGroupId,
          String? notes}) =>
      throw UnimplementedError();

  @override
  Future<void> deleteStudentPermanently(
      {required UserProfile actor, required String studentId}) async {}

  @override
  Future<List<StudentTransfer>> fetchStudentTransfers(String studentId) async =>
      const [];

  @override
  Future<List<StudentHistoryEntry>> fetchStudentHistory(
          String studentId) async =>
      const [];

  @override
  Future<StudentNote> addStudentNote(
          {required String studentId, required String content}) =>
      throw UnimplementedError();

  @override
  Future<StudentNote> updateStudentNote(
          {required String noteId, required String content}) =>
      throw UnimplementedError();

  @override
  Future<void> deleteStudentNote(String noteId) async {}
}

UserProfile _testUser() => UserProfile(
      id: 'u-1',
      username: 'instructor_1',
      fullName: 'مؤطر',
      role: UserRole.instructor,
      isActive: true,
      sessionVersion: 1,
      updatedAt: DateTime.utc(2026, 12, 18),
    );

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final sampleNote = StudentNote(
    id: 'n-1',
    studentId: 'stu-1',
    authorId: 'u-1',
    content: 'ملاحظة تجريبية',
    createdAt: DateTime.utc(2026, 12, 18, 10, 0),
    updatedAt: DateTime.utc(2026, 12, 18, 10, 0),
  );

  group('Step 5.3-C studentNotesProvider', () {
    test('returns empty list without calling repo when unauthenticated',
        () async {
      final repo = _FakeNotesStudentsRepo();
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(null)),
          studentsRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      final result = await container.read(studentNotesProvider('stu-1').future);

      expect(result, isEmpty);
      expect(repo.calls, 0);
    });

    test('fetches notes for exact studentId and supports invalidation',
        () async {
      final repo = _FakeNotesStudentsRepo(
        notesByStudent: {
          'stu-1': [sampleNote],
          'stu-2': const [],
        },
      );
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_testUser())),
          studentsRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      final result = await container.read(studentNotesProvider('stu-1').future);
      expect(repo.calls, 1);
      expect(repo.lastStudentId, 'stu-1');
      expect(result, hasLength(1));
      expect(result.first.id, 'n-1');

      final emptyResult =
          await container.read(studentNotesProvider('stu-2').future);
      expect(repo.lastStudentId, 'stu-2');
      expect(emptyResult, isEmpty);

      container.invalidate(studentNotesProvider('stu-1'));
      await container.read(studentNotesProvider('stu-1').future);
      expect(repo.calls, 3);
    });

    test('exposes repository errors as AsyncError', () async {
      final repo = _FakeNotesStudentsRepo(
        error: const UnauthorizedStudentActionException('غير مصرح'),
      );
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_testUser())),
          studentsRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await expectLater(
        container.read(studentNotesProvider('stu-1').future),
        throwsA(isA<UnauthorizedStudentActionException>()),
      );
      expect(
        container.read(studentNotesProvider('stu-1')),
        isA<AsyncError<List<StudentNote>>>(),
      );
    });
  });
}
