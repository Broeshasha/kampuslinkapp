import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/config/phase2_flags.dart';
import '../../core/theme/tokens.dart';
import '../../data/core_loop/daily5_progress.dart' show bacStreamProvider;
import '../../data/games/game_bot.dart';
import '../../data/games/games_providers.dart';
import '../../data/profile/study_level.dart' show visibleModulesProvider;
import '../../data/unlock/unlock_stages.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/empty_state.dart';
import '../../ui/fhemt/games_strings.dart';
import '../../ui/fhemt/home/v2/app_art_scope.dart';
import '../../ui/fhemt/home/v2/chapter_art.dart' show ArtScope;
import '../../ui/fhemt/home/v2/subject_art.dart';
import '../../ui/fhemt/motion.dart';
import '../../ui/fhemt/play_strings.dart';
import '../../ui/fhemt/tokens.dart';
import '../daily5/fhemt_frame.dart';
import '../games/games_pages.dart' show GamesMapPage;
import '../night_battle/nb_home_card.dart';
import '../night_battle/nb_repository.dart' show nbTonightProvider;
import '../profile/profile_button.dart';
import '../profile/profile_page.dart' show DivisionCard;
import 'resume_bar.dart' show resumeLevel;

/// One subject of the stream on the Play tab.
@immutable
class PlaySubject {
  const PlaySubject({required this.moduleId, required this.name});
  final int moduleId;
  final String name;
}

/// The quick match against the (labelled) bot.
@immutable
class QuickMatch {
  const QuickMatch({
    required this.botLevel,
    required this.moduleId,
    required this.subjectName,
    required this.onPlay,
  });

  /// The bot level suggested from the student's own accuracy (GameBot).
  final int botLevel;
  final int moduleId;
  final String subjectName;
  final VoidCallback onPlay;
}

/// The Play tab (Home v2 brief A): an entry hub to the games that exist,
/// never new games. Each part only when its switch is on and its data is
/// real: tonight's Night Battle, a quick match against the Fhemt bot
/// (always labelled as a program), the worlds of each subject, challenge a
/// friend, the league division. No counts at all.
class PlayPage extends ConsumerWidget {
  const PlayPage({super.key});

  Future<void> _openMap(BuildContext context, int moduleId, String name) =>
      Navigator.of(context, rootNavigator: true).push(
        // the map grows out of the tapped tile (premium feel)
        FhemtExpandRoute<void>(
          origin: PressOrigin.take(),
          builder: (_) => GamesMapPage(moduleId: moduleId, title: name),
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flags = ref.watch(phase2FlagsProvider);
    final bac = ref.watch(bacStreamProvider) != null;
    final modules = ref.watch(visibleModulesProvider).value ?? const [];
    final subjects = [
      for (final m in modules) PlaySubject(moduleId: m.id, name: m.name),
    ];
    final names = {for (final s in subjects) s.moduleId: s.name};

    // Night Battle: tonight's card (lobby, countdown, Remind me) when the
    // day file has a game or a replay; else one plain entry to the lobby
    Widget? nightBattle;
    if (flags.nightBattle && bac) {
      final t = ref.watch(nbTonightProvider).value;
      nightBattle = t?.game != null || t?.replay != null
          ? const NbHomeCard()
          : PlayEntryTile(
              key: const ValueKey('play-nb-entry'),
              icon: Icons.nightlight_round,
              color: context.fc.night,
              title: FhemtStrings.of(context).nightBattle,
              onTap: () => context.push('/nb'),
            );
    }

    QuickMatch? quick;
    final worlds = flags.worldMap && bac && subjects.isNotEmpty;
    if (worlds) {
      final last = ref.watch(lastPlayedProvider);
      ref.watch(gameProgressTickProvider);
      final progress = ref.watch(gameProgressProvider);
      final level = GameBot.suggest(
        studentAccuracy: progress.accuracy,
        recentWins: progress.recentWins,
      );
      final moduleId = last != null && names.containsKey(last.moduleId)
          ? last.moduleId
          : subjects.first.moduleId;
      quick = QuickMatch(
        botLevel: level,
        moduleId: moduleId,
        subjectName: names[moduleId] ?? '',
        onPlay: () {
          Analytics.log('play_quick_match', {'module': moduleId});
          if (last != null && last.moduleId == moduleId) {
            // the level the student is on: its start sheet (bot level there)
            unawaited(
              resumeLevel(
                context,
                ref,
                moduleId: moduleId,
                chapterRef: last.chapterRef,
                level: last.level,
              ),
            );
          } else {
            unawaited(_openMap(context, moduleId, names[moduleId] ?? ''));
          }
        },
      );
    }

    final challenge = flags.challenge && ref.watch(unlockProvider).has(3);
    return FhemtFrame(
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          // the subjects' chapter pictures on their rows (founder 16 Dec)
          child: AppArtScope(
          child: PlayView(
            nightBattle: nightBattle,
            quickMatch: quick,
            subjects: worlds ? subjects : const [],
            onSubject: (s) => _openMap(context, s.moduleId, s.name),
            onChallenge: challenge
                ? () => context.push('/challenge/new')
                : null,
            league: flags.nightBattle && bac ? const DivisionCard() : null,
            onStudy: () => context.go('/modules'),
            entrance: true,
            // Nav V2: the profile avatar at the top end (no Me tab)
            trailing: const ProfileAvatarButton(),
          ),
          ),
        ),
      ),
    );
  }
}

