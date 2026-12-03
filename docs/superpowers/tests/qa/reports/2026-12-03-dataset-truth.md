# Dataset truth baseline, 2026-12-03 (run `dataset-truth-1`)

Suite `dataset_truth` (`suites/25_dataset_truth.lua`), Fancy Pitch Correct v2.43.4, REAPER 7.86, macOS. Report only:
15 cases, 15 pass (a case fails only when the file cannot be analysed). No script errors, settings restored
(`ext_diff_after` empty), no stray windows after the run.

Material (outside the repo, never committed): vocadito and VocalSet + Annotated-VocalSet in
`~/.fancy-scripts-fixtures/{vocadito,vocalset}/` (CC BY 4.0; sources in the README.md of each). Each file is
analysed with the defaults (Auto range) and then with the fixed wide range (60-1200 Hz).

## Headline

- **No octave errors**, in frames or notes, on any file, with either range. This includes low male voices down to
  69 Hz, breathy, belt and vibrato, male and female.
- Notes that match one to one are close: median 1.3-9.9 cents per file.
- The **Auto range and the wide range give the same scores** (within a frame or two), so the range scan did not
  cost anything here.
- The weak points are **over-splitting** (more detected notes than sung, worst on vibrato and the vocadito high
  control) and **notes made on vocal fry**.

## Per file (Auto range; the wide range is the same unless noted)

Frames: share of annotated voiced frames read within 50 cents (RPA), median / 95th-percentile cents (not counting
octave errors), voiced frames read as unvoiced. Notes: truth notes (vocadito: those both annotators agree on),
detected, matched one to one, split / merged / missed / extra, median cents of matched, onsets / offsets within 50 ms.

| File | Voice, technique | RPA | Median / p95 c | Missed fr | Truth / det | Matched | Split / merged / missed / extra | Note c | On / off ok |
|---|---|---|---|---|---|---|---|---|---|
| vocadito 4 | low male | 0.915 | 3.7 / 28.6 | 159 | 33 / 48 | 26 | 5 / 2 / 0 / 0 | 4.3 | 0.92 / 0.85 |
| vocadito 26 | low male | 0.899 | 5.4 / 40.8 | 89 | 34 / 44 | 25 | 1 / 5 / 0 / 0 | 9.4 | 0.80 / 0.92 |
| vocadito 28 | low male | 0.940 | 4.6 / 29.3 | 67 | 23 / 28 | 15 | 0 / 3 / 1 / 0 | 9.9 | 0.93 / 0.93 |
| vocadito 35 | low male | 0.953 | 4.9 / 26.8 | 55 | 21 / 28 | 20 | 1 / 0 / 0 / 0 | 6.5 | 0.95 / 0.95 |
| vocadito 23 | low | 0.883 | 4.0 / 23.2 | 207 | 39 / 44 | 31 | 1 / 2 / 3 / 0 | 7.0 | 0.94 / 0.81 |
| vocadito 18 | low | 0.951 | 2.7 / 23.8 | 80 | 29 / 43 | 27 | 2 / 0 / 0 / 0 | 5.4 | 1.00 / 1.00 |
| vocadito 2 | high control | 0.962 | 1.6 / 13.3 | 171 | 38 / 82 | 24 | **12** / 1 / 1 / 0 (wide: 1 extra) | 2.0 | 0.83 / 0.92 |
| m8 arp straight | bass | 0.900 | 7.6 / 53.5 | 13 | 7 / 7 | 7 | 0 / 0 / 0 / 0 | 2.1 | 1.00 / 0.86 |
| m10 arp straight | bass-baritone | 0.863 | 9.3 / 77.2 | 12 | 7 / 7 | 7 | 0 / 0 / 0 / 0 | 2.4 | 1.00 / 0.86 |
| m4 arp breathy | bass(?) | 0.927 | 9.4 / 51.6 | 6 | 7 / 9 | 5 | 2 / 0 / 0 / 0 | 2.7 | 1.00 / 1.00 |
| m8 scales vibrato | bass | 0.831 | 22.3 / 73.9 | 12 | 17 / 17 | 11 | 2 / 2 / 0 / 0 | 3.3 | 1.00 / 1.00 |
| m1 arp belt | baritone | 0.915 | 6.2 / 33.9 | 22 | 7 / 8 | 7 | 0 / 0 / 0 / 1 | 1.3 | 1.00 / 0.71 |
| f2 arp belt | soprano | 0.952 | 7.0 / 43.0 | 3 | 7 / 7 | 7 | 0 / 0 / 0 / 0 | 1.5 | 1.00 / 1.00 |
| f2 arp vibrato | soprano | 0.867 | 25.4 / 63.5 | 9 | 7 / 12 | 3 | **4** / 0 / 0 / 0 | 16.2 | 1.00 / 0.67 |

