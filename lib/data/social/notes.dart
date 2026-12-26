import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_controller.dart' show authControllerProvider, isGuestProvider;
import '../../core/config/phase2_flags.dart';
import '../../ui/fhemt/tokens.dart' show FSubject, subjectForModule;
import '../challenge/challenge_repository.dart' show ChallengeChapter, challengeRepositoryProvider;
import '../profile/study_level.dart' show visibleModuleIdsProvider;
import '../learning/learning_providers.dart' show serverStatsProvider;
import 'media_client.dart';
import 'post_rules.dart' show noteTerms;
import 'social_api.dart';

/// Study Notes (SQL 204): photos of handwritten notes, 1 to 10 pages, public
/// or private. The server decides who sees what; the phone never gets the id
/// of a student, only nicknames.

final notesOnProvider = Provider<bool>(
  (ref) =>
      ref.watch(phase2FlagsProvider.select((f) => f.socialNotes)) &&
      ref.watch(authControllerProvider.select((a) => a.userId)) != null,
);

/// May notes be public? Off = «Ma bibliothèque» only (the server refuses too).
final notesPublicProvider = Provider<bool>(
  (ref) => ref.watch(notesOnProvider) && ref.watch(phase2FlagsProvider.select((f) => f.socialNotesPublic)),
);

/// Following needs a real account (no guest).
final followOnProvider = Provider<bool>(
  (ref) =>
      ref.watch(notesOnProvider) &&
      ref.watch(phase2FlagsProvider.select((f) => f.socialFollow)) &&
      !ref.watch(isGuestProvider),
);

enum Reaction { heart, fire, courage }

int _int(Object? v) => v is num ? v.toInt() : 0;

@immutable
class Note {
  const Note({
    required this.id,
    required this.nickname,
    required this.subject,
    required this.pages,
    this.stream,
    this.chapter,
    this.chapterNo,
    this.at,
    this.public = true,
    this.hidden = false,
    this.check = 'none',
    this.badPage,
    this.mine = false,
    this.following = false,
    this.counts = const {},
    this.my,
    this.sizes = const [],
  });

  factory Note.fromJson(Map<String, dynamic> j) => Note(
    id: '${j['id']}',
    nickname: '${j['u'] ?? ''}',
    stream: j['stream'] as String?,
    subject: FSubject.parse(j['subject']),
    chapter: j['chapter'] as String?,
    chapterNo: (j['chapter_no'] as num?)?.toInt(),
    pages: _int(j['pages']),
    at: DateTime.tryParse('${j['at']}'),
    public: j['public'] == true,
    hidden: j['state'] == 'hidden',
    check: '${j['check'] ?? 'none'}',
    badPage: (j['bad_page'] as num?)?.toInt(),
    mine: j['mine'] == true,
    following: j['following'] == true,
    counts: {for (final r in Reaction.values) r: _int(j[r.name])},
    my: Reaction.values.where((r) => r.name == j['my']).firstOrNull,
    sizes: [
      for (final s in (j['sizes'] as List? ?? const []))
        if (s is List && s.length == 2) (_int(s[0]), _int(s[1])),
    ],
  );

  final String id, nickname;
  final String? stream, chapter;
  final int? chapterNo;
  final FSubject subject;
  final int pages;
  final DateTime? at;
  final bool public, hidden, mine, following;

  /// Mine only: none | pending («en vérification») | clean | blocked (it can
  /// only be private, [badPage] = why).
  final String check;
  final int? badPage;
  bool get checking => mine && check == 'pending';
  bool get blocked => mine && check == 'blocked';
  final Map<Reaction, int> counts;
  final Reaction? my;
  final List<(int, int)> sizes;

  int get reactions => counts.values.fold(0, (a, b) => a + b);

  PhotoRef page(int p, {bool thumb = false}) => PhotoRef(id, p, thumb: thumb);

  /// My tap, shown at once: one reaction per student.
  Note reacted(Reaction? r) => _copy(
    my: () => r,
    counts: {
      for (final e in counts.entries)
        e.key: e.value + (e.key == r ? 1 : 0) - (e.key == my ? 1 : 0),
    },
  );
  Note followed(bool on) => _copy(following: on);
  Note withPublic(bool on) => _copy(public: on);

