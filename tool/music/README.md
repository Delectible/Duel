# Duel's music

The Store's tracks are written here, note by note (`tracks.py`), and played
by `engine.py`: real sampled instruments through fluidsynth, plus a few
synths made in numpy (electric piano, pads, sub bass, drums, brushes), mixed and
looped seamlessly (the tail of each track rings over its start) at the
loudness of the other tracks (-20 LUFS).

```
python3 tool/music/render.py                 # all of them, into build/music
python3 tool/music/render.py late_deal --out /tmp/music
DUEL_STEMS=/tmp/stems python3 tool/music/render.py late_deal   # each part too
```

Then encode the loop as a gapless AAC file named after the `Track` enum
(the app plays `assets/music/music_<trackName>.m4a` with just_audio, which
loops it with no gap):

```
python3 tool/music/encode_loop.py build/music/music_late_deal.wav assets/music/shelf/music_lateDeal.m4a
```

`encode_loop.py` stretches the loop to a whole number of AAC frames (under
0.02 %), encodes it with a bit of its own end before and its own start after,
and writes an edit list that plays only the loop, so the codec's priming and
padding never play (`test/music_test.dart` checks every track's edit list).

The five free tracks are CC0 recordings (see `CREDITS.txt`), cut to a loop
where the music repeats itself:

```
python3 tool/music/loop_old.py in.mp3 out.wav [--min 0.5] [--cut START LENGTH]
```

It finds two points where the music carries on the same way (spectral
match), lands the end on the beat (onsets, then the waveform) and blends the
join over 30 ms. `--cut` keeps a fixed span instead and folds what follows
it onto the start. Then `encode_loop.py` as above.

## What it needs

- `fluidsynth`, `ffmpeg`, `fluid-soundfont-gm` (apt), and
  `pip install numpy scipy mido pedalboard pyloudnorm`.
- The FreePats instruments, unpacked anywhere under
  `~/.cache/duel-music` (or `$DUEL_SF_DIR`):
  - Salamander Grand Piano V3 (SF2), by Alexander Holm, CC BY 3.0 (credit it
    in `assets/music/CREDITS.txt` for any track that uses it):
    https://freepats.zenvoid.org/Piano/acoustic-grand-piano.html
  - Upright Piano KW (SF2, CC0): https://freepats.zenvoid.org/Piano/acoustic-grand-piano.html
  - Spanish Classical Guitar (SF2, CC0): https://freepats.zenvoid.org/Guitar/acoustic-guitar.html
  - Tenor Saxophone (SF2, CC0): https://freepats.zenvoid.org/Reed/saxophone.html
- FluidR3 GM (MIT) for vibraphone, kalimba, music box and upright bass.
- Ride and foot hat: Karoryfer's Swirly Drums (CC0) (brush sweeps and hits
  too, no longer used). Only four sample folders are needed (about 80 MB), so fetch just
  those into `~/.cache/duel-music/swirly-drums` (or `$DUEL_BRUSHES`):

      git clone --filter=blob:none --no-checkout \
        https://github.com/sfzinstruments/karoryfer.swirly-drums \
        ~/.cache/duel-music/swirly-drums
      cd ~/.cache/duel-music/swirly-drums
      git sparse-checkout set --no-cone 'Samples/snare_main/*' \
        'Samples/snare_stir/*' 'Samples/hat_foot/*' 'Samples/ride/*'
      git checkout HEAD

Every note, chord and groove is our own. The instruments ask nothing of the
music made with them beyond the Salamander credit.
