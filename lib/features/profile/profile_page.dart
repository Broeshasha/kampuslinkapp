import 'dart:async' show unawaited;

import '../video/video_settings.dart' show ClearVideoCacheTile;
import 'clear_pictures_tile.dart';
import '../../data/notif_v2/notif_admin.dart' show isNotifAdminProvider;
import '../brain/founder_brain_page.dart' show brainInspectorAllowedProvider;
import '../../data/notif_v2/notif_channels.dart' show notifV2Provider;
import '../notif_v2/notif_settings_page.dart' show NotifSettingsTile;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/auth/auth_repository.dart';
import '../../core/config/founder.dart';
import '../../core/config/phase2_flags.dart';
import '../../core/device/device_class.dart'
    show LiteChoice, liteChoiceProvider;
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/logging/logger.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_mode_controller.dart';
import '../../core/theme/tokens.dart';
import '../../core/util/open_link.dart';
import '../../data/catalog/catalog.dart'
    show isBacProvider, isUniversityProvider;
import '../../data/catalog/source_credit.dart';
import '../../data/core_loop/streak_info.dart' show streakProvider;
import '../../data/learning/feed_repository.dart';
import '../../data/learning/learning_providers.dart';
import '../../data/motivation/bac_readiness.dart' show SubjectReadiness;
import '../../data/motivation/motivation_providers.dart';
import '../../data/profile/live_division.dart';
import '../../data/providers.dart';
import '../../data/push/push_registration.dart' show sendTestPush;
import '../../data/unlock/unlock_stages.dart';
import '../../l10n/app_localizations.dart';
import '../../render/reader_settings.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/me/me_view.dart' show FhemtAvatar, avatarIcons;
import '../../ui/fhemt/me_strings.dart';
import '../../ui/fhemt/haptics.dart';
import '../../ui/fhemt/sounds.dart';
import '../../ui/fhemt/streak.dart';
import '../../ui/fhemt/tokens.dart';
import '../../ui/legal_links.dart';
import '../../ui/max_width.dart';
import '../../ui/states.dart';
import '../auth/google_sign_in_button.dart';
import '../daily5/fhemt_frame.dart';
import '../preview/preview_page.dart';
import '../reminders/reminders_page.dart';
import 'account_actions.dart';
import 'guest_save.dart';
import 'language_picker.dart';
import 'semester_sheet.dart';
import '../modules/tech_option_sheet.dart';
import '../onboarding/stream_sheets.dart' show showChangeStreamSheet;
import '../../data/profile/tech_option.dart';
import 'share_app.dart';
import '../../ui/responsive.dart';
import 'offline_prep_sheet.dart';
import '../../data/sync/offline_prep.dart' show offlinePrepProvider;
import '../../ui/fhemt/games_strings.dart';
import '../social/notes_pages.dart' show NotesProfileSection;
import '../social/buddy_profile_section.dart';
import '../../core/device/data_saver.dart' show dataSaverProvider, dataSaverChoiceProvider;

/// Where feedback goes. Change it here only.
const feedbackEmail = 'kampuslink.team@kampus-link.com';
const feedbackTelegram = 'Shasha23prof';

final appVersionProvider = FutureProvider<String>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform();
    return '${info.version} (${info.buildNumber})';
  } catch (error) {
    appLog.info('version unavailable: $error');
    return '';
  }
});

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

/// The avatar the student picked (one of the 12 drawn ones), on this phone
/// only. Not picked yet: one from the username, always the same.
class MeAvatar extends Notifier<int?> {
  String get _key =>
      'me_avatar:${ref.read(authControllerProvider).userId ?? ''}';

  @override
  int? build() {
    ref.watch(authControllerProvider.select((a) => a.userId));
    return ref.read(sharedPrefsProvider).getInt(_key);
  }

  Future<void> set(int id) async {
    state = id;
    await ref.read(sharedPrefsProvider).setInt(_key, id);
  }
}

final meAvatarProvider = NotifierProvider<MeAvatar, int?>(MeAvatar.new);

/// The avatar shown for the student: the picked one, else the one drawn
/// from the username (the same rule as the profile header). Never a name.
/// Nav V2: the round button at the top of every tab.
final shownAvatarProvider = Provider<int>((ref) {
  final picked = ref.watch(meAvatarProvider);
  if (picked != null) return picked;
  final stats = ref.watch(serverStatsProvider).value;
  final email = switch (ref.watch(sessionProvider)) {
    AsyncData(:final value) => value?.user.email ?? '',
    _ => '',
  };
  final username = '${stats?['username'] ?? ''}';
  return avatarFor(username.isEmpty ? email : username);
});

int avatarFor(String name) =>
    name.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0x7fffffff) %
    avatarIcons.length;

