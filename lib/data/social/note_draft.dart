import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/auth/auth_controller.dart' show authControllerProvider;
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../ui/fhemt/tokens.dart' show FSubject;
import 'media_client.dart';
import 'notes.dart';
import 'photo_prep.dart';
import 'post_rules.dart' show noteTerms;
import 'social_api.dart';

/// The note being made (camera -> «Vérifie ta note» -> sent). Lives in memory
/// only: the photos never go to the gallery of the phone.
const maxNotePages = 10;

@immutable
class NoteDraft {
  const NoteDraft({
    this.pages = const [],
    this.subject,
    this.public,
    this.chapter,
    this.chapterNo,
    this.busy = false,
    this.sent = 0,
    this.noteId,
    this.noteFor,
  });

  final List<PreparedPhoto> pages;
  final FSubject? subject;

  /// null = nothing chosen yet (the very first note): the shutter is off.
  final bool? public;
  final String? chapter;
  final int? chapterNo;

  /// A photo is being checked, or the note is on its way.
  final bool busy;
  final int sent;

  /// The id a retry uses again, and for which content it was made.
  final String? noteId;
  final String? noteFor;

  bool get full => pages.length >= maxNotePages;
  bool get canShoot => public != null && subject != null && !busy && !full;

  /// One page without all checks = this note can only be private.
  bool get checked => pages.isNotEmpty && pages.every((p) => p.checked);

  NoteDraft copy({
    List<PreparedPhoto>? pages,
    FSubject? subject,
    bool? public,
    (String, int?)? chapter,
    bool? busy,
    int? sent,
    (String, String)? note,
  }) => NoteDraft(
    pages: pages ?? this.pages,
    subject: subject ?? this.subject,
    public: public ?? this.public,
    // another subject = its chapters are not these
    chapter: chapter?.$1 ?? (subject == null || subject == this.subject ? this.chapter : null),
    chapterNo: chapter != null ? chapter.$2 : (subject == null || subject == this.subject ? chapterNo : null),
    busy: busy ?? this.busy,
    sent: sent ?? this.sent,
    noteId: note?.$1 ?? noteId,
    noteFor: note?.$2 ?? noteFor,
  );
}

class NoteDraftController extends Notifier<NoteDraft> {
  String get _choiceKey => 'note_public_v1:${ref.read(authControllerProvider).userId ?? ''}';

  @override
  NoteDraft build() {
    ref.watch(authControllerProvider.select((a) => a.userId));
    return _empty();
  }

  /// First note: nothing chosen. Later: the last choice.
  NoteDraft _empty({FSubject? subject}) =>
      NoteDraft(subject: subject, public: ref.read(sharedPrefsProvider).getBool(_choiceKey));

  void clear() => state = _empty(subject: state.subject);
  void setSubject(FSubject s) => state = state.copy(subject: s);
  void setChapter(String? title, int? no) => state = NoteDraft(
    pages: state.pages,
    subject: state.subject,
    public: state.public,
    chapter: title,
    chapterNo: title == null ? null : no,
  );
  void setPublic(bool v) {
    state = state.copy(public: v);
    unawaited(ref.read(sharedPrefsProvider).setBool(_choiceKey, v));
  }

  void removePage(int i) => state = state.copy(pages: [...state.pages]..removeAt(i));
  void movePage(int from, int to) {
    final p = [...state.pages];
    p.insert(to, p.removeAt(from));
    state = state.copy(pages: p);
  }

  /// Checks and adds photos. The reasons of the refused ones come back.
  Future<List<String>> add(List<String> paths) async {
    if (state.busy) return const [];
    state = state.copy(busy: true);
    final prep = ref.read(photoPrepProvider);
    final refused = <String>[];
    for (final path in paths) {
      if (!ref.mounted) return refused;
      if (state.full) {
        refused.add('full');
        break;
      }
      try {
        final p = await prep.prepare(path);
        if (!ref.mounted) return refused;
        state = state.copy(pages: [...state.pages, p]);
      } on PhotoRefused catch (e) {
        refused.add(e.why);
      } catch (_) {
        refused.add('broken');
      } finally {
        await prep.tools.remove(path);
      }
    }
    if (ref.mounted) state = state.copy(busy: false);
    return refused;
  }

  /// Sends the note. A second try goes on where the first one stopped.
  Future<SocialAnswer> send({required bool public}) async {
    final d = state;
    final subject = d.subject;
    if (d.busy || d.pages.isEmpty || subject == null) return const SocialAnswer({}, 'bad_input');
    if (public && !d.checked) return const SocialAnswer({}, 'not_checked');
    // the same content = the same note; anything changed = a new one
    final what = '$public|${subject.name}|${d.chapter}|${d.pages.map(identityHashCode).join(',')}';
    final id = d.noteFor == what ? d.noteId! : const Uuid().v4();
    state = d.copy(busy: true, sent: 0, note: (id, what));
    final rpc = ref.read(socialRpcProvider);
    final a = await _send(rpc, id, d, subject, public);
    if (!ref.mounted) return a;
    if (a.ok) {
      clear();
      ref.read(myNotesVersionProvider.notifier).now();
    } else {
      state = state.copy(busy: false);
    }
    return a;
  }

  Future<SocialAnswer> _send(SocialRpc? rpc, String id, NoteDraft d, FSubject subject, bool public) async {
    // the note may already be complete: only the last answer was lost
    if (d.noteId == id) {
      final again = await socialCall(rpc, 'note_publish', {'p_note': id});
      if (again.ok) return again;
      if (again.error == 'offline') return again;
    }
    final begin = await socialCall(rpc, 'note_begin', {
      'p_note': id,
      'p_subject': subject.name,
      'p_public': public,
      'p_pages': [for (final p in d.pages) [p.width, p.height]],
      'p_chapter': d.chapter,
      'p_chapter_no': d.chapterNo,
      'p_checked': d.checked,
    });
    if (!begin.ok) return noteTerms(ref, begin);
    final media = ref.read(mediaClientProvider);
    final ups = (begin.data['uploads'] as List).cast<Map<Object?, Object?>>();
    for (var i = 0; i < d.pages.length; i++) {
      if (ups[i]['done'] != true) {
        final e = await media.upload('${ups[i]['id']}', d.pages[i]);
        if (e != null) return SocialAnswer(const {}, e);
      }
      if (!ref.mounted) return const SocialAnswer({}, 'offline');
      state = state.copy(sent: i + 1);
    }
    return socialCall(rpc, 'note_publish', {'p_note': id});
  }
}

final noteDraftProvider = NotifierProvider<NoteDraftController, NoteDraft>(NoteDraftController.new);
