import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;
import '../../../core/database/local_database.dart';
import '../domain/auth_state.dart';
import '../domain/user_profile.dart';

class AuthRepository {
  AuthRepository({
    required sb.SupabaseClient? supabase,
    required LocalDatabase localDatabase,
    FlutterSecureStorage? secureStorage,
  })  : _supabase = supabase,
        _localDatabase = localDatabase,
        _secureStorage = secureStorage ?? const FlutterSecureStorage();

  final sb.SupabaseClient? _supabase;
  final LocalDatabase _localDatabase;
  final FlutterSecureStorage _secureStorage;

  static const String _kUserIdKey = 'auth_user_id';
  static const String _kSessionVersionKey = 'auth_session_version';

  String _toTechnicalEmail(String username) {
    return '${username.trim().toLowerCase()}@rawdat.local';
  }

  /// تسجيل الدخول عبر Supabase Auth (اسم مستخدم + كلمة مرور).
  /// يتطلب اتصالاً بالإنترنت؛ لا يسمح ببدء جلسة جديدة دون اتصال.
  Future<AuthState> signIn({
    required String username,
    required String password,
  }) async {
    final client = _supabase;
    if (client == null) {
      return const AuthState.unauthenticated(
        errorMessage: 'لم يتم تهيئة الاتصال بالخادم.',
      );
    }

    try {
      final response = await client.auth.signInWithPassword(
        email: _toTechnicalEmail(username),
        password: password,
      );

      final user = response.user;
      if (user == null) {
        return const AuthState.unauthenticated(
          errorMessage: 'بيانات الدخول غير صحيحة.',
        );
      }

      final profileRow = await client
          .from('profiles')
          .select()
          .eq('id', user.id)
          .maybeSingle();

      if (profileRow == null) {
        await client.auth.signOut();
        return const AuthState.unauthenticated(
          errorMessage: 'تعذر العثور على ملف المستخدم.',
        );
      }

      final profile = UserProfile.fromJson(profileRow);
      if (!profile.isActive) {
        await client.auth.signOut();
        await _clearLocalSession();
        return const AuthState.disabled();
      }

      await _saveLocalSession(profile);
      return AuthState.authenticated(profile);
    } on sb.AuthException catch (e) {
      return AuthState.unauthenticated(errorMessage: e.message);
    } on SocketException {
      return const AuthState.unauthenticated(
        errorMessage: 'لا يوجد اتصال بالإنترنت لتسجيل الدخول.',
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Login error: $e');
      }
      return const AuthState.unauthenticated(
        errorMessage: 'حدث خطأ أثناء تسجيل الدخول.',
      );
    }
  }

  /// استعادة الجلسة عند فتح التطبيق (مع دعم العمل دون اتصال للجلسة المحفوظة).
  /// ملاحظة أمنية: التحقق من session_version محلياً هو إجراء تكميلي؛
  /// الحماية الخادمية الكاملة تتطلب التحقق من session_version على الخادم عند المزامنة.
  Future<AuthState> restoreSession() async {
    final savedUserId = await _secureStorage.read(key: _kUserIdKey);
    final savedVersionStr = await _secureStorage.read(key: _kSessionVersionKey);
    final savedVersion = int.tryParse(savedVersionStr ?? '');

    final client = _supabase;
    final currentUser = client?.auth.currentUser;

    if (client != null && currentUser != null) {
      try {
        final profileRow = await client
            .from('profiles')
            .select()
            .eq('id', currentUser.id)
            .maybeSingle()
            .timeout(const Duration(seconds: 5));

        if (profileRow == null) {
          await signOut();
          return const AuthState.sessionExpired();
        }

        final remoteProfile = UserProfile.fromJson(profileRow);
        if (!remoteProfile.isActive) {
          await signOut();
          return const AuthState.disabled();
        }

        if (savedVersion != null && remoteProfile.sessionVersion != savedVersion) {
          await signOut();
          return const AuthState.sessionExpired(
            errorMessage: 'تم إنهاء جلستك من قِبل الإدارة.',
          );
        }

        await _saveLocalSession(remoteProfile);
        return AuthState.authenticated(remoteProfile);
      } on SocketException {
        // انقطاع الاتصال: نعتمد مؤقتاً على الجلسة المحلية المحفوظة إن وجدت
      } catch (_) {
        // في حال تعذر الوصول للخادم نتحقق من الجلسة المحلية
      }
    }

    if (savedUserId != null) {
      final localProfile = await _loadLocalProfile(savedUserId);
      if (localProfile != null && localProfile.isActive) {
        return AuthState.authenticated(localProfile, isOfflineSession: true);
      }
    }

    return const AuthState.unauthenticated();
  }

  Future<void> signOut() async {
    try {
      await _supabase?.auth.signOut();
    } catch (_) {
      // تجاهل أخطاء الشبكة عند الخروج دون اتصال
    }
    await _clearLocalSession();
  }

  /// تغيير كلمة مرور المستخدم المسجل حالياً عبر Supabase Auth.
  /// تتطلب اتصالاً بالإنترنت، وتحافظ على الجلسة الحالية، ولا تُرجع كلمة المرور في أي رسالة خطأ.
  Future<String?> changePassword(String newPassword) async {
    final client = _supabase;
    if (client == null || client.auth.currentUser == null) {
      return 'يجب تسجيل الدخول مع توفر الاتصال لتغيير كلمة المرور.';
    }

    try {
      await client.auth
          .updateUser(sb.UserAttributes(password: newPassword))
          .timeout(const Duration(seconds: 10));
      return null;
    } on sb.AuthException catch (e) {
      return e.message.isNotEmpty
          ? 'تعذر تغيير كلمة المرور: ${e.message}'
          : 'تعذر تغيير كلمة المرور.';
    } on SocketException {
      return 'لا يوجد اتصال بالإنترنت لتغيير كلمة المرور.';
    } catch (_) {
      return 'حدث خطأ غير متوقع أثناء تغيير كلمة المرور.';
    }
  }

  Future<void> _saveLocalSession(UserProfile profile) async {
    final db = await _localDatabase.database;
    await db.insert(
      'local_profile',
      profile.toSqliteMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await _secureStorage.write(key: _kUserIdKey, value: profile.id);
    await _secureStorage.write(
      key: _kSessionVersionKey,
      value: profile.sessionVersion.toString(),
    );
  }

  Future<UserProfile?> _loadLocalProfile(String userId) async {
    final db = await _localDatabase.database;
    final rows = await db.query(
      'local_profile',
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return UserProfile.fromSqliteMap(rows.first);
  }

  Future<void> _clearLocalSession() async {
    final storedUserId = (await _secureStorage.read(key: _kUserIdKey))?.trim();
    await _secureStorage.delete(key: _kUserIdKey);
    await _secureStorage.delete(key: _kSessionVersionKey);
    final db = await _localDatabase.database;
    if (storedUserId != null && storedUserId.isNotEmpty) {
      await db.delete(
        'local_profile',
        where: 'id = ?',
        whereArgs: [storedUserId],
      );
    }
  }
}