/// The Play tab drawn from plain data (tests and golden screens use it).
class PlayView extends StatelessWidget {
  const PlayView({
    super.key,
    this.nightBattle,
    this.quickMatch,
    this.subjects = const [],
    this.onSubject,
    this.onChallenge,
    this.league,
    this.onStudy,
    this.entrance = false,
    this.trailing,
  });

  /// At the end of the title row (the real tab: the profile avatar).
  final Widget? trailing;

  final Widget? nightBattle;
  final QuickMatch? quickMatch;
  final List<PlaySubject> subjects;
  final ValueChanged<PlaySubject>? onSubject;
  final VoidCallback? onChallenge;
  final Widget? league;
  final VoidCallback? onStudy;

  /// Rows come in one after the other (the real tab; tests: still).
  final bool entrance;

  bool get isEmpty =>
      nightBattle == null &&
      quickMatch == null &&
      subjects.isEmpty &&
      onChallenge == null &&
      league == null;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final p = PlayStrings.of(context);
    final quick = quickMatch;
    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.only(bottom: KSpace.md),
        child: trailing == null
            ? Text(p.title, style: FType.title.copyWith(color: fc.text))
            : Row(
                children: [
                  Expanded(
                    child: Text(
                      p.title,
                      style: FType.title.copyWith(color: fc.text),
                    ),
                  ),
                  trailing!,
                ],
              ),
      ),
      if (isEmpty) _PlaySoon(onStudy: onStudy),
      if (nightBattle case final nb?) ...[
        _Section(p.tonight),
        nb,
        const SizedBox(height: KSpace.lg),
      ],
      if (quick != null) ...[
        _QuickMatchCard(match: quick),
        const SizedBox(height: KSpace.lg),
      ],
      if (subjects.isNotEmpty) ...[
        _Section(p.worlds),
        for (final s in subjects)
          Padding(
            padding: const EdgeInsets.only(bottom: KSpace.sm),
            child: PlayEntryTile(
              key: ValueKey('play-subject-${s.moduleId}'),
              icon: subjectForModule(s.moduleId).icon,
              color: fc.subject(subjectForModule(s.moduleId)),
              title: s.name,
              moduleId: s.moduleId,
              onTap: onSubject == null ? null : () => onSubject!(s),
            ),
          ),
        const SizedBox(height: KSpace.md),
      ],
      if (onChallenge != null) ...[
        _Section(p.friends),
        PlayEntryTile(
          key: const ValueKey('play-challenge'),
          icon: Icons.sports_kabaddi_rounded,
          color: fc.brand,
          title: FhemtStrings.of(context).challengeFriend,
          onTap: onChallenge,
        ),
        const SizedBox(height: KSpace.lg),
      ],
      if (league case final l?) ...[_Section(p.league), l],
    ];
    return ListView(
      key: const ValueKey('play-list'),
      padding: const EdgeInsets.fromLTRB(
        KSpace.lg,
        KSpace.lg,
        KSpace.lg,
        KSpace.xxl * 3,
      ),
      children: [
        for (final (i, c) in children.indexed)
          StaggeredEntrance(
            index: i,
            play: entrance,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                // full width: titles start at the reading side (RTL / LTR)
                child: SizedBox(width: double.infinity, child: c),
              ),
            ),
          ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: KSpace.sm, top: KSpace.xs),
    child: Text(
      text,
      style: FType.headline.copyWith(color: context.fc.text),
    ),
  );
}

