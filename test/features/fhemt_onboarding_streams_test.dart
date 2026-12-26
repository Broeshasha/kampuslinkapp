// The bac streams come from the server only (get_onboarding_options):
// onboarding and "change my stream" follow it without a new build.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/errors/result.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/brain/brain_plan_data.dart' show brainSubjectOf;
import 'package:kampuslink/data/catalog/catalog.dart';
import 'package:kampuslink/data/core_loop/core_loop_repository.dart';
import 'package:kampuslink/data/core_loop/daily5_progress.dart' show bacStreamProvider;
import 'package:kampuslink/data/profile/offers.dart';
import 'package:kampuslink/data/profile/study_level.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/remote/kampus_api.dart';
import 'package:kampuslink/features/onboarding/fhemt_onboarding.dart';
import 'package:kampuslink/features/onboarding/stream_sheets.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/core/core_loop.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart' show FSubject, subjectForModule;
import 'package:shared_preferences/shared_preferences.dart';

const _names = {
  'SE': ('علوم تجريبية', 'Sciences expérimentales', 'Experimental sciences', 'science'),
  'M': ('رياضيات', 'Mathématiques', 'Mathematics', 'math'),
  'MTM': ('تقني رياضي', 'Techniques mathématiques', 'Technical mathematics', 'tools'),
  'GE': ('تسيير واقتصاد', 'Gestion et économie', 'Management and economics', 'trending'),
  'LP': ('آداب وفلسفة', 'Lettres et philosophie', 'Letters and philosophy', 'book'),
  'LE': ('لغات أجنبية', 'Langues étrangères', 'Foreign languages', 'languages'),
  // a stream no build has ever heard of, with an unknown icon
  'XX': ('شعبة جديدة', 'Filière nouvelle', 'New stream', 'rocket_9000'),
};

Map<String, dynamic> _answer(Set<String> open, {List<String>? order, bool icons = true, Set<String>? waiting}) => {
  'bac': {
    'streams': [
      for (final c in order ?? _names.keys)
        {
          'code': c,
          'id': 70 + _names.keys.toList().indexOf(c),
          'name': 'db $c',
          'name_i18n': {'ar': _names[c]!.$1, 'fr': _names[c]!.$2, 'en': _names[c]!.$3},
          'active': open.contains(c),
          if (icons) 'icon': _names[c]!.$4,
          if (waiting != null) 'waiting': waiting.contains(c),
        },
    ],
    'years': [
      {'year': '3AS', 'position': 1},
    ],
  },
};

class _Server implements KampusApi {
  Map<String, dynamic>? answer;
  Object? refuse;
  int asked = 0;
  final saved = <String>[];

  @override
  Future<Map<String, dynamic>> getOnboardingOptions() async {
    asked++;
    return answer ?? (throw Exception('offline'));
  }

  @override
  Future<List<String>> suggestUsernames() async => ['swift_comet42', 'calm_prism07', 'bold_atom11'];

