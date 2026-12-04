import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:webview_flutter/webview_flutter.dart';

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

String turnstileHtml(String siteKey) =>
    '''
<!doctype html><html><head>
<meta name="viewport" content="width=device-width,initial-scale=1">
<script>
function go(){turnstile.render('#w',{sitekey:'$siteKey',
 callback:function(t){Fhemt.postMessage('ok:'+t);},
 'error-callback':function(){Fhemt.postMessage('error');},
 'expired-callback':function(){Fhemt.postMessage('error');}});}
</script>
<script src="https://challenges.cloudflare.com/turnstile/v0/api.js?onload=go&render=explicit" async defer></script>
</head><body style="margin:0;display:flex;justify-content:center;background:transparent">
<div id="w"></div></body></html>''';

/// Shows a small sheet ("one moment") while the invisible Turnstile check
/// runs; returns its token, or null (error, timeout, closed). If Cloudflare
/// wants a tap, the box shows inside the sheet.
Future<String?> askTurnstileToken(BuildContext context) =>
    showModalBottomSheet<String>(
      context: context,
      isDismissible: true,
      builder: (_) => const _TurnstileSheet(),
    );

class _TurnstileSheet extends StatefulWidget {
  const _TurnstileSheet();

  @override
  State<_TurnstileSheet> createState() => _TurnstileSheetState();
}

class _TurnstileSheetState extends State<_TurnstileSheet> {
  late final WebViewController _web;
  Timer? _timeout;
  bool _done = false;

  void _finish(String? token) {
    if (_done || !mounted) return;
    _done = true;
    _timeout?.cancel();
    Navigator.of(context).pop(token);
  }

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..addJavaScriptChannel(
        'Fhemt',
        onMessageReceived: (m) => _finish(
          m.message.startsWith('ok:') ? m.message.substring(3) : null,
        ),
      )
      ..loadHtmlString(
        turnstileHtml(turnstileSiteKey),
        baseUrl: turnstileOrigin,
      );
    _timeout = Timer(const Duration(seconds: 40), () => _finish(null));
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
