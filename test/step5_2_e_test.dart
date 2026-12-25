import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/features/auth/data/auth_repository.dart';
import 'package:rawdat_al_quran/features/auth/domain/auth_state.dart';
import 'package:rawdat_al_quran/features/auth/domain/user_profile.dart';
import 'package:rawdat_al_quran/features/auth/presentation/auth_controller.dart';
import 'package:rawdat_al_quran/features/memorization/application/memorization_providers.dart';
import 'package:rawdat_al_quran/features/memorization/data/quran_warsh_service.dart';
import 'package:rawdat_al_quran/features/memorization/domain/memorization_record.dart';
import 'package:rawdat_al_quran/features/memorization/domain/memorization_repository.dart';
import 'package:rawdat_al_quran/features/memorization/presentation/memorization_screen.dart';
import 'package:rawdat_al_quran/features/ratings/application/ratings_providers.dart';
import 'package:rawdat_al_quran/features/ratings/domain/ratings_repository.dart';
import 'package:rawdat_al_quran/features/ratings/domain/student_rating.dart';
import 'package:rawdat_al_quran/features/schedules/domain/group_session.dart';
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

  final UserProfile _profile;

  @override
  Future<AuthState> restoreSession() async => AuthState.authenticated(_profile);
}

class _FakeStudentsRepo implements StudentsRepository {
  _FakeStudentsRepo(this._students);
  final List<Student> _students;

  @override
  Future<List<Student>> fetchStudents(
          {required UserProfile user,
          String query = '',
          String? groupId,
          bool? isActive}) async =>
      _students;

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
  Future<List<StudentTransfer>> fetchStudentTransfers(String studentId) async =>
      const [];

  @override
  Future<List<StudentHistoryEntry>> fetchStudentHistory(
          String studentId) async =>
      const [];

  @override
  Future<void> deleteStudentPermanently(
      {required UserProfile actor, required String studentId}) async {}

  @override
  Future<List<StudentNote>> fetchStudentNotes(String studentId) async =>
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

class _FakeMemorizationRepo implements MemorizationRepository {
  _FakeMemorizationRepo({
    this.initialRecords = const [],
    this.onSave,
    this.onUpdate,
  });

  final List<MemorizationRecord> initialRecords;
  final Future<MemorizationRecord> Function(MemorizationRecord record)? onSave;
  final Future<MemorizationRecord> Function(MemorizationRecord record)?
      onUpdate;

  @override
  Future<List<MemorizationRecord>> fetchMemorizationForSession({
    required UserProfile user,
    required String sessionId,
  }) async =>
      initialRecords;

  @override
  Future<List<MemorizationRecord>> fetchMemorizationForStudent({
    required UserProfile user,
    required String studentId,
  }) async =>
      initialRecords;

  @override
  Future<MemorizationRecord> saveMemorization({
    required UserProfile actor,
    required MemorizationRecord record,
  }) async {
    if (onSave != null) return onSave!(record);
    return record;
  }

  @override
  Future<MemorizationRecord> updateMemorization({
    required UserProfile actor,
    required MemorizationRecord record,
  }) async {
    if (onUpdate != null) return onUpdate!(record);
    return record;
  }

  @override
  Future<MemorizationWithRatingResult> updateMemorizationWithRating({
    required UserProfile actor,
    required MemorizationRecord memorization,
    required StudentRating rating,
  }) async {
    final updated =
        onUpdate != null ? await onUpdate!(memorization) : memorization;
    return MemorizationWithRatingResult(
      memorization: updated,
      rating: rating,
    );
  }

  @override
  Future<MemorizationWithRatingResult> saveMemorizationWithRating({
    required UserProfile actor,
    required MemorizationRecord memorization,
    required StudentRating rating,
  }) async {
    final saved = onSave != null ? await onSave!(memorization) : memorization;
    return MemorizationWithRatingResult(memorization: saved, rating: rating);
  }
}

class _FakeRatingsRepo implements RatingsRepository {
  _FakeRatingsRepo({this.ratings = const []});

  final List<StudentRating> ratings;

  @override
  Future<List<StudentRating>> fetchRatingsForSession(
          {required UserProfile user, required String sessionId}) async =>
      ratings;

  @override
  Future<List<StudentRating>> fetchRatingsForStudent(
          {required UserProfile user, required String studentId}) async =>
      ratings;

  @override
  Future<StudentRating> saveRating(
          {required UserProfile actor, required StudentRating rating}) async =>
      rating;

  @override
  Future<StudentRating> updateRating(
          {required UserProfile actor, required StudentRating rating}) async =>
      rating;
}

UserProfile _admin() => UserProfile(
      id: 'u-1',
      username: 'admin_1',
      fullName: 'أدمن',
      role: UserRole.admin,
      isActive: true,
      sessionVersion: 1,
      updatedAt: DateTime.utc(2026, 12, 18),
    );

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final quranService = QuranWarshService(
    assetLoader: () => File('assets/quran/quran_warsh_604.json').readAsString(),
  );