Fry (`m8_arpeggios_vocal_fry_a`, no annotation): the detector read a pitch in 69 % of the frames and made
**18 notes, 15 of them at least 150 ms long** (with either range).

## Findings for the user to rule on (report only, nothing changed)

1. **Over-splitting.** vocadito 2 (the high control): 82 detected notes for 38 agreed truth notes, 12 truth notes
   split in two or more. f2 vibrato: 4 of 7 notes split. Some of this is how the annotators segment notes (vocadito
   annotators disagree on many notes too: 63 disputed notes on file 2), but vibrato splitting is a likely
   candidate for a real fault: a singer's vibrato note should stay one note.
2. **Notes on vocal fry.** 15 confident notes on a fry arpeggio. Whether that is wrong is a product question:
   fry has no steady pitch, and correcting it would sound odd.
3. **The 93.8 Hz floor holds up better than expected on real singing.** Frames under 93.8 Hz were read in 58-86 %
   of cases with Auto (121 of 175, 149 of 202, 68 of 118, 119 of 138), less with the wide range (23-63 %). The Auto
   range went down to 65-69 Hz on those singers. Not scored for accuracy (`floor_frames` / `floor_read` count only
   whether a pitch was read).
4. **A few large note errors that are not octave errors:** vocadito 23 at 4.65 s (+162 cents), vocadito 26 at
   8.82 s (+126 cents), vocadito 28 at 11.76 s (-83 cents). Worth a listen: they may be glides the annotators held
   as one note, or real misreads.
5. **Vibrato frames are 22-25 cents off at the median** while vibrato notes are 3-16 cents off. Likely a time
   alignment effect (frame centres vs annotation times on a pitch that moves fast), not a pitch error. To check
   before setting a frame threshold for vibrato.
6. **The Auto range is wide on some low singers:** m1 belt 69-1175 Hz, m10 straight 104-784 Hz. It cost nothing
   here (same scores as the fixed range) but the range scan heard something far above what was sung.

## Suggested thresholds (for the user to pick)

From this baseline: zero octave errors on notes (all files); RPA ≥ 0.85 and note median ≤ 10 cents on
non-vibrato files; vibrato and fry stay report-only until findings 1, 2 and 5 are ruled on.

## After review (same day): no tuning on poor singers

The user listened to the vocadito files: untrained singers (the French ones, 23, 26 and 28, barely carry a melody)
are not material to tune the detector on. The suite now judges notes on VocalSet's professional singers only.
vocadito keeps files 4 and 35, scored on **frames only**, for the one thing VocalSet lacks: singing under the
93.8 Hz floor. vocadito 2, 18, 23, 26 and 28 are out. So the vocadito note numbers above (and the over-splitting on
vocadito 2, finding 1, and the large errors of finding 4) no longer count; the vibrato splitting on VocalSet does.
Re-run as `dataset-truth-3`: 10 cases, 10 pass, no script errors, settings restored. The numbers of the kept
files are identical to the first run (the analysis is deterministic). What stands: no octave errors on any file;
the professional singers' notes are 1.3-3.3 cents off (soprano vibrato 16.2); **vibrato splitting** (f2 vibrato
4 of 7 notes split, m8 vibrato 2 split and 2 merged of 17, m4 breathy 2 of 7 split); 15 confident notes on fry.

## v2.43.5: vibrato no longer cuts a held note (before / after)

Fix in `K.segment` (Pitch/Fancy_Pitch Correct.lua): a level dip on a vibrato crest (the pitch at a local extreme
at least 0.25 semitones from the cycle median, falling away on both sides, dip under twice the Separation dip) is
not a split; a short unvoiced gap is bridged when the pitch matches over about one vibrato cycle on each side, or
over the old narrow window. A glide rule was tried and dropped: the real "glides" were vibrato overshoot.

