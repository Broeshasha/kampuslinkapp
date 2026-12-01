import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../../../core/theme/tokens.dart';
import '../channels/channel_screens.dart';
import '../fhemt_strings.dart';
import '../home/home_view.dart';
import '../look.dart';
import '../models.dart';
import '../nav_bar.dart';
import '../skeleton.dart';
import '../streak.dart';
import '../theme.dart';
import '../tokens.dart';
import 'mock_data.dart';

/// Settings of the gallery (also from the URL in the web entry).
class GalleryOptions {
  const GalleryOptions({
    this.section = 0,
    this.lang = 'ar',
    this.dark = true,
    this.lite = false,
    this.reduceMotion = false,
    this.textScale = 1.0,
    this.load = FLoad.ready,
    this.chrome = true,
    this.extra = '',
  });

  /// ?section=home&lang=ar&theme=light&lite=1&rm=1&scale=1.3&load=offline
  /// &chrome=0&extra=...
  factory GalleryOptions.fromQuery(Map<String, String> q) => GalleryOptions(
    section: math.max(0, gallerySections.indexOf(q['section'] ?? 'tokens')),
    lang: q['lang'] ?? 'ar',
    dark: q['theme'] != 'light',
    lite: q['lite'] == '1',
    reduceMotion: q['rm'] == '1',
    textScale: double.tryParse(q['scale'] ?? '') ?? 1.0,
    load: FLoad.values.firstWhere(
      (l) => l.name == q['load'],
      orElse: () => FLoad.ready,
    ),
    chrome: q['chrome'] != '0',
    extra: q['extra'] ?? '',
  );

  final int section;
  final String lang;
  final bool dark, lite, reduceMotion, chrome;
  final double textScale;
  final FLoad load;

  /// Section-specific state for screenshots (e.g. 'empty', 'upcoming',
  /// 'celebrate', 'sheet', 'joined').
  final String extra;

  GalleryOptions copyWith({
    int? section,
    String? lang,
    bool? dark,
    bool? lite,
    bool? reduceMotion,
    double? textScale,
    FLoad? load,
    String? extra,
  }) => GalleryOptions(
    section: section ?? this.section,
    lang: lang ?? this.lang,
    dark: dark ?? this.dark,
    lite: lite ?? this.lite,
    reduceMotion: reduceMotion ?? this.reduceMotion,
    textScale: textScale ?? this.textScale,
    load: load ?? this.load,
    chrome: chrome,
    extra: extra ?? this.extra,
  );
}

const gallerySections = [
  'tokens',
  'nav',
  'home',
  'channels',
  'feed',
  'join',
  'streak',
];

/// Debug-only design gallery (DESIGN_SPEC 4): every Phase 2 component with
/// its states. Its own MaterialApp so language, theme and text size can be
/// switched without touching the real app.
class DesignGalleryPage extends StatefulWidget {
  const DesignGalleryPage({
    super.key,
    this.initial = const GalleryOptions(),
    this.onClose,
    this.now,
  });

  final GalleryOptions initial;
  final VoidCallback? onClose;

  /// Fixed clock for tests / screenshots (default: today 20:10).
  final DateTime? now;

  @override
  State<DesignGalleryPage> createState() => _DesignGalleryPageState();
}

class _DesignGalleryPageState extends State<DesignGalleryPage> {
  late GalleryOptions _o = widget.initial;

  DateTime get _now {
    if (widget.now != null) return widget.now!;
    final t = DateTime.now();
    return DateTime(t.year, t.month, t.day, 20, 10);
  }

  @override
  Widget build(BuildContext context) {
    final o = _o;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Fhemt design gallery',
      theme: FhemtTheme.light(),
      darkTheme: FhemtTheme.dark(),
      themeMode: o.dark ? ThemeMode.dark : ThemeMode.light,
      locale: Locale(o.lang),
      supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(o.textScale)),
        child: FhemtLook(
          lite: o.lite,
          forceReduceMotion: o.reduceMotion,
          child: child!,
        ),
      ),
      home: _GalleryHome(
        options: o,
        now: _now,
        onChanged: (n) => setState(() => _o = n),
        onClose: widget.onClose,
      ),
    );
  }
}

