"""video_sound.py with the real ffmpeg on small videos that ffmpeg draws itself (nothing downloaded, nothing sent)."""
import sys
import unittest
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import tempfile  # noqa: E402

import video_sound as S  # noqa: E402

try:
    S.find_ffmpeg()
    TOOL = True
except S.NoTool:
    TOOL = False


def heard(data):
    with tempfile.TemporaryDirectory() as t:
        p = Path(t) / 'v.mp4'
        p.write_bytes(data)
        return S.listen(p)


@unittest.skipUnless(TOOL, 'no ffmpeg here')
class RealFfmpeg(unittest.TestCase):
    def good(self, data, seconds):
        a = heard(data)
        self.assertEqual(S.problem(a), '')
        self.assertAlmostEqual(a['seconds'], seconds, delta=.15)
        self.assertLess(a['peak'], 0)
        return a

    def test_no_track_and_a_silent_track_both_get_music(self):
        for sound in ('', 'anullsrc'):
            raw = S.test_video(sound)
            self.assertTrue(S.is_silent(raw))
            self.good(S.make(raw, 'FH-A01'), 3)

    def test_effects_with_long_gaps_get_music_under_them(self):
        raw = S.test_video("aevalsrc='0.5*sin(2*PI*600*t)*lt(t,0.4)':s=48000", 4)
        self.assertIn('silent for', S.problem(heard(raw)))
        self.good(S.make(raw, 'T-A1'), 4)

    def test_a_long_video_has_music_to_the_end(self):
        self.good(S.make(S.test_video('anullsrc', 45), 'T-B2'), 45)

    def test_a_good_video_is_sent_as_it_is(self):
        raw = S.make(S.test_video('anullsrc'), 'FH-A01')
        self.assertEqual(S.make(raw, 'FH-A01'), raw)

    def test_broken_file_wide_video_and_too_big(self):
        for data in (b'', b'not a video', S.test_video('anullsrc')[:3000], S.test_video('anullsrc', size='480x270')):
            with self.assertRaises(S.SilentVideo):
                S.make(data, 'FH-A01')
        with mock.patch.object(S, 'MAX_BYTES', 100), self.assertRaises(S.SilentVideo):
            S.make(S.test_video('anullsrc'), 'FH-A01')

    def test_music_missing_is_not_the_fault_of_the_video(self):
        S.self_check()
        with mock.patch.object(S, 'SOUND', Path('nowhere')), self.assertRaises(S.NoTool):
            S.self_check()


class Rules(unittest.TestCase):
    OK = {'track': True, 'lufs': -15.0, 'gap': 0.0, 'width': 1080, 'height': 1920}

    def test_problem(self):
        self.assertEqual(S.problem(self.OK), '')
        for change, word in (({'track': False}, 'no sound track'), ({'lufs': None}, 'silent'), ({'gap': 4.0}, 'silent for 4'),
                             ({'lufs': -25.0}, 'quiet'), ({'lufs': -8.0}, 'loud'), ({'height': 1080}, 'upright')):
            self.assertIn(word, S.problem({**self.OK, **change}))

    def test_music_is_ours_stable_and_changes_between_neighbours(self):
        self.assertEqual(S.music_for('FH-A05'), S.music_for('FH-A05'))
        self.assertNotEqual(S.music_for('FH-A05'), S.music_for('FH-A06'))
        self.assertGreaterEqual(len(list(S.SOUND.glob('music_*.m4a'))), 4)
        for f in ('fx_FH-A', 'fx_FH-B', 'fx_FH-C'):
            self.assertTrue((S.SOUND / f'{f}.m4a').exists())

    def test_no_tool_is_installed_outside_github(self):
        calls = []
        with mock.patch.object(S, '_found', None), mock.patch.object(S, 'works', return_value=False):
            with self.assertRaises(S.NoTool):
                S.find_ffmpeg(run=lambda *a, **k: calls.append(a), on_github=False)
            self.assertEqual(calls, [])
            with self.assertRaises(S.NoTool):
                S.find_ffmpeg(run=lambda *a, **k: calls.append(a), on_github=True)
            self.assertEqual(len(calls), 3)  # pip, apt, apt after an update


if __name__ == '__main__':
    unittest.main()