/// The Me tab (Phase 2): who you are (avatar, @username, stream), streak,
/// division (only a real one), this week, the road to the bac, your
/// library, then one «Settings» entry that holds every old Profile
/// function. Shop stays hidden. Signed out: sign-in + settings.
class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(isSignedInProvider);
    final s = FhemtStrings.of(context);
    final children = <Widget>[
      _TopBar(title: s.tabMe),
      if (signedIn) ...[
        const _MeHeader(),
        const SizedBox(height: KSpace.xl),
        const GuestSaveCard(),
        const _StreakCard(),
        const DivisionCard(),
        const BuddyProfileSection(), // switch social_buddy
        const NotesProfileSection(), // switch social_notes
        const _ThisWeek(),
        const _BacJourney(),
        const _Library(),
      ] else ...[
        const _SignedOutHeader(),
        const SizedBox(height: KSpace.xl),
      ],
      const _SettingsEntry(),
    ];
    // Nav V2: a page above the tabs. Opened from a link with nothing
    // below it (cold start, website), Back lands on Home, never outside.
    return PopScope(
      canPop: GoRouter.maybeOf(context)?.canPop() ?? true,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) closeProfile(context);
      },
      child: FhemtFrame(
        child: Scaffold(
          body: SafeArea(
            bottom: false,
            child: ListView(
              key: const ValueKey('me-list'),
              padding: const EdgeInsets.fromLTRB(
                KSpace.lg,
                0,
                KSpace.lg,
                KSpace.xxl,
              ),
              children: [
                for (final c in children)
                  MaxWidth(maxWidth: KBreakpoints.formMaxWidth, child: c),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Back from the profile: to the tab it was opened from, or Home.
void closeProfile(BuildContext context) {
  final router = GoRouter.maybeOf(context);
  if (router == null) return;
  if (router.canPop()) {
    router.pop();
  } else {
    router.go('/home');
  }
}

/// Back arrow (Nav V2: a page above the tabs), screen title + the settings
/// gear.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final l10n = AppLocalizations.of(context);
    return SizedBox(
      height: 64,
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('me-back'),
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: () => closeProfile(context),
            // mirrors itself in Arabic (matchTextDirection)
            icon: Icon(Icons.arrow_back_rounded, color: fc.text),
          ),
          const SizedBox(width: KSpace.xs),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: FType.title.copyWith(color: fc.text),
            ),
          ),
          IconButton(
            key: const ValueKey('me-settings-icon'),
            tooltip: l10n.settingsTitle,
            onPressed: () => context.push('/profile/settings'),
            icon: Icon(Icons.settings_outlined, color: fc.text),
          ),
        ],
      ),
    );
  }
}

/// A titled block of the Me screen (same spacing everywhere).
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: KSpace.xs,
              bottom: KSpace.sm,
            ),
            child: Text(title, style: FType.headline.copyWith(color: fc.text)),
          ),
          child,
        ],
      ),
    );
  }
}

/// Tone-only card (no border), the Fhemt surface.
class _Tone extends StatelessWidget {
  const _Tone({
    super.key,
    required this.child,
    this.color,
    this.padding,
    this.onTap,
  });

  final Widget child;
  final Color? color;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Material(
      color: color ?? fc.surface,
      borderRadius: BorderRadius.circular(KRadius.card),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: padding ?? const EdgeInsets.all(KSpace.lg),
          child: child,
        ),
      ),
    );
  }
}

class _SignedOutHeader extends StatelessWidget {
  const _SignedOutHeader();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final fc = context.fc;
    return _Tone(
      padding: const EdgeInsets.all(KSpace.xl),
      child: Column(
        children: [
          Icon(Icons.badge_outlined, size: 56, color: fc.brandText),
          const SizedBox(height: KSpace.md),
          Text(
            l10n.profilePlaceholder,
            textAlign: TextAlign.center,
            style: FType.headline.copyWith(color: fc.text),
          ),
          const SizedBox(height: KSpace.lg),
          const GoogleSignInButton(),
        ],
      ),
    );
  }
}

/// Avatar (tap = pick another), @username, stream + bac class. Never a
/// wilaya or a school.
class _MeHeader extends ConsumerWidget {
  const _MeHeader();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final stats = ref.watch(serverStatsProvider).value;
    final email = switch (ref.watch(sessionProvider)) {
      AsyncData(:final value) => value?.user.email ?? '',
      _ => '',
    };
    final username = '${stats?['username'] ?? ''}';
    final name = username.isNotEmpty ? '@$username' : email;
    final bac = ref.watch(isBacProvider);
    final details = [
      stats?['speciality_name'],
      bac ? s.bacClass : stats?['academic_year'],
    ].where((v) => v != null && '$v'.isNotEmpty).join(' · ');
    final avatar =
        ref.watch(meAvatarProvider) ??
        avatarFor(username.isEmpty ? email : username);
    final guest = ref.watch(isGuestProvider);
    return Row(
      children: [
        Semantics(
          button: true,
          label: s.chooseAvatar,
          child: InkWell(
            key: const ValueKey('me-avatar'),
            customBorder: const CircleBorder(),
            onTap: () => showFSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) => FhemtFrame(child: _AvatarSheet(selected: avatar)),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                FhemtAvatar(id: avatar, size: 76),
                PositionedDirectional(
                  bottom: -2,
                  end: -2,
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: fc.surfaceRaised,
                      shape: BoxShape.circle,
                      border: Border.all(color: fc.bg, width: 2),
                    ),
                    child: Icon(Icons.edit_rounded, size: 14, color: fc.text),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: KSpace.lg),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // a username has no spaces: on a small phone with big text it
              // gets a bit smaller instead of «...»
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  name,
                  maxLines: 1,
                  textDirection: TextDirection.ltr,
                  style: FType.title.copyWith(color: fc.text),
                ),
              ),
              if (details.isNotEmpty)
                Text(
                  details,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: FType.small.copyWith(color: fc.textSoft),
                ),
              if (guest) ...[
                const SizedBox(height: KSpace.xs),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: KSpace.sm,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: fc.surfaceSunken,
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
        ),
      ],
    );
  }
}