class _GalleryHome extends StatelessWidget {
  const _GalleryHome({
    required this.options,
    required this.now,
    required this.onChanged,
    this.onClose,
  });

  final GalleryOptions options;
  final DateTime now;
  final ValueChanged<GalleryOptions> onChanged;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final o = options;
    final body = switch (gallerySections[o.section]) {
      'tokens' => const _TokensSection(),
      'nav' => _NavSection(now: now, extra: o.extra),
      'home' => _HomeSection(now: now, load: o.load, extra: o.extra),
      'channels' => _ChannelsSection(now: now, load: o.load, extra: o.extra),
      'feed' => _FeedSection(now: now, load: o.load, extra: o.extra),
      'join' => _JoinSection(offline: o.load == FLoad.offline),
      _ => _StreakSection(extra: o.extra),
    };
    if (!o.chrome) return Scaffold(body: body);
    final fc = context.fc;
    return Scaffold(
      appBar: AppBar(
        leading: onClose == null
            ? null
            : IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded),
              ),
        title: const Text('Design gallery (debug)'),
        titleTextStyle: FType.headline.copyWith(color: fc.text),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(96),
          child: _Controls(options: o, onChanged: onChanged),
        ),
      ),
      body: body,
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.options, required this.onChanged});

  final GalleryOptions options;
  final ValueChanged<GalleryOptions> onChanged;

  @override
  Widget build(BuildContext context) {
    final o = options;
    Widget chip(String label, bool on, VoidCallback tap) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 6),
      child: FilterChip(
        label: Text(label),
        selected: on,
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
        onSelected: (_) => tap(),
      ),
    );
    return Column(
      children: [
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: KSpace.sm),
            children: [
              for (var i = 0; i < gallerySections.length; i++)
                chip(
                  gallerySections[i],
                  o.section == i,
                  () => onChanged(o.copyWith(section: i, extra: '')),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: KSpace.sm),
            children: [
              for (final l in ['ar', 'fr', 'en'])
                chip(l, o.lang == l, () => onChanged(o.copyWith(lang: l))),
              chip(
                o.dark ? 'dark' : 'light',
                true,
                () => onChanged(o.copyWith(dark: !o.dark)),
              ),
              chip('lite', o.lite, () => onChanged(o.copyWith(lite: !o.lite))),
              chip(
                'reduce motion',
                o.reduceMotion,
                () => onChanged(o.copyWith(reduceMotion: !o.reduceMotion)),
              ),
              chip(
                'text 1.3x',
                o.textScale > 1,
                () =>
                    onChanged(o.copyWith(textScale: o.textScale > 1 ? 1 : 1.3)),
              ),
              for (final l in FLoad.values)
                chip(l.name, o.load == l, () => onChanged(o.copyWith(load: l))),
            ],
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------- sections

class _Title extends StatelessWidget {
  const _Title(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      KSpace.lg,
      KSpace.xl,
      KSpace.lg,
      KSpace.sm,
    ),
    child: Text(text, style: FType.headline.copyWith(color: context.fc.text)),
  );
}

class _TokensSection extends StatelessWidget {
  const _TokensSection();

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    Widget swatch(String name, Color c) => SizedBox(
      width: 76,
      child: Column(
        children: [
          Container(
            height: 44,
            decoration: BoxDecoration(
              color: c,
              borderRadius: BorderRadius.circular(KRadius.chip),
              border: Border.all(color: fc.hairline),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: FType.caption.copyWith(color: fc.textSoft),
          ),
        ],
      ),
    );
    Widget wrap(List<Widget> c) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
      child: Wrap(spacing: KSpace.sm, runSpacing: KSpace.sm, children: c),
    );
    const bac = [
      FSubject.maths,
      FSubject.physics,
      FSubject.chemistry,
      FSubject.svt,
    ];
    return ListView(
      padding: const EdgeInsets.only(bottom: 48),
      children: [
        const _Title('Base'),
        wrap([
          swatch('bg', fc.bg),
          swatch('surface', fc.surface),
          swatch('raised', fc.surfaceRaised),
          swatch('sunken', fc.surfaceSunken),
          swatch('hairline', fc.hairline),
          swatch('text', fc.text),
          swatch('textSoft', fc.textSoft),
          swatch('brand', fc.brand),
        ]),
        const _Title('Meaning'),
        wrap([
          swatch('success', fc.success),
          swatch('danger', fc.danger),
          swatch('warning', fc.warning),
          swatch('live', fc.live),
          swatch('night', fc.night),
          swatch('xp', fc.xp),
          swatch('ice', fc.ice),
          swatch('flame', fc.flame),
          swatch('bot', fc.bot),
        ]),
        const _Title('Subjects'),
        wrap([for (final sub in FSubject.values) swatch(sub.name, sub.color)]),
        const _Title('Chapter accents (chapters 1-5, derived)'),
        for (final sub in bac)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              KSpace.lg,
              0,
              KSpace.lg,
              KSpace.sm,
            ),
            child: Wrap(
              spacing: 2,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 90,
                  child: SubjectChip(subject: sub, label: sub.name),
                ),
                const SizedBox(width: KSpace.sm),
                for (var i = 0; i < 5; i++)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: ChapterCover(
                      accent: chapterAccent(sub, i),
                      number: i + 1,
                      progress: [0.0, 0.3, 0.6, 0.85, 1.0][i],
                      mastered: i == 4,
                      size: 44,
                    ),
                  ),
              ],
            ),
          ),
        const _Title('Type'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (name, style) in [
                ('display 28', FType.display),
                ('title 22', FType.title),
                ('headline 18', FType.headline),
                ('body 16', FType.body),
                ('bodyStrong 16', FType.bodyStrong),
                ('small 14', FType.small),
                ('label 13', FType.label),
                ('caption 12', FType.caption),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: KSpace.xs),
                  child: Text(
                    '$name · ${s.lang == 'ar' ? 'فهمت الدرس 2027' : 'Fhemt lesson 2027'}',
                    style: style.copyWith(color: fc.text),
                  ),
                ),
              Text(
                '20:00 · 3/5 · 182',
                style: FType.number(22, color: fc.text),
              ),
            ],
          ),
        ),
        const _Title('Buttons'),
        wrap([
          FilledButton(onPressed: () {}, child: Text(s.join)),
          OutlinedButton(onPressed: () {}, child: Text(s.remindMe)),
          TextButton(onPressed: () {}, child: Text(s.skip)),
          FilledButton.tonal(onPressed: () {}, child: Text(s.play)),
          BotLabel(text: '${s.botLabel} · ${s.levelMedium}'),
          BotLabel(text: s.replayLabel, icon: Icons.replay_rounded),
        ]),
        const _Title('States'),
        Padding(
          padding: const EdgeInsets.only(bottom: KSpace.sm),
          child: Center(
            child: StateNote(
              kind: StateNoteKind.offline,
              text: s.offlineHomeFrom('14:20'),
            ),
          ),
        ),
        Center(
          child: StateNote(
            kind: StateNoteKind.error,
            text: s.couldntRefresh,
            onRetry: () {},
          ),
        ),
        StateNote(kind: StateNoteKind.empty, text: s.emptyChannels),
        const SkeletonShimmer(child: ShelfSkeleton()),
        const _Title('Glass (blur, or solid in lite)'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
          child: SizedBox(
            height: 90,
            child: Stack(
              children: [
                Row(
                  children: [
                    for (final sub in bac)
                      Expanded(child: Container(color: sub.color)),
                  ],
                ),
                const Center(
                  child: SizedBox(
                    width: 220,
                    height: 56,
                    child: GlassSurface(
                      radius: FRadius.pill,
                      child: Center(child: Text('GlassSurface')),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _NavSection extends StatefulWidget {
  const _NavSection({required this.now, required this.extra});
  final DateTime now;
  final String extra;

  @override
  State<_NavSection> createState() => _NavSectionState();
}

class _NavSectionState extends State<_NavSection> {
  int _tab = 0;
  final _hide = NavHideController();

  @override
  void dispose() {
    _hide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final states = <(String, LiveSignalState)>[
      ('none', const LiveSignalState.none()),
      ('25 min', const LiveSignalState.countdown(25)),
      ('5 min', const LiveSignalState.countdown(5)),
      ('live', const LiveSignalState.live()),
      ('night', const LiveSignalState.night()),
    ];
    final accent = _tab == 1 ? FSubject.physics.color : null;
    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _hide.handle,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 140),
            children: [
              const _Title('Live signal on the Home icon'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    for (final (label, st) in states)
                      Column(
                        children: [
                          LiveSignal(
                            state: st,
                            child: Icon(Icons.home_rounded, color: fc.text),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            label,
                            style: FType.caption.copyWith(color: fc.textSoft),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              for (final (label, st) in states) ...[
                _Title('Bar · $label'),
                FhemtNavBar(
                  selectedIndex: label == 'none' ? 1 : 0,
                  accent: label == 'none' ? FSubject.physics.color : null,
                  onSelected: (_) {},
                  live: st,
                ),
              ],
              const _Title('Scroll down: the bar hides; up: it comes back'),
              for (var i = 0; i < 12; i++)
                Container(
                  height: 64,
                  margin: const EdgeInsets.fromLTRB(
                    KSpace.lg,
                    0,
                    KSpace.lg,
                    KSpace.sm,
                  ),
                  decoration: BoxDecoration(
                    color: fc.surface,
                    borderRadius: BorderRadius.circular(KRadius.card),
                  ),
                  alignment: AlignmentDirectional.centerStart,
                  padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
                  child: Text(
                    '${s.tabStudy} ${i + 1}',
                    style: FType.body.copyWith(color: fc.text),
                  ),
                ),
            ],
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: ValueListenableBuilder<bool>(
            valueListenable: _hide,
            builder: (context, hidden, _) => FhemtNavBar(
              selectedIndex: _tab,
              accent: accent,
              hidden: hidden,
              live: const LiveSignalState.countdown(12),
              onSelected: (i) => setState(() => _tab = i),
            ),
          ),
        ),
      ],
    );
  }
}

class _HomeSection extends StatefulWidget {
  const _HomeSection({
    required this.now,
    required this.load,
    required this.extra,
  });
  final DateTime now;
  final FLoad load;
  final String extra;

  @override
  State<_HomeSection> createState() => _HomeSectionState();
}

class _HomeSectionState extends State<_HomeSection> {
  final _hide = NavHideController();
  int _tab = 0;

  @override
  void dispose() {
    _hide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final empty = widget.extra == 'empty';
    final feed = empty
        ? const HomeFeed(version: 1, shelves: [])
        : widget.load == FLoad.loading
        ? null
        : HomeFeed.fromJson(mockHomeJson(widget.now));
    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _hide.handle,
          child: FhemtHomeView(
            feed: feed,
            now: widget.now,
            load: widget.load,
            savedAt: widget.now.subtract(const Duration(hours: 5, minutes: 50)),
            streak: 6,
            streakToday: 0.6,
            onStreakTap: () => showModalBottomSheet<void>(
              context: context,
              backgroundColor: Colors.transparent,
              builder: (_) => const _SheetDemo(),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: ValueListenableBuilder<bool>(
            valueListenable: _hide,
            builder: (context, hidden, _) => FhemtNavBar(
              selectedIndex: _tab,
              hidden: hidden,
              live: LiveSignalState.fromSchedule(
                now: widget.now,
                nextStart: widget.now.add(const Duration(minutes: 12)),
              ),
              onSelected: (i) => setState(() => _tab = i),
            ),
          ),
        ),
      ],
    );
  }
}

class _ChannelsSection extends StatelessWidget {
  const _ChannelsSection({
    required this.now,
    required this.load,
    required this.extra,
  });
  final DateTime now;
  final FLoad load;

  /// 'empty' = no channel joined yet.
  final String extra;

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    final all = mockChannels(now, s.lang);
    return ChannelListView(
      channels: extra == 'empty'
          ? [for (final c in all) c.copyWith(joined: false)]
          : all,
      now: now,
      load: load,
      onOpen: (c) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (ctx) => Scaffold(
            body: ChannelFeedView(
              channel: c,
              posts: c.id == 'phy-se' ? mockPosts(now) : const [],
              now: now,
              onBack: () => Navigator.of(ctx).pop(),
            ),
          ),
        ),
      ),
    );
  }
}

class _FeedSection extends StatelessWidget {
  const _FeedSection({
    required this.now,
    required this.load,
    required this.extra,
  });
  final DateTime now;
  final FLoad load;
  final String extra;

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    final ch = mockChannels(now, s.lang).first;
    final posts = mockPosts(now, sessionLive: extra != 'upcoming');
    // extra=bottom: open scrolled to the newest posts.
    return ChannelFeedView(
      channel: ch,
      posts: extra == 'empty' ? const [] : posts,
      now: extra == 'upcoming'
          ? DateTime(now.year, now.month, now.day, 19, 56)
          : now,
      load: load,
      onBack: () {},
    );
  }
}

class _JoinSection extends StatelessWidget {
  const _JoinSection({required this.offline});
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    final list = [
      for (final c in mockChannels(DateTime.now(), s.lang))
        c.copyWith(joined: false),
    ];
    return JoinChannelsView(channels: list, offline: offline);
  }
}

class _SheetDemo extends StatelessWidget {
  const _SheetDemo();

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    final days = s.lang == 'ar'
        ? ['س', 'ح', 'ن', 'ث', 'ر', 'خ', 'ج']
        : s.lang == 'fr'
        ? ['S', 'D', 'L', 'M', 'M', 'J', 'V']
        : ['Sa', 'Su', 'Mo', 'Tu', 'We', 'Th', 'Fr'];
    return StreakSheetPreview(
      streak: 6,
      answersToday: 3,
      freezes: 2,
      weekLabels: days,
      week: const [
        StreakDay.done,
        StreakDay.done,
        StreakDay.freeze,
        StreakDay.done,
        StreakDay.done,
        StreakDay.done,
        StreakDay.today,
      ],
    );
  }
}

