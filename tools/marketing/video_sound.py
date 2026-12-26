"""Every video that goes to the founder must have SOUND (founder, 26 Dec 2026). Used by posting.py just before a video is sent.

make(data, id) -> the video with music, or SilentVideo (it must not be sent) or NoTool (ffmpeg is missing: try again later).
  1. listen: is there a sound track, is it really heard, how loud, any long silent gap?
  2. put our own music under it (sound/music_*.m4a, made in code by sound/make_music.py: no licence needed). A cartoon with
     no sound of its own also gets our effects at the right moments. The PICTURE is copied, never encoded again.
  3. set the loudness to about -15 LUFS (TikTok, Reels, Shorts), then listen again. Only a video that passes is sent.
A video whose own sound is already full (heard all the time, good loudness) is sent as it is.

  python tools/marketing/video_sound.py check FILE.mp4 ...           # one line per video, changes nothing
  python tools/marketing/video_sound.py make FILE.mp4 OUT_FOLDER     # the video as the founder gets it
"""
from __future__ import annotations

import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
SOUND = HERE / 'sound'
TARGET, LOW, HIGH = -15.0, -16.5, -13.5  # LUFS
MAX_GAP = 1.0       # seconds without any sound
MAX_BYTES = 49_000_000  # Telegram takes 50 MB from a bot
PIP = 'imageio-ffmpeg==0.8.2'


class SilentVideo(Exception):
    """This video has no good sound (or is broken). It must not be sent. The text is safe to show."""


class NoTool(Exception):
    """The sound tool (ffmpeg) is missing on this machine. Says nothing about the video."""


_found = None


def works(exe) -> bool:
    try:
        return bool(exe) and subprocess.run([exe, '-version'], capture_output=True, timeout=60).returncode == 0
    except (OSError, subprocess.SubprocessError):
        return False


def find_ffmpeg(run=subprocess.run, on_github=None) -> str:
    """ffmpeg of the machine, else of the package imageio-ffmpeg, else (on GitHub only) installed now: pip, then apt."""
    global _found
    if _found:
        return _found

    def packaged():
        try:
            import importlib
            importlib.invalidate_caches()
            return importlib.import_module('imageio_ffmpeg').get_ffmpeg_exe()
        except Exception:
            return None
    exe = shutil.which('ffmpeg')
    if not works(exe):
        exe = packaged()
    if not works(exe) and (os.environ.get('GITHUB_ACTIONS') == 'true' if on_github is None else on_github):
        lib = tempfile.mkdtemp()
        for cmd in ([sys.executable, '-m', 'pip', 'install', '-q', '--target', lib, PIP],
                    ['sudo', 'apt-get', 'install', '-y', '-q', 'ffmpeg'],
                    ['sudo', 'sh', '-c', 'apt-get update -q && apt-get install -y -q ffmpeg']):
            try:
                run(cmd, capture_output=True, timeout=240)
            except (OSError, subprocess.SubprocessError):
                continue
            if lib not in sys.path:
                sys.path.append(lib)
            exe = shutil.which('ffmpeg') or packaged()
            if works(exe):
                break
    if not works(exe):
        raise NoTool('the sound tool (ffmpeg) could not be installed')
    _found = exe
    return exe


def ffmpeg(*args) -> str:
    try:
        r = subprocess.run([find_ffmpeg(), '-hide_banner', '-nostdin', *map(str, args)], capture_output=True, timeout=180)
    except subprocess.TimeoutExpired:
        raise SilentVideo('the sound check took too long') from None
    err = r.stderr.decode('utf-8', 'replace')
    if r.returncode != 0:
        raise SilentVideo('the video file is damaged or cannot be read')
    return err


def listen(path) -> dict:
    """What a person would hear. lufs None = nothing."""
    e = ffmpeg('-i', path, '-map', '0:v:0?', '-map', '0:a:0?', '-c:v', 'copy', '-af',
               f'silencedetect=n=-50dB:d={MAX_GAP},ebur128=framelog=quiet:peak=true', '-f', 'null', '-')
    d = re.search(r'Duration: (\d+):(\d+):([\d.]+)', e)
    size = re.search(r'Video: .*? (\d{2,5})x(\d{2,5})', e)
    if not d or not size:
        raise SilentVideo('the video file is damaged or cannot be read')
    out = {'seconds': int(d[1]) * 3600 + int(d[2]) * 60 + float(d[3]), 'width': int(size[1]), 'height': int(size[2]),
           'track': ' Audio: ' in e, 'lufs': None, 'peak': None, 'gap': None}
    # the summary is at the end of the output
    lufs, peak = re.findall(r'I:\s+(-?[\d.]+) LUFS', e), re.findall(r'Peak:\s+(-?[\d.]+|-inf) dBFS', e)
    if out['track'] and lufs and float(lufs[-1]) > -60:
        gaps = [float(x) for x in re.findall(r'silence_duration: ([\d.]+)', e)]
        out.update(lufs=float(lufs[-1]), peak=float(peak[-1]) if peak else 0.0, gap=max(gaps, default=0.0))
    return out


def problem(a: dict) -> str:
    """'' = good to send, else one plain reason."""
    if not a['track']:
        return 'it has no sound track'
    if a['lufs'] is None:
        return 'it is silent'
    if a['gap'] > MAX_GAP:
        return f'it is silent for {a["gap"]:.0f} seconds'
    if not LOW <= a['lufs'] <= HIGH:
        return f'its sound is too {"quiet" if a["lufs"] < LOW else "loud"}'
    if abs(a['width'] / a['height'] - 9 / 16) > .01:
        return 'it is not an upright phone video (9:16)'
    return ''


