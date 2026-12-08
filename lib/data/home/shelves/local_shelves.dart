import 'package:flutter/material.dart' show Icons;

import '../../../ui/fhemt/home_strings.dart';
import '../../../ui/fhemt/tokens.dart' show FSubject, subjectForModule;
import 'channel_unread.dart';
import 'shelf_model.dart';

/// A subject of the student's stream (Study modules).
class HomeSubject {
  const HomeSubject({required this.moduleId, required this.name, this.subjectOverride});
  final int moduleId;
  final String name;
  final FSubject? subjectOverride;
  FSubject get subject => subjectOverride ?? subjectForModule(moduleId);
}

/// Something to pick up again (resume bar item or the last level played).
class HomeResume {
  const HomeResume({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.route,
    required this.kind,
    this.subject,
    this.chapterId,
  });
  final String id, title, subtitle, route;
  final ItemKind kind;
  final FSubject? subject;
  final String? chapterId;
}

class HomeChannel {
  const HomeChannel({required this.id, required this.name, required this.subject});
  final String id, name;
  final FSubject subject;
}

class HomeReadiness {
  const HomeReadiness({required this.key, required this.name, required this.subject, required this.value});
  final String key, name;
  final FSubject subject;
  final double value;
}

/// Everything the phone knows for the Home, read by the page from its
/// providers. Plain data: [buildLocalShelves] is a pure function (tested).
class LocalHomeInputs {
  const LocalHomeInputs({
    this.bac = false,
    this.daily5Answered = 0,
    this.daily5Done = false,
    this.planSubject,
    this.planChapter,
    this.subjects = const [],
    this.resume = const [],
    this.lastLevel,
    this.botLevel,
    this.worldMap = false,
    this.challenge = false,
    this.nbTonight = false,
    this.nbSubject,
    this.nbTime,
    this.channels = const [],
    this.unread = const {},
    this.readiness = const [],
    this.league = false,
    this.spotlight = false,
    this.saved = const [],
  });

  final bool bac;
  final int daily5Answered;
  final bool daily5Done;
  final FSubject? planSubject;
  final String? planChapter;
  final List<HomeSubject> subjects;
  final List<HomeResume> resume;

  /// The last level played (quick picks tile "Level N").
  final HomeResume? lastLevel;
  final int? botLevel;
  final bool worldMap, challenge, nbTonight;
  final FSubject? nbSubject;
  final String? nbTime;
  final List<HomeChannel> channels;
  final Map<String, ChannelUnread> unread;
  final List<HomeReadiness> readiness;
  final bool league, spotlight;
  final List<ShelfItem> saved;
}