class _AvatarSheet extends ConsumerStatefulWidget {
  const _AvatarSheet({required this.selected});

  final int selected;

  @override
  ConsumerState<_AvatarSheet> createState() => _AvatarSheetState();
}

class _AvatarSheetState extends ConsumerState<_AvatarSheet> {
  late int _sel = widget.selected;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final m = MeStrings.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              s.chooseAvatar,
              style: FType.headline.copyWith(color: fc.text),
            ),
            Text(
              m.avatarLocal,
              style: FType.small.copyWith(color: fc.textSoft),
            ),
            const SizedBox(height: KSpace.lg),
            Wrap(
              spacing: KSpace.md,
              runSpacing: KSpace.md,
              alignment: WrapAlignment.center,
              children: [
                for (var i = 0; i < avatarIcons.length; i++)
                  Semantics(
                    button: true,
                    selected: i == _sel,
                    label: '${i + 1}',
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => setState(() => _sel = i),
                      child: FhemtAvatar(id: i, size: 60, selected: i == _sel),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: KSpace.xl),
            FilledButton(
              key: const ValueKey('me-avatar-save'),
              onPressed: () {
                ref.read(meAvatarProvider.notifier).set(_sel);
                Navigator.of(context).maybePop();
              },
              child: Text(s.save),
            ),
          ],
        ),
      ),
    );
  }
}

/// Big flame + days in a row + freezes + bar to the next milestone. Before
/// the streak V2 server data: the weekly goal (MOT-1, no guilt) or the
/// phone's own count.
class _StreakCard extends ConsumerWidget {
  const _StreakCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final l10n = AppLocalizations.of(context);
    final info = ref.watch(phase2FlagsProvider).streakV2
        ? ref.watch(streakProvider).value
        : null;
    final mission = info == null ? ref.watch(missionProvider).value : null;
    final stats = ref.watch(serverStatsProvider).value;
    final days = ref.watch(studyDaysProvider).value ?? const <String, int>{};
    final streak =
        info?.current ??
        (stats?['current_streak'] == null
            ? localStreak(days, DateTime.now())
            : _int(stats?['current_streak']));
    final Widget body;
    if (info == null && mission != null) {
      body = Row(
        children: [
          Icon(Icons.flag_rounded, size: 40, color: fc.flame),
          const SizedBox(width: KSpace.md),
          Text(
            '${mission.weekDays}/${mission.weekGoal}',
            style: FType.number(32, color: fc.text),
          ),
          const SizedBox(width: KSpace.md),
          Expanded(
            child: Text(
              l10n.weekTileLabel,
              style: FType.bodyStrong.copyWith(color: fc.text),
            ),
          ),
        ],
      );
    } else {
      final colour = flameColor(fc, bestMilestoneFor(streak));
      final next = nextMilestoneFor(streak);
      final prev = bestMilestoneFor(streak);
      body = Column(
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
              Text('$streak', style: FType.number(34, color: fc.text)),
              const SizedBox(width: KSpace.sm),
              Expanded(
                child: Text(
                  s.daysInRowLabel(streak),
                  style: FType.bodyStrong.copyWith(color: fc.text),
                ),
              ),
            ],
          ),
          if (info != null) ...[
            const SizedBox(height: KSpace.xs),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FreezeCounter(count: info.freezes, max: info.freezeCap),
            ),
          ],
          if (next != null) ...[
            const SizedBox(height: KSpace.md),
            Text(
              s.daysToMilestone(next - streak, next),
              style: FType.caption.copyWith(color: fc.textSoft),
            ),
            const SizedBox(height: KSpace.xs),
            ClipRRect(
              borderRadius: BorderRadius.circular(FRadius.pill),
              child: LinearProgressIndicator(
                value: next == prev ? 1 : (streak - prev) / (next - prev),
                minHeight: 8,
                backgroundColor: fc.surfaceSunken,
                color: colour,
              ),
            ),
          ],
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.md),
      child: _Tone(
        key: const ValueKey('me-streak'),
        color: fc.tint(fc.flame, 0.14),
        child: body,
      ),
    );
  }
}

Color divisionColour(FhemtColors fc, Division d) => switch (d) {
  Division.bronze => FPalette.bronze,
  Division.silver => FPalette.silver,
  Division.gold => fc.xp,
  Division.diamond => FPalette.diamond,
  Division.legend => fc.night,
};

