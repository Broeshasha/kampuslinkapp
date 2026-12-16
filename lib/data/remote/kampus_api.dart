import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/errors/app_failure.dart';
import '../../core/logging/logger.dart';
import '../sync/server_merge.dart';

/// The backend calls used so far (BACKEND_CONTRACT A, B, C). Each has a
/// timeout so a dead network becomes an OfflineFailure instead of hanging.
class KampusApi {
  KampusApi(this._client);

  final SupabaseClient _client;
  static const _timeout = Duration(seconds: 20);

  Map<String, dynamic> _map(Object? v) => (v as Map).cast<String, dynamic>();

  Future<Map<String, dynamic>?>? _meCall;

  /// null when the profile row does not exist yet. B04: calls made while
  /// one is running share it (start, Home and onboarding ask at once).
  Future<Map<String, dynamic>?> getMe() =>
      _meCall ??= _fetchMe().whenComplete(() => _meCall = null);

  Future<Map<String, dynamic>?> _fetchMe() async {
    final me = await _client.rpc('get_me').timeout(_timeout);
    return me == null ? null : _map(me);
  }

  Future<Map<String, dynamic>> getOnboardingOptions() async =>
      _map(await _client.rpc('get_onboarding_options').timeout(_timeout));

  Future<Map<String, dynamic>> completeOnboarding({
    required String username,
    required int universityId,
    required int specialityId,
    required String academicYear,
    required String language,
  }) async => _map(
    await _client
        .rpc(
          'complete_onboarding',
          params: {
            'p_username': username,
            'p_university_id': universityId,
            'p_speciality_id': specialityId,
            'p_academic_year': academicYear,
            'p_language': language,
          },
        )
        .timeout(_timeout),
  );

  /// The student's year and current semester (null for a year without
  /// semesters). Returns the new get_me().
  /// Errors: invalid_year, invalid_semester, profile_missing.
  Future<Map<String, dynamic>> setStudyLevel(
    String year,
    int? semester,
  ) async => _map(
    await _client
        .rpc(
          'set_study_level',
          params: {'p_year': year, 'p_semester': semester},
        )
        .timeout(_timeout),
  );

  /// File 50 (BAC-1): bac onboarding. Returns get_me().
  /// Errors: invalid_stream, invalid_year, not_offered, invalid_wilaya,
  /// invalid_username, username_taken, username_not_allowed (SQL 89).
  /// SQL 89: [wilaya] null = not asked (1.5.0 onboarding; the old one stays).
  Future<Map<String, dynamic>> setBacProfile({
    required String stream,
    required String year,
    required int? wilaya,
    required String language,
    String? username,
  }) async => _map(
    await _client
        .rpc(
          'set_bac_profile',
          params: {
            'p_stream': stream,
            'p_year': year,
            'p_wilaya': wilaya,
            'p_language': language,
            'p_username': username,
          },
        )
        .timeout(_timeout),
  );

  /// SQL 89: 3 free, allowed usernames ("swift_comet42").
  Future<List<String>> suggestUsernames() async {
    final r = await _client.rpc('suggest_usernames').timeout(_timeout);
    return [for (final x in (r as List? ?? const [])) '$x'];
  }

  /// SQL 89: {ok} or {ok: false, reason: format | taken | not_allowed}.
  Future<Map<String, dynamic>> checkUsername(String name) async => _map(
    await _client
        .rpc('check_username', params: {'p_name': name})
        .timeout(_timeout),
  );

  /// SQL 87: {done: false} or {done: true, stream, score, bot_score, day}.
  Future<Map<String, dynamic>> getFirstMatch() async =>
      _map(await _client.rpc('get_first_match').timeout(_timeout));

  /// SQL 77/79/97: the streak sheet (current, today, freezes, week...).
  Future<Map<String, dynamic>> getStreak() async =>
      _map(await _client.rpc('get_streak').timeout(_timeout));

