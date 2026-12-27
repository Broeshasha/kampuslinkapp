import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../logging/logger.dart';

/// null = Supabase not available yet (still starting), or never (tests,
/// missing config, init failure). main() sets it once Supabase is ready.
class SupabaseClientHolder extends Notifier<SupabaseClient?> {
  @override
  SupabaseClient? build() => null;

  void set(SupabaseClient? client) => state = client;
}

final supabaseClientProvider =
    NotifierProvider<SupabaseClientHolder, SupabaseClient?>(
      SupabaseClientHolder.new,
    );

/// true while Supabase starts in the background (main sets it). Until then
/// the app trusts the student remembered on the phone.
class BackendStarting extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool starting) => state = starting;
}

final backendStartingProvider = NotifierProvider<BackendStarting, bool>(
  BackendStarting.new,
);

/// Web builds get the values from --dart-define (Cloudflare build variables),
/// so they never depend on serving a dotfile. Values are NOT in the repo.
const _urlDefine = String.fromEnvironment('SUPABASE_URL');
const _keyDefine = String.fromEnvironment('SUPABASE_ANON_KEY');

/// The project address + public key once started (the guest check reads
/// the public auth settings with them). null = not started.
({String url, String key})? supabaseEndpoint;

/// SUPABASE_URL + SUPABASE_ANON_KEY (public by design): --dart-define first,
/// then .env (phone / PC). Never throws: on failure the app runs offline-only.
Future<SupabaseClient?> initSupabase() async {
  try {
    var url = _urlDefine;
    var key = _keyDefine;
    var source = 'dart-define';
    // The website never reads a .env file (advisor 19 Dec): web builds get the
    // values only from --dart-define (tools/web/build_web.sh), and the build
    // deletes build/web/assets/.env. Phones keep the .env asset.
    if ((url.isEmpty || key.isEmpty) && !kIsWeb) {
      source = '.env';
      try {
        await dotenv.load(fileName: '.env');
        url = dotenv.env['SUPABASE_URL'] ?? '';
        key = dotenv.env['SUPABASE_ANON_KEY'] ?? '';
      } catch (error) {
        appLog.warn('supabase: .env not readable ($error)');
      }
    }
    if (url.isEmpty || key.isEmpty) {
      appLog.error(
        StateError('SUPABASE_URL / SUPABASE_ANON_KEY missing'),
        StackTrace.current,
        reason: 'supabase init',
      );
      return null;
    }
    await Supabase.initialize(url: url, publishableKey: key);
    supabaseEndpoint = (url: url, key: key);
    appLog.info('supabase: ready (from $source)');
    return Supabase.instance.client;
  } catch (error, stack) {
    appLog.error(error, stack, reason: 'supabase init');
    return null;
  }
}