/// Only a REAL division (the weekly league row). None yet: an invitation
/// to the Night Battle (when it is on), never a made-up «Bronze».
class DivisionCard extends ConsumerWidget {
  const DivisionCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fc = context.fc;
    final m = MeStrings.of(context);
    final nb = ref.watch(phase2FlagsProvider).nightBattle;
    final d = ref.watch(liveDivisionProvider).value;
    if (d == null && !nb) return const SizedBox.shrink();
    final c = d == null ? fc.textSoft : divisionColour(fc, d);
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.xl),
      child: _Tone(
        key: ValueKey(d == null ? 'me-division-none' : 'me-division-${d.name}'),
        onTap: nb ? () => context.push('/nb') : null,
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: d == null ? fc.surfaceSunken : fc.tint(c, 0.3),
                border: Border.all(color: c, width: 2),
              ),
              child: Icon(
                d == null ? Icons.shield_outlined : Icons.shield_rounded,
                color: d == null ? fc.textSoft : fc.readable(c),
              ),
            ),
            const SizedBox(width: KSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    m.divisionTitle,
                    style: FType.label.copyWith(color: fc.textSoft),
                  ),
                  Text(
                    d == null ? m.divisionNone : m.division(d),
                    style: (d == null ? FType.bodyStrong : FType.headline)
                        .copyWith(color: fc.text),
                  ),
                  if (d != null)
                    Text(
                      m.divisionHint,
                      style: FType.caption.copyWith(color: fc.textSoft),
                    ),
                ],
              ),
            ),
            if (nb)
              Icon(
                Icons.chevron_right_rounded,
                color: fc.textSoft,
                textDirection: Directionality.of(context),
              ),
          ],
        ),
      ),
    );
  }
}

