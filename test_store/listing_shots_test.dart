// Google Play listing pictures for "Fhemt – Bac 2027" (founder, 21 Dec 2026): the screens of build 1.4.1+20, PLAIN
// (no caption yet: the advisor sends the caption texts), Arabic, French and English.
//
//   flutter test test_store/listing_shots_test.dart --update-goldens
//   python tools/store/finish_listing.py        (no alpha, size check, list)
//
// 1. RAW: the real app screens, 360x616 dp at 3x -> build/listing_raw/NN_<lang>.png (not committed)
// 2. PHONE: a plain status bar (10:00, full battery, no notifications) on top -> 1080x1920 (9:16)
//                                                  -> store_listing/<lang>/NN_<name>.png
// 3. store_listing/feature_graphic_<lang>.png (1024x500, the Fhemt mark + one line) and icon_512.png (copied).
//
// The 8 screens: 01 Home with today's plan card, 02 a Content V2 subject page with its chapter picture (V2 lessons
// have no pictures inside the text; the chapter pictures are on the subject page), 03 a question answered wrong with
// its explanation, 04 the placement result (a level in words per subject), 05 a Night Battle question (no ranks, no
// names), 06 Daily 5 done, 07 "Get ready for offline" ready ✓, 08 the skill map.
//
// HONESTY (users are minors): no real names (the student is the generated pseudonym of the store set), no school, no
// wilaya, no "#1", no "best", no ratings, no player counts. Streak / XP / skill colours / placement levels are SAMPLE
// values of the one demo student. Questions, skills and chapter pictures are the real published content.

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Uint8List;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/brain/placement.dart';
import 'package:kampuslink/brain/plan_core.dart';
import 'package:kampuslink/brain/planner.dart';
import 'package:kampuslink/brain/skill_levels.dart';
import 'package:kampuslink/data/brain/brain_config.dart';
import 'package:kampuslink/data/brain/brain_plan_data.dart';
import 'package:kampuslink/data/brain/brain_plan_service.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/content/content_source.dart' show cdnBaseUrl;
import 'package:kampuslink/data/content/content_v2.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/home/art_manifest.dart';
import 'package:kampuslink/data/sync/offline_prep.dart';
import 'package:kampuslink/features/brain/brain_strings.dart';
import 'package:kampuslink/features/brain/placement_page.dart';
import 'package:kampuslink/features/brain/skill_map_page.dart';
import 'package:kampuslink/features/daily5/fhemt_frame.dart';
import 'package:kampuslink/features/home/quick_question_card.dart';
import 'package:kampuslink/features/profile/offline_prep_sheet.dart';
import 'package:kampuslink/ui/fhemt/core/core_loop.dart' show Daily5DoneView;
import 'package:kampuslink/ui/fhemt/fhemt_strings.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';

import 'package:kampuslink/features/night_battle/nb_game_page.dart' show NbGameView;

import '../test_screens/app_harness.dart' show closeHarnessApp, harnessRouter, settleApp;
import '../test_screens/nb_fixtures.dart' show nbSessionWith;
import '../test_screens/responsive_shots_test.dart' show pumpShotScreen;
import 'store_screens_test.dart';

const outDir = 'store_listing';
const statusPx = 72.0; // 24 dp at 3x
const phoneDp = 616.0; // 1848 px + 72 = 1920

const names = <String>[
  '01_home_plan',
  '02_lesson_v2_picture',
  '03_question_explanation',
  '04_placement_result',
  '05_night_battle',
  '06_daily5_done',
  '07_offline_ready',
  '08_skill_map',
];

/// Content language of a UI language: lessons are Arabic + English (French UI shows Arabic content, as the app does).
String contentLang(String lang) => lang == 'en' ? 'en' : 'ar';

// ------------------------------------------------------------------ 01 plan card

