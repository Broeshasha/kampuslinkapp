// Pictures of difficult verses of module 3028 with the Quran font
// (docs/claude/QURAN_FONT.md). Compare with reference_*.png, made from the
// same words with the King Fahd Complex font.
//
//   flutter test test_screens/quran_font_shots_test.dart --update-goldens \
//     --dart-define=SHOT_OUT=C:/kampuslink-quran/docs/claude/quran_font

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/render/lesson_view.dart';

import 'shot_env.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(
      Future.value(
        ByteData.sublistView(File('assets/fonts/$f').readAsBytesSync()),
      ),
    );
  }
  await l.load();
}

void main() {
  final verses =
      ((jsonDecode(
                    File(
                      'test_screens/fixtures/quran_verses.json',
                    ).readAsStringSync(),
                  )
                  as Map<String, dynamic>)['verses']
              as List)
          .cast<Map<String, dynamic>>();

  setUpAll(() async {
    await _font('Cairo', [
      'Cairo-Regular.ttf',
      'Cairo-SemiBold.ttf',
      'Cairo-Bold.ttf',
    ]);
    await _font('NotoSans', ['NotoSans-Regular.ttf']);
    await _font('ScheherazadeNew', ['ScheherazadeNew-Regular.ttf']);
  });

  Future<void> shot(
    WidgetTester tester,
    String name,
    List<Map<String, dynamic>> part, {
    bool dark = false,
    double text = 1,
  }) async {
    if (!autoUpdateGoldenFiles) return;
    tester.view.physicalSize = const Size(412 * 2, 1100 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: dark ? AppTheme.dark : AppTheme.light,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: Scaffold(
          body: LessonView(
            language: 'ar',
            blocks: [
              for (final v in part)
                {
                  'id': v['name'],
                  'type': 'paragraph',
                  'content':
                      '\u0642\u0627\u0644 \u062A\u0639\u0627\u0644\u0649: '
                      '{${v['text']} (1)} [${v['name']}]',
                },
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile(
        '${shotDir('../docs/claude/quran_font')}/${shotPrefix}app_$name.png',
      ),
    );
  }

  testWidgets('verses 1', (t) => shot(t, 'light_1', verses.take(6).toList()));
  testWidgets('verses 2', (t) => shot(t, 'light_2', verses.skip(6).toList()));
  testWidgets(
    'dark',
    (t) => shot(t, 'dark', verses.take(6).toList(), dark: true),
  );
  testWidgets(
    'big text',
    (t) => shot(t, 'big_text', verses.take(4).toList(), text: 1.6),
  );
}