/// One row: coloured icon, title, chevron (48 dp and more).
class PlayEntryTile extends StatelessWidget {
  const PlayEntryTile({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    this.onTap,
    this.moduleId,
  });

  /// A subject's row: its chapter pictures, slowly one after the other
  /// (no picture yet = the round icon, as before).
  final int? moduleId;
  final IconData icon;
  final Color color;
  final String title;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final disc = Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fc.tint(color, 0.18),
      ),
      child: Icon(icon, size: 22, color: fc.readable(color)),
    );
    return Pressable(
      enabled: onTap != null,
      child: Material(
      color: fc.surface,
      borderRadius: BorderRadius.circular(KRadius.card),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: KSpace.lg,
              vertical: KSpace.sm,
            ),
            child: Row(
              children: [
                if (moduleId case final id?
                    when SubjectArt.keysFor(ArtScope.of(context), moduleId: id)
                        .isNotEmpty)
                  SizedBox.square(
                    dimension: 48,
                    child: SubjectArt(
                      key: ValueKey('play-art-$id'),
                      subject: subjectForModule(id),
                      moduleId: id,
                      radius: KRadius.chip,
                      small: true,
                      fallback: Center(child: disc),
                    ),
                  )
                else
                  disc,
                const SizedBox(width: KSpace.md),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: FType.bodyStrong.copyWith(color: fc.text),
                  ),
                ),
                // mirrors itself in RTL (points to the reading end)
                Icon(Icons.chevron_right_rounded, color: fc.textSoft),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}

/// Quick match: the bot's name WITH its level and «it is a program, not a
/// person» (bots are always labelled, CLAUDE.md rule 6).
class _QuickMatchCard extends StatelessWidget {
  const _QuickMatchCard({required this.match});

  final QuickMatch match;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final p = PlayStrings.of(context);
    final g = GamesStrings.of(context);
    final subject = subjectForModule(match.moduleId);
    final accent = fc.subject(subject);
    return Pressable(
      child: Material(
      key: const ValueKey('play-quick-match'),
      color: fc.tint(accent, 0.12),
      borderRadius: BorderRadius.circular(KRadius.card),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: match.onPlay,
        child: Padding(
          padding: const EdgeInsets.all(KSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    // a soft disc, no ring (games polish 9 Dec)
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: fc.surface,
                    ),
                    child: Icon(Icons.smart_toy_rounded, color: fc.bot),
                  ),
                  const SizedBox(width: KSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.quickMatch,
                          style: FType.headline.copyWith(color: fc.text),
                        ),
                        Text(
                          g.botName(match.botLevel),
                          style: FType.label.copyWith(color: fc.textSoft),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: KSpace.sm),
              Text(
                [
                  if (match.subjectName.isNotEmpty) match.subjectName,
                  g.botIsProgram,
                ].join(' · '),
                style: FType.small.copyWith(color: fc.textSoft),
              ),
              const SizedBox(height: KSpace.md),
              FilledButton.icon(
                style: FhemtColors.mainButton(
                  accent,
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: match.onPlay,
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(p.playNow),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

/// Nothing to play yet (switches off, or not a bac account): one calm card.
class _PlaySoon extends StatelessWidget {
  const _PlaySoon({this.onStudy});
  final VoidCallback? onStudy;

  @override
  Widget build(BuildContext context) {
    final p = PlayStrings.of(context);
    return FhemtEmptyState(
      key: const ValueKey('play-soon'),
      art: EmptyArt.games,
      title: p.soonTitle,
      body: p.soonBody,
      actionLabel: onStudy == null ? null : FhemtStrings.of(context).tabStudy,
      actionIcon: Icons.menu_book_rounded,
      onAction: onStudy,
    );
  }
}
