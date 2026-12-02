# Layer 0 baseline: lint and headless specs on Lua 5.4

Date: 2026-11-29. Commit: `2c3f255` (v2.42.0). Lua 5.4.9 (`brew --prefix lua@5.4`), luacheck from Homebrew.
Platform: macOS. These specs run outside REAPER against `reaper_stub.lua`; they are the baseline only.

## Result

| Check | Before triage | After triage |
|---|---|---|
| `luacheck .` | 0 warnings / 0 errors (108 files) | the same |
| `pitch_correct_spec.lua` | 534 tests, 5 failed | **534 passed** |
| `theme_spec.lua` | 52 tests, 5 failed | 52 tests, **3 failed** (all three are findings below) |

The failures are the same on Lua 5.4.9 as on 5.5.1: none comes from the Lua version.

## Stale tests (updated; the script's behaviour was changed on purpose later)

| Test | What the test still expected | Changed on purpose by |
|---|---|---|
| pitch `find_again_replaces_record` | Find Range and Key Again writes only the track record; the open item keeps its key; old ⓘ line | v2.41.0, `0d6605e`: the item it was asked from takes the key found, in the same undo point (CHANGELOG 2.41.0) |
| pitch `pre_external_change_survives_find_again` | the same undo block without the take | `0d6605e` |
| pitch `find_again_drops_the_user_set` | the open item keeps its own note set | `0d6605e`: `K.find_again_finish` gives the item the fresh record's key, scale and set |
| pitch `again_card_keeps_its_note_in_the_info` | "Items already analyzed keep theirs." | `0d6605e` reworded `K.CARD_AGAIN_KEEP` |
| pitch `help_tiles_are_the_sections_then_words_used` | four "Words used" rows | v2.32.0, `daf9a16`: Clear This Track added a fifth |
| theme `canvas: key set unchanged, both modes` | 86 canvas keys | 11 keys added by v2.14.0 `aa76959` (`trace_far`, `trace_note`), v2.18.0 `269b358` (`ruler_*`), `4a8b367` (`readout_*`), v2.37.0 `d741dc9` (`param_separation`); the list now has 97 |
| theme `canvas: curated values` | `overview_bg == P.well` | v2.14.0 `aa76959`: `P.inset` |
| theme `canvas: the four value colours…` (its source table and last block) | Strength from `accent`, Slide In the lightened orange | v2.37.0 `d741dc9`: Strength from `accent2`, Slide In = the canvas `anchor` (design doc `pitch-correct-header.md`, row "Changed: colours") |

Two of the tests in the pitch spec (`find_again_range_only_keeps_the_key`, `find_again_unreadable_media_says_so`) still
expect the record-only undo block, and still pass: with no key found, the item is not written.

## Findings (tests left red, nothing fixed)

### B-1. Strength's colour is under 3:1 on three of the four note fills in Fancy Dark (severity 2, disagreement)

- Test: theme `canvas: contrast, all three palettes` (`theme_spec.lua:734`, "fancy: param_strength on a note fill 2.72").
- Measured (`C.param_strength` = `#A990F5`, composited note fill over every row colour):
  untouched note 3.55:1, **edited note 2.72 to 2.76:1, selected note 2.67 to 2.68:1, selected edited note 2.51 to 2.54:1**.
- Cause: since v2.37.0 (`d741dc9`) the Fancy Dark branch of `Theme.build_palette` sets
  `C.param_strength = P.accent2` unfitted (`_lib/theme.lua:758`); the Match Theme branch fits it with `fit_hue(…, 3.0, …)` (line 946).
- Disagrees with: `docs/design/pitch-correct-header.md` line 183 ("`C.param_strength` fitted from `P.accent2` … in both
  `build_palette` branches"), the earlier fix `f1d1240` ("value colours keep 3:1 on note fills") and HC1 (state indicators under 3:1).
- Where a user sees it: the Strength highlight's edge and reached-note outline over an edited or selected note while Strength is dragged.
- Not confirmed on screen yet (layer 4 screenshot sweep).

### B-2. In a light Match Theme, Slide In is hard to tell from Tighten (severity 1)

- Test: theme `canvas: the four value colours stay apart and keep their hue` (`theme_spec.lua:801`).
- Measured on the spec's light theme fixture: `param_tighten` vs `param_slide_in` Delta E 17.2 (the test asks for 25),
  and Slide In's chroma is 16.1 (the test asks for 20). Fancy Dark and the dark Match fixture pass.
- Cause: since v2.37.0 Slide In takes `C.anchor` (the trend cyan, fitted for contrast only), so nothing keeps it apart from the fitted green.
- Limits: the light theme is the stub's fixture, not a theme seen on this machine; Separation (`param_separation`) is not in this test at all.
- Resolved as a known limit (WEB-60, 2026-12-02): fitting the cyan by hue apart from Tighten passes this test but drops Slide In
  and the trend to 1.6:1 on the note fills (from 3.4:1). On this fixture no cyan with C* >= 20 is 25 from Tighten and
  still 2.4:1 on the fills (best: Delta E 19.9). Colours kept; the test now holds the light pair at Delta E 17 and C* 16.
  Also seen: the trend and the preview green are Delta E 11 apart here (not tested). User-set canvas colours only on request.

### B-3. Help lists "▾ / ▸ (section header)" with two glyphs the test says Fira Sans lacks (severity 1, to confirm on screen)

- Test: theme `source: no script or library string holds a glyph the font lacks` (`theme_spec.lua:934`, U+25B8; U+25BE is on the same line).
- Where: `Pitch/Fancy_Pitch Correct.lua:12580`, the "Buttons & Icons" rows of the shortcuts list. The string has been there
  since v2.9.0 (`0670b63`); the test is older (`5d8a2ff`), so it has been red since then.
- Expected on screen if the font really lacks them: a "?" or an empty box in Help > Buttons & Icons. To be confirmed by the layer 4 screenshot of Help.

## Commands

```bash
LUA54="$(brew --prefix lua@5.4)/bin/lua"
luacheck .
"$LUA54" docs/superpowers/tests/pitch_correct_spec.lua   # ok 534 tests
"$LUA54" docs/superpowers/tests/theme_spec.lua           # 52 tests, 2 failed (B-1, B-3)
```
