import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../database/local_database.dart';
import '../network/supabase_provider.dart';

class DeveloperLink {
  const DeveloperLink({
    required this.label,
    required this.url,
  });

  final String label;
  final String url;

  factory DeveloperLink.fromJson(Map<String, dynamic> json) {
    return DeveloperLink(
      label: json['label'] as String? ?? '',
      url: json['url'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {'label': label, 'url': url};
}

class ContactLinksData {
  const ContactLinksData({
    this.phone = '',
    this.whatsapp = '',
    this.address = '',
    this.email = '',
    this.facebookUrl = '',
    this.schoolFacebookUrl = '',
    this.developerFacebookUrl = '',
    this.developerTelegramUrl = '',
    this.developerWhatsapp = '',
    this.developerEmail = '',
    required this.mosquePageUrl,
    required this.mosqueLabel,
    required this.developerLinks,
    this.isFromCache = false,
    this.hasError = false,
  });

  const ContactLinksData.error()
      : phone = '',
        whatsapp = '',
        address = '',
        email = '',
        facebookUrl = '',
        schoolFacebookUrl = '',
        developerFacebookUrl = '',
        developerTelegramUrl = '',
        developerWhatsapp = '',
        developerEmail = '',
        mosquePageUrl = '',
        mosqueLabel = 'صفحة المسجد الرسمية',
        developerLinks = const [],
        isFromCache = false,
        hasError = true;

  /// رابط فيسبوك حساب المسجد.
  final String mosquePageUrl;
  final String mosqueLabel;
  final List<DeveloperLink> developerLinks;
  final String phone;
  final String whatsapp;
  final String address;
  final String email;
  final String facebookUrl;
  final String schoolFacebookUrl;
  final String developerFacebookUrl;
  final String developerTelegramUrl;
  final String developerWhatsapp;
  final String developerEmail;
  final bool isFromCache;
  final bool hasError;

  factory ContactLinksData.fromJson(
    Map<String, dynamic> json, {
    bool isFromCache = false,
  }) {
    final rawDevLinks = json['developer_links'] as List<dynamic>? ?? const [];
    final devLinks = rawDevLinks
        .whereType<Map<String, dynamic>>()
        .map(DeveloperLink.fromJson)
        .where((l) => l.url.isNotEmpty)
        .toList(growable: false);

    return ContactLinksData(
      phone: json['phone'] as String? ?? '',
      whatsapp: json['whatsapp'] as String? ?? '',
      address: json['address'] as String? ?? '',
      email: json['email'] as String? ?? '',
      facebookUrl: json['facebook_url'] as String? ?? '',
      schoolFacebookUrl: json['school_facebook_url'] as String? ?? '',
      developerFacebookUrl: json['developer_facebook_url'] as String? ?? '',
      developerTelegramUrl: json['developer_telegram_url'] as String? ?? '',
      developerWhatsapp: json['developer_whatsapp'] as String? ?? '',
      developerEmail: json['developer_email'] as String? ?? '',
      mosquePageUrl: json['mosque_page_url'] as String? ?? '',
      mosqueLabel: json['mosque_label'] as String? ?? 'صفحة المسجد الرسمية',
      developerLinks: devLinks,
      isFromCache: isFromCache,
      hasError: false,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'phone': phone,
      'whatsapp': whatsapp,
      'address': address,
      'email': email,
      'facebook_url': facebookUrl,
      'school_facebook_url': schoolFacebookUrl,
      'developer_facebook_url': developerFacebookUrl,
      'developer_telegram_url': developerTelegramUrl,
      'developer_whatsapp': developerWhatsapp,
      'developer_email': developerEmail,
      'mosque_page_url': mosquePageUrl,
      'mosque_label': mosqueLabel,
      'developer_links': developerLinks.map((e) => e.toJson()).toList(),
    };
  }
}

class ContactLinksService {
  ContactLinksService({
    required SupabaseClient? supabase,
    required LocalDatabase localDatabase,
    Future<Map<String, dynamic>?> Function()? remoteFetcher,
    Future<void> Function(ContactLinksData data)? cacheWriter,
    Future<ContactLinksData?> Function()? cacheReader,
  })  : _supabase = supabase,
        _localDatabase = localDatabase,
        _remoteFetcher = remoteFetcher,
        _cacheWriter = cacheWriter,
        _cacheReader = cacheReader;

  final SupabaseClient? _supabase;
  final LocalDatabase _localDatabase;
  final Future<Map<String, dynamic>?> Function()? _remoteFetcher;
  final Future<void> Function(ContactLinksData data)? _cacheWriter;
  final Future<ContactLinksData?> Function()? _cacheReader;

  static const String _settingsKey = 'contact_links';

  Future<ContactLinksData> fetchContactLinks() async {
    try {
      final remoteJson = await _fetchRemote().timeout(const Duration(seconds: 5));
      if (remoteJson != null) {
        final data = ContactLinksData.fromJson(remoteJson, isFromCache: false);
        await _writeCache(data);
        return data;
      }
    } catch (_) {
      // تعذر الاتصال أو انتهت المهلة: ننتقل لقراءة الكاش المحلي
    }

    final cached = await _readCache();
    if (cached != null) {
      return cached;
    }

    return const ContactLinksData.error();
  }

  Future<Map<String, dynamic>?> _fetchRemote() async {
    final remoteFetcher = _remoteFetcher;
    if (remoteFetcher != null) {
      return remoteFetcher();
    }
    final client = _supabase;
    if (client == null) return null;

    final row = await client
        .from('app_settings')
        .select('value')
        .eq('key', _settingsKey)
        .maybeSingle();

    if (row != null && row['value'] is Map<String, dynamic>) {
      return row['value'] as Map<String, dynamic>;
    }
    return null;
  }

  Future<void> _writeCache(ContactLinksData data) async {
    final cacheWriter = _cacheWriter;
    if (cacheWriter != null) {
      await cacheWriter(data);
      return;
    }
    final db = await _localDatabase.database;
    await db.insert(
      'local_app_settings',
      {
        'key': _settingsKey,
        'value': jsonEncode(data.toJson()),
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<ContactLinksData?> _readCache() async {
    final cacheReader = _cacheReader;
    if (cacheReader != null) {
      return cacheReader();
    }
    final db = await _localDatabase.database;
    final rows = await db.query(
      'local_app_settings',
      where: 'key = ?',
      whereArgs: [_settingsKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final raw = rows.first['value'] as String?;
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return ContactLinksData.fromJson(decoded, isFromCache: true);
  }
}

final contactLinksServiceProvider = Provider<ContactLinksService>((ref) {
  return ContactLinksService(
    supabase: ref.watch(supabaseClientProvider),
    localDatabase: ref.watch(localDatabaseProvider),
  );
});