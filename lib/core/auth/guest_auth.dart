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
/// sees a spinner). If Cloudflare asks for a tap, [turnstileTapTimeout].
const turnstileTimeout = Duration(seconds: 8);
const turnstileTapTimeout = Duration(seconds: 60);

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

class _TurnstileSheet extends StatefulWidget {
  const _TurnstileSheet();

  @override
  State<_TurnstileSheet> createState() => _TurnstileSheetState();
}

class _TurnstileSheetState extends State<_TurnstileSheet> {
  final WebViewController _web = WebViewController();
  Timer? _timeout;
  bool _done = false;

  void _finish(TurnstileResult result) {
    if (_done || !mounted) return;
    _done = true;
    _timeout?.cancel();
    if (result.error != null) {
      appLog.warn('turnstile: failed (${result.error})');
    }
    Navigator.of(context).pop(result);
  }

  void _wait(Duration d) {
    _timeout?.cancel();
    _timeout = Timer(d, () => _finish(const TurnstileResult.failed('timeout')));
  }

  @override
  void initState() {
    super.initState();
    _wait(turnstileTimeout);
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
            _wait(turnstileTapTimeout); // a box to tap: give the student time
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
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 12),
          SizedBox(height: 80, child: WebViewWidget(controller: _web)),
        ],
      ),
    ),
  );
}