  Note _copy({Reaction? Function()? my, Map<Reaction, int>? counts, bool? following, bool? public}) => Note(
    id: id,
    nickname: nickname,
    stream: stream,
    subject: subject,
    chapter: chapter,
    chapterNo: chapterNo,
    pages: pages,
    at: at,
    public: public ?? this.public,
    hidden: hidden,
    check: check,
    badPage: badPage,
    mine: mine,
    following: following ?? this.following,
    counts: counts ?? this.counts,
    my: my == null ? this.my : my(),
    sizes: sizes,
  );
}

List<Note> notesOf(Object? list) => [
  for (final n in (list as List? ?? const []))
    if (n is Map && _int(n['pages']) > 0) Note.fromJson(Map<String, dynamic>.from(n)),
];

/// One yellow folder: a subject and how many notes.
@immutable
class NoteFolder {
  const NoteFolder(this.subject, this.count, {this.private = 0});
  factory NoteFolder.fromJson(Map<String, dynamic> j) =>
      NoteFolder(FSubject.parse(j['subject']), _int(j['n']), private: _int(j['private']));
  final FSubject subject;
  final int count, private;
}

List<NoteFolder> foldersOf(Object? list) => [
  for (final f in (list as List? ?? const []))
    if (f is Map) NoteFolder.fromJson(Map<String, dynamic>.from(f)),
];

// ------------------------------------------------------------------ feed

@immutable
class FeedFilter {
  const FeedFilter({this.who = 'all', this.subject});

  /// all | following | stream
  final String who;
  final FSubject? subject;

  @override
  bool operator ==(Object other) => other is FeedFilter && other.who == who && other.subject == subject;
  @override
  int get hashCode => Object.hash(who, subject);
}

@immutable
class NotesFeed {
  const NotesFeed({this.notes = const [], this.next, this.loading = false, this.error});
  final List<Note> notes;
  final Map<String, dynamic>? next;
  final bool loading;
  final String? error;
  bool get done => next == null && !loading && error == null;
}

class NotesFeedController extends Notifier<NotesFeed> {
  FeedFilter filter = const FeedFilter();
  int _turn = 0;

  @override
  NotesFeed build() {
    ref.watch(authControllerProvider.select((a) => a.userId));
    filter = const FeedFilter();
    _turn++;
    return const NotesFeed();
  }

  void setFilter(FeedFilter f) {
    if (f == filter && state.notes.isNotEmpty) return;
    filter = f;
    unawaited(refresh());
  }

  Future<void> refresh() async {
    _turn++;
    state = const NotesFeed();
    await more();
  }

  /// The next 10 notes; their 10 thumbnails come in ONE request.
  Future<void> more() async {
    if (state.loading || state.done && state.notes.isNotEmpty) return;
    final turn = ++_turn;
    final before = state;
    state = NotesFeed(notes: before.notes, next: before.next, loading: true);
    final a = await socialCall(ref.read(socialRpcProvider), 'feed_notes', {
      'p_filter': filter.who,
      'p_subject': filter.subject?.name,
      'p_cursor': before.next,
    });
    if (!ref.mounted || turn != _turn) return;
    if (!a.ok) {
      state = NotesFeed(notes: before.notes, next: before.next, error: a.error);
      return;
    }
    final seen = {for (final n in before.notes) n.id};
    final fresh = [for (final n in notesOf(a.data['notes'])) if (seen.add(n.id)) n];
    unawaited(ref.read(mediaClientProvider).loadMany([for (final n in fresh) n.page(1, thumb: true)]));
    final next = a.data['next'];
    state = NotesFeed(
      notes: [...before.notes, ...fresh],
      next: next is Map ? Map<String, dynamic>.from(next) : null,
    );
  }

  void change(String id, Note Function(Note) f) => state = NotesFeed(
    notes: [for (final n in state.notes) n.id == id ? f(n) : n],
    next: state.next,
    loading: state.loading,
    error: state.error,
  );