/// The Home built on the phone (brief B order is the ranker's job). Only
/// real things: a shelf with nothing real is not made at all.
List<HomeShelfV2> buildLocalShelves(LocalHomeInputs i, HomeStrings s) {
  final out = <HomeShelfV2>[];

  // Hero: today's plan = «تحدي اليوم» (Daily 5) for bac students
  if (i.bac) {
    out.add(
      HomeShelfV2(
        id: 'hero',
        kind: ShelfKind.hero,
        subject: i.planSubject,
        data: {
          'title': s.heroDaily5,
          'minutes': 5,
          'steps_done': i.daily5Done ? 5 : i.daily5Answered.clamp(0, 5),
          'steps_total': 5,
          'done': i.daily5Done,
          'route': '/daily5',
          'chapter': ?i.planChapter,
          if (i.nbTonight && i.nbTime != null) 'nb_time': i.nbTime,
        },
      ),
    );
  }

  // Tonight's Night Battle: the existing card (subject, countdown, Remind me)
  if (i.nbTonight) {
    out.add(
      HomeShelfV2(
        id: 'nb_tonight',
        kind: ShelfKind.event,
        embed: 'nb',
        subject: i.nbSubject,
      ),
    );
  }

  if (i.spotlight) {
    out.add(const HomeShelfV2(id: 'spotlight', kind: ShelfKind.spotlight, embed: 'spotlight'));
  }

  // Quick picks: 3 columns, 6-9 tiles; fewer than 3 real ones = no shelf
  final picks = <ShelfItem>[];
  final last = i.lastLevel;
  if (last != null) {
    picks.add(
      ShelfItem(
        id: 'qp:${last.id}',
        title: last.title,
        subtitle: last.subtitle,
        subject: last.subject,
        chapterId: last.chapterId,
        route: last.route,
        kind: ItemKind.level,
      ),
    );
  }
  if (i.bac && i.worldMap && i.subjects.isNotEmpty) {
    final subj = last?.subject ?? i.subjects.first.subject;
    picks.add(
      ShelfItem(
        id: 'qp:bot',
        title: s.botMatch,
        subtitle: i.botLevel == null ? '' : s.level(i.botLevel!),
        subject: subj,
        route: 'app:bot',
        kind: ItemKind.bot,
        icon: Icons.smart_toy_outlined,
      ),
    );
  }
  if (i.bac && i.subjects.isNotEmpty) {
    picks.add(
      ShelfItem(
        id: 'qp:cards',
        title: s.todaysCards,
        subtitle: s.min(2),
        route: '/reels',
        kind: ItemKind.cards,
        minutes: 2,
        icon: Icons.style_rounded,
      ),
    );
    picks.add(
      ShelfItem(
        id: 'qp:review',
        title: s.reviewSet,
        subtitle: s.min(10),
        route: '/review',
        kind: ItemKind.review,
        minutes: 10,
        icon: Icons.replay_rounded,
      ),
    );
  }
  // (tonight's Night Battle is its own card, never twice on Home)
  if (i.challenge) {
    picks.add(
      ShelfItem(
        id: 'qp:challenge',
        title: s.challengeFriend,
        route: '/challenge/new',
        kind: ItemKind.challenge,
        icon: Icons.sports_kabaddi_rounded,
      ),
    );
  }
  if (i.bac && i.worldMap) {
    for (final subj in i.subjects) {
      if (picks.length >= 9) break;
      picks.add(
        ShelfItem(
          id: 'qp:map:${subj.moduleId}',
          title: subj.name,
          subtitle: s.worlds,
          subject: subj.subject,
          route: 'app:map:${subj.moduleId}',
          kind: ItemKind.level,
        ),
      );
    }
  }
  if (picks.length >= 3) {
    out.add(
      HomeShelfV2(
        id: 'quick_picks',
        kind: ShelfKind.quickPicks,
        items: picks.take(9).toList(),
      ),
    );
  }

  // 2-minute cards: today's cards + one deck per subject; Play all = Reels
  if (i.bac && i.subjects.isNotEmpty) {
    out.add(
      HomeShelfV2(
        id: 'two_min_cards',
        kind: ShelfKind.tallCards,
        data: const {'play_all': '/reels'},
        items: [
          ShelfItem(
            id: 'cards:today',
            title: s.todaysCards,
            subtitle: s.allSubjects,
            route: '/reels',
            kind: ItemKind.cards,
            minutes: 2,
          ),
          for (final subj in i.subjects)
            ShelfItem(
              id: 'cards:${subj.moduleId}',
              title: subj.name,
              subtitle: s.min(2),
              subject: subj.subject,
              route: '/reels?module=${subj.moduleId}',
              kind: ItemKind.cards,
              minutes: 2,
            ),
        ],
      ),
    );
  }

  // Continue: what was left unfinished (one per thing, no duplicates)
  final seen = <String>{};
  final cont = [
    for (final r in i.resume)
      if (seen.add(r.route))
        ShelfItem(
          id: 'continue:${r.id}',
          title: r.title,
          subtitle: r.subtitle,
          subject: r.subject,
          chapterId: r.chapterId,
          route: r.route,
          kind: r.kind,
        ),
  ];
  if (cont.isNotEmpty) {
    out.add(HomeShelfV2(id: 'continue', kind: ShelfKind.continueRow, items: cont));
  }

  // Your channels: joined channels with their real unread state
  if (i.channels.isNotEmpty) {
    out.add(
      HomeShelfV2(
        id: 'your_channels',
        kind: ShelfKind.channels,
        seeAll: '/channels',
        items: [
          for (final c in i.channels)
            ShelfItem(
              id: 'channel:${c.id}',
              title: c.name,
              subtitle: i.unread[c.id]?.lastPreview ?? '',
              subject: c.subject,
              route: '/channels/${c.id}',
              kind: ItemKind.channel,
              unread: i.unread[c.id]?.count,
              at: i.unread[c.id]?.lastAt,
            ),
        ],
      ),
    );
  }

  // Your subjects: real bac readiness from this phone (MOT-2)
  if (i.readiness.isNotEmpty) {
    out.add(
      HomeShelfV2(
        id: 'your_subjects',
        kind: ShelfKind.progress,
        seeAll: '/profile',
        items: [
          for (final r in i.readiness)
            ShelfItem(
              id: 'ready:${r.key}',
              title: r.name,
              subject: r.subject,
              progress: r.value.clamp(0, 1).toDouble(),
            ),
        ],
      ),
    );
  }

  if (i.league) {
    out.add(const HomeShelfV2(id: 'friends_league', kind: ShelfKind.friendsLeague, embed: 'league'));
  }

  if (i.saved.isNotEmpty) {
    out.add(HomeShelfV2(id: 'saved', kind: ShelfKind.saved, items: i.saved));
  }
  return out;
}
