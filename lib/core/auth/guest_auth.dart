import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../logging/logger.dart';
import '../supabase/supabase_bootstrap.dart';

/// Cloudflare Turnstile site key of the "Fhemt app" widget (PUBLIC by design:
/// every phone sees it; the secret key lives only in Supabase).
const turnstileSiteKey = '0x4AAAAAAGdByt6V7QN0Y9K5';

/// The widget's hostname (Cloudflare checks the page's origin).
const turnstileOrigin = 'https://kampus-link.com/';

/// Supabase's public auth settings say whether anonymous sign-ins are ON.
/// That dashboard switch is the guest launch switch: OFF = Google only.
bool guestsOnFromSettings(Object? json) {
  if (json is! Map) return false;
  final ext = json['external'];
  return ext is Map && ext['anonymous_users'] == true;
}

/// true = show "Start without an account". Web, offline or any error ->
/// false (Google only, as today).
final guestAvailableProvider = FutureProvider<bool>((ref) async {
  if (kIsWeb) return false;
  final ep = supabaseEndpoint;
  if (ep == null) return false;
  try {
    final r = await http
        .get(
          Uri.parse('${ep.url}/auth/v1/settings'),
          headers: {'apikey': ep.key},
        )
        .timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) return false;
    return guestsOnFromSettings(jsonDecode(r.body));
  } catch (_) {
    return false;
  }
});

/// How long the invisible check may take before we give up (the student
/// sees "one moment"). 6 Dec: 8 s was too short for a cold WebView +
/// Cloudflare's script on a 2 GB phone (Villaon V30: 'cf_timeout' every
/// time). If Cloudflare asks for a tap, [turnstileTapTimeout].
const turnstileTimeout = Duration(seconds: 25);
const turnstileTapTimeout = Duration(seconds: 60);

/// The background check started when onboarding opens (no one waits on it).
const turnstileWarmTimeout = Duration(seconds: 45);

/// Cloudflare keeps a token valid 300 s; we use it within 290 s, once.
const turnstileTokenLife = Duration(seconds: 290);


/// The check's outcome: a [token], or an [error] code that is shown small
/// under the failure message (Cloudflare's own number, e.g. 110200 = this
/// host is not in the widget's hostnames; 'timeout', 'script', 'closed').
class TurnstileResult {
  const TurnstileResult.ok(String this.token) : error = null;
  const TurnstileResult.failed(String this.error) : token = null;

  final String? token;
  final String? error;
}

/// Message from the page -> result (null = keep waiting).
TurnstileResult? turnstileMessage(String m) {
  if (m.startsWith('ok:') && m.length > 3) {
    return TurnstileResult.ok(m.substring(3));
  }
  if (m.startsWith('error:')) {
    final code = m.substring(6);
    return TurnstileResult.failed(code.isEmpty ? 'unknown' : code);
  }
  return null;
}

String turnstileHtml(String siteKey) =>
    '''
<!doctype html><html><head>
<meta name="viewport" content="width=device-width,initial-scale=1">
<script>
function say(m){try{Fhemt.postMessage(m);}catch(e){}}
function go(){try{turnstile.render('#w',{sitekey:'$siteKey',retry:'never',
 callback:function(t){say('ok:'+t);},
 'error-callback':function(c){say('error:'+(c||'unknown'));return true;},
 'expired-callback':function(){say('error:expired');},
 'timeout-callback':function(){say('error:timeout');},
 'unsupported-callback':function(){say('error:unsupported');},
 'before-interactive-callback':function(){say('interactive');}});}
 catch(e){say('error:render');}}
</script>
<script src="https://challenges.cloudflare.com/turnstile/v0/api.js?onload=go&render=explicit" async defer onerror="say('error:script')"></script>
</head><body style="margin:0;display:flex;justify-content:center;background:transparent">
<div id="w"></div></body></html>''';


/// A Turnstile token got ahead of time (pre-warm) and when it came.
class WarmToken {
  const WarmToken({this.token, this.at, this.running = false, this.error});

  final String? token;
  final DateTime? at;
  final bool running;
  final String? error;

  /// A token still valid at [now] (Cloudflare: 300 s, we keep 290 s).
  bool freshAt(DateTime now) =>
      token != null && at != null && now.difference(at!) < turnstileTokenLife;
}

/// START (6 Dec): the invisible check starts in the background as soon as
/// the onboarding opens, so «Start» usually finds a ready token. A token is
/// used once (Cloudflare refuses a second use) and only while fresh.
class TurnstileWarm extends Notifier<WarmToken> {
  Completer<void>? _wait;

  @override
  WarmToken build() => const WarmToken();

  void started() {
    state = const WarmToken(running: true);
    _wait ??= Completer<void>();
  }

  void finished(TurnstileResult r, {DateTime? now}) {
    state = r.token != null && r.token!.isNotEmpty
        ? WarmToken(token: r.token, at: now ?? DateTime.now())
        : WarmToken(error: r.error);
    _wait?.complete();
    _wait = null;
  }

