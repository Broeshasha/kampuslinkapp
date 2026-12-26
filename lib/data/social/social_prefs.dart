import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_controller.dart' show authControllerProvider;
import '../../core/l10n/locale_controller.dart';
import '../notif_v2/notif_channels.dart';
import 'social_api.dart';

/// The social alerts (SQL 202, kl_social_prefs): all OFF until the student
/// says yes. Kept apart from the 5 old switches: an old app that saves its
/// own switches can never change these.
const socialSwitches = [
  'buddy_nudge',
  'buddy_reminder',
  'desk_reactions',
  'note_reactions',
  'new_followers',
];

@immutable
class SocialPrefs {
  const SocialPrefs({this.on = const {}, this.asked = false, this.loaded = false});

  factory SocialPrefs.fromJson(Map<String, dynamic> j) => SocialPrefs(
    on: {for (final k in socialSwitches) if (j[k] == true) k},
    asked: j['asked'] == true,
    loaded: true,
  );

  final Set<String> on;

  /// The one question was answered (yes or no) on any phone.
  final bool asked;

  /// The server answered in this run or is in the cache.
  final bool loaded;

  bool get(String k) => on.contains(k);
}

class SocialPrefsController extends Notifier<SocialPrefs> {
  String get _uid => ref.read(authControllerProvider).userId ?? '';
  String get _key => 'social_prefs_v1:$_uid';
  String get _patchKey => 'social_prefs_patch_v1:$_uid';
  bool _sending = false;

  @override
  SocialPrefs build() {
    ref.watch(authControllerProvider.select((a) => a.userId));
    _sending = false;
    return _with(_read(_key), _read(_patchKey));
  }

  Map<String, dynamic> _read(String key) {
    try {
      return Map<String, dynamic>.from(
        jsonDecode(ref.read(sharedPrefsProvider).getString(key) ?? '{}') as Map,
      );
    } catch (_) {
      return {};
    }
  }

  SocialPrefs _with(Map<String, dynamic> server, Map<String, dynamic> patch) =>
      server.isEmpty && patch.isEmpty
      ? const SocialPrefs()
      : SocialPrefs.fromJson({...server, ...patch, if (patch.isNotEmpty) 'asked': true});

  bool get hasPending => _read(_patchKey).isNotEmpty;

  /// The screen changes at once; the change waits on the phone until the
  /// server has it. Turning one on also creates the Android channel.
  Future<void> set(Map<String, bool> change) async {
    final prefs = ref.read(sharedPrefsProvider);
    if (change.containsValue(true)) {
      unawaited(
        ref
            .read(notifPlatformProvider)
            .createChannel(socialNotifChannel, currentNotifLang(ref.read(localeControllerProvider))),
      );
    }
    await prefs.setString(_patchKey, jsonEncode({..._read(_patchKey), ...change}));
    if (!ref.mounted) return;
    state = _with(_read(_key), _read(_patchKey));
    await refresh();
  }

  /// Sends what waits, then takes the server's answer.
  Future<void> refresh() async {
    if (_sending) return;
    _sending = true;
    try {
      final uid = _uid;
      for (var i = 0; i < 3; i++) {
        final sent = _read(_patchKey);
        final a = await socialCall(
          ref.read(socialRpcProvider),
          sent.isEmpty ? 'get_social_prefs' : 'set_social_prefs',
          sent.isEmpty ? null : {'p': sent},
        );
        if (!ref.mounted || uid != _uid) return;
        // offline / signed out / SQL not there yet: the change waits
        if (!a.ok) return;
        final prefs = ref.read(sharedPrefsProvider);
        final left = {
          for (final e in _read(_patchKey).entries)
            if (sent[e.key] != e.value) e.key: e.value,
        };
        left.isEmpty
            ? await prefs.remove(_patchKey)
            : await prefs.setString(_patchKey, jsonEncode(left));
        await prefs.setString(_key, jsonEncode(a.data));
        if (!ref.mounted) return;
        state = _with(a.data, left);
        if (left.isEmpty) return;
      }
    } finally {
      _sending = false;
    }
  }
}

final socialPrefsProvider = NotifierProvider<SocialPrefsController, SocialPrefs>(
  SocialPrefsController.new,
);
