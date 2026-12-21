import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';
import '../fhemt_strings.dart';
import '../skeleton.dart';
import '../haptics.dart';
import '../sounds.dart';
import '../streak.dart';
import '../tokens.dart';
import '../../responsive.dart';

/// 12 illustrated avatars (no photo upload, minors). Drawn: colour + icon.
const avatarIcons = <IconData>[
  Icons.rocket_launch_rounded,
  Icons.auto_awesome_rounded,
  Icons.eco_rounded,
  Icons.palette_rounded,
  Icons.sports_soccer_rounded,
  Icons.science_rounded,
  Icons.music_note_rounded,
  Icons.menu_book_rounded,
  Icons.psychology_rounded,
  Icons.pets_rounded,
  Icons.star_rounded,
  Icons.nightlight_round,
];

const avatarColours = FPalette.avatars;

class FhemtAvatar extends StatelessWidget {
  const FhemtAvatar({
    super.key,
    required this.id,
    this.size = 72,
    this.selected = false,
  });

  final int id;
  final double size;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = avatarColours[id % avatarColours.length];
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c, HSLColor.fromColor(c).withLightness(0.3).toColor()],
        ),
        border: selected ? Border.all(color: context.fc.text, width: 3) : null,
      ),
      child: Icon(
        avatarIcons[id % avatarIcons.length],
        size: size * 0.5,
        color: FhemtColors.onColor(c),
      ),
    );
  }
}

class MeBadge {
  const MeBadge(this.icon, this.name, {this.earned = true, this.how = ''});
  final IconData icon;
  final String name, how;
  final bool earned;
}

class MeSubject {
  const MeSubject(this.subject, this.name, this.mastery, this.gold, this.units);
  final FSubject subject;
  final String name;
  final double mastery;
  final int gold, units;
}

class MeFriend {
  const MeFriend(this.username, this.avatar, this.friendStreak);
  final String username;
  final int avatar, friendStreak;
}

/// Everything the Me tab draws. New students get the short version; the
/// rest appears with the unlock stages ([peopleUnlocked], [leagueUnlocked],
/// [fullProgress]). No wilaya anywhere.
class MeData {
  const MeData({
    required this.username,
    required this.avatar,
    required this.isGuest,
    required this.streak,
    required this.freezes,
    required this.week,
    required this.minutesWeek,
    required this.answersWeek,
    required this.bestCombo,
    this.daysToBac,
    this.subjects = const [],
    this.badges = const [],
    this.fullProgress = false,
    this.leagueUnlocked = false,
    this.leagueRank,
    this.peopleUnlocked = false,
    this.friends = const [],
    this.groupName,
    this.groupMembers,
    this.dataToday = 0,
    this.dataMonth = 0,
  });

  final String username;
  final int avatar;
  final bool isGuest;
  final int streak, freezes;

  /// 7 study days (oldest first; last = today).
  final List<bool> week;
  final int minutesWeek, answersWeek, bestCombo;
  final int? daysToBac;
  final List<MeSubject> subjects;
  final List<MeBadge> badges;
  final bool fullProgress, leagueUnlocked, peopleUnlocked;
  final int? leagueRank;
  final List<MeFriend> friends;
  final String? groupName;
  final int? groupMembers;
  final int dataToday, dataMonth;
}

/// The Me tab (stop 3).
class MeView extends StatelessWidget {
  const MeView({
    super.key,
    required this.data,
    this.offline = false,
    this.onDownloadAll,
    this.dataSaver = false,
    this.onDataSaver,
  });

  final bool dataSaver;
  final ValueChanged<bool>? onDataSaver;

  final MeData data;
  final bool offline;