  /// SQL 77: marks a milestone as celebrated (once, on every phone).
  Future<bool> celebrateMilestone(int milestone) async =>
      await _client
          .rpc('celebrate_milestone', params: {'p_milestone': milestone})
          .timeout(_timeout) ==
      true;

  /// SQL 103: join / leave a channel, its bell (pushes) as a second switch.
  Future<Map<String, dynamic>> setChannel(
    String channel, {
    bool? join,
    bool? push,
  }) async => _map(
    await _client
        .rpc(
          'set_channel',
          params: {'p_channel': channel, 'p_join': join, 'p_push': push},
        )
        .timeout(_timeout),
  );

  /// SQL 103: [{channel, push}] of the joined channels.
  Future<List<Map<String, dynamic>>> getMyChannels() async {
    final r = await _client.rpc('get_my_channels').timeout(_timeout);
    return [
      if (r is List)
        for (final x in r)
          if (x is Map) x.cast<String, dynamic>(),
    ];
  }

  /// SQL 131: read positions [{channel, read_at, post}] (max 50 a call;
  /// the server only moves them forward).
  Future<void> setChannelReads(List<Map<String, dynamic>> reads) async {
    final r = await _client
        .rpc('set_channel_reads', params: {'p_reads': reads})
        .timeout(_timeout);
    // {ok:false, reason:'no_profile'}: profile not created yet (onboarding):
    // nothing saved, so the marks stay in the outbox (retried later).
    if (r is Map && r['ok'] == false) {
      throw StateError('set_channel_reads: ${r['reason'] ?? 'not saved'}');
    }
  }

  /// SQL 131: [{channel, read_at, post}] of this student.
  Future<List<Map<String, dynamic>>> getChannelReads() async {
    final r = await _client.rpc('get_channel_reads').timeout(_timeout);
    return [
      if (r is List)
        for (final x in r)
          if (x is Map) x.cast<String, dynamic>(),
    ];
  }

  /// SQL 129: «Remind me» Night Battle on the server ('every' / 'tonight'
  /// + Algiers day / 'off'). Answers get_nb_reminder().
  Future<Map<String, dynamic>> setNbReminder(String mode, String? day) async =>
      _map(
        await _client
            .rpc('set_nb_reminder', params: {'p_mode': mode, 'p_day': day})
            .timeout(_timeout),
      );

  /// SQL 129: {ok, mode, day, server: {on_tonight, remind_at, start}}.
  Future<Map<String, dynamic>> getNbReminder() async =>
      _map(await _client.rpc('get_nb_reminder').timeout(_timeout));

  /// SQL 81: 'after_school' / 'after_dinner' / 'late_evening', or null =
  /// "not now" (the server remembers it and does not ask again soon).
  Future<void> setReminderSlot(String? slot) async {
    await _client
        .rpc('set_reminder_slot', params: {'p_slot': slot})
        .timeout(_timeout);
  }

  /// File 46: me + wallet + catalog in ONE call when the app opens. The
  /// catalog is null when [catalogHash] is still the server's.
  Future<Map<String, dynamic>> appOpen(String? catalogHash) async => _map(
    await _client
        .rpc('app_open', params: {'p_catalog_hash': catalogHash})
        .timeout(_timeout),
  );

  /// WP17/18-1: config, me, speciality, levels and modules in one call.
  Future<Map<String, dynamic>> getMyCatalog() async =>
      _map(await _client.rpc('get_my_catalog').timeout(_timeout));

  /// Contract 11 (admins only): the bundle WITH draft lessons and sets.
  Future<Map<String, dynamic>> getModuleBundlePreview(
    int moduleId,
    List<String> langs,
  ) async => _map(
    await _client
        .rpc(
          'get_module_bundle_preview',
          params: {'p_module': moduleId, 'p_langs': langs},
        )
        .timeout(const Duration(seconds: 90)),
  );