def music_for(vid: str) -> Path:
    """The same video always gets the same tune; neighbours in the list get different ones."""
    tunes = sorted(SOUND.glob('music_*.m4a'))
    if not tunes:
        raise SilentVideo('the music files are missing')
    n = int((re.findall(r'\d+', vid) or ['0'])[-1]) + sum(map(ord, re.sub(r'\d', '', vid)))
    return tunes[n % len(tunes)]


def make(data: bytes, vid: str) -> bytes:
    """The video with good sound. Raises SilentVideo or NoTool; never returns a video that did not pass the check."""
    find_ffmpeg()
    with tempfile.TemporaryDirectory() as t:
        src, wav, out = Path(t) / 'in.mp4', Path(t) / 'mix.wav', Path(t) / 'out.mp4'
        src.write_bytes(data)
        a = listen(src)
        if not problem(a):
            good = src
        else:
            sec = a['seconds']
            if a['lufs'] is None:  # a silent cartoon: our effects at its own moments, if we know them
                fx = SOUND / f'fx_{re.sub(r"[0-9]+$", "", vid)}.m4a'
                own, level = (['-i', fx] if fx.exists() else []), 0.8
                pick = '1:a:0'
            else:
                own, level = ['-i', src], 0.5
                pick = '1:a:0'
            f = (f'[0:a]atrim=0:{sec},volume={level},afade=t=in:d=0.05,afade=t=out:st={max(0, sec - .5)}:d=0.5[m]')
            f += (f';[{pick}]aresample=48000,aformat=channel_layouts=stereo[e];[m][e]amix=inputs=2:duration=first:normalize=0[x]'
                  if own else ';[m]anull[x]')
            ffmpeg('-y', '-stream_loop', '-1', '-i', music_for(vid), *own, '-filter_complex', f, '-map', '[x]',
                   '-ar', '48000', '-ac', '2', '-c:a', 'pcm_f32le', wav)
            gain = TARGET - float(re.findall(r'I:\s+(-?[\d.]+) LUFS', ffmpeg('-i', wav, '-af', 'ebur128=framelog=quiet',
                                                                          '-f', 'null', '-'))[-1])
            good = None
            for _ in range(4):  # the limiter takes a little loudness away: correct and listen again
                ffmpeg('-y', '-i', src, '-i', wav, '-map', '0:v:0', '-map', '1:a:0', '-c:v', 'copy', '-af',
                       f'volume={gain:.2f}dB,alimiter=limit=0.8:level=false:latency=true', '-c:a', 'aac', '-b:a', '160k', '-ar', '48000',
                       '-t', f'{sec}', '-movflags', '+faststart', out)
                b = listen(out)
                if not problem(b):
                    good = out
                    if abs(b['lufs'] - TARGET) < .6:
                        break
                if b['lufs'] is None:
                    break
                gain += TARGET - b['lufs']
            if good is None:
                raise SilentVideo(problem(b) or problem(listen(out)))
        if good.stat().st_size > MAX_BYTES:
            raise SilentVideo('the file is too big for Telegram')
        return good.read_bytes()


def is_silent(data: bytes) -> bool:
    with tempfile.TemporaryDirectory() as t:
        p = Path(t) / 'in.mp4'
        p.write_bytes(data)
        return listen(p)['lufs'] is None


def test_video(sound: str = '', seconds: float = 3, size: str = '270x480') -> bytes:
    """A small video made by ffmpeg itself. sound: '' = no track, else an ffmpeg source ('anullsrc', 'sine=f=440')."""
    with tempfile.TemporaryDirectory() as t:
        out = Path(t) / 't.mp4'
        ffmpeg('-y', '-f', 'lavfi', '-i', f'testsrc=s={size}:r=10', *(['-f', 'lavfi', '-i', sound] if sound else []), '-t', seconds,
               '-c:v', 'mpeg4', *(['-c:a', 'aac'] if sound else []), out)
        return out.read_bytes()


def self_check() -> None:
    """Proves that the tool and the music work, with a silent test video. Raises NoTool if not."""
    try:
        make(test_video('anullsrc'), 'FH-A01')
    except SilentVideo:
        raise NoTool('the sound check itself does not work on this machine') from None


def main(argv=None) -> int:
    argv = sys.argv[1:] if argv is None else argv
    if argv[:1] == ['check'] and argv[1:]:
        bad = 0
        for p in argv[1:]:
            try:
                a = listen(p)
                why = problem(a)
                print(f'{Path(p).stem}: {why or "OK"} | {a["lufs"]} LUFS, peak {a["peak"]}, longest silence {a["gap"]} s, '
                      f'{a["seconds"]:.1f} s, {a["width"]}x{a["height"]}, {os.path.getsize(p) / 1e6:.1f} MB')
            except SilentVideo as e:
                why = str(e)
                print(f'{Path(p).stem}: {why}')
            bad += bool(why)
        return 1 if bad else 0
    if argv[:1] == ['make'] and len(argv) == 3:
        src, folder = Path(argv[1]), Path(argv[2])
        if folder.resolve() == src.resolve().parent:
            print('Choose another folder: the original is never replaced.')
            return 2
        folder.mkdir(parents=True, exist_ok=True)
        (folder / src.name).write_bytes(make(src.read_bytes(), src.stem))
        return main(['check', str(folder / src.name)])
    print(__doc__)
    return 2


if __name__ == '__main__':
    sys.exit(main())
