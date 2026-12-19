import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/video/video_history.dart';
import 'package:kampuslink/data/video/video_models.dart';
import 'package:kampuslink/data/video/video_recommender.dart';

VideoItem v(
  String id, {
  int m = 3013,
  VideoKind kind = VideoKind.skill,
  int? ch,
  String? skill,
  String? mc,
  String style = 'board',
  double bac = 0,
}) => VideoItem(
  id: id,
  moduleId: m,
  kind: kind,
  hd: 'v2/video/f/$id/720.mp4',
  chapter: ch,
  skill: skill,
  misconception: mc,
  style: style,
  bac: bac,
);

List<String> ids(List<VideoItem> l) => [for (final x in l) x.id];

void main() {
  const off = RecoContext(brainOn: false, today: 1000);

  group('brain off: chapter order + bac + unseen', () {
    test('chapter order first, then bac frequency', () {
      final pool = [
        v('c3', ch: 3, m: 1, style: 'a'),
        v('c1', ch: 1, m: 2, style: 'b'),
        v('c2lo', ch: 2, m: 3, style: 'c', bac: 0.1),
        v('c2hi', ch: 2, m: 4, style: 'd', bac: 0.9),
      ];
      expect(ids(recommendVideos(pool: pool, history: VideoHistory.empty, ctx: off)), ['c1', 'c2hi', 'c2lo', 'c3']);
    });

    test('mistake videos never come in Reels with the brain off', () {
      final pool = [v('m1', kind: VideoKind.mistake, mc: 'mcA'), v('s1', ch: 1)];
      expect(ids(recommendVideos(pool: pool, history: VideoHistory.empty, ctx: off)), ['s1']);
    });

    test('unseen first; a finished video goes to the back', () {
      final pool = [v('a', ch: 1, m: 1), v('b', ch: 1, m: 2, style: 'x')];
      final h = VideoHistory.empty.put('a', const VideoSeen(starts: 1, completes: 1));
      expect(ids(recommendVideos(pool: pool, history: h, ctx: off)), ['b', 'a']);
    });

    test('a skip under 2 s lowers the item', () {
      final pool = [v('a', ch: 1, m: 1, bac: 0.9), v('b', ch: 1, m: 2, style: 'x', bac: 0.1)];
      expect(ids(recommendVideos(pool: pool, history: VideoHistory.empty, ctx: off)).first, 'a');
      final h = VideoHistory.empty.put('a', const VideoSeen(starts: 1, quickSkips: 1));
      expect(ids(recommendVideos(pool: pool, history: h, ctx: off)).first, 'b');
    });
  });

  group('brain on: misconceptions -> weak -> plan -> chapter', () {
    test('the order of the tiers', () {
      final ctx = RecoContext(
        brainOn: true,
        today: 1000,
        misconceptionDays: const {'mcA': [998]},
        weakSkills: const {'weak'},
        planSkills: const {'plan'},
        currentChapter: const {5: 4},
      );
      final pool = [
        v('chapter', m: 5, ch: 4, style: 's1'),
        v('plan', m: 4, skill: 'plan', style: 's2'),
        v('other', m: 6, ch: 9, style: 's3'),
        v('weak', m: 3, skill: 'weak', style: 's4'),
        v('mistake', m: 2, kind: VideoKind.mistake, mc: 'mcA', style: 's5'),
        v('next', m: 7, ch: 5, style: 's6'),
      ];
      final got = ids(recommendVideos(pool: pool, history: VideoHistory.empty, ctx: ctx));
      expect(got, ['mistake', 'weak', 'plan', 'chapter', 'next', 'other']);
    });

    test('mistake video: only after 7 days and only if the mistake came back', () {
      final mistake = v('m', kind: VideoKind.mistake, mc: 'mcA');
      RecoContext ctx(int today, List<int> days) =>
          RecoContext(brainOn: true, today: today, misconceptionDays: {'mcA': days});
      const shownDay10 = VideoSeen(starts: 1, completes: 1, mistakeShownDay: 10);
      // never shown + a recent mistake: yes; an old mistake only: no
      expect(mistakeEligible(mistake, const VideoSeen(), ctx(12, [11])), isTrue);
      expect(mistakeEligible(mistake, const VideoSeen(), ctx(30, [11])), isFalse);
      // shown on day 10: not before day 17
      expect(mistakeEligible(mistake, shownDay10, ctx(15, [14])), isFalse);
      // day 17, but no mistake after day 10: no
      expect(mistakeEligible(mistake, shownDay10, ctx(17, [9, 10])), isFalse);
      // day 17 and the mistake repeated on day 12: yes
      expect(mistakeEligible(mistake, shownDay10, ctx(17, [9, 12])), isTrue);
    });
  });

  group('rules', () {
    test('never 3 of one subject in a row (while another subject is left)', () {
      final pool = [
        for (var i = 0; i < 6; i++) v('a$i', m: 1, ch: 1, style: 's$i', bac: 0.9),
        for (var i = 0; i < 3; i++) v('b$i', m: 2, ch: 1, style: 't$i', bac: 0.1),
      ];
      final out = recommendVideos(pool: pool, history: VideoHistory.empty, ctx: off);
      for (var i = 2; i < 7; i++) {
        final three = {out[i - 2].moduleId, out[i - 1].moduleId, out[i].moduleId};
        expect(three.length, greaterThan(1), reason: 'positions ${i - 2}..$i: ${ids(out)}');
      }
    });

    test('styles rotate when the scores are close', () {
      final pool = [
        v('b1', m: 1, ch: 1, style: 'board', bac: 0.50),
        v('b2', m: 2, ch: 1, style: 'board', bac: 0.49),
        v('x1', m: 3, ch: 1, style: 'anim', bac: 0.40),
      ];
      expect(ids(recommendVideos(pool: pool, history: VideoHistory.empty, ctx: off)), ['b1', 'x1', 'b2']);
    });

    test('about 1 in 8 is a discover from another subject', () {
      // subject 1 is strong (current chapter), subject 2 weak; 3 subjects in the stream
      final ctx = const RecoContext(brainOn: false, today: 1000, currentChapter: {1: 1, 2: 1});
      final pool = [
        for (var i = 0; i < 10; i++) v('a$i', m: 1, ch: 1, style: 's${i % 3}', bac: 0.9),
        for (var i = 0; i < 10; i++) v('b$i', m: 2, ch: 1, style: 's${(i + 1) % 3}', bac: 0.8),
        for (var i = 0; i < 3; i++) v('c$i', m: 3, ch: 9, style: 'x'),
      ];
      final out = recommendVideos(pool: pool, history: VideoHistory.empty, ctx: ctx, count: 16);
      expect(out[7].moduleId, 3, reason: ids(out).join(' '));
      expect(out[15].moduleId, 3, reason: ids(out).join(' '));
      expect(out.take(7).where((x) => x.moduleId == 3), isEmpty);
    });

    test('same inputs, same order (stable)', () {
      final pool = [for (var i = 0; i < 12; i++) v('v$i', m: 1 + i % 3, ch: 1 + i % 4, style: 's${i % 2}')];
      final a = recommendVideos(pool: pool, history: VideoHistory.empty, ctx: off);
      final b = recommendVideos(pool: pool.reversed.toList(), history: VideoHistory.empty, ctx: off);
      expect(ids(a), ids(b));
      expect(a.length, 12);
    });
  });

  test('history keeps at most 600 videos (oldest go)', () {
    var h = VideoHistory.empty;
    for (var i = 0; i < 605; i++) {
      h = h.put('v$i', VideoSeen(starts: 1, lastMs: i));
    }
    expect(h.items.length, VideoHistory.maxEntries);
    expect(h.items.containsKey('v0'), isFalse);
    expect(VideoHistory.decode(h.encode()).items.length, VideoHistory.maxEntries);
  });
}