/// SAMPLE plan of the demo student: physics today, 20 minutes, review + learn + practice.
class _Plan extends BrainPlanController {
  @override
  Future<PlanCardState?> build() async => PlanCardState(
    plan: TodayPlan(
      day: 100,
      moduleId: physics,
      plan: DailyPlan(
        minutes: 20,
        short: false,
        finishS: 1200,
        blocks: [
          PlanBlock(kind: 'review', budgetS: 300),
          PlanBlock(kind: 'learn', budgetS: 600),
          PlanBlock(kind: 'practice', budgetS: 300),
        ],
        bac: const BacLine(weeks: 25, estimate: true),
      ),
      computedAtMs: 0,
    ),
    chosenMinutes: 20,
    doneToday: false,
    extrasToday: 0,
    placementOffer: false,
    bacEstimate: true,
  );

  @override
  Future<void> ensure({bool force = false, Duration stale = const Duration(minutes: 30)}) async {}

  @override
  Future<void> refresh() async {}
}

// ------------------------------------------------------------------ 02 Content V2 (same fake server as v2_study_shots)

const _cdnOut = 'C:/kampuslink-content/_cdn_out/';
const _chem = 3003;

Future<Uint8List?> _artLoader(String url) async {
  if (!url.startsWith(cdnBaseUrl)) return null;
  final f = File('$_cdnOut${url.substring(cdnBaseUrl.length)}');
  return f.existsSync() ? f.readAsBytesSync() : null;
}

final _v2 = jsonDecode(File('test_screens/fixtures/content_v2_3003.json').readAsStringSync()) as Map<String, dynamic>;

ContentV2Call _v2Server() {
  final chapters = (_v2['chapters'] as List).cast<Map<String, dynamic>>();
  return (module, chapter) async {
    if (module == null) {
      return {
        'enabled': true,
        'tester': true,
        'modules': {
          '$_chem': {
            'rev': 1,
            'state': 'live',
            'exams': false,
            'chapters': [
              for (final c in chapters)
                {'ref': c['ref'], 'number': c['number'], 'title': c['title'], 'lessons': (c['lessons'] as List).length},
            ],
          },
        },
      };
    }
    final c = chapters.firstWhere((c) => c['ref'] == chapter);
    return {
      'enabled': true,
      'module_id': module,
      'rev': 1,
      'chapter': chapter,
      'lessons': c['lessons'],
      'items': const [],
      'skills': const [],
    };
  };
}

/// Chemistry (3003) on the phone in V1 too (as on a real phone: V2 sits on top of the V1 module).
Future<void> _addChemV1(WidgetTester t, AppDatabase db) => t.runAsync(
  () => BundleImporter(db).importBundle({
    'schema_version': 2,
    'module': {'id': _chem, 'name': 'الكيمياء', 'semester': 1},
    'version': 1,
    'languages': ['ar'],
    'lessons': [
      {
        'id': 523,
        'position': 101,
        'unit': {'number': 1, 'title': 'V1'},
        'i18n': {
          'ar': {
            'title': 'V1',
            'blocks': [
              {'id': 'b1', 'type': 'paragraph', 'text': 'V1'},
            ],
          },
        },
      },
    ],
    'resources': const [],
    'glossary': const [],
  }),
);

// ------------------------------------------------------------------ 03 the real question

/// Chemistry 3003 chapter 1, q_002 (real published item, 2023 official answer): role of the sulfuric acid.
/// The student picks "A catalyst" (option 0 = the common mistake, MC-CHEM-005).
Map<String, dynamic> _q002(String lang) {
  Map<String, dynamic>? find(Object? n) {
    if (n is Map) {
      if (n['ref'] == 'q_002' && n['i18n'] is Map) return n.cast<String, dynamic>();
      for (final v in n.values) {
        if (find(v) case final f?) return f;
      }
    } else if (n is List) {
      for (final v in n) {
        if (find(v) case final f?) return f;
      }
    }
    return null;
  }

  if (find(_v2) case final q?) {
    return {...(q['i18n'] as Map)[contentLang(lang)] as Map<String, dynamic>, 'correct': q['correct_index']};
  }
  throw StateError('q_002 not in the fixture');
}

// ------------------------------------------------------------------ 04 placement