/// This week (streak V2 days when the server sent them) + real numbers:
/// minutes studied, lessons done, XP.
class _ThisWeek extends ConsumerWidget {
  const _ThisWeek();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final l10n = AppLocalizations.of(context);
    final info = ref.watch(phase2FlagsProvider).streakV2
        ? ref.watch(streakProvider).value
        : null;
    final stats = ref.watch(serverStatsProvider).value;
    final days = ref.watch(studyDaysProvider).value ?? const <String, int>{};
    final done = ref.watch(lessonsDoneProvider).value ?? 0;
    final minutes = days.values.fold<int>(0, (a, b) => a + b) ~/ 60;
    Widget stat(IconData icon, Color c, String value, String label) => Expanded(
      child: _Tone(
        padding: const EdgeInsets.all(KSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: c, size: 22),
            const SizedBox(height: KSpace.sm),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(value, style: FType.number(22, color: fc.text)),
            ),
            Text(
              label,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: FType.caption.copyWith(color: fc.textSoft),
            ),
          ],
        ),
      ),
    );
    return _Section(
      title: s.thisWeek,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (info != null && info.week.length == 7) ...[
            _Tone(
              child: StreakWeekStrip(
                days: info.week,
                labels: weekLabelsFor(s.lang),
              ),
            ),
            const SizedBox(height: KSpace.sm),
          ],
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                stat(
                  Icons.timer_outlined,
                  fc.brandText,
                  '$minutes',
                  l10n.minutesStudied,
                ),
                const SizedBox(width: KSpace.sm),
                stat(
                  Icons.task_alt_rounded,
                  fc.success,
                  '$done',
                  l10n.lessonsDoneLabel,
                ),
                const SizedBox(width: KSpace.sm),
                stat(
                  Icons.bolt_rounded,
                  fc.xp,
                  '${_int(stats?['xp'])}',
                  l10n.xpLabel,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Week strip labels, Monday first (the server's week).
List<String> weekLabelsFor(String lang) => switch (lang) {
  'ar' => const ['ن', 'ث', 'ر', 'خ', 'ج', 'س', 'ح'],
  'fr' => const ['L', 'M', 'M', 'J', 'V', 'S', 'D'],
  _ => const ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'],
};

/// «My road to the bac»: the real countdown (weeks until the date is
/// confirmed) + readiness per subject from the phone's own results.
class _BacJourney extends ConsumerWidget {
  const _BacJourney();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final m = MeStrings.of(context);
    final l10n = AppLocalizations.of(context);
    final countdown = ref.watch(bacCountdownProvider);
    final readiness =
        ref.watch(bacReadinessProvider).value ?? const <SubjectReadiness>[];
    if (countdown == null && readiness.isEmpty) return const SizedBox.shrink();
    (String?, FSubject) subject(String key) => switch (key) {
      'svt' => (l10n.bacSubjectSvt, FSubject.svt),
      'math' => (l10n.bacSubjectMath, FSubject.maths),
      'phys' => (l10n.bacSubjectPhys, FSubject.physics),
      _ => (null, FSubject.general),
    };
    return _Section(
      title: s.bacJourney,
      child: _Tone(
        key: const ValueKey('me-bac-journey'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (countdown != null)
              Row(
                children: [
                  Icon(Icons.event_rounded, color: fc.brandText),
                  const SizedBox(width: KSpace.sm),
                  Expanded(
                    child: Text(
                      countdown.days
                          ? m.daysToBac(countdown.value)
                          : m.weeksToBac(countdown.value),
                      style: FType.bodyStrong.copyWith(color: fc.text),
                    ),
                  ),
                ],
              ),
            if (countdown != null && readiness.isNotEmpty)
              const SizedBox(height: KSpace.lg),
            if (readiness.isNotEmpty) ...[
              Text(
                m.readiness,
                style: FType.label.copyWith(color: fc.textSoft),
              ),
              const SizedBox(height: KSpace.sm),
              for (final r in readiness)
                Padding(
                  padding: const EdgeInsets.only(bottom: KSpace.md),
                  child: Builder(
                    builder: (context) {
                      final (name, sub) = subject(r.subject.key);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(sub.icon, size: 16, color: fc.subject(sub)),
                              const SizedBox(width: KSpace.xs + 2),
                              Expanded(
                                child: Text(
                                  name ?? r.subject.title ?? r.subject.key,
                                  style: FType.label.copyWith(color: fc.text),
                                ),
                              ),
                              Text(
                                '${(r.value * 100).round()}%',
                                style: FType.number(13, color: fc.textSoft),
                              ),
                            ],
                          ),
                          const SizedBox(height: KSpace.xs),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(FRadius.pill),
                            child: LinearProgressIndicator(
                              value: r.value,
                              minHeight: 8,
                              backgroundColor: fc.surfaceSunken,
                              color: fc.subject(sub),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Saved cards + downloads (used often, so on the Me screen itself).
class _Library extends ConsumerWidget {
  const _Library();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final m = MeStrings.of(context);
    final fc = context.fc;
    final count = ref.watch(savedCardsProvider).value?.length ?? 0;
    return _Section(
      title: m.library,
      child: _Group(
        children: [
          _Row(
            key: const ValueKey('me-saved'),
            icon: Icons.bookmark_rounded,
            iconColour: fc.xp,
            title: l10n.savedCards,
            trailing: Text(
              '$count',
              style: FType.number(15, color: fc.textSoft),
            ),
            onTap: () => context.push('/profile/saved'),
          ),
          _Row(
            key: const ValueKey('me-downloads'),
            icon: Icons.download_for_offline_rounded,
            iconColour: fc.brandText,
            title: l10n.downloadsTitle,
            onTap: () => context.push('/profile/downloads'),
          ),
          // polish 7: ONE button for everything a week offline needs
          Consumer(
            builder: (context, ref, _) {
              final t = OfflinePrepText(GamesStrings.of(context).lang);
              final ready = ref.watch(offlinePrepProvider).readyAt != null;
              return _Row(
                key: const ValueKey('me-offline-prep'),
                icon: ready ? Icons.offline_pin_rounded : Icons.cloud_download_outlined,
                iconColour: ready ? fc.success : fc.brandText,
                title: ready ? t.readyShort : t.title,
                onTap: () => showOfflinePrepSheet(context),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SettingsEntry extends StatelessWidget {
  const _SettingsEntry();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return _Group(
      children: [
        _Row(
          key: const ValueKey('me-settings'),
          icon: Icons.settings_rounded,
          title: l10n.settingsTitle,
          onTap: () => context.push('/profile/settings'),
        ),
      ],
    );
  }
}

/// A group of rows on one tone card, hairlines between rows.
class _Group extends StatelessWidget {
  const _Group({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Material(
      color: fc.surface,
      borderRadius: BorderRadius.circular(KRadius.card),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 1,
                indent: KSpace.lg,
                endIndent: KSpace.lg,
                color: fc.hairline.withValues(alpha: 0.5),
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.iconColour,
    this.trailing,
    this.onTap,
    this.onLongPress,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? iconColour;
  final Widget? trailing;
  final VoidCallback? onTap, onLongPress;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return ListTile(
      minTileHeight: 56,
      contentPadding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
      leading: Icon(icon, color: iconColour ?? fc.textSoft),
      title: Text(title, style: FType.bodyStrong.copyWith(color: fc.text)),
      subtitle: subtitle == null
          ? null
          : Text(subtitle!, style: FType.small.copyWith(color: fc.textSoft)),
      trailing:
          trailing ??
          (onTap == null
              ? null
              : Icon(
                  Icons.chevron_right_rounded,
                  color: fc.textFaint,
                  textDirection: Directionality.of(context),
                )),
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}

// ---------------------------------------------------------------- Settings

/// Every Profile function from before, grouped: account, app, help, then
/// founder tools (founder / debug only) and sign out / delete.
class MeSettingsPage extends ConsumerWidget {
  const MeSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final m = MeStrings.of(context);
    final signedIn = ref.watch(isSignedInProvider);
    final founder = ref.watch(founderToolsProvider);
    // the server's answer (asked once a session, never for guests)
    final notifAdmin = signedIn && ref.watch(isNotifAdminProvider);
    final children = <Widget>[
      if (signedIn)
        _Section(
          title: m.account,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Group(
                children: [
                  if (ref.watch(isBacProvider))
                    const _BacStudiesTile()
                  else if (ref.watch(isUniversityProvider))
                    const _UniversityStudiesTile(),
                  // Notifications V2: the server switches replace the old
                  // local reminder settings in this build
                  if (ref.watch(notifV2Provider))
                    const NotifSettingsTile()
                  else
                    const RemindersTile(),
                  const PreviewDraftsTile(),
                ],
              ),
              // Bac students have no semesters (3AS, one year). University
              // (frozen): still moves between the years / semesters of
              // their own speciality (content they already had).
              if (ref.watch(isUniversityProvider)) ...[
                const SizedBox(height: KSpace.md),
                const SemesterCard(),
              ],
              const SizedBox(height: KSpace.md),
              const _SyncRow(),
            ],
          ),
        ),
      _Section(title: m.app, child: const _AppSettings()),
      // Videos (phase D): empty unless videos exist or something is cached
      const ClearVideoCacheTile(),
      const ClearPicturesTile(),
      _Section(title: m.help, child: const _AboutGroup()),
      if (founder || kDebugMode || notifAdmin)
        _Section(title: m.founderTools, child: const _FounderTools()),
      if (signedIn) const _AccountActions(),
    ];
    return FhemtFrame(
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.settingsTitle)),
        body: ListView(
          key: const ValueKey('me-settings-list'),
          padding: const EdgeInsets.fromLTRB(
            KSpace.lg,
            KSpace.sm,
            KSpace.lg,
            KSpace.xxl * 2,
          ),
          children: [
            for (final c in children)
              MaxWidth(maxWidth: KBreakpoints.formMaxWidth, child: c),
          ],
        ),
      ),
    );
  }
}

class _AppSettings extends ConsumerWidget {
  const _AppSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final fc = context.fc;
    final mode = ref.watch(themeModeProvider);
    final step = ref.watch(readerScaleStepProvider);
    final flags = ref.watch(phase2FlagsProvider);
    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(bottom: KSpace.sm),
      child: Text(text, style: FType.label.copyWith(color: fc.textSoft)),
    );
    return _Group(
      children: [
        Padding(
          padding: const EdgeInsets.all(KSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              label(l10n.languageLabel),
              const LanguagePicker(),
              const SizedBox(height: KSpace.lg),
              label(l10n.themeLabel),
              Wrap(
                spacing: KSpace.sm,
                runSpacing: KSpace.sm,
                children: [
                  for (final (m, text) in [
                    (ThemeMode.system, l10n.themeSystem),
                    (ThemeMode.light, l10n.themeLight),
                    (ThemeMode.dark, l10n.themeDark),
                  ])
                    ChoiceChip(
                      label: Text(text),
                      selected: mode == m,
                      onSelected: (_) =>
                          ref.read(themeModeProvider.notifier).set(m),
                    ),
                ],
              ),
              const SizedBox(height: KSpace.lg),
              label(l10n.readerTextSize),
              Wrap(
                spacing: KSpace.sm,
                runSpacing: KSpace.sm,
                children: [
                  for (final (s, text) in [(0, 'A-'), (1, 'A'), (2, 'A+')])
                    ChoiceChip(
                      label: Text(text),
                      selected: step == s,
                      onSelected: (_) =>
                          ref.read(readerScaleStepProvider.notifier).setStep(s),
                    ),
                ],
              ),
            ],
          ),
        ),
        // weak phones: fewer effects (Auto = the phone decides)
        Padding(
          key: const ValueKey('me-lite'),
          padding: const EdgeInsets.all(KSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                MeStrings.of(context).liteTitle,
                style: FType.bodyStrong.copyWith(color: fc.text),
              ),
              Text(
                MeStrings.of(context).liteHint,
                style: FType.small.copyWith(color: fc.textSoft),
              ),
              const SizedBox(height: KSpace.sm),
              Wrap(
                spacing: KSpace.sm,
                runSpacing: KSpace.sm,
                children: [
                  for (final (c, text) in [
                    (LiteChoice.auto, MeStrings.of(context).liteAuto),
                    (LiteChoice.on, MeStrings.of(context).liteOn),
                    (LiteChoice.off, MeStrings.of(context).liteOff),
                  ])
                    ChoiceChip(
                      key: ValueKey('me-lite-${c.name}'),
                      label: Text(text),
                      selected: ref.watch(liteChoiceProvider) == c,
                      onSelected: (_) =>
                          ref.read(liteChoiceProvider.notifier).set(c),
                    ),
                ],
              ),
            ],
          ),
        ),
        // polish 8: a real data saver (default on for lite phones)
        Builder(builder: (context) {
          final lang = GamesStrings.of(context).lang;
          String t(String ar, String fr, String en) => switch (lang) { 'ar' => ar, 'fr' => fr, _ => en };
          return SwitchListTile(
            key: const ValueKey('me-data-saver'),
            value: ref.watch(dataSaverProvider),
            onChanged: (v) => ref.read(dataSaverChoiceProvider.notifier).set(v),
            secondary: const Icon(Icons.data_saver_on_rounded),
            // NEEDS NATIVE CHECK
            title: Text(t('توفير البيانات', 'Économiseur de données', 'Data saver')),
            subtitle: Text(t(
              'على بيانات الهاتف: لا تنزيلات كبيرة تلقائية، صور أصغر.',
              'Sur les données mobiles : pas de gros téléchargements automatiques, images plus petites.',
              'On mobile data: no big automatic downloads, smaller pictures.',
            )),
          );
        }),
        // Phase 2 (only behind p2_new_look): game sounds on/off.
        if (flags.newLook) const GameSoundsTile(),
        // every vibration of the app on / off (premium feel)
        if (flags.newLook) const HapticsTile(),
        // job 7: never forced step by step
        if (flags.homeV2)
          SwitchListTile(
            key: const ValueKey('me-show-everything'),
            value: ref.watch(unlockProvider).everything,
            onChanged: (v) =>
                ref.read(unlockProvider.notifier).showEverything(v),
            secondary: const Icon(Icons.apps_rounded),
            title: Text(FhemtStrings.of(context).showEverything),
          ),
        const ShareAppTile(),
        const RateOnPlayTile(),
      ],
    );
  }
}

class _FounderTools extends ConsumerWidget {
  const _FounderTools();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return _Group(
      children: [
        // «Download check»: debug builds and the founder's account only.
        if (ref.watch(founderToolsProvider))
          _Row(
            key: const ValueKey('me-doctor'),
            icon: Icons.troubleshoot_rounded,
            title: l10n.dlRunCheck,
            onTap: () => context.push('/doctor'),
          ),
        if (ref.watch(founderToolsProvider))
          _Row(
            key: const ValueKey('me-diag'),
            icon: Icons.monitor_heart_outlined,
            title: 'Diagnostics (founder)',
            onTap: () => context.push('/diag'),
          ),
        // Notifications V2 founder page: only on the server's yes
        if (ref.watch(isNotifAdminProvider))
          _Row(
            key: const ValueKey('me-founder-notifs'),
            icon: Icons.campaign_outlined,
            title: 'Notifications (founder)',
            onTap: () => context.push('/founder/notifs'),
          ),
        // Brain V1 inspector (this phone's brain): founder only
        if (ref.watch(brainInspectorAllowedProvider))
          _Row(
            key: const ValueKey('me-founder-brain'),
            icon: Icons.psychology_outlined,
            title: 'Brain (founder)',
            onTap: () => context.push('/founder/brain'),
          ),
        // Videos (phase D): this phone's video counts
        if (ref.watch(brainInspectorAllowedProvider))
          _Row(
            key: const ValueKey('me-founder-videos'),
            icon: Icons.smart_display_outlined,
            title: 'Videos (founder)',
            onTap: () => context.push('/founder/videos'),
          ),
        // Content V2 preview: debug builds, or the founder in the test build (the server shows V2 to testers only)
        if (kDebugMode ||
            ref.watch(founderToolsProvider) ||
            ref.watch(isNotifAdminProvider))
          _Row(
            key: const ValueKey('me-content-v2'),
            icon: Icons.auto_stories_outlined,
            title: 'Content V2 preview (testers)',
            onTap: () => context.push('/content-v2'),
          ),
        if (kDebugMode) ...[
          // job 7 test: walk the stages in a simulated week
          _Row(
            icon: Icons.fast_forward_rounded,
            title:
                'Unlock: +1 day (now +${UnlockController.debugDaysOffset}, '
                'stage ${ref.watch(unlockProvider).stage}) (debug)',
            onTap: () {
              UnlockController.debugDaysOffset++;
              ref.read(unlockProvider.notifier).evaluate();
            },
          ),
          _Row(
            icon: Icons.palette_outlined,
            title: 'Design gallery, Phase 2 (debug)',
            onTap: () => context.push('/design'),
          ),
          _Row(
            icon: Icons.layers_outlined,
            title: 'UI states (debug)',
            onTap: () => context.push('/profile/states'),
          ),
          _Row(
            icon: Icons.text_fields_rounded,
            title: 'Renderer preview (debug)',
            onTap: () => context.push('/profile/renderer'),
          ),
          _Row(
            icon: Icons.functions_rounded,
            title: 'Math audit (debug)',
            onTap: () => context.push('/profile/math-audit'),
          ),
        ],
      ],
    );
  }
}

class _SyncRow extends ConsumerWidget {
  const _SyncRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final fc = context.fc;
    final pending = ref.watch(pendingOpsProvider).value ?? 0;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: KSpace.xs),
      child: Row(
        children: [
          Icon(
            pending == 0
                ? Icons.cloud_done_outlined
                : Icons.cloud_upload_outlined,
            size: 18,
            color: fc.textSoft,
          ),
          const SizedBox(width: KSpace.sm),
          Expanded(
            child: Text(
              pending == 0 ? l10n.allSynced : l10n.pendingSync(pending),
              style: FType.small.copyWith(color: fc.textSoft),
            ),
          ),
        ],
      ),
    );
  }
}

class _AboutGroup extends ConsumerWidget {
  const _AboutGroup();

  Future<void> _testPush(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(const SnackBar(content: Text('Test push...')));
    final line = await sendTestPush(ref);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(line), duration: const Duration(seconds: 8)),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final fc = context.fc;
    final version = ref.watch(appVersionProvider).value ?? '';
    final open = Icon(Icons.open_in_new_rounded, size: 18, color: fc.textFaint);
    final source = ref.watch(quranSourceProvider);
    return _Group(
      children: [
        _Row(
          icon: Icons.mail_outline_rounded,
          iconColour: fc.brandText,
          title: l10n.sendFeedback,
          subtitle: feedbackEmail,
          trailing: open,
          onTap: () => openLink(
            Uri(
              scheme: 'mailto',
              path: feedbackEmail,
              query:
                  'subject=${Uri.encodeComponent('Fhemt feedback $version')}',
            ),
          ),
        ),
        _Row(
          icon: Icons.send_rounded,
          iconColour: fc.brandText,
          title: 'Telegram',
          subtitle: '@$feedbackTelegram',
          trailing: open,
          onTap: () => openLink(
            Uri.parse('https://t.me/$feedbackTelegram'),
          ),
        ),
        _Row(
          icon: Icons.description_outlined,
          title: l10n.legalTerms,
          trailing: open,
          onTap: () => openLegalPage(termsUrl),
        ),
        _Row(
          icon: Icons.privacy_tip_outlined,
          title: l10n.legalPrivacy,
          trailing: open,
          onTap: () => openLegalPage(privacyUrl),
        ),
        // app_config quran_source; missing = no line
        if (source != null)
          _Row(
            key: const ValueKey('quran-source'),
            icon: Icons.menu_book_outlined,
            title: source.text(Localizations.localeOf(context).languageCode),
            trailing: open,
            onTap: () => openLink(source.url),
          ),
        // Founder only (server list, SQL 66): long press = test push.
        // Everybody else gets "Not sent: not_tester" and nothing happens.
        _Row(
          icon: Icons.info_outline_rounded,
          title: l10n.appVersion(version.isEmpty ? '-' : version),
          onLongPress: () => _testPush(context, ref),
        ),
      ],
    );
  }
}

class _AccountActions extends ConsumerWidget {
  const _AccountActions();

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => const _DeleteDialog(),
    );
    if (ok != true) return;
    final failure = await deleteAccount(ref);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          failure == null
              ? l10n.deleteAccountDone
              : failureMessage(l10n, failure),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final fc = context.fc;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          key: const ValueKey('me-sign-out'),
          onPressed: () => signOutWithGuestCheck(context, ref),
          icon: const Icon(Icons.logout_rounded),
          label: Text(l10n.signOut),
        ),
        const SizedBox(height: KSpace.sm),
        TextButton.icon(
          key: const ValueKey('me-delete'),
          style: TextButton.styleFrom(foregroundColor: fc.danger),
          onPressed: () => _confirmDelete(context, ref),
          icon: const Icon(Icons.delete_forever_outlined),
          label: Text(l10n.deleteAccount),
        ),
      ],
    );
  }
}