  /// Blocked: everything of this student leaves the feed. Reported: this note.
  void drop({String? id, String? nickname}) => state = NotesFeed(
    notes: [for (final n in state.notes) if (n.id != id && n.nickname != nickname) n],
    next: state.next,
    loading: state.loading,
    error: state.error,
  );

  void follow(String nickname, bool on) => state = NotesFeed(
    notes: [for (final n in state.notes) n.nickname == nickname ? n.followed(on) : n],
    next: state.next,
    loading: state.loading,
    error: state.error,
  );
}

final notesFeedProvider = NotifierProvider<NotesFeedController, NotesFeed>(NotesFeedController.new);

// ------------------------------------------------------------------ folders

/// Counts up after I add, change or delete a note: my folders ask again.
class _Bump extends Notifier<int> {
  @override
  int build() => 0;
  void now() => state++;
}

final myNotesVersionProvider = NotifierProvider<_Bump, int>(_Bump.new);

/// The Home shelf: 3 subjects of my stream. Asked once per app start (and on
/// pull to refresh): Home stays light.
final notesHomeProvider = FutureProvider<List<NoteFolder>>((ref) async {
  if (!ref.watch(notesPublicProvider)) return const [];
  final a = await socialCall(ref.read(socialRpcProvider), 'notes_home');
  return foldersOf(a.data['folders']);
});

typedef MyFolders = ({int total, List<NoteFolder> folders});

final myFoldersProvider = FutureProvider.autoDispose.family<MyFolders, String>((ref, filter) async {
  ref.watch(myNotesVersionProvider);
  if (!ref.watch(notesOnProvider)) return (total: 0, folders: const <NoteFolder>[]);
  final a = await socialCall(ref.read(socialRpcProvider), 'notes_folders', {'p_filter': filter});
  if (!a.ok) throw SocialError(a.error!);
  return (total: _int(a.data['total']), folders: foldersOf(a.data['folders']));
});

class SocialError implements Exception {
  const SocialError(this.code);
  final String code;
}

/// One open folder. user null = mine.
typedef FolderKey = ({String? user, FSubject subject, String filter});

final folderNotesProvider = FutureProvider.autoDispose.family<List<Note>, FolderKey>((ref, k) async {
  if (k.user == null) ref.watch(myNotesVersionProvider);
  final a = await socialCall(ref.read(socialRpcProvider), 'notes_folder', {
    'p_subject': k.subject.name,
    'p_user': k.user,
    'p_filter': k.filter,
  });
  if (!a.ok) throw SocialError(a.error!);
  final list = notesOf(a.data['notes']);
  final media = ref.read(mediaClientProvider);
  for (var i = 0; i < list.length && i < 30; i += 10) {
    unawaited(media.loadMany([for (final n in list.skip(i).take(10)) n.page(1, thumb: true)]));
  }
  return list;
});

@immutable
class StudentPage {
  const StudentPage({
    required this.nickname,
    this.stream,
    this.streak = 0,
    this.lessons = 0,
    this.notes = 0,
    this.followers,
    this.following = false,
    this.canFollow = false,
    this.mine = false,
    this.folders = const [],
  });
  factory StudentPage.fromJson(Map<String, dynamic> j) => StudentPage(
    nickname: '${j['u'] ?? ''}',
    stream: j['stream'] as String?,
    streak: _int(j['streak']),
    lessons: _int(j['lessons']),
    notes: _int(j['notes']),
    followers: j['followers'] == null ? null : _int(j['followers']),
    following: j['following'] == true,
    canFollow: j['can_follow'] == true,
    mine: j['mine'] == true,
    folders: foldersOf(j['folders']),
  );
  final String nickname;
  final String? stream;
  final int streak, lessons, notes;

  /// Only when the server switch show_follower_count is on.
  final int? followers;
  final bool following, canFollow, mine;
  final List<NoteFolder> folders;
}

final studentPageProvider = FutureProvider.autoDispose.family<StudentPage, String>((ref, name) async {
  final a = await socialCall(ref.read(socialRpcProvider), 'profile_public', {'p_user': name});
  if (!a.ok) throw SocialError(a.error!);
  return StudentPage.fromJson(a.data);
});