/// The SE subjects of the level check. Questions never show on the result (only words per subject).
List<PlacementSubject> _placementSubjects() => [
  for (final (key, coef, module) in [('maths', 5, 3004), ('physics', 5, 3002), ('svt', 6, 3001)])
    PlacementSubject(key, coef, [module], [
      for (var i = 0; i < 12; i++)
        PlacementQuestion(id: '$key:$i', cluster: 'c${i % 3}', difficulty: 1 + i % 3, data: {
          'prompt': {'ar': 'سؤال ${i + 1}', 'en': 'Question ${i + 1}'},
          'options': [
            {'ar': 'صحيح', 'en': 'right'},
            {'ar': 'خطأ', 'en': 'wrong'},
          ],
          'correct_index': 0,
        }),
    ]),
];

/// SAMPLE answers of the demo student: maths all right, physics half, SVT mostly wrong -> 3 different words.
bool _placementRight(String id, int n) => switch (id.split(':').first) {
  'maths' => true,
  'physics' => n.isEven,
  _ => n % 4 == 0,
};

// ------------------------------------------------------------------ 07 offline

// ------------------------------------------------------------------ 05 Night Battle

/// A Night Battle question while it is open (founder 21 Dec: no rank, no "Top 10", no names, no player count).
/// The same real-style maths question as the store set's board.
Widget nbQuestion() {
  final server = DateTime.utc(2026, 12, 17, 19, 40).millisecondsSinceEpoch;
  return NbGameView(
    session: nbSessionWith([
      {
        't': 'q', 'i': 7, 'n': 20, 'round': 'core', 'kind': 'concept',
        'text': r'احسب نهاية الدالة \(f(x)=\frac{2x+1}{x-3}\) عندما يؤول \(x\) إلى \(+\infty\)',
        'opts': [r'\(2\)', r'\(0\)', r'\(+\infty\)', r'\(-\frac{1}{3}\)'],
        'read_ms': 4000, 'ans_ms': 15000, 't_open': server - 2000, 'bac': null,
      },
    ]),
  );
}

// ------------------------------------------------------------------ 08 skill map

/// Real chemistry skills (C:\kampuslink-content\v2\skills\3003), SAMPLE colours of the demo student.
List<SkillGroup> _skillGroups(String lang) {
  const levels = [
    SkillLevel.solid, SkillLevel.solid, SkillLevel.gettingThere, SkillLevel.learning, SkillLevel.learning,
    SkillLevel.newSkill, SkillLevel.newSkill, SkillLevel.newSkill, SkillLevel.newSkill, SkillLevel.newSkill,
  ];
  final out = <SkillGroup>[];
  var k = 0;
  for (final ch in ['chapter_01', 'chapter_02']) {
    final f = File('C:/kampuslink-content/v2/skills/3003/$ch.json');
    if (!f.existsSync()) continue;
    final d = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    String pick(Object? m) => m is Map ? '${m[lang] ?? m['en']}' : '';
    final skills = (d['skills'] as List).cast<Map<String, dynamic>>().take(6).toList();
    out.add(SkillGroup(pick(d['chapter_short_title']), [
      for (var i = 0; i < skills.length; i++)
        SkillDot(
          pick(skills[i]['name']),
          k < levels.length ? levels[k++] : SkillLevel.newSkill,
          ready: ch == 'chapter_01' && i == 5,
        ),
    ]));
  }
  return out;
}

// ------------------------------------------------------------------ helpers

Future<void> _rawShot(WidgetTester t, String name) async {
  await t.pump();
  await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('../build/listing_raw/$name.png'));
}

Future<void> _done(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 3));
}

String _n(int i) => (i + 1).toString().padLeft(2, '0');