class _StreakSection extends StatefulWidget {
  const _StreakSection({required this.extra});
  final String extra;

  @override
  State<_StreakSection> createState() => _StreakSectionState();
}

class _StreakSectionState extends State<_StreakSection> {
  late int? _celebrate = widget.extra == 'celebrate' ? 7 : null;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    if (widget.extra == 'sheet') {
      return const Align(
        alignment: Alignment.bottomCenter,
        child: _SheetDemo(),
      );
    }
    final flames = <(String, Widget)>[
      ('0', const StreakFlame(streak: 0)),
      ('2 · 3/5', const StreakFlame(streak: 2, todayProgress: 0.6)),
      ('3 ✓', const StreakFlame(streak: 3, todayDone: true)),
      ('7 ✓', const StreakFlame(streak: 7, todayDone: true)),
      ('14 ✓', const StreakFlame(streak: 14, todayDone: true)),
      ('30 ✓', const StreakFlame(streak: 30, todayDone: true)),
      ('50 ✓', const StreakFlame(streak: 50, todayDone: true)),
      ('66 ✓', const StreakFlame(streak: 66, todayDone: true)),
      ('100 ✓', const StreakFlame(streak: 100, todayDone: true)),
      ('365 ✓', const StreakFlame(streak: 365, todayDone: true)),
      ('paused', const StreakFlame(streak: 12, paused: true)),
    ];
    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.only(bottom: 48),
          children: [
            const _Title('Flame chip (top bar)'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
              child: Wrap(
                spacing: KSpace.md,
                runSpacing: KSpace.md,
                children: [
                  for (final (label, w) in flames)
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        w,
                        Text(
                          label,
                          style: FType.caption.copyWith(color: fc.textSoft),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const _Title('Freezes'),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: KSpace.lg),
              child: Wrap(
                spacing: KSpace.xl,
                children: [
                  FreezeCounter(count: 0),
                  FreezeCounter(count: 2),
                  FreezeCounter(count: 3),
                ],
              ),
            ),
            const _Title('Streak sheet'),
            const _SheetDemo(),
            const _Title('Share card (no username)'),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 64),
              child: StreakShareCard(streak: 7, level: 4),
            ),
            const _Title('Milestone celebration'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
              child: Wrap(
                spacing: KSpace.sm,
                children: [
                  for (final m in [3, 7, 30, 66, 100])
                    OutlinedButton(
                      onPressed: () => setState(() => _celebrate = m),
                      child: Text('▶ $m'),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (_celebrate != null)
          Positioned.fill(
            child: MilestoneCelebration(
              key: ValueKey(_celebrate),
              milestone: _celebrate!,
              onShare: () {},
              onContinue: () => setState(() => _celebrate = null),
            ),
          ),
      ],
    );
  }
}
