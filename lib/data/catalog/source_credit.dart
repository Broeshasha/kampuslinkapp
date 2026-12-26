import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'catalog.dart';

/// The source of a text, one line in Settings > Help: app_config
/// `quran_source` = {"ar": "...", "fr": "...", "en": "...", "url": "https://..."}.
class SourceCredit {
  const SourceCredit(this._text, this.url);

  final Map<String, String> _text;
  final Uri url;

  String text(String lang) => _text[lang] ?? _text['fr']!;

  /// null = no line: missing, a language missing, or not an https link.
  static SourceCredit? parse(Object? v) {
    if (v is! Map) return null;
    final text = <String, String>{};
    for (final lang in const ['ar', 'fr', 'en']) {
      final t = v[lang];
      if (t is! String || t.trim().isEmpty || t.length > 200) return null;
      text[lang] = t.trim();
    }
    final link = v['url'];
    final url = link is String ? Uri.tryParse(link.trim()) : null;
    if (url == null || !url.isScheme('https') || url.host.isEmpty || url.userInfo.isNotEmpty) return null;
    return SourceCredit(text, url);
  }
}

final quranSourceProvider = Provider<SourceCredit?>(
  (ref) => SourceCredit.parse(ref.watch(catalogValueProvider)?.config['quran_source']),
);
