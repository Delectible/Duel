"""Encodes a seamless loop (a wav) as a gapless AAC .m4a that players loop
without a gap or a click.

AAC can't start or stop cleanly: the encoder adds 1024 samples of priming,
pads the last frame, and smears the first and last few milliseconds of
anything that starts or stops abruptly. So the loop is encoded with 2048
samples of its own end before it and 1024 of its own start after it, and
the file's edit list says to play only the loop itself: from sample
1024 + 2048, for exactly the loop's length. ExoPlayer (Android) reads that
as gapless info, AVFoundation (iOS) honours edit lists, and the codec's
rough edges fall in the parts that are never played.

    python3 tool/music/encode_loop.py loop.wav out.m4a [--kbps 112]
"""

import argparse
import os
import struct
import subprocess
import tempfile

import numpy as np
from scipy import signal as sig
from scipy.io import wavfile

PRE = 2048
PRIMING = 1024  # ffmpeg's AAC encoder delay


def patch(path, n, pre):
    """Rewrites the edit list (and the movie / track durations) so only the
    loop plays. Needs the movie timescale to be the sample rate."""
    b = bytearray(open(path, 'rb').read())
    found = {}

    def walk(off, end):
        while off < end:
            size, typ = struct.unpack('>I4s', b[off:off + 8])
            hdr = 8
            if size == 1:
                size = struct.unpack('>Q', b[off + 8:off + 16])[0]
                hdr = 16
            typ = typ.decode('latin1')
            if typ in ('moov', 'trak', 'edts', 'mdia'):
                walk(off + hdr, off + size)
            elif typ in ('mvhd', 'tkhd', 'elst', 'mdhd'):
                found.setdefault(typ, off)
            off += size

    walk(0, len(b))
    mv = found['mvhd']
    assert b[mv + 8] == 0 and struct.unpack('>I', b[mv + 20:mv + 24])[0] == 44100, 'movie timescale must be 44100'
    md = found['mdhd']
    assert b[md + 8] == 0 and struct.unpack('>I', b[md + 20:md + 24])[0] == 44100
    struct.pack_into('>I', b, mv + 24, n)
    tk = found['tkhd']
    assert b[tk + 8] == 0
    struct.pack_into('>I', b, tk + 28, n)
    el = found['elst']
    assert b[el + 8] == 0 and struct.unpack('>I', b[el + 12:el + 16])[0] == 1, 'one edit, version 0'
    struct.pack_into('>Ii', b, el + 16, n, PRIMING + pre)
    open(path, 'wb').write(bytes(b))


def encode(src, out, kbps=112):
    sr, x = wavfile.read(src)
    assert sr == 44100
    x = x.astype(np.float64)
    # A whole number of AAC frames, so even a player that only trims whole
    # frames plays exactly the loop. A loop is periodic, so resampling it in
    # the frequency domain is exact; the speed changes by under 0.02 %.
    n = max(1024, round(len(x) / 1024) * 1024)
    if n != len(x):
        x = sig.resample(x, n, axis=0)
    x = x.astype(np.float32)
    post = 1024
    padded = np.concatenate([x[-PRE:], x, x[:post]])
    with tempfile.TemporaryDirectory() as d:
        wav = os.path.join(d, 'x.wav')
        wavfile.write(wav, sr, padded)
        subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', wav, '-c:a', 'aac', '-b:a', f'{kbps}k',
                        '-movie_timescale', '44100', '-movflags', '+faststart', out], check=True)
    patch(out, n, PRE)
    return n


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('src')
    ap.add_argument('out')
    ap.add_argument('--kbps', type=int, default=112)
    a = ap.parse_args()
    n = encode(a.src, a.out, a.kbps)
    print(f'{a.out}: {n} samples ({n / 44100:.2f} s)')


if __name__ == '__main__':
    main()