  /// The client may update its own study_goal_minutes (row security).
  Future<void> setStudyGoal(int minutes) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return;
    await _client
        .from('profiles')
        .update({'study_goal_minutes': minutes})
        .eq('id', uid)
        .timeout(_timeout);
  }

  Future<void> setReminders({required bool enabled}) async {
    await _client
        .rpc('set_reminders', params: {'p_enabled': enabled})
        .timeout(_timeout);
  }

  /// Store policy: reachable from Profile. Deletes the account server-side.
  Future<void> deleteMyAccount() async {
    await _client.rpc('delete_my_account').timeout(_timeout);
  }

  Future<void> registerPushToken(String token) async {
    await _client
        .rpc(
          'register_push_token',
          params: {'p_token': token, 'p_platform': 'android'},
        )
        .timeout(_timeout);
  }

  /// Notifications V2 (SQL 151): one JSON answer `{ok, ...}`; the functions
  /// answer `{ok:false, error}` instead of raising. Signed-in student only.
  Future<Map<String, dynamic>> notifRpc(
    String name, [
    Map<String, dynamic>? params,
  ]) async {
    final r = await _client.rpc(name, params: params).timeout(_timeout);
    return r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{'ok': false, 'error': 'bad_answer'};
  }

  Future<void> unregisterPushToken(String token) async {
    await _client
        .rpc('unregister_push_token', params: {'p_token': token})
        .timeout(_timeout);
  }

  /// BACKEND_CONTRACT D: newest first, blocked users already filtered out.
  Future<List<Map<String, dynamic>>> getChatMessages(
    int moduleId,
    DateTime? before, {
    int limit = 50,
  }) async {
    final rows = await _client
        .rpc(
          'get_chat_messages',
          params: {
            'p_module': moduleId,
            'p_before': before?.toUtc().toIso8601String(),
            'p_limit': limit,
          },
        )
        .timeout(_timeout);
    return [for (final r in rows as List) (r as Map).cast<String, dynamic>()];
  }

  /// Always with the phone's client_id: a retry never posts twice.
  Future<Map<String, dynamic>> postChatMessage(
    int moduleId,
    String body,
    String lang,
    String clientId,
  ) async => _map(
    await _client
        .rpc(
          'post_chat_message',
          params: {
            'p_module': moduleId,
            'p_body': body,
            'p_lang': lang,
            'p_client_id': clientId,
          },
        )
        .timeout(_timeout),
  );

  Future<void> deleteChatMessage(String id) async {
    await _client
        .rpc('delete_chat_message', params: {'p_id': id})
        .timeout(_timeout);
  }

  /// Chat translations arrive in this language (profiles.preferred_language).
  Future<void> setLanguage(String lang) async {
    await _client
        .rpc('set_language', params: {'p_lang': lang})
        .timeout(_timeout);
  }

  /// target_type: user | module_message | flashcard_comment | resource.
  Future<void> report({
    required String targetType,
    required String targetId,
    required String reason,
    String? details,
  }) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw const UnauthenticatedFailure();
    await _client
        .from('reports')
        .insert({
          'reporter_id': uid,
          'target_type': targetType,
          'target_id': targetId,
          'reason': reason,
          if (details != null && details.isNotEmpty) 'details': details,
        })
        .timeout(_timeout);
  }

  Future<void> blockUser(String userId) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw const UnauthenticatedFailure();
    await _client
        .from('blocked_users')
        .insert({'blocker_id': uid, 'blocked_id': userId})
        .timeout(_timeout);
  }

  Future<List<Map<String, dynamic>>> getMyModules() async {
    final rows = await _client.rpc('get_my_modules').timeout(_timeout);
    return [for (final r in rows as List) (r as Map).cast<String, dynamic>()];
  }

  /// File 13: tiny list of the module's lessons with a rev per lesson.
  Future<Map<String, dynamic>> getModuleManifest(
    int moduleId,
    List<String> langs,
  ) async => _map(
    await _client
        .rpc(
          'get_module_manifest',
          params: {'p_module': moduleId, 'p_langs': langs},
        )
        .timeout(_timeout),
  );

  /// File 13: ONE lesson (same shape as one element of bundle.lessons).
  Future<Map<String, dynamic>> getLessonBundle(
    int lessonId,
    List<String> langs,
  ) async => _map(
    await _client
        .rpc(
          'get_lesson_bundle',
          params: {'p_lesson': lessonId, 'p_langs': langs},
        )
        .timeout(const Duration(seconds: 45)),
  );

  /// File 13: glossary, carousel sets and resources of a module.
  Future<Map<String, dynamic>> getModuleExtras(
    int moduleId,
    List<String> langs,
  ) async => _map(
    await _client
        .rpc(
          'get_module_extras',
          params: {'p_module': moduleId, 'p_langs': langs},
        )
        .timeout(const Duration(seconds: 45)),
  );

  /// File 55 (CDN-2): the library list of a module alone (same rows as
  /// "resources" in get_module_extras).
  /// not_in_module (a module that is no longer the student's) = none.
  Future<List<Object?>> getModuleResources(int moduleId) async {
    final rows = await notInModuleIsEmpty(
      'get_module_resources',
      moduleId,
      () => _client
          .rpc('get_module_resources', params: {'p_module': moduleId})
          .timeout(_timeout),
    );
    return rows is List ? rows : const <Object?>[];
  }

  /// Phone session 8 Dec: 13x 400 not_in_module (resources / attempts of a
  /// module the student no longer has). Not an error: an empty answer,
  /// logged as info.
  @visibleForTesting
  static Future<Object?> notInModuleIsEmpty(
    String call,
    int moduleId,
    Future<Object?> Function() run,
  ) async {
    try {
      return await run();
    } on PostgrestException catch (e) {
      if (e.message != 'not_in_module') rethrow;
      appLog.info('$call: module $moduleId is not in the student list (none)');
      return const <Object?>[];
    }
  }

  /// Contract file 15: the practice items of one chapter (all languages
  /// asked); an ARRAY.
  Future<List<Object?>> getPractice(
    int moduleId,
    String chapterRef,
    List<String> langs,
  ) async {
    final rows = await _client
        .rpc(
          'get_practice',
          params: {
            'p_module': moduleId,
            'p_chapter': chapterRef,
            'p_langs': langs,
          },
        )
        .timeout(const Duration(seconds: 45));
    return rows is List ? rows : const <Object?>[];
  }

  /// Contract file 15: one mock exam paper.
  Future<Map<String, dynamic>> getExamPaper(
    int paperId,
    List<String> langs,
  ) async => _map(
    await _client
        .rpc('get_exam_paper', params: {'p_paper': paperId, 'p_langs': langs})
        .timeout(const Duration(seconds: 45)),
  );

  /// Contract file 15: the student's attempts of a module (new phone).
  Future<List<Map<String, dynamic>>> getMyExamAttempts(int moduleId) async {
    final rows = await notInModuleIsEmpty(
      'get_my_exam_attempts',
      moduleId,
      () => _client
          .rpc('get_my_exam_attempts', params: {'p_module': moduleId})
          .timeout(_timeout),
    );
    return [
      if (rows is List)
        for (final r in rows)
          if (r is Map) r.cast<String, dynamic>(),
    ];
  }

  /// Fallback only (servers without file 13): the whole module at once.
  Future<Map<String, dynamic>> getModuleBundle(
    int moduleId,
    List<String> langs,
  ) async {
    final bundle = await _client
        .rpc(
          'get_module_bundle',
          params: {'p_module': moduleId, 'p_langs': langs},
        )
        .timeout(const Duration(seconds: 90));
    return _map(bundle);
  }

  // ---- shop, paid with XP (BACKEND_CONTRACT H, file 39) ----
  Future<Map<String, dynamic>> getWallet() async =>
      _map(await _client.rpc('get_wallet').timeout(_timeout));

  /// Errors: item_not_found, item_inactive, not_for_sale, insufficient_xp,
  /// already_owned, freeze_limit.
  /// MOT-2: last week missed the goal -> spend a week freeze (idempotent).
  /// Error: bad_week. Answer: {used, week_freezes}.
  Future<Map<String, dynamic>> useWeekFreeze(String monday) async => _map(
    await _client
        .rpc('use_week_freeze', params: {'p_week': monday})
        .timeout(_timeout),
  );

  Future<Map<String, dynamic>> buyItem(String itemId) async => _map(
    await _client.rpc('buy_item', params: {'p_item': itemId}).timeout(_timeout),
  );

  /// Error: not_owned.
  Future<Map<String, dynamic>> equipItem(
    String itemId, {
    bool on = true,
  }) async => _map(
    await _client
        .rpc('equip_item', params: {'p_item': itemId, 'p_on': on})
        .timeout(_timeout),
  );

  /// The active shop rows (readable by every signed-in student).
  Future<List<Map<String, dynamic>>> getShopItems() async {
    final rows = await _client
        .from('kl_shop_items')
        .select('id, kind, price, name_i18n, desc_i18n, payload, sort')
        .eq('active', true)
        .order('sort')
        .timeout(_timeout);
    return [for (final r in rows) (r as Map).cast<String, dynamic>()];
  }

  Future<List<dynamic>> syncProgress(List<Map<String, Object?>> ops) async {
    final results = await _client
        .rpc('sync_progress', params: {'p_ops': ops})
        .timeout(_timeout);
    return results as List<dynamic>;
  }

  /// Every own row of [table] (row security), 1000 per page.
  Future<List<Map<String, dynamic>>> _all(
    String table,
    String columns,
    String orderBy,
  ) async {
    const page = 1000;
    final out = <Map<String, dynamic>>[];
    for (var from = 0; ; from += page) {
      final rows = await _client
          .from(table)
          .select(columns)
          .order(orderBy)
          .range(from, from + page - 1)
          .timeout(_timeout);
      out.addAll([for (final r in rows) Map<String, dynamic>.from(r)]);
      if (rows.length < page) break;
    }
    return out;
  }

  /// MASTER_PLAN 7.6: the student's own progress rows, for ServerMerge.
  Future<ServerProgress> fetchMyProgress() async {
    final cards = await _all(
      'learn_card_progress',
      'card_id, box, due_at, last_reviewed_at',
      'card_id',
    );
    final lessons = await _all(
      'learn_lesson_progress',
      'lesson_id, score',
      'lesson_id',
    );
    final positions = await _all(
      'learn_reading_position',
      'lesson_id, block_id, progress, updated_at',
      'lesson_id',
    );
    final likes = await _all('learn_card_likes', 'card_id', 'card_id');
    final saves = await _all('learn_card_saves', 'card_id', 'card_id');
    int id(Map<String, dynamic> r) => (r['card_id'] as num).toInt();
    // Contract 11 table; older servers do not have it yet.
    var sets = const <Map<String, dynamic>>[];
    try {
      sets = await _all(
        'learn_set_progress',
        'set_id, reached, guess, correct, completed',
        'set_id',
      );
    } on PostgrestException {
      sets = const [];
    }
    // study_daily (own rows, RLS "daily own read"): minutes studied after a
    // reinstall / on a second phone. Never blocks the rest of the merge.
    var studyDays = const <Map<String, dynamic>>[];
    try {
      studyDays = await _all('study_daily', 'day, active_seconds', 'day');
    } on PostgrestException {
      studyDays = const [];
    }
    return ServerProgress(
      studyDays: studyDays,
      sets: sets,
      cards: cards,
      lessons: lessons,
      positions: positions,
      likes: likes.map(id).toSet(),
      saves: saves.map(id).toSet(),
    );
  }
}