void main() {
  setUpAll(loadStoreFonts);
  setUp(() => storePhoneHeight = phoneDp);

  for (final lang in langs) {
    testWidgets('listing raw 01 home plan $lang', (t) async {
      final db = await storeApp(t, lang, start: '/home', extra: [
        brainEnabledProvider.overrideWithValue(true),
        brainPlanProvider.overrideWith(_Plan.new),
      ]);
      await storeSettle(t, n: 12);
      await _rawShot(t, '01_$lang');
      await storeCloseApp(t, db);
    });

    testWidgets('listing raw 02 v2 subject page $lang', (t) async {
      final manifestFile = File('${_cdnOut}v2/art/manifest.json');
      final manifest = manifestFile.existsSync()
          ? ArtManifest.fromJson(jsonDecode(manifestFile.readAsStringSync()), v2: true)
          : ArtManifest.empty;
      final (AppDatabase db, hang) = await pumpShotScreen(
        t,
        'home',
        const Size(360, phoneDp),
        lang,
        nbTonight: false,
        extra: [
          artManifestProvider.overrideWith((ref) async => manifest),
          artLoaderProvider.overrideWithValue(_artLoader),
          contentV2EnabledProvider.overrideWithValue(true),
          contentV2CallProvider.overrideWithValue(_v2Server()),
        ],
      );
      await _addChemV1(t, db);
      t.view.physicalSize = const Size(360, phoneDp) * rawDpr;
      t.view.devicePixelRatio = rawDpr;
      harnessRouter(t).go('/modules/$_chem');
      await settleApp(t, n: 12);
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
        await t.pump(const Duration(milliseconds: 300));
      }
      await _rawShot(t, '02_$lang');
      await closeHarnessApp(t, db: db, hang: hang);
    });

    testWidgets('listing raw 03 question explanation $lang', (t) async {
      final q = _q002(lang);
      final fc = FhemtColors.light;
      await storeView(
        t,
        lang,
        FhemtFrame(
          child: Builder(
            builder: (context) => Scaffold(
              appBar: AppBar(title: Text(FhemtStrings.of(context).subjectName(FSubject.chemistry))),
              body: QuickQuestionCard(
                prompt: q['prompt'] as String,
                options: (q['options'] as List).cast<String>(),
                correctIndex: q['correct'] as int,
                explanation: q['explanation'] as String,
                language: contentLang(lang),
                moduleName: FhemtStrings.of(context).subjectName(FSubject.chemistry),
                accent: fc.subject(FSubject.chemistry),
                onAnswered: (_) {},
              ),
            ),
          ),
        ),
        page: true,
        wait: 6,
      );
      await t.tap(find.byKey(const ValueKey<String>('option-0')));
      await storeFrames(t, 12);
      await _rawShot(t, '03_$lang');
      await _done(t);
    });

    testWidgets('listing raw 04 placement result $lang', (t) async {
      await storePage(t, lang, FhemtFrame(child: Scaffold(body: SafeArea(child: PlacementPage(subjectsOverride: _placementSubjects())))), wait: 6);
      await t.tap(find.byKey(const ValueKey('placement-start')));
      await storeFrames(t, 6);
      final seen = <String, int>{};
      for (var step = 0; step < 80; step++) {
        if (find.byKey(const ValueKey('placement-result')).evaluate().isNotEmpty) break;
        final card = find.byWidgetPredicate((w) => w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('placement-q-'));
        if (card.evaluate().isEmpty) {
          await storeFrames(t, 3);
          continue;
        }
        final id = (t.widget(card.first).key! as ValueKey<String>).value.substring('placement-q-'.length);
        final subject = id.split(':').first;
        final n = seen[subject] = (seen[subject] ?? 0) + 1;
        await t.tap(find.byKey(ValueKey<String>(_placementRight(id, n) ? 'option-0' : 'option-1')));
        await storeFrames(t, 4);
        await t.tap(find.byKey(const ValueKey('placement-next')));
        await storeFrames(t, 4);
      }
      expect(find.byKey(const ValueKey('placement-result')), findsOneWidget);
      await storeFrames(t, 20);
      await _rawShot(t, '04_$lang');
      await _done(t);
    });

    testWidgets('listing raw 05 night battle $lang', (t) async {
      await storeView(t, lang, nbQuestion(), page: true, wait: 8);
      await _rawShot(t, '05_$lang');
      await _done(t);
    });

    testWidgets('listing raw 06 daily5 done $lang', (t) async {
      await storeView(t, lang, const Daily5DoneView(score: 5, streakBefore: 6, onHome: _noop), wait: 4);
      await storeFrames(t, 8); // the count-up and the burst half way
      await _rawShot(t, '06_$lang');
      await _done(t);
    });

    testWidgets('listing raw 07 offline ready $lang', (t) async {
      final db = await storeApp(
        t,
        lang,
        start: '/profile',
        // the size line needs a real estimate (lesson sizes from the server): left out of the picture rather than
        // showing a made-up number (a step list that cannot be read = no size line, as on a phone that cannot ask)
        extra: [offlinePrepStepsProvider.overrideWith((ref) => throw StateError('no size in the picture'))],
        extraPrefs: {offlinePrepReadyKey: DateTime.now().toIso8601String()},
      );
      await storeSettle(t, n: 6);
      final ctx = t.element(find.byType(Scaffold).first);
      // ignore: unawaited_futures
      showOfflinePrepSheet(ctx);
      await storeSettle(t, n: 8);
      expect(find.byKey(const ValueKey('offline-prep-ready')), findsOneWidget);
      await _rawShot(t, '07_$lang');
      await storeCloseApp(t, db);
    });

    testWidgets('listing raw 08 skill map $lang', (t) async {
      await storeView(
        t,
        lang,
        FhemtFrame(
          child: Builder(
            builder: (context) => Scaffold(
              appBar: AppBar(title: Text(BrainStrings.of(context).skillMap)),
              body: SkillMapView(groups: _skillGroups(lang), onLevelCheck: _noop),
            ),
          ),
        ),
        page: true,
      );
      await _rawShot(t, '08_$lang');
      await _done(t);
    });
  }

  // ---------------------------------------------------------------- the phone picture 1080x1920
  for (final lang in langs) {
    for (var i = 0; i < names.length; i++) {
      testWidgets('listing ${names[i]} $lang', (t) async {
        final raw = File('build/listing_raw/${_n(i)}_$lang.png');
        if (!raw.existsSync()) {
          markTestSkipped('no raw picture (run with --update-goldens)');
          return;
        }
        final bytes = raw.readAsBytesSync();
        final image = (await t.runAsync(() async {
          final codec = await ui.instantiateImageCodec(bytes);
          return (await codec.getNextFrame()).image;
        }))!;
        final top = (await t.runAsync(() => image.toByteData()))!;
        // the status bar takes the colour of the screen's first row (middle pixel)
        final o = (image.width ~/ 2) * 4;
        final bar = Color.fromARGB(255, top.getUint8(o), top.getUint8(o + 1), top.getUint8(o + 2));
        t.view.physicalSize = const Size(1080, 1920);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(PhoneShot(shot: image, bar: bar));
        await t.pump();
        await expectLater(find.byType(PhoneShot), matchesGoldenFile('../$outDir/$lang/${names[i]}.png'));
      });
    }
  }

  // ---------------------------------------------------------------- feature graphic 1024x500
  for (final lang in langs) {
    testWidgets('listing feature graphic $lang', (t) async {
      t.view.physicalSize = const Size(1024, 500);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(FeatureGraphic(lang: lang));
      await t.pump();
      await expectLater(find.byType(FeatureGraphic), matchesGoldenFile('../$outDir/feature_graphic_$lang.png'));
    });
  }
}