  /// "Download all" = Get ready for offline (polish 7).
  final VoidCallback? onDownloadAll;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final d = data;
    final top = MediaQuery.paddingOf(context).top;
    return ColoredBox(
      color: fc.bg,
      child: ListView(
        padding: EdgeInsets.fromLTRB(0, top + KSpace.md, 0, 110),
        children: [
          if (offline)
            Center(
              child: StateNote(
                kind: StateNoteKind.offline,
                text: s.offlineSaved,
              ),
            ),
          _Header(d: d),
          if (d.isGuest) _SaveCard(d: d, offline: offline),
          _Section(
            title: s.thisWeek,
            child: _Week(d: d),
          ),
          if (d.fullProgress && d.subjects.isNotEmpty)
            _Section(
              title: s.bacJourney,
              child: _Journey(d: d),
            ),
          if (d.badges.isNotEmpty)
            _Section(
              title: s.badges,
              child: _Badges(badges: d.badges),
            ),
          if (d.leagueUnlocked && d.leagueRank != null)
            _Section(
              title: s.league,
              child: _League(rank: d.leagueRank!),
            ),
          if (d.peopleUnlocked) ...[
            _Section(
              title: s.friends,
              child: _Friends(friends: d.friends, offline: offline),
            ),
            if (d.groupName != null)
              _Section(
                title: s.myGroup,
                child: _Tile(
                  icon: Icons.groups_rounded,
                  title: d.groupName!,
                  subtitle: s.members(d.groupMembers ?? 0, 8),
                ),
              ),
          ],
          _Section(
            title: s.settings,
            child: _Settings(
              d: d,
              offline: offline,
              onDownloadAll: onDownloadAll,
              dataSaver: dataSaver,
              onDataSaver: onDataSaver,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              KSpace.lg,
              KSpace.md,
              KSpace.lg,
              0,
            ),
            child: Row(
              children: [
                Icon(Icons.visibility_outlined, size: 16, color: fc.textSoft),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    s.othersSee,
                    style: FType.caption.copyWith(color: fc.textSoft),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.d});
  final MeData d;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final colour = flameColor(fc, bestMilestoneFor(d.streak));
    final next = nextMilestoneFor(d.streak);
    final prev = bestMilestoneFor(d.streak);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
      child: Column(
        children: [
          Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => showFSheet<void>(
                      context: context,
                      builder: (_) => AvatarPicker(selected: d.avatar),
                    ),
                    child: FhemtAvatar(id: d.avatar, size: 76),
                  ),
                  PositionedDirectional(
                    bottom: -2,
                    end: -2,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: fc.surfaceRaised,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.edit_rounded, size: 14, color: fc.text),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: KSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            '@${d.username}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textDirection: TextDirection.ltr,
                            style: FType.title.copyWith(color: fc.text),
                          ),
                        ),
                        if (d.isGuest) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              border: Border.all(color: fc.hairline),
                              borderRadius: BorderRadius.circular(FRadius.pill),
                            ),
                            child: Text(
                              s.guest,
                              style: FType.caption.copyWith(color: fc.textSoft),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      s.bacClass,
                      style: FType.small.copyWith(color: fc.textSoft),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: KSpace.lg),
          Container(
            padding: const EdgeInsets.all(KSpace.md),
            decoration: BoxDecoration(
              color: fc.tint(colour, 0.14),
              borderRadius: BorderRadius.circular(KRadius.card),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.local_fire_department_rounded,
                      size: 44,
                      color: colour,
                    ),
                    const SizedBox(width: KSpace.sm),
                    Text(
                      fNum(d.streak),
                      style: FType.number(34, color: fc.text),
                    ),
                    const SizedBox(width: KSpace.sm),
                    Expanded(
                      child: Text(
                        s.daysInRow(d.streak),
                        style: FType.bodyStrong.copyWith(color: fc.text),
                      ),
                    ),
                    FreezeCounter(count: d.freezes),
                  ],
                ),
                if (next != null) ...[
                  const SizedBox(height: KSpace.sm),
                  Text(
                    s.daysToMilestone(next - d.streak, next),
                    style: FType.caption.copyWith(color: fc.textSoft),
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(FRadius.pill),
                    child: LinearProgressIndicator(
                      value: next == prev
                          ? 1
                          : (d.streak - prev) / (next - prev),
                      minHeight: 8,
                      backgroundColor: fc.surfaceSunken,
                      color: colour,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Guest-only, calm: no pop-up, no fear wording.
class _SaveCard extends StatelessWidget {
  const _SaveCard({required this.d, required this.offline});
  final MeData d;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.md, KSpace.lg, 0),
      padding: const EdgeInsets.all(KSpace.md),
      decoration: BoxDecoration(
        color: fc.surface,
        borderRadius: BorderRadius.circular(KRadius.card),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_done_outlined, color: fc.brandText, size: 30),
          const SizedBox(width: KSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.saveProgress,
                  style: FType.bodyStrong.copyWith(color: fc.text),
                ),
                Text(
                  d.streak >= 3
                      ? s.saveStreakLine(d.streak)
                      : s.saveProgressLine,
                  style: FType.small.copyWith(color: fc.textSoft),
                ),
              ],
            ),
          ),
          const SizedBox(width: KSpace.sm),
          FilledButton.tonal(
            onPressed: offline ? null : () {},
            child: Text(s.linkGoogle),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.xl, KSpace.lg, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: FType.headline.copyWith(color: fc.text)),
          const SizedBox(height: KSpace.sm),
          child,
        ],
      ),
    );
  }
}