  @override
  Future<Map<String, dynamic>> setBacProfile({
    required String stream,
    required String year,
    required int? wilaya,
    required String language,
    String? username,
  }) async {
    if (refuse case final e?) throw e;
    saved.add('$stream $year $username');
    return {};
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Waitlist implements StudiesApi {
  final joined = <int?>[];
  @override
  Future<void> joinWaitlist({int? specialityId, String? specialityText, String? year, int? universityId}) async =>
      joined.add(specialityId);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Level extends StudyLevelController {
  @override
  StudyLevel build() => const StudyLevel();
  @override
  Future<Result<void>> save(String year, int? semester, {bool bac = false}) async => const Ok(null);
}

class _Loop implements CoreLoopRepository {
  final files = <String>[];
  @override
  Future<void> prefetchFirstMatch(Iterable<String> streams) async => files.addAll(streams);
  @override
  Future<List<GameQuestion>?> loadFirstMatch(String stream, String lang) async {
    files.add('match $stream');
    return null; // no files for this stream yet
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late _Server server;
  late _Waitlist waitlist;
  late _Loop loop;
  late SharedPreferences prefs;
  var home = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    server = _Server();
    waitlist = _Waitlist();
    loop = _Loop();
    home = 0;
  });

  List<Override> overrides({String? mine}) => [
    sharedPrefsProvider.overrideWithValue(prefs),
    kampusApiProvider.overrideWithValue(server),
    studiesApiProvider.overrideWithValue(waitlist),
    studyLevelProvider.overrideWith(_Level.new),
    coreLoopRepositoryProvider.overrideWithValue(loop),
    if (mine != null) bacStreamProvider.overrideWithValue(mine),
  ];

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> pump(WidgetTester t, Widget home, {String lang = 'fr', String? mine, Size size = const Size(360, 780), double text = 1}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        retry: (_, _) => null,
        overrides: overrides(mine: mine),
        child: MaterialApp(
          locale: Locale(lang),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
            child: child!,
          ),
          home: home,
        ),
      ),
    );
    await settle(t);
  }

  Future<void> onboarding(WidgetTester t, {String lang = 'fr', Size size = const Size(360, 780), double text = 1}) =>
      pump(t, FhemtOnboardingFlow(onFinish: () async => home++), lang: lang, size: size, text: text);

  Finder tile(String code) => find.byKey(ValueKey('stream-$code'));
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await settle(t);
  }

  for (final code in _names.keys) {
    testWidgets('$code: open = picked and saved; closed = Soon + waiting list', (t) async {
      server.answer = _answer({code});
      await onboarding(t);
      expect(find.text('Bientôt'), findsNWidgets(_names.length - 1));
      await tap(t, tile(code));
      expect(find.byType(UsernameView), findsOneWidget);
      expect(loop.files, [code.toLowerCase()]); // only its own files
      await tap(t, find.byType(FilledButton).last);
      expect(server.saved, ['$code 3AS swift_comet42']);
      expect(loop.files.last, 'match ${code.toLowerCase()}'); // never the SE match
      expect(home, 1); // no files yet: straight to Home, no dead end

      server.answer = _answer(_names.keys.toSet()..remove(code));
      await onboarding(t);
      expect(find.text('Bientôt'), findsOneWidget);
      await tap(t, tile(code));
      expect(find.byType(UsernameView), findsNothing);
      expect(find.byType(OtherStreamsSheet), findsOneWidget);
      await tap(t, find.byType(OutlinedButton));
      expect(waitlist.joined, [70 + _names.keys.toList().indexOf(code)]);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets("the server's order, names and icons; ar, fr, en", (t) async {
    const order = ['XX', 'LE', 'SE', 'GE', 'M', 'LP', 'MTM'];
    server.answer = _answer({'XX', 'SE'}, order: order);
    for (final (i, lang) in const ['ar', 'fr', 'en'].indexed) {
      await onboarding(t, lang: lang);
      final tiles = t.widgetList<StreamChoiceTile>(find.byType(StreamChoiceTile)).toList();
      expect([for (final x in tiles) x.choice.code], order);
      for (final n in _names.values) {
        expect(find.text([n.$1, n.$2, n.$3][i]), findsOneWidget);
      }
      final icon = t.getCenter(find.descendant(of: tile('SE'), matching: find.byIcon(Icons.science_rounded)));
      expect(icon.dx < 180, lang != 'ar'); // Arabic: from the right
    }
    expect(streamLook('rocket_9000'), streamLook(null)); // unknown = neutral
  });

  testWidgets('an old server without icons still works', (t) async {
    server.answer = _answer({'SE', 'M'}, icons: false);
    await onboarding(t);
    expect(find.byType(StreamChoiceTile), findsNWidgets(7));
    await tap(t, tile('M'));
    expect(find.byType(UsernameView), findsOneWidget);
  });

  testWidgets('small screen, 7 streams, large text: no overflow, the last one can be reached', (t) async {
    server.answer = _answer({'XX'});
    for (final lang in ['ar', 'fr']) {
      await onboarding(t, lang: lang, size: const Size(320, 568), text: 2);
      expect(t.takeException(), isNull);
      await tap(t, tile('XX'));
      expect(find.byType(UsernameView), findsOneWidget);
    }
  });

  testWidgets('offline: the last saved list; none saved: Try again, never an invented list', (t) async {
    await onboarding(t);
    expect(find.byType(StreamChoiceTile), findsNothing);
    expect(find.byType(StreamsNotLoaded), findsOneWidget);
    server.answer = _answer({'GE'});
    await tap(t, find.text('Réessayer').first);
    expect(find.byType(StreamChoiceTile), findsNWidgets(7));
    server.answer = null; // the line drops, the app is opened again
    await onboarding(t);
    expect(find.byType(StreamChoiceTile), findsNWidgets(7));
    await tap(t, tile('GE'));
    expect(find.byType(UsernameView), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('waits for GE, studies SE meanwhile: the server keeps it, the app does not ask twice', (t) async {
    server.answer = _answer({'SE'}, waiting: {});
    await onboarding(t);
    server.answer = _answer({'SE'}, waiting: {'GE'}); // what it says after the tap
    await tap(t, tile('GE'));
    await tap(t, find.byType(OutlinedButton).at(2)); // M, MTM, GE
    expect(waitlist.joined, [73]);
    Navigator.of(t.element(find.byType(OtherStreamsSheet))).pop();
    await settle(t);
    expect(find.text('Bientôt · On te prévient'), findsOneWidget);
    await tap(t, tile('SE'));
    await tap(t, find.byType(FilledButton).last);
    expect(waitlist.joined, [73]);
  });

  testWidgets('"waiting" comes from the server, several at once; an open stream shows none', (t) async {
    server.answer = _answer({'SE', 'M'}, waiting: {'M', 'GE', 'XX'});
    await onboarding(t); // another phone: nothing remembered here
    expect(find.text('Bientôt · On te prévient'), findsNWidgets(2));
    expect(find.text('Bientôt'), findsNWidgets(3));
    await tap(t, tile('LP'));
    expect(find.descendant(of: find.byType(OtherStreamsSheet), matching: find.text('On te prévient')), findsNWidgets(2));
    expect(find.byType(OutlinedButton), findsNWidgets(3));
  });

  group('change my stream', () {
    Widget page() => Scaffold(
      body: Builder(
        builder: (context) => TextButton(onPressed: () => showChangeStreamSheet(context), child: const Text('open')),
      ),
    );

    testWidgets('reads the server again at each opening; saves the new one', (t) async {
      server.answer = _answer({'SE'});
      await pump(t, page(), mine: 'se');
      await tap(t, find.text('open'));
      expect(find.text('Bientôt'), findsNWidgets(6));
      expect(t.widget<FilledButton>(find.byKey(const ValueKey('stream-save'))).onPressed, isNull); // nothing changed
      Navigator.of(t.element(find.byType(ChangeStreamSheet))).pop();
      await settle(t);
      server.answer = _answer({'SE', 'XX'}); // opened on the server, same app
      await tap(t, find.text('open'));
      expect(find.text('Bientôt'), findsNWidgets(5));
      await tap(t, tile('XX'));
      expect(server.saved, isEmpty); // a tap alone changes nothing
      await tap(t, find.byKey(const ValueKey('stream-save')));
      expect(server.saved, ['XX 3AS null']); // the username stays
      expect(find.byType(ChangeStreamSheet), findsNothing);
    });

    testWidgets('no answer when saving: words, and the sheet stays', (t) async {
      server.answer = _answer({'SE', 'M'});
      server.refuse = Exception('down');
      await pump(t, page(), mine: 'se');
      await tap(t, find.text('open'));
      await tap(t, tile('M'));
      await tap(t, find.byKey(const ValueKey('stream-save')));
      expect(find.byKey(const ValueKey('stream-failed')), findsOneWidget);
      expect(find.byType(ChangeStreamSheet), findsOneWidget);
    });
  });

  test('the stream of the profile: any code, never SE instead', () {
    String? of(Object? code) {
      final c = ProviderContainer(
        overrides: [
          catalogValueProvider.overrideWithValue(Catalog.fromMap({'me': {'track': 'bac', 'bac_stream': code}})),
        ],
      );
      addTearDown(c.dispose);
      return c.read(bacStreamProvider);
    }

    expect([for (final s in _names.keys) of(s)], ['se', 'm', 'mtm', 'ge', 'lp', 'le', 'xx']);
    expect([of(null), of(''), of('../x')], [null, null, null]);
  });

  test('strange answers: no crash, no empty button', () {
    final o = OnboardingOffers.fromMap(jsonDecode('{"bac":{"streams":[{"code":""},{"code":"A1","icon":7,"name_i18n":{"ar":null}},3]}}') as Map<String, dynamic>);
    expect(o.bacStreams.single.code, 'A1');
    expect(o.bacStreams.single.label('ar'), 'A1');
    expect(o.bacStreams.single.icon, isNull);
    expect(o.bacStreams.single.active, isFalse);
  });

  test('TM and GE modules: colour of their subject, no brain files yet; an unknown module is neutral', () {
    expect(subjectForModule(3015), FSubject.maths);
    expect(subjectForModule(3023), FSubject.maths);
    expect(subjectForModule(3020), FSubject.philosophy);
    for (var id = 3015; id <= 3031; id++) {
      expect(brainSubjectOf(id), isNull);
    }
    expect(brainSubjectOf(3014), 'math');
    // LP: its own subjects and the three extras; Islamic sciences is neutral
    expect([for (final id in [3025, 3026, 3027, 3029, 3030, 3031]) subjectForModule(id)], [
      FSubject.arabic, FSubject.philosophy, FSubject.maths, FSubject.historyGeo, FSubject.english, FSubject.french,
    ]);
    expect(subjectForModule(3028), FSubject.general);
    expect(subjectForModule(3040), FSubject.general);
  });
}