final openNoteProvider = FutureProvider.autoDispose.family<Note, String>((ref, id) async {
  final a = await socialCall(ref.read(socialRpcProvider), 'note_open', {'p_note': id});
  if (!a.ok) throw SocialError(a.error!);
  return Note.fromJson(Map<String, dynamic>.from(a.data['note'] as Map));
});

// ------------------------------------------------------------------ actions

/// Small actions on a note or a student; each one also corrects the feed.
class NoteActions {
  NoteActions(this.ref);
  final Ref ref;

  /// The student blocked last (the desk viewer needs to know which of the two
  /// was chosen in the shared sheet).
  String? lastBlocked;

  Future<SocialAnswer> _call(String name, Map<String, dynamic> p) =>
      socialCall(ref.read(socialRpcProvider), name, p);

  Future<SocialAnswer> react(Note n, Reaction? r) async {
    final feed = ref.read(notesFeedProvider.notifier);
    feed.change(n.id, (x) => x.reacted(r));
    final a = await _call('react_item', {'p_kind': 'note', 'p_item': n.id, 'p_reaction': r?.name});
    if (!a.ok) feed.change(n.id, (x) => x.reacted(n.my));
    return a;
  }

  Future<SocialAnswer> follow(String nickname, bool on) async {
    final feed = ref.read(notesFeedProvider.notifier)..follow(nickname, on);
    final a = await _call('follow_user', {'p_user': nickname, 'p_on': on});
    if (!a.ok) feed.follow(nickname, !on);
    ref.invalidate(studentPageProvider(nickname));
    return a;
  }

  Future<SocialAnswer> report(String kind, String id, String reason) async {
    final a = await _call('report_item', {'p_kind': kind, 'p_item': id, 'p_reason': reason});
    if (a.ok) ref.read(notesFeedProvider.notifier).drop(id: id);
    return a;
  }

  /// The student, not one photo (SQL 208).
  Future<SocialAnswer> reportStudent(String nickname, String reason) => _call('report_user', {'p_user': nickname, 'p_reason': reason});

  Future<SocialAnswer> block(String nickname) async {
    final a = await _call('block_user', {'p_user': nickname});
    if (a.ok) {
      lastBlocked = nickname;
      ref.read(notesFeedProvider.notifier).drop(nickname: nickname);
    }
    return a;
  }

  Future<SocialAnswer> setPublic(Note n, bool on) async {
    var a = await _call('note_set_public', {'p_note': n.id, 'p_public': on});
    if (on) a = await checkedNow(ref, n.id, a, 'note_publish', {'p_note': n.id});
    if (a.ok || a.error == 'blocked') ref.read(myNotesVersionProvider.notifier).now();
    return noteTerms(ref, a);
  }

  Future<SocialAnswer> delete(Note n) async {
    final a = await _call('note_delete', {'p_note': n.id});
    if (a.ok) {
      ref.read(myNotesVersionProvider.notifier).now();
      unawaited(ref.read(mediaClientProvider).forget(n.id));
    }
    return a;
  }
}

final noteActionsProvider = Provider<NoteActions>(NoteActions.new);

/// My nickname, as the others see it ('' = not known yet).
final myNicknameProvider = Provider<String>((ref) => '${ref.watch(serverStatsProvider).value?['username'] ?? ''}');

// ------------------------------------------------------------------ choices

/// My subjects (the modules of my stream), for the camera and the filters.
final noteSubjectsProvider = Provider<List<FSubject>>((ref) {
  final mine = {
    for (final id in ref.watch(visibleModuleIdsProvider)) subjectForModule(id),
  }..remove(FSubject.general);
  return [...mine, FSubject.general];
});

/// The chapters of one subject that are on this phone: a title is picked from
/// this list, never typed.
final noteChaptersProvider = FutureProvider.autoDispose.family<List<ChallengeChapter>, FSubject>((ref, s) async {
  final ids = [for (final id in ref.watch(visibleModuleIdsProvider)) if (subjectForModule(id) == s) id];
  if (ids.isEmpty || s == FSubject.general) return const [];
  return ref.read(challengeRepositoryProvider).chapters(ids);
});