class _DeleteDialog extends StatefulWidget {
  const _DeleteDialog();

  @override
  State<_DeleteDialog> createState() => _DeleteDialogState();
}

class _DeleteDialogState extends State<_DeleteDialog> {
  bool _understood = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final kc = context.kc;
    return AlertDialog(
      icon: Icon(Icons.warning_amber_rounded, color: kc.danger),
      title: Text(l10n.deleteAccountTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.deleteAccountBody),
            const SizedBox(height: KSpace.md),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _understood,
              onChanged: (v) => setState(() => _understood = v ?? false),
              title: Text(l10n.deleteAccountCheck),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: FhemtColors.mainFill(kc.danger),
            foregroundColor: FhemtColors.onMain,
          ),
          onPressed: _understood ? () => Navigator.of(context).pop(true) : null,
          child: Text(l10n.deleteAccountConfirm),
        ),
      ],
    );
  }
}

/// Bac: "My studies" = the stream, no universities or semesters.
class _BacStudiesTile extends ConsumerWidget {
  const _BacStudiesTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final fc = context.fc;
    final stats = ref.watch(serverStatsProvider).value;
    final stream = '${stats?['speciality_name'] ?? ''}';
    final year = '${stats?['academic_year'] ?? ''}';
    final studies = _Row(
      icon: Icons.school_outlined,
      iconColour: fc.brandText,
      title: l10n.myStudiesTitle,
      subtitle: [
        l10n.trackBac,
        stream,
        year,
      ].where((v) => v.isNotEmpty).join(' · '),
      onTap: () => unawaited(showChangeStreamSheet(context)),
    );
    // TM: the technology option, changeable here
    final tech = ref.watch(techOptionProvider);
    if (!tech.known) return studies;
    return Column(
      children: [
        studies,
        _Row(
          key: const ValueKey('tech-option-profile'),
          icon: Icons.tune_rounded,
          iconColour: fc.brandText,
          title: l10n.techOptionLabel,
          subtitle: tech.option == null ? l10n.techOptionTitle : techOptionName(l10n, tech.option!),
          onTap: () => unawaited(showTechOptionSheet(context)),
        ),
      ],
    );
  }
}

/// University = FROZEN (founder, Dec 2026): "My studies" of a 1.4.0
/// university account, read-only (no speciality change, no new university
/// content) with the calm note.
class _UniversityStudiesTile extends ConsumerWidget {
  const _UniversityStudiesTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final fc = context.fc;
    final stats = ref.watch(serverStatsProvider).value;
    final studies = [
      '${stats?['speciality_name'] ?? ''}',
      '${stats?['academic_year'] ?? ''}',
    ].where((v) => v.isNotEmpty).join(' · ');
    final note = FhemtStrings.of(context).universityFrozenNote;
    return _Row(
      key: const ValueKey('university-studies'),
      icon: Icons.school_outlined,
      iconColour: fc.brandText,
      title: l10n.myStudiesTitle,
      subtitle: studies.isEmpty ? note : '$studies\n$note',
    );
  }
}