**Dataset suite** (dataset-truth-3 on v2.43.4 vs dataset-truth-5 on v2.43.5; Auto and wide range give the same
numbers; every other file identical):

| File | Detected | Split | Matched | Median cents | p95 cents | Offset ok |
|---|---|---|---|---|---|---|
| m8 scales vibrato | 17 → 15 | 2 → 0 | 11 → 13 | = | 8.9 → 12.5 | 1.000 → 0.923 |
| f2 arpeggios vibrato | 12 → 9 | 4 → 2 | 3 → 5 | 16.2 → 12.4 | | 0.667 → 0.800 |

**Full QA** (full4-v2434 vs full5-v2435, same freshly built project): identical statuses on all 109 cases (100
pass, 6 fail, 3 skip on both; the 6 fails are the known ones: vocal_6 MIDI miss at 3.00 s, vocal_8 three notes
over 15 cents, three edge_load pitch/rate cases, long-file time). Changed numbers, statuses unchanged:

- Real Human (vocal_8): 66 → 62 notes, 36 → 37 notes checked, median 4.27 → 4.37 cents.
- Low Vocal Melody 1 and 2 (vocal_6, vocal_7): **one more note each** (9 → 10, 8 → 9; vocal_7's MIDI has 8). Both
  are the same opening: the MIDI's first note is D2 (38) at 0.00-0.44 s, under the old floor. v2.43.4 found only its
  tail (0.42-0.52 s); v2.43.5 bridges the broken frames before it and also finds 0.15-0.32 s, a separate piece
  because the detector hears nothing from 0.33 to 0.41 s. That piece reads **41.4 instead of 38**: one frame at
  0.235 s reads 587 Hz, 35.6 semitones above the note (an 8th-harmonic pick that `K.octave_fix` does not touch), and
  the note average counts every frame. Shorter than 200 ms, so neither round-trip check measures it, but Tighten
  would pull it toward F2. Pre-existing fault (stray harmonic frame inside a note), exposed by the wider bridge.

Still open (not changed by v2.43.5): f2 vibrato 2 splits (overshoot on the last crest), m4 breathy 2 splits
(drift-in / scoop pieces), m8 half-step merge under vibrato (B→C), 15 confident notes on fry.

### Same day: the stray frame put back (v2.43.5, second change)

Root cause of the F2 reading: `K.octave_fix` judged each stretch of frames that all have a pitch alone, while
`K.pitch_track` and `K.segment` treat an unvoiced gap shorter than `K.SEG.BRIDGE_S` (25 ms) as part of the same line.
The 587 Hz frame sat alone between two such gaps, so the octave fix saw a one-frame stretch with no majority. It now
looks across those short gaps too: the frame (a 3-octave jump, 35.6 semitones) is put back to 37.98, and the opening
piece reads **38.46 (D2)** instead of 41.4. Spec: `octave_fix_across_short_gaps` (the real frames); the old
"judged alone" assertion now uses a 32 ms gap (not shorter than BRIDGE_S). 566 tests pass; the recorded noisy-signal
numbers did not change.

The opening piece is now 0.117-0.320 s (203 ms), so round-trip check (b) measured it for the first time, and read
+3588 cents. Measured offline with the same single-block YIN on the case's before / after WAVs, the uncorrected audio
reads about 74 (three octaves up) too: the measurement hears the 8th harmonic there, as the detector does without
`K.low_reread`. The correction moved it by the intended -0.46 semitones (74.0 to 73.7). Check (b) now leaves out a
note under the floor that `heard` already reads more than 6 semitones off before the correction
(`low_notes_not_heard`); every other low note is still measured.

Full QA full6 (v2.43.5 with this change) against full5 (v2.43.5 without it): no status or number changed except
Low Vocal Melody 1 and 2 (this note) and vocal_5. vocal_5 was skipped in full6 by a first, broader version of the test
change, which also left out low notes `heard` reads correctly; it was narrowed, and vocal_5, 6 and 7 re-run alone:
same checked notes and cents as full5 (7, 7 and 1), one D2 opening left out on each melody, vocal_6 fails only on its
known MIDI miss at 3.00 s. Dataset suite (dataset-truth-7): identical to dataset-truth-6. Still open on the melodies:
the D2 opening is two notes (0.12-0.32 and 0.42-0.53 s) because the detector hears nothing from 0.33 to 0.41 s.