class _Week extends StatelessWidget {
  const _Week({required this.d});
  final MeData d;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final days = s.lang == 'ar'
        ? ['س', 'ح', 'ن', 'ث', 'ر', 'خ', 'ج']
        : s.lang == 'fr'
        ? ['S', 'D', 'L', 'M', 'M', 'J', 'V']
        : ['Sa', 'Su', 'Mo', 'Tu', 'We', 'Th', 'Fr'];
    Widget stat(IconData i, String t) => Expanded(
      child: Row(
        children: [
          Icon(i, size: 16, color: fc.textSoft),
          const SizedBox(width: 4),
          Flexible(
            child: Text(t, style: FType.small.copyWith(color: fc.text)),
          ),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.all(KSpace.md),
      decoration: BoxDecoration(
        color: fc.surface,
        borderRadius: BorderRadius.circular(KRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < 7; i++)
                Column(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: d.week[i] ? fc.flame : fc.surfaceSunken,
                        border: i == 6
                            ? Border.all(color: fc.text, width: 1.5)
                            : null,
                      ),
                      child: d.week[i]
                          ? Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: FhemtColors.onColor(fc.flame),
                            )
                          : null,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      days[i],
                      style: FType.caption.copyWith(color: fc.textSoft),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: KSpace.md),
          Row(
            children: [
              stat(Icons.timer_outlined, s.minutesStat(d.minutesWeek)),
              stat(
                Icons.check_circle_outline_rounded,
                s.answersStat(d.answersWeek),
              ),
            ],
          ),
          const SizedBox(height: KSpace.xs),
          Row(children: [stat(Icons.bolt_rounded, s.bestCombo(d.bestCombo))]),
        ],
      ),
    );
  }
}

