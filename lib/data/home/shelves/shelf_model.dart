import 'package:flutter/widgets.dart' show IconData;

import '../../../ui/fhemt/models.dart' show asMap, asMaps, parseTime, pickText;
import '../../../ui/fhemt/tokens.dart' show FSubject;

/// Home v2 (brief B): the shelf kinds the new Home draws. Server names
/// (home.json `type`) in [ShelfKind.wire]; legacy shelves (banner, mine,
/// live ...) keep their old drawing through [ShelfKind.legacy].
enum ShelfKind {
  hero('hero'),
  quickPicks('quick_picks'),
  tallCards('tall_cards'),
  listRows('list_rows'),
  event('event'),
  progress('progress'),
  bacPapers('bac_papers'),
  continueRow('continue'),
  readyToLearn('ready_to_learn'),
  reviewSoon('review_soon'),
  channels('your_channels'),
  friendsLeague('friends_league'),
  seasonal('seasonal'),

  /// The spotlight carousel of today (kept: first match, join channels,
  /// bot match, new world ... as one shelf).
  spotlight('spotlight'),

  /// Things the student saved from an item's ⋯ menu.
  saved('saved'),

  /// An old home.json shelf (banner, mine, live ...), drawn as before.
  legacy('legacy');

  const ShelfKind(this.wire);
  final String wire;

  static ShelfKind? parse(Object? v) {
    for (final k in values) {
      if (k.wire == v && k != legacy && k != spotlight && k != saved) return k;
    }
    return null;
  }
}

/// What an item opens / is (drives the ⋯ menu and the 5 min chip).
enum ItemKind {
  level,
  question,
  cards,
  lesson,
  review,
  paper,
  bot,
  nb,
  challenge,
  daily5,
  channel,
  other;

  static ItemKind parse(Object? v) {
    for (final k in values) {
      if (k.name == v) return k;
    }
    return other;
  }
}

/// The ⋯ menu's report target (features/cases/report_sheet.dart types).
class ReportTarget {
  const ReportTarget(this.type, this.id);
  final String type, id;
}

/// One tile / card / row of a shelf. Texts are already in the student's
/// language. Nothing made up: what the server or the phone does not know
/// stays null and is not drawn.
class ShelfItem {
  const ShelfItem({
    required this.id,
    required this.title,
    this.subtitle = '',
    this.subject,
    this.chapterId,
    this.route,
    this.kind = ItemKind.other,
    this.minutes,
    this.progress,
    this.unread,
    this.at,
    this.report,
    this.icon,
  });

  /// Stable id, also the key of "not now" / saved / recent opens.
  final String id;
  final String title, subtitle;
  final FSubject? subject;

  /// Art manifest key (`<module>-<chapter>`, ART_MANIFEST.md).
  final String? chapterId;

  /// The app screen it opens ('/daily5', '/reels?module=3002', or an
  /// 'app:' action the Home page handles itself).
  final String? route;
  final ItemKind kind;
  final int? minutes;
  final double? progress;

  /// Channels: real unread posts (null = unknown, nothing drawn).
  final int? unread;

  /// Channels: time of the last post.
  final DateTime? at;
  final ReportTarget? report;

  /// Local tiles: their own icon (quick picks); null = the subject's.
  final IconData? icon;

  /// A question or a game level can be sent to a friend (challenge).
  bool get challengeable => kind == ItemKind.question || kind == ItemKind.level;

  ShelfItem copyWith({int? unread}) => ShelfItem(
    id: id,
    title: title,
    subtitle: subtitle,
    subject: subject,
    chapterId: chapterId,
    route: route,
    kind: kind,
    minutes: minutes,
    progress: progress,
    unread: unread ?? this.unread,
    at: at,
    report: report,
    icon: icon,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    if (subtitle.isNotEmpty) 'subtitle': subtitle,
    'subject': ?subject?.name,
    'chapter': ?chapterId,
    'route': ?route,
    'kind': kind.name,
    'minutes': ?minutes,
    if (report != null) 'report': {'type': report!.type, 'id': report!.id},
  };

  /// Server item (kl-home v2Item) or a saved one. null = no title (never
  /// an empty tile).
  static ShelfItem? fromJson(Map<String, dynamic> j, String lang) {
    final title = pickText(j['title'], lang).trim();
    final id = '${j['id'] ?? ''}';
    if (title.isEmpty || id.isEmpty) return null;
    final r = asMap(j['report']);
    final m = j['minutes'], p = j['progress'];
    final route = j['route'];
    return ShelfItem(
      id: id,
      title: title,
      subtitle: pickText(j['subtitle'], lang),
      subject: j['subject'] is String ? FSubject.parse(j['subject']) : null,
      chapterId: j['chapter'] is String ? j['chapter'] as String : null,
      route: route is String && isAppRoute(route) ? route : null,
      kind: ItemKind.parse(j['kind']),
      minutes: m is int && m > 0 ? m : null,
      progress: p is num && p >= 0 && p <= 1 ? p.toDouble() : null,
      at: parseTime(j['at']),
      report: r['type'] is String && r['id'] != null
          ? ReportTarget(r['type'] as String, '${r['id']}')
          : null,
    );
  }
}

