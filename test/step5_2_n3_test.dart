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
import 'package:rawdat_al_quran/features/memorization/data/supabase_memorization_repository.dart';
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
    this.onAtomicSave,
  });

  final List<MemorizationRecord> initialRecords;
  final Future<MemorizationWithRatingResult> Function(
      MemorizationRecord mem, StudentRating rat)? onAtomicSave;

  @override
  Future<List<MemorizationRecord>> fetchMemorizationForSession(
          {required UserProfile user, required String sessionId}) async =>
      initialRecords;

  @override
  Future<List<MemorizationRecord>> fetchMemorizationForStudent(
          {required UserProfile user, required String studentId}) async =>
      initialRecords;

  @override
  Future<MemorizationRecord> saveMemorization(
          {required UserProfile actor, required MemorizationRecord record}) =>
      throw UnimplementedError();

  @override
  Future<MemorizationRecord> updateMemorization(
      {required UserProfile actor, required MemorizationRecord record}) async {
    return record;
  }

  @override
  Future<MemorizationWithRatingResult> updateMemorizationWithRating({
    required UserProfile actor,
    required MemorizationRecord memorization,
    required StudentRating rating,
  }) =>
      throw UnimplementedError();

  @override
  Future<MemorizationWithRatingResult> saveMemorizationWithRating({
    required UserProfile actor,
    required MemorizationRecord memorization,
    required StudentRating rating,
  }) async {
    if (onAtomicSave != null) return onAtomicSave!(memorization, rating);
    return MemorizationWithRatingResult(
        memorization: memorization, rating: rating);
  }
}

class _FakeRatingsRepo implements RatingsRepository {
  _FakeRatingsRepo({this.initialRatings = const []});
  final List<StudentRating> initialRatings;
  int saveCalls = 0;

  @override
  Future<List<StudentRating>> fetchRatingsForSession(
          {required UserProfile user, required String sessionId}) async =>
      initialRatings;

  @override
  Future<List<StudentRating>> fetchRatingsForStudent(
          {required UserProfile user, required String studentId}) async =>
      initialRatings;

