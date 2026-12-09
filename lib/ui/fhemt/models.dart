import 'tokens.dart';

/// Server text: a plain string or {"ar","fr","en"}; falls back to ar, then
/// any language.
String pickText(Object? v, String lang) {
  if (v is String) return v;
  if (v is Map) {
    final t = v[lang] ?? v['ar'] ?? (v.values.isEmpty ? null : v.values.first);
    return t is String ? t : '';
  }
  return '';
}

/// A count is drawn only when the server sent a real number (DESIGN_SPEC
/// 6.1). null = do not draw.
int? realCount(Object? v) => v is int && v >= 0 ? v : null;

DateTime? parseTime(Object? v) =>
    v is String ? DateTime.tryParse(v)?.toLocal() : null;

Map<String, dynamic> asMap(Object? v) =>
    v is Map ? v.cast<String, dynamic>() : const {};

List<Map<String, dynamic>> asMaps(Object? v) => v is List
    ? [
        for (final e in v)
          if (e is Map) e.cast<String, dynamic>(),
      ]
    : const [];

// ---------------------------------------------------------------- Home

/// Shelf types the app can draw. Anything else in home.json is skipped.
const knownShelfTypes = {
  'banner',
  'mine',
  'live',
  'schedule',
  'groups',
  'challenges',
  'open_quiz',
  'dream',
  'mocks',
  'question',
  'channels',
};

class HomeShelf {
  const HomeShelf({required this.id, required this.type, required this.raw});

  final String id, type;
  final Map<String, dynamic> raw;

  List<Map<String, dynamic>> get items => asMaps(raw['items']);
  Map<String, dynamic> get data => asMap(raw['data']);
}

class HomeFeed {
  const HomeFeed({
    required this.version,
    required this.shelves,
    this.generatedAt,
    this.theme = 'default',
    this.spotlight = const [],
    this.newStudent = false,
    this.rawShelves = const [],
  });

  /// Every shelf of home.json as sent (Home v2 reads its own types from
  /// here; [shelves] keeps the old known types only).
  final List<Map<String, dynamic>> rawShelves;

  /// The Worker says this student has done nothing yet (spotlight = first
  /// match only).
  final bool newStudent;

  final int version;
  final List<HomeShelf> shelves;

  /// Raw "spotlight" slides (parsed by SpotSlide.fromJson).
  final List<Map<String, dynamic>> spotlight;
  final DateTime? generatedAt;
  final String theme;

  /// Tolerant parser: bad shelves and unknown types are dropped, never a
  /// crash (old apps must survive new shelves).
  factory HomeFeed.fromJson(Map<String, dynamic> j) => HomeFeed(
    version: j['v'] is int ? j['v'] as int : 1,
    generatedAt: parseTime(j['generated_at']),
    theme: j['theme'] is String ? j['theme'] as String : 'default',
    spotlight: asMaps(j['spotlight']),
    newStudent: j['new_student'] == true,
    rawShelves: asMaps(j['shelves']),
    shelves: [
      for (final s in asMaps(j['shelves']))
        if (s['type'] is String && knownShelfTypes.contains(s['type']))
          HomeShelf(
            id: '${s['id'] ?? s['type']}',
            type: s['type'] as String,
            raw: s,
          ),
    ],
  );
}

// ---------------------------------------------------------------- Channels

class FhemtChannel {
  const FhemtChannel({
    required this.id,
    required this.name,
    required this.subject,
    this.joined = false,
    this.unread,
    this.liveNow = false,
    this.latest = '',
    this.latestAt,
    this.posts = '',
    this.push = false,
  });

  final String id;
  final String name;
  final FSubject subject;
  final bool joined;

  /// The channel's pushes (a second switch: joining never turns them on).
  final bool push;

  /// Real unread count (null = unknown, nothing drawn).
  final int? unread;
  final bool liveNow;
  final String latest;
  final DateTime? latestAt;

  /// What it posts ("a question a day...").
  final String posts;

  FhemtChannel copyWith({bool? joined, bool? push}) => FhemtChannel(
    id: id,
    name: name,
    subject: subject,
    joined: joined ?? this.joined,
    push: push ?? this.push,
    unread: unread,
    liveNow: liveNow,
    latest: latest,
    latestAt: latestAt,
    posts: posts,
  );

  factory FhemtChannel.fromJson(Map<String, dynamic> j, String lang) =>
      FhemtChannel(
        id: '${j['id']}',
        name: pickText(j['name'], lang),
        subject: FSubject.parse(j['subject']),
        joined: j['joined'] == true,
        unread: realCount(j['unread']),
        liveNow: j['live_now'] == true,
        latest: pickText(j['latest'], lang),
        latestAt: parseTime(j['latest_at']),
        posts: pickText(j['posts'], lang),
        push: j['push'] == true,
      );
}

/// note = a plain message from the Fhemt team (official / countdown
/// channels): title + text, no study buttons.
enum PostType { lesson, poll, mistake, session, reveal, simple, note }

PostType? parsePostType(Object? v) => switch (v) {
  'lesson' => PostType.lesson,
  'poll' => PostType.poll,
  'mistake' => PostType.mistake,
  'session' => PostType.session,
  'reveal' => PostType.reveal,
  'simple' => PostType.simple,
  'note' => PostType.note,
  _ => null,
};

/// The 5 fixed reactions.
const reactionEmojis = ['👍', '🔥', '💡', '🤯', '😮'];

class ChannelPost {
  const ChannelPost({
    required this.id,
    required this.type,
    required this.at,
    required this.raw,
    this.reactions = const {},
    this.myReaction,
    this.replies = const {},
    this.hidden = false,
  });

  final String id;
  final PostType type;
  final DateTime at;
  final Map<String, dynamic> raw;

  /// emoji -> real count (missing = not drawn).
  final Map<String, int> reactions;
  final String? myReaction;

  /// preset key -> real count.
  final Map<String, int> replies;

  /// Hidden by "this is wrong" until checked.
  final bool hidden;

  static ChannelPost? fromJson(Map<String, dynamic> j) {
    final type = parsePostType(j['type']);
    final at = parseTime(j['at']);
    if (type == null || at == null) return null;
    Map<String, int> counts(Object? v) => {
      for (final e in asMap(v).entries)
        if (realCount(e.value) != null) e.key: e.value as int,
    };
    return ChannelPost(
      id: '${j['id']}',
      type: type,
      at: at,
      raw: j,
      reactions: counts(j['reactions']),
      myReaction: j['my_reaction'] is String
          ? j['my_reaction'] as String
          : null,
      replies: counts(j['replies']),
      hidden: j['hidden'] == true,
    );
  }
}

/// Poll results shown only after answering, and only from 5 answers.
class PollResult {
  const PollResult({required this.counts});

  final List<int> counts;

  int get total => counts.fold(0, (a, b) => a + b);
  bool get enough => total >= 5;

  /// Whole percents that add up to 100 (largest remainder).
  List<int> get percents {
    final t = total;
    if (t == 0) return List.filled(counts.length, 0);
    final raw = [for (final c in counts) c * 100 / t];
    final floors = [for (final r in raw) r.floor()];
    var left = 100 - floors.fold(0, (a, b) => a + b);
    final order = List.generate(counts.length, (i) => i)
      ..sort((a, b) => (raw[b] - floors[b]).compareTo(raw[a] - floors[a]));
    for (final i in order) {
      if (left <= 0) break;
      floors[i]++;
      left--;
    }
    return floors;
  }
}
