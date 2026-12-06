# Duel's music

The Store's tracks are written here, note by note (`tracks.py`), and played
by `engine.py`: real sampled instruments through fluidsynth, plus a few
synths made in numpy (electric piano, pads, sub bass, drums, brushes), mixed,
looped seamlessly (the tail of each track rings over its start) and saved as
mp3 at the loudness of the other tracks (-20 LUFS).

```
python3 tool/music/render.py                 # all of them, into build/music
python3 tool/music/render.py late_deal --out /tmp/music
DUEL_STEMS=/tmp/stems python3 tool/music/render.py late_deal   # each part too
```

Then copy `music_<name>.mp3` to `assets/music/` as `music_<trackName>.mp3`
(the `Track` enum's name, e.g. `music_lateDeal.mp3`).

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
- Brushes: Karoryfer's Swirly Drums (CC0), recorded brush sweeps, hits and
  foot hat. Only four sample folders are needed (about 80 MB), so fetch just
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