  /// The ready token (then forgotten: one use), or null.
  String? take({DateTime? now}) {
    final s = state;
    if (!s.freshAt(now ?? DateTime.now())) return null;
    state = const WarmToken();
    return s.token;
  }

  /// A check still running: wait for it (at most [max]), then [take].
  Future<String?> waitAndTake(Duration max) async {
    final w = _wait;
    if (state.running && w != null) {
      await w.future.timeout(max, onTimeout: () {});
    }
    return take();
  }
}

final turnstileWarmProvider = NotifierProvider<TurnstileWarm, WarmToken>(
  TurnstileWarm.new,
);

/// Builds the hidden background check; null = no WebView here (web, tests).
/// Tests replace it.
typedef TurnstileWarmBuilder =
    Widget Function(ValueChanged<TurnstileResult> onResult);

final turnstileWarmBuilderProvider = Provider<TurnstileWarmBuilder?>(
  (ref) => kIsWeb || WebViewPlatform.instance == null
      ? null
      : (onResult) => TurnstileView(
          hidden: true,
          timeout: turnstileWarmTimeout,
          onResult: onResult,
        ),
);

/// Shows a small sheet ("one moment") while the invisible Turnstile check
/// runs. Never waits forever: [turnstileTimeout], or [turnstileTapTimeout]
/// once Cloudflare shows a box to tap.
Future<TurnstileResult> askTurnstileToken(BuildContext context) async =>
    await showModalBottomSheet<TurnstileResult>(
      context: context,
      isDismissible: true,
      builder: (_) => const _TurnstileSheet(),
    ) ??
    const TurnstileResult.failed('closed');

class _TurnstileSheet extends StatelessWidget {
  const _TurnstileSheet();

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 12),
          SizedBox(
            height: 80,
            child: TurnstileView(
              timeout: turnstileTimeout,
              onResult: (r) {
                if (context.mounted) Navigator.of(context).pop(r);
              },
            ),
          ),
        ],
      ),
    ),
  );
}

/// The Turnstile page in a WebView. [hidden] = the background check: a box
/// to tap cannot be shown there, so it ends ('interactive') and «Start»
/// opens the visible sheet instead.
class TurnstileView extends StatefulWidget {
  const TurnstileView({
    super.key,
    required this.onResult,
    this.timeout = turnstileTimeout,
    this.hidden = false,
  });

  final ValueChanged<TurnstileResult> onResult;
  final Duration timeout;
  final bool hidden;

  @override
  State<TurnstileView> createState() => _TurnstileViewState();
}

class _TurnstileViewState extends State<TurnstileView> {
  final WebViewController _web = WebViewController();
  Timer? _timeout;
  bool _done = false;

  void _finish(TurnstileResult result) {
    if (_done || !mounted) return;
    _done = true;
    _timeout?.cancel();
    if (result.error != null) {
      appLog.warn(
        'turnstile${widget.hidden ? ' (warm)' : ''}: failed (${result.error})',
      );
    }
    widget.onResult(result);
  }

  void _wait(Duration d) {
    _timeout?.cancel();
    _timeout = Timer(d, () => _finish(const TurnstileResult.failed('timeout')));
  }

  @override
  void initState() {
    super.initState();
    _wait(widget.timeout);
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      // Android WebView blocks third-party cookies by default; the Turnstile
      // frame (challenges.cloudflare.com) inside our page needs them
      // (Cloudflare's mobile guide turns them on for Android).
      final platform = _web.platform;
      if (platform is AndroidWebViewController) {
        final cookies = WebViewCookieManager().platform;
        if (cookies is AndroidWebViewCookieManager) {
          await cookies.setAcceptThirdPartyCookies(platform, true);
        }
      }
      await _web.setJavaScriptMode(JavaScriptMode.unrestricted);
      await _web.setBackgroundColor(Colors.transparent);
      await _web.setNavigationDelegate(
        NavigationDelegate(
          onWebResourceError: (e) {
            if (e.isForMainFrame ?? false) {
              _finish(TurnstileResult.failed('web${e.errorCode}'));
            }
          },
        ),
      );
      await _web.addJavaScriptChannel(
        'Fhemt',
        onMessageReceived: (m) {
          if (m.message == 'interactive') {
            if (widget.hidden) {
              // nobody can tap a hidden box: «Start» shows the sheet
              _finish(const TurnstileResult.failed('interactive'));
            } else {
              _wait(turnstileTapTimeout); // a box to tap: give time
            }
            return;
          }
          final r = turnstileMessage(m.message);
          if (r != null) _finish(r);
        },
      );
      // The page "lives" on the widget's hostname so Cloudflare accepts it.
      await _web.loadHtmlString(
        turnstileHtml(turnstileSiteKey),
        baseUrl: turnstileOrigin,
      );
    } catch (error, stack) {
      appLog.error(error, stack, reason: 'turnstile webview');
      _finish(const TurnstileResult.failed('webview'));
    }
  }

  @override
  void dispose() {
    _timeout?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: _web);
}
