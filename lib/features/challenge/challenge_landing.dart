import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/tokens.dart';
import '../../data/challenge/challenge_repository.dart' show challengeWorkerUrl;
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/models.dart' show asMap;
import '../../ui/fhemt/tokens.dart';
import '../daily5/fhemt_frame.dart';
import '../../core/net/host_fallback.dart';

/// Google Play with the challenge as install referrer: after install, the
/// app opens straight into the challenge (after the username).
Uri playUrlFor(String code) => Uri.parse(
  'https://play.google.com/store/apps/details?id=com.kampuslink.kampuslink'
  '&referrer=${Uri.encodeComponent('challenge=$code')}',
);

/// kampus-link.com/c/<code> on the web (a friend without the app): what the
/// challenge is (public preview: no questions) and the Google Play button.
class ChallengeLandingPage extends StatefulWidget {
  const ChallengeLandingPage({super.key, required this.code, this.load});
  final String code;

  /// Test seam (screenshots): the preview instead of the network.
  final Future<Map<String, dynamic>?> Function()? load;

  @override
  State<ChallengeLandingPage> createState() => _ChallengeLandingPageState();
}

class _ChallengeLandingPageState extends State<ChallengeLandingPage> {
  late final Future<Map<String, dynamic>?> _preview = (widget.load ?? _load)();

  Future<Map<String, dynamic>?> _load() async {
    try {
      final r = await HostFallback.send(
        Uri.parse('$challengeWorkerUrl/v1/challenges/${widget.code}/preview'),
        (u) => http.get(u).timeout(const Duration(seconds: 10)),
      );
      return r.statusCode == 200 ? asMap(jsonDecode(r.body)) : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    return FhemtFrame(
      phone: true, // the website on a laptop: a phone-shaped centre
      child: Builder(
        builder: (context) {
          final fc = context.fc;
          return Scaffold(
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: FutureBuilder<Map<String, dynamic>?>(
                    future: _preview,
                    builder: (context, snap) {
                      final p = snap.data;
                      final subject = FSubject.parse(p?['subject']);
                      return ListView(
                        padding: const EdgeInsets.all(KSpace.xl),
                        shrinkWrap: true,
                        children: [
                          Text(
                            'فهمت · Fhemt',
                            textAlign: TextAlign.center,
                            style: FType.title.copyWith(color: fc.text),
                          ),
                          const SizedBox(height: KSpace.lg),
                          if (snap.connectionState != ConnectionState.done)
                            const Center(child: CircularProgressIndicator())
                          else if (p == null || p['expired'] == true)
                            Text(
                              s.challengeEnded,
                              textAlign: TextAlign.center,
                              style: FType.body.copyWith(color: fc.textSoft),
                            )
                          else ...[
                            Icon(subject.icon, size: 48, color: context.fc.subject(subject)),
                            const SizedBox(height: KSpace.sm),
                            Text(
                              s.challengeTitle('${p['title']}'),
                              textAlign: TextAlign.center,
                              style: FType.headline.copyWith(color: fc.text),
                            ),
                            Text(
                              s.questionsCount(p['size'] is int ? p['size'] as int : 5),
                              textAlign: TextAlign.center,
                              style: FType.body.copyWith(color: fc.textSoft),
                            ),
                            const SizedBox(height: KSpace.md),
                            Text(
                              '@${asMap(p['creator'])['name']} · ${asMap(p['creator'])['score']}/${p['size']}',
                              textAlign: TextAlign.center,
                              textDirection: TextDirection.ltr,
                              style: FType.bodyStrong.copyWith(color: fc.text),
                            ),
                          ],
                          const SizedBox(height: KSpace.xl),
                          FilledButton.icon(
                            onPressed: () => launchUrl(playUrlFor(widget.code)),
                            icon: const Icon(Icons.shop_rounded),
                            label: Text(s.openChallenge),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