  @override
  Future<StudentRating> saveRating(
      {required UserProfile actor, required StudentRating rating}) async {
    saveCalls++;
    return rating;
  }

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
    allowedOps: const SessionAllowedOps(memorization: true, rating: true),
    sessionDate: DateTime(2026, 12, 18),
    startTime: '00:00:00',
    endTime: '23:59:00',
    isExceptional: false,
    updatedAt: DateTime.utc(2026, 12, 18),
  );

  group('Step 5.2-N3 MemorizationScreen Mandatory Rating', () {
    testWidgets(
        'blocks saving without selecting stars and succeeds with atomic call',
        (tester) async {
      await tester.runAsync(() => quranService.load());
      var atomicCalls = 0;
      StudentRating? savedRating;

      final memRepo = _FakeMemorizationRepo(
        onAtomicSave: (m, r) async {
          atomicCalls++;
          savedRating = r;
          return MemorizationWithRatingResult(memorization: m, rating: r);
        },
      );
      final ratingsRepo = _FakeRatingsRepo();

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin())),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo([student])),
          quranWarshServiceProvider.overrideWithValue(quranService),
          memorizationRepositoryProvider.overrideWithValue(memRepo),
          ratingsRepositoryProvider.overrideWithValue(ratingsRepo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: MemorizationScreen(session: openSession)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('إضافة سجل حفظ'));
      await tester.pumpAndSettle();

      // Try saving without stars
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(find.text('يرجى اختيار تقييم من 1 إلى 5 نجوم.'), findsOneWidget);
      expect(atomicCalls, 0);

      // Select 4 stars and save
      await tester.tap(find.byKey(const ValueKey('rating_star_4')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();

      expect(atomicCalls, 1);
      expect(ratingsRepo.saveCalls, 0);
      expect(savedRating?.stars, 4);
      expect(find.text('تم حفظ سجل الحفظ والتقييم بنجاح.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'prefills existing student rating when adding second memorization record',
        (tester) async {
      await tester.runAsync(() => quranService.load());
      final existingRating = StudentRating(
        id: 'rat-1',
        sessionId: 'sess-1',
        studentId: 'stu-1',
        stars: 5,
        comment: 'أداء رائع',
        ratedBy: 'u-1',
        recordedAtDevice: DateTime.utc(2026, 12, 18, 9, 0),
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin())),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo([student])),
          quranWarshServiceProvider.overrideWithValue(quranService),
          memorizationRepositoryProvider
              .overrideWithValue(_FakeMemorizationRepo()),
          ratingsRepositoryProvider.overrideWithValue(
            _FakeRatingsRepo(initialRatings: [existingRating]),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: MemorizationScreen(session: openSession)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('إضافة سجل حفظ'));
      await tester.pumpAndSettle();

      expect(find.text('أداء رائع'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('disables adding memorization when allowedOps.rating is false',
        (tester) async {
      await tester.runAsync(() => quranService.load());
      final noRatingSession = GroupSession(
        id: 'sess-2',
        groupId: 'g1',
        sessionType: SessionType.memorization,
        allowedOps: const SessionAllowedOps(memorization: true, rating: false),
        sessionDate: DateTime(2026, 12, 18),
        startTime: '00:00:00',
        endTime: '23:59:00',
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
          ratingsRepositoryProvider.overrideWithValue(_FakeRatingsRepo()),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child:
              MaterialApp(home: MemorizationScreen(session: noRatingSession)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('يجب تفعيل التقييم في الحصة لتسجيل الحفظ.'),
          findsOneWidget);
      final addBtn = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'إضافة سجل حفظ'),
      );
      expect(addBtn.onPressed, isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'shows error inside dialog without closing on repository failure',
        (tester) async {
      await tester.runAsync(() => quranService.load());
      final memRepo = _FakeMemorizationRepo(
        onAtomicSave: (_, __) async =>
            throw const UnauthorizedMemorizationActionException(
          'ليس لديك صلاحية تسجيل الحفظ والتقييم لهذه الحصة.',
        ),
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin())),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo([student])),
          quranWarshServiceProvider.overrideWithValue(quranService),
          memorizationRepositoryProvider.overrideWithValue(memRepo),
          ratingsRepositoryProvider.overrideWithValue(_FakeRatingsRepo()),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: MemorizationScreen(session: openSession)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('إضافة سجل حفظ'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rating_star_5')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();

      expect(
        find.text('ليس لديك صلاحية تسجيل الحفظ والتقييم لهذه الحصة.'),
        findsOneWidget,
      );
      expect(find.byType(AlertDialog), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'rejects editing existing memorization record without its required rating',
        (tester) async {
      await tester.runAsync(() => quranService.load());
      final existingMem = MemorizationRecord(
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
      final ratingsRepo = _FakeRatingsRepo();

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin())),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo([student])),
          quranWarshServiceProvider.overrideWithValue(quranService),
          memorizationRepositoryProvider.overrideWithValue(
            _FakeMemorizationRepo(initialRecords: [existingMem]),
          ),
          ratingsRepositoryProvider.overrideWithValue(ratingsRepo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: MemorizationScreen(session: openSession)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('تعديل سجل الحفظ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ التعديل'));
      await tester.pumpAndSettle();

      expect(ratingsRepo.saveCalls, 0);
      expect(
        find.text('لا يمكن تعديل الحفظ دون التقييم المرتبط به.'),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets(
        'shows existing rating as read-only when editing memorization with rating disabled',
        (tester) async {
      await tester.runAsync(() => quranService.load());
      final noRatingSession = GroupSession(
        id: 'sess-3',
        groupId: 'g1',
        sessionType: SessionType.memorization,
        allowedOps: const SessionAllowedOps(memorization: true, rating: false),
        sessionDate: DateTime(2026, 12, 18),
        startTime: '00:00:00',
        endTime: '23:59:00',
        isExceptional: false,
        updatedAt: DateTime.utc(2026, 12, 18),
      );
      final existingMem = MemorizationRecord(
        id: 'mem-1',
        sessionId: 'sess-3',
        studentId: 'stu-1',
        surahNumber: 114,
        ayahFrom: 1,
        ayahTo: 6,
        pageNumber: 604,
        recordedBy: 'u-1',
        recordedAtDevice: DateTime.utc(2026, 12, 18, 9, 0),
      );
      final existingRating = StudentRating(
        id: 'rat-1',
        sessionId: 'sess-3',
        studentId: 'stu-1',
        stars: 4,
        comment: 'تقييم سابق',
        ratedBy: 'u-1',
        recordedAtDevice: DateTime.utc(2026, 12, 18, 9, 0),
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_admin())),
          studentsRepositoryProvider
              .overrideWithValue(_FakeStudentsRepo([student])),
          quranWarshServiceProvider.overrideWithValue(quranService),
          memorizationRepositoryProvider.overrideWithValue(
            _FakeMemorizationRepo(initialRecords: [existingMem]),
          ),
          ratingsRepositoryProvider.overrideWithValue(
            _FakeRatingsRepo(initialRatings: [existingRating]),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child:
              MaterialApp(home: MemorizationScreen(session: noRatingSession)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('تعديل سجل الحفظ'));
      await tester.pumpAndSettle();

      expect(find.text('تقييم الأداء (للقراءة فقط)'), findsOneWidget);
      final starBtn = tester.widget<IconButton>(
        find.byKey(const ValueKey('rating_star_5')),
      );
      expect(starBtn.onPressed, isNull);

      final commentField = tester.widget<TextField>(
        find.widgetWithText(TextField, 'ملاحظة التقييم (اختياري)'),
      );
      expect(commentField.enabled, isFalse);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });
}