/// Only the app's own screens (same rule as kl-home appRoute); 'app:' =
/// an action the Home page runs itself.
bool isAppRoute(String r) =>
    r.length <= 200 &&
    (r.startsWith('app:') ||
        (r.startsWith('/') &&
            !r.startsWith('//') &&
            RegExp(r'^/[A-Za-z0-9/_\-?=&,.%:]*$').hasMatch(r)));

/// The server's wish for a shelf's place. [position] = slot from the top
/// (0 = first, after the fixed chips); [weight] -1..1 nudges it.
class RankHint {
  const RankHint({this.position, this.weight});
  final int? position;
  final double? weight;

  static RankHint? fromJson(Object? v) {
    final m = asMap(v);
    final p = m['position'], w = m['weight'];
    final pos = p is int && p >= 0 && p <= 30 ? p : null;
    final wt = w is num && w >= -1 && w <= 1 ? w.toDouble() : null;
    return pos == null && wt == null ? null : RankHint(position: pos, weight: wt);
  }
}

enum ShelfSource { local, server }

/// One shelf of the new Home.
class HomeShelfV2 {
  const HomeShelfV2({
    required this.id,
    required this.kind,
    this.title = '',
    this.kicker = '',
    this.items = const [],
    this.seeAll,
    this.hint,
    this.subject,
    this.embed,
    this.data = const {},
    this.source = ShelfSource.local,
    this.legacy,
  });

  final String id;
  final ShelfKind kind;

  /// Empty = the shelf's default title (HomeStrings).
  final String title, kicker;
  final List<ShelfItem> items;

  /// The list page behind the shelf; null = no "See all".
  final String? seeAll;
  final RankHint? hint;

  /// The shelf's own subject (subject chips keep it; hero tint).
  final FSubject? subject;

  /// A widget the page provides ('nb' = tonight's Night Battle card,
  /// 'league' = the division card, 'spotlight', 'daily5' ...).
  final String? embed;
  final Map<String, dynamic> data;
  final ShelfSource source;

  /// The old shelf JSON (kind == legacy).
  final Map<String, dynamic>? legacy;

  HomeShelfV2 copyWith({
    List<ShelfItem>? items,
    RankHint? hint,
    String? title,
    String? kicker,
    FSubject? subject,
    Map<String, dynamic>? data,
  }) => HomeShelfV2(
    id: id,
    kind: kind,
    title: title ?? this.title,
    kicker: kicker ?? this.kicker,
    items: items ?? this.items,
    seeAll: seeAll,
    hint: hint ?? this.hint,
    subject: subject ?? this.subject,
    embed: embed,
    data: data ?? this.data,
    source: source,
    legacy: legacy,
  );

  /// Shelves drawn by the page (embed / hero / progress) may have no items;
  /// all others need real items.
  bool get hasContent => switch (kind) {
    ShelfKind.hero => data.isNotEmpty || items.isNotEmpty,
    ShelfKind.legacy => legacy != null,
    _ => embed != null || items.isNotEmpty,
  };

  /// A v2 shelf from home.json; null = unknown type or nothing to draw.
  static HomeShelfV2? fromJson(Map<String, dynamic> j, String lang) {
    final kind = ShelfKind.parse(j['type']);
    if (kind == null) return null;
    final items = [
      for (final it in asMaps(j['items'])) ?ShelfItem.fromJson(it, lang),
    ];
    final see = j['see_all'];
    return HomeShelfV2(
      id: '${j['id'] ?? j['type']}',
      kind: kind,
      title: pickText(j['title'], lang),
      kicker: pickText(j['kicker'], lang),
      items: items,
      seeAll: see is String && isAppRoute(see) ? see : null,
      hint: RankHint.fromJson(j['rank']),
      subject: j['subject'] is String ? FSubject.parse(j['subject']) : null,
      data: asMap(j['data']),
      source: ShelfSource.server,
    );
  }
}

/// The chips under the top bar: For you · 5 min · each subject of the
/// stream. A chip filters the whole Home.
class HomeChip {
  const HomeChip._(this.id, this.subject);

  static const forYou = HomeChip._('for_you', null);
  static const fiveMin = HomeChip._('five_min', null);
  factory HomeChip.subject(FSubject s) => HomeChip._('subject:${s.name}', s);

  final String id;
  final FSubject? subject;

  @override
  bool operator ==(Object other) => other is HomeChip && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
