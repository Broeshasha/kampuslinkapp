import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/push/push_registration.dart';
import '../errors/app_failure.dart';
import '../logging/logger.dart';
import '../supabase/supabase_bootstrap.dart';

export 'auth_controller.dart'
    show AuthView, authControllerProvider, isGuestProvider, isSignedInProvider;

/// Public OAuth web client id: Supabase checks Google ID tokens against it.
const _googleServerClientId =
    '649045631810-bajsvemrs6bcec2f4jtu3gfc3bb68her.apps.googleusercontent.com';

/// Result of "save my progress with Google" for a guest.
enum LinkResult { linked, googleTaken, canceled }

/// Google sign-in (D-001, same flow as the Play build that works today) and,
/// from 1.5.0, guests (anonymous + Turnstile) who can later link Google.
class AuthRepository {
  AuthRepository(this._client);

  final SupabaseClient? _client;
  static bool _googleReady = false;

  /// The session saved on the phone (may have an expired access token).
  Session? get session => _client?.auth.currentSession;

  /// A new access token from the saved refresh token (null = cannot). Used
  /// when one of our servers answers 401: the saved token had expired
  /// (phone asleep, app opened after an hour) and the auto refresh had not
  /// landed yet.
  Future<String?> freshAccessToken() async {
    final auth = _client?.auth;
    if (auth == null || auth.currentSession == null) return null;
    try {
      final r = await auth.refreshSession().timeout(
        const Duration(seconds: 15),
      );
      return r.session?.accessToken;
    } catch (error) {
      appLog.warn('auth: token refresh failed ($error)');
      return null;
    }
  }

  /// Session changes; refresh errors are dropped here (AuthController
  /// decides what they mean).
  Stream<Session?> sessionChanges() =>
      _client?.auth.onAuthStateChange
          .map((s) => s.session)
          .handleError((Object _) {}) ??
      const Stream<Session?>.empty();

  Future<String> _googleIdToken() async {
    if (!_googleReady) {
      await GoogleSignIn.instance.initialize(
        serverClientId: _googleServerClientId,
      );
      _googleReady = true;
    }
    final account = await GoogleSignIn.instance.authenticate();
    final idToken = account.authentication.idToken;
    if (idToken == null) throw const UnauthenticatedFailure();
    return idToken;
  }

  Future<void> signInWithGoogle() async {
    final client = _client;
    if (client == null) throw const ServerFailure('supabase_not_ready');
    if (kIsWeb) {
      await client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: '${Uri.base.origin}/',
      );
      return;
    }
    await client.auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: await _googleIdToken(),
    );
  }

  /// Guest = Supabase anonymous user; [captchaToken] from Turnstile, or
  /// null when app_config guest_captcha is off (the default, 9 Dec).
  Future<void> signInAsGuest(String? captchaToken) async {
    final client = _client;
    if (client == null) throw const ServerFailure('supabase_not_ready');
    await client.auth.signInAnonymously(captchaToken: captchaToken);
  }

  /// Guest -> Google on the SAME user id (nothing moves, nothing is wiped).
  /// Google account already used by another Fhemt account -> [googleTaken]
  /// (the student stays a guest; a merge comes later).
  Future<LinkResult> linkGoogle() async {
    final client = _client;
    if (client == null) throw const ServerFailure('supabase_not_ready');
    final String idToken;
    try {
      idToken = await _googleIdToken();
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return LinkResult.canceled;
      }
      rethrow;
    }
    try {
      await client.auth.linkIdentityWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
      );
      return LinkResult.linked;
    } on AuthException catch (e) {
      if (isGoogleTaken(e)) {
        // the Google session on the phone must not stay half signed in
        try {
          await GoogleSignIn.instance.signOut();
        } catch (_) {}
        return LinkResult.googleTaken;
      }
      rethrow;
    }
  }

  /// The student's own Sign out: works offline too (falls back to ending
  /// the session on this phone only).
  Future<void> signOut() async {
    if (!kIsWeb && _googleReady) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (error, stack) {
        appLog.error(error, stack, reason: 'google sign-out');
      }
    }
    final auth = _client?.auth;
    if (auth == null) return;
    // MOT-3: this phone stops getting pushes for the account that leaves.
    if (auth.currentSession != null) {
      await dropPushToken(
        (token) async {
          await _client!.rpc(
            'unregister_push_token',
            params: {'p_token': token},
          );
        },
      );
    }
    try {
      await auth.signOut();
    } catch (error) {
      appLog.warn('auth: global sign-out failed ($error), local only');
      await auth.signOut(scope: SignOutScope.local);
    }
  }
}

/// The Google account already belongs to another user.
bool isGoogleTaken(AuthException e) =>
    e.code == 'identity_already_exists' ||
    e.code == 'email_exists' ||
    e.message.toLowerCase().contains('already linked') ||
    e.message.toLowerCase().contains('already been linked') ||
    e.message.toLowerCase().contains('already registered');

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(ref.watch(supabaseClientProvider)),
);

/// Only for display (e-mail in Profile). Never errors.
final sessionProvider = StreamProvider<Session?>((ref) async* {
  final repo = ref.watch(authRepositoryProvider);
  yield repo.session;
  yield* repo.sessionChanges();
});
