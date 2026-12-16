import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/content/content_v2.dart';
import 'package:kampuslink/data/home/art_manifest.dart';

void main() {
  group('Content V2 flag', () {
    test('a release build never reads V2', () {
      expect(contentV2Enabled(release: true, define: true), isFalse);
      expect(contentV2Enabled(release: true, define: false), isFalse);
      // the founder's test build: release + FHEMT_CONTENT_V2_RELEASE=true
      expect(contentV2Enabled(release: true, define: true, releaseDefine: true), isTrue);
      expect(contentV2Enabled(release: true, define: false, releaseDefine: true), isFalse);
    });
    test('debug build: on, unless turned off by --dart-define', () {
      expect(contentV2Enabled(release: false, define: true), isTrue);
      expect(contentV2Enabled(release: false, define: false), isFalse);
    });
    test('flag off = no server call at all', () async {
      final c = ProviderContainer(overrides: [
        contentV2EnabledProvider.overrideWithValue(false),
      ]);
      addTearDown(c.dispose);
      expect(c.read(contentV2CallProvider), isNull);
      expect(await c.read(contentV2ModulesProvider.future), isEmpty);
    });
    test('flag on: modules come from get_my_content_v2', () async {
      final calls = <(int?, String?)>[];
      final c = ProviderContainer(overrides: [
        contentV2EnabledProvider.overrideWithValue(true),
        contentV2CallProvider.overrideWithValue((m, ch) async {
          calls.add((m, ch));
          return {
            'enabled': true,
            'modules': {
              '3015': {
                'rev': 2,
                'exams': true,
                'chapters': [
                  {'ref': 'chapter_01', 'number': 1, 'lessons': 6},
                ],
              },
              'x': {'rev': 1},
            },
          };
        }),
      ]);
      addTearDown(c.dispose);
      final mods = await c.read(contentV2ModulesProvider.future);
      expect(calls, [(null, null)]);
      expect(mods.single.id, 3015);
      expect(mods.single.hasExams, isTrue);
      expect(mods.single.chapters.single.ref, 'chapter_01');
      expect(mods.single.chapters.single.lessons, 6);
    });
    test('a normal student (enabled false) gets nothing', () {
      expect(parseV2Modules({'enabled': false}), isEmpty);
      expect(parseV2Modules(null), isEmpty);
    });
  });

  group('V2 pictures', () {
    const v2 = {
      'chapters': {
        '3004-ch2': {
          'tint': '#26409E',
          'square': 'v2/art/math/math_ch02_square_full.0123456789ab.webp',
          'wide': 'v1/art/math/x.svg', // wrong place for V2: skipped
          'tall': 'https://evil.example/x.webp', // outside: skipped
        },
      },
    };
    test('V2 manifest accepts only v2/art/*.webp', () {
      final m = ArtManifest.fromJson(v2, v2: true);
      final e = m['3004-ch2']!;
      expect(e.files.keys, [ArtShape.square]);
      expect(isBitmapArt(e.url(ArtShape.square)), isTrue);
    });
    test('the V1 parser (release path) still refuses WebP and v2/ paths', () {
      final m = ArtManifest.fromJson(v2);
      expect(m['3004-ch2']!.files.keys, [ArtShape.wide]);
      expect(validArtPath('v2/art/math/a.webp'), isFalse);
      expect(validV2ArtPath('v2/art/../v1/a.webp'), isFalse);
    });
    test('V2 entries win over V1, V1-only chapters stay', () {
      final v1 = ArtManifest.fromJson({
        'chapters': {
          '3004-ch2': {'square': 'v1/art/a.svg'},
          '3001-ch1': {'square': 'v1/art/b.svg'},
        },
      });
      final both = v1.overlaid(ArtManifest.fromJson(v2, v2: true));
      expect(both['3004-ch2']!.files[ArtShape.square], endsWith('.webp'));
      expect(both['3001-ch1']!.files[ArtShape.square], 'v1/art/b.svg');
      expect(identical(v1.overlaid(ArtManifest.empty), v1), isTrue);
    });
  });
}