class _Journey extends StatelessWidget {
  const _Journey({required this.d});
  final MeData d;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    return Container(
      padding: const EdgeInsets.all(KSpace.md),
      decoration: BoxDecoration(
        color: fc.surface,
        borderRadius: BorderRadius.circular(KRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (d.daysToBac != null)
            Row(
              children: [
                Text(
                  fNum(d.daysToBac!),
                  style: FType.number(28, color: fc.text),
                ),
                const SizedBox(width: KSpace.sm),
                Flexible(
                  child: Text(
                    s.bacDaysLeftLabel,
                    style: FType.small.copyWith(color: fc.textSoft),
                  ),
                ),
              ],
            ),
          const SizedBox(height: KSpace.sm),
          for (final sub in d.subjects)
            Padding(
              padding: const EdgeInsets.only(bottom: KSpace.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        sub.subject.icon,
                        size: 16,
                        color: fc.subject(sub.subject),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          sub.name,
                          style: FType.label.copyWith(color: fc.text),
                        ),
                      ),
                      Icon(
                        Icons.workspace_premium_rounded,
                        size: 14,
                        color: fc.xp,
                      ),
                      const SizedBox(width: 2),
                      Text(
                        s.goldUnits(sub.gold, sub.units),
                        style: FType.caption.copyWith(color: fc.textSoft),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(FRadius.pill),
                    child: LinearProgressIndicator(
                      value: sub.mastery,
                      minHeight: 8,
                      backgroundColor: fc.surfaceSunken,
                      color: fc.subject(sub.subject),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Badges extends StatelessWidget {
  const _Badges({required this.badges});
  final List<MeBadge> badges;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final earned = badges.where((b) => b.earned).toList();
    final next = badges.where((b) => !b.earned).take(3).toList();
    Widget badge(MeBadge b) => SizedBox(
      width: 96,
      child: Opacity(
        opacity: b.earned ? 1 : 0.45,
        child: Column(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: b.earned ? fc.tint(fc.xp, 0.35) : fc.surfaceSunken,
                border: Border.all(
                  color: b.earned ? fc.xp : fc.hairline,
                  width: 2,
                ),
              ),
              child: Icon(
                b.icon,
                color: b.earned ? fc.readable(fc.xp) : fc.textSoft,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              b.name,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: FType.caption.copyWith(color: fc.text),
            ),
            if (!b.earned && b.how.isNotEmpty)
              Text(
                b.how,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: FType.caption.copyWith(color: fc.textSoft),
              ),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: KSpace.sm,
          runSpacing: KSpace.md,
          children: [for (final b in earned) badge(b)],
        ),
        if (next.isNotEmpty) ...[
          const SizedBox(height: KSpace.md),
          Text(s.nextBadges, style: FType.label.copyWith(color: fc.textSoft)),
          const SizedBox(height: KSpace.sm),
          Wrap(
            spacing: KSpace.sm,
            runSpacing: KSpace.md,
            children: [for (final b in next) badge(b)],
          ),
        ],
      ],
    );
  }
}

class _League extends StatelessWidget {
  const _League({required this.rank});
  final int rank;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    return _Tile(
      icon: Icons.shield_rounded,
      iconColour: fc.xp,
      title: s.leagueGold,
      subtitle: s.leagueRank(rank, 30),
    );
  }
}

class _Friends extends StatelessWidget {
  const _Friends({required this.friends, required this.offline});
  final List<MeFriend> friends;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final f in friends.take(5))
          Padding(
            padding: const EdgeInsets.only(bottom: KSpace.sm),
            child: Row(
              children: [
                FhemtAvatar(id: f.avatar, size: 40),
                const SizedBox(width: KSpace.md),
                Expanded(
                  child: Text(
                    '@${f.username}',
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.start,
                    style: FType.bodyStrong.copyWith(color: fc.text),
                  ),
                ),
                Icon(
                  Icons.local_fire_department_rounded,
                  size: 16,
                  color: fc.flame,
                ),
                const SizedBox(width: 2),
                Text(
                  s.friendStreak(f.friendStreak),
                  style: FType.caption.copyWith(color: fc.textSoft),
                ),
              ],
            ),
          ),
        Text(s.addFriendHow, style: FType.caption.copyWith(color: fc.textSoft)),
        const SizedBox(height: KSpace.sm),
        Wrap(
          spacing: KSpace.sm,
          children: [
            OutlinedButton.icon(
              onPressed: offline ? null : () {},
              icon: const Icon(Icons.link_rounded),
              label: Text(s.shareLink),
            ),
            OutlinedButton.icon(
              onPressed: () {},
              icon: const Icon(Icons.qr_code_2_rounded),
              label: Text(s.myCode),
            ),
            OutlinedButton.icon(
              onPressed: offline ? null : () {},
              icon: const Icon(Icons.qr_code_scanner_rounded),
              label: Text(s.scanQr),
            ),
          ],
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.title,
    this.subtitle,
    this.iconColour,
    this.onTap,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? iconColour;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Material(
      color: fc.surface,
      borderRadius: BorderRadius.circular(KRadius.chip),
      child: ListTile(
        onTap: onTap,
        leading: Icon(icon, color: iconColour ?? fc.text),
        title: Text(title, style: FType.bodyStrong.copyWith(color: fc.text)),
        subtitle: subtitle == null
            ? null
            : Text(subtitle!, style: FType.small.copyWith(color: fc.textSoft)),
      ),
    );
  }
}

class _Settings extends StatelessWidget {
  const _Settings({
    required this.d,
    required this.offline,
    this.onDownloadAll,
    this.dataSaver = false,
    this.onDataSaver,
  });
  final MeData d;
  final bool offline;

  /// polish 8: the real data saver (the app passes both).
  final bool dataSaver;
  final ValueChanged<bool>? onDataSaver;

  /// polish 7: opens "Get ready for offline" (the app passes it).
  final VoidCallback? onDownloadAll;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final langName = switch (s.lang) {
      'ar' => 'العربية',
      'fr' => 'Français',
      _ => 'English',
    };
    Widget gap() => const SizedBox(height: 6);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Tile(
          icon: Icons.translate_rounded,
          title: s.language,
          subtitle: langName,
        ),
        gap(),
        _Tile(
          icon: Icons.notifications_none_rounded,
          title: s.notifications,
          subtitle: [
            s.notifDaily,
            s.notifStreak,
            s.notifLive,
            s.notifChannels,
          ].join(' · '),
        ),
        gap(),
        _Tile(
          icon: Icons.alarm_rounded,
          title: s.reminderTime,
          subtitle: '${s.slotAfterDinner} · 20:30',
        ),
        gap(),
        Material(
          color: fc.surface,
          borderRadius: BorderRadius.circular(KRadius.chip),
          child: const GameSoundsTile(),
        ),
        gap(),
        Material(
          color: fc.surface,
          borderRadius: BorderRadius.circular(KRadius.chip),
          child: const HapticsTile(),
        ),
        gap(),
        _Tile(
          icon: Icons.play_circle_outline_rounded,
          title: s.autoplay,
          subtitle: s.wifiOnly,
        ),
        gap(),
        Material(
          color: fc.surface,
          borderRadius: BorderRadius.circular(KRadius.chip),
          child: SwitchListTile(
            value: dataSaver,
            onChanged: onDataSaver,
            secondary: const Icon(Icons.data_saver_on_rounded),
            title: Text(s.dataSaver),
            subtitle: Text(s.dataMeter(d.dataToday, d.dataMonth)),
          ),
        ),
        gap(),
        _Tile(
          icon: Icons.download_for_offline_outlined,
          title: s.downloadAll,
          onTap: offline ? null : onDownloadAll,
        ),
        gap(),
        Material(
          color: fc.surface,
          borderRadius: BorderRadius.circular(KRadius.chip),
          child: SwitchListTile(
            value: false,
            onChanged: (_) {},
            secondary: const Icon(Icons.apps_rounded),
            title: Text(s.showEverything),
          ),
        ),
        gap(),
        _Tile(icon: Icons.flag_outlined, title: s.reportBlock),
        gap(),
        _Tile(
          icon: Icons.delete_outline_rounded,
          iconColour: fc.danger,
          title: s.deleteAccount,
          onTap: offline ? null : () {},
        ),
      ],
    );
  }
}

/// Bottom sheet: pick one of the illustrated avatars.
class AvatarPicker extends StatefulWidget {
  const AvatarPicker({super.key, required this.selected});
  final int selected;

  @override
  State<AvatarPicker> createState() => _AvatarPickerState();
}

class _AvatarPickerState extends State<AvatarPicker> {
  late int _sel = widget.selected;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(KSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              s.chooseAvatar,
              style: FType.headline.copyWith(color: fc.text),
            ),
            const SizedBox(height: KSpace.md),
            Wrap(
              spacing: KSpace.md,
              runSpacing: KSpace.md,
              alignment: WrapAlignment.center,
              children: [
                for (var i = 0; i < avatarIcons.length; i++)
                  GestureDetector(
                    onTap: () => setState(() => _sel = i),
                    child: FhemtAvatar(id: i, size: 64, selected: i == _sel),
                  ),
              ],
            ),
            const SizedBox(height: KSpace.lg),
            FilledButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: Text(s.save),
            ),
          ],
        ),
      ),
    );
  }
}