  final student = Student(
    id: 'stu-1',
    studentCode: 'STU-000001',
    firstName: 'أحمد',
    lastName: 'علي',
    birthDate: DateTime(2015, 5, 1),
    guardianName: 'علي',
    guardianPhone: '0550123456',
    groupId: 'g1',
    isActive: true,
    updatedAt: DateTime.utc(2026, 12, 18),
  );

  final openSession = GroupSession(
    id: 'sess-1',
    groupId: 'g1',
    sessionType: SessionType.memorization,
    allowedOps: const SessionAllowedOps(memorization: true),
    sessionDate: DateTime(2026, 12, 18),
    startTime: '00:00:00',
    endTime: '23:59:00',
    isExceptional: false,
    updatedAt: DateTime.utc(2026, 12, 18),
  );

  group('Step 5.2-E MemorizationScreen', () {
    testWidgets(
        'displays session info, existing records, and allows adding new record',
        (tester) async {
      MemorizationRecord? savedRecord;
      final existing = MemorizationRecord(
        id: 'mem-1',
        sessionId: 'sess-1',
        studentId: 'stu-1',
        surahNumber: 114,
        ayahFrom: 1,
        ayahTo: 6,
        pageNumber: 604,
        recordedBy: 'u-1',
        recordedAtDevice: DateTime.utc(2026, 12, 18, 9, 0),
      );

      final repo = _FakeMemorizationRepo(
        initialRecords: [existing],
        onSave: (r) async {
          savedRecord = r;
          return r;
        },
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin())),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo([student])),
          quranWarshServiceProvider.overrideWithValue(quranService),
          memorizationRepositoryProvider.overrideWithValue(repo),
          ratingsRepositoryProvider.overrideWithValue(_FakeRatingsRepo()),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.runAsync(() => quranService.load());
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: MemorizationScreen(
                session: openSession, groupName: 'فوج النور'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('تسجيل الحفظ'), findsOneWidget);
      expect(find.text('الفوج: فوج النور'), findsOneWidget);
      expect(find.text('سورة الناس'), findsOneWidget);

      await tester.tap(find.text('إضافة سجل حفظ'));
      await tester.pumpAndSettle();

      expect(find.text('114. الناس'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('rating_star_5')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();

      expect(savedRecord, isNotNull);
      expect(savedRecord!.surahNumber, 114);
      expect(find.text('تم حفظ سجل الحفظ والتقييم بنجاح.'), findsOneWidget);

      await tester.runAsync(() => quranService.load());
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('edits existing memorization record', (tester) async {
      MemorizationRecord? updatedRecord;
      final existing = MemorizationRecord(
        id: 'mem-1',
        sessionId: 'sess-1',
        studentId: 'stu-1',
        surahNumber: 114,
        ayahFrom: 1,
        ayahTo: 6,
        pageNumber: 604,
        recordedBy: 'u-1',
        recordedAtDevice: DateTime.utc(2026, 12, 18, 9, 0),
      );
      final existingRating = StudentRating(
        id: 'rating-1',
        sessionId: 'sess-1',
        studentId: 'stu-1',
        stars: 5,
        comment: 'جيد',
        ratedBy: 'u-1',
        recordedAtDevice: DateTime.utc(2026, 12, 18, 9, 1),
      );

      final repo = _FakeMemorizationRepo(
        initialRecords: [existing],
        onUpdate: (r) async {
          updatedRecord = r;
          return r;
        },
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin())),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo([student])),
          quranWarshServiceProvider.overrideWithValue(quranService),
          memorizationRepositoryProvider.overrideWithValue(repo),
          ratingsRepositoryProvider.overrideWithValue(
            _FakeRatingsRepo(ratings: [existingRating]),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.runAsync(() => quranService.load());
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: MemorizationScreen(session: openSession)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('تعديل سجل الحفظ'));
      await tester.pumpAndSettle();

      expect(find.text('تعديل سجل الحفظ'), findsOneWidget);
      await tester.tap(find.text('حفظ التعديل'));
      await tester.pumpAndSettle();

      expect(updatedRecord?.id, 'mem-1');
      expect(find.text('تم تعديل سجل الحفظ بنجاح.'), findsOneWidget);

      await tester.runAsync(() => quranService.load());
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'disables adding memorization when allowedOps.memorization is false',
        (tester) async {
      final disallowedSession = GroupSession(
        id: 'sess-2',
        groupId: 'g1',
        sessionType: SessionType.activity,
        allowedOps: const SessionAllowedOps(memorization: false),
        sessionDate: DateTime(2026, 12, 18),
        startTime: '08:00:00',
        endTime: '10:00:00',
        isExceptional: false,
        updatedAt: DateTime.utc(2026, 12, 18),
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin())),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo([student])),
          quranWarshServiceProvider.overrideWithValue(quranService),
          memorizationRepositoryProvider
              .overrideWithValue(_FakeMemorizationRepo()),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.runAsync(() => quranService.load());
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child:
              MaterialApp(home: MemorizationScreen(session: disallowedSession)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('تسجيل الحفظ غير مفعل لهذه الحصة.'), findsOneWidget);
      final addBtn = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'إضافة سجل حفظ'),
      );
      expect(addBtn.onPressed, isNull);

      await tester.runAsync(() => quranService.load());
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });
}