void _noop() {}

/// 1080x1920: a plain Android status bar (10:00, Wi-Fi, signal, full battery, no notification icons) + the screen.
class PhoneShot extends StatelessWidget {
  const PhoneShot({super.key, required this.shot, required this.bar});

  final ui.Image shot;
  final Color bar;

  @override
  Widget build(BuildContext context) {
    final ink = bar.computeLuminance() > 0.45 ? const Color(0xFF1B1B1F) : Colors.white;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: bar,
        child: Column(
          children: [
            SizedBox(
              height: statusPx,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 48),
                child: Row(
                  children: [
                    Text('10:00',
                        style: TextStyle(fontFamily: 'NotoSans', fontSize: 38, fontWeight: FontWeight.w500, color: ink)),
                    const Spacer(),
                    Icon(Icons.wifi_rounded, size: 42, color: ink),
                    const SizedBox(width: 14),
                    Icon(Icons.signal_cellular_alt_rounded, size: 42, color: ink),
                    const SizedBox(width: 14),
                    Icon(Icons.battery_full_rounded, size: 44, color: ink),
                  ],
                ),
              ),
            ),
            Expanded(child: RawImage(image: shot, fit: BoxFit.fill, filterQuality: FilterQuality.high)),
          ],
        ),
      ),
    );
  }
}
