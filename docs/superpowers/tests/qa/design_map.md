# Design docs → QA cases

Every `docs/design/pitch-correct*.md` (25 files) and the cases that check it, or why it is not automated.
Suite files are in `suites/`; a case is `suite/name`. Layer 4 (real mouse and keyboard) is in `input_cases.md`.
Where a doc and the script differ, the newest of the Approved doc and the CHANGELOG is the expected behaviour
(spec 10); a difference is filed as a disagreement, never fixed in the test.

| Doc | Status | Automated cases (layers 1, 2, 3, 5) | Not automated, and why |
|---|---|---|---|
| `pitch-correct.md` | **Draft**: not used as expected behaviour | (its canvas and zoom are drawn in code) | Draft (spec 10); the readable canvas and zoom strips are drawing: layer 4 screenshot sweep |
| `pitch-correct-analysis-card.md` | Approved | `analyze/analyze_writes_one_undo` (card done), `analyze/cancel_restores_previous_model` (Cancel writes nothing: **F-1**), `key_scale/find_range_and_key_again` (the again card's ⓘ), `analyze/silence_and_noise_give_no_notes` (the "No pitched notes found" line) | Tiles, keyboard, ‹ › key flip, Done/Esc by hand: layer 4 |
| `pitch-correct-analyze-selected.md` | Approved | `analyze/batch_is_one_undo`, `analyze/batch_skips_midi_and_empty`, `edge_load/batch_50_items`, `terminal/batch_interrupted_keeps_finished` + `terminal_check/interrupted_left_a_clean_state` | The confirm "Analyze N items?" and the ••• entry's disabled reason: layer 4 |
| `pitch-correct-analyze-settings.md` | Approved | `analyze/analysis_settings_per_item`, `analyze/reanalyze_reads_uncorrected_audio`, `analyze/analyze_writes_one_undo` (labels "Show Pitch Envelope", "Analyze Pitch") | The settings form at the Analyze button: layer 4 |
| `pitch-correct-auto-range-key.md` | Approved (parts superseded by later docs, noted in it) | every first analysis runs the track pre-pass (all `analyze/*`, `audio_truth/*`); `key_scale/find_range_and_key_again`, `key_scale/forget_range_and_key`; `audio_truth/vocal_*` (key found on the user's tracks) | Superseded parts are not used (spec 10) |
| `pitch-correct-clear-track.md` | Approved | `clear_sync/clear_track`, `key_scale/forget_range_and_key`, `clear_sync/clear_all_one_undo` | The Clear Data buttons and confirms: layer 4 |
| `pitch-correct-context-menus.md` | Approved | (menus only call actions covered above) | Every menu opened once: layer 4 |
| `pitch-correct-empty-state.md` | Approved | `clear_sync/selection_follows_arrange` (an unanalysed item closes with the selection; an analysed one stays) | The empty-canvas picture: layer 4 screenshot |
| `pitch-correct-header-labels.md` | Approved | `key_scale/scale_pick_rewrites_targets` (scale rows of K.SCALE_ORDER), `key_scale/user_scale_toggle` | The title text "A# Major ▾", "Range": layer 4 screenshot |
| `pitch-correct-header.md` | Approved | value writes and labels: `note_edits/tighten_and_slide_in`, `note_edits/tolerance_levels`, `note_edits/mode_switch_keeps_note_modes`, `random/*` (Adjust Tighten / Slide In / Tolerance / Correction Strength, Set Mode); value colours: baseline **B-1**, **B-2** | Meter fills and the fixed order on screen: layer 4 |
| `pitch-correct-items-multi-select.md` | Approved | `clear_sync/remove_from_session`, `clear_sync/clear_item`, `clear_sync/unreadable_data_is_listed_not_loaded` | Multi-select in the Pitched Items list: layer 4 |
| `pitch-correct-modals.md` | Approved | `note_edits/reset_selected_and_all` (the "Reset all notes?" confirm is requested, nothing written before it is answered) | The card style of every modal: layer 4 screenshot |
| `pitch-correct-modes.md` | Approved | `note_edits/mode_switch_keeps_note_modes`, `key_scale/scale_pick_rewrites_targets` (Hard notes follow the scale), `random/*` (mode steps) | — |
| `pitch-correct-note-actions.md` | Approved | `note_edits/snap_quantize`, `note_edits/split_then_merge`, `note_edits/note_action_noop_says_why`, `random/*` | The action bar's position under the note: layer 4 |
| `pitch-correct-pitch-points.md` | Approved | `note_edits/points_add_set_remove`, `random/*` (point add / set / remove) | Dragging a point: layer 4 |
| `pitch-correct-preview-feedback.md` | Approved | (the preview curve is `K.correction_build`, which every `A.act` compares with the written envelope through `K.envelope_check`) | The highlight drawing itself: layer 4 screenshot |
| `pitch-correct-saved-defaults.md` | Approved (2026-11-25, "Build it!") | `key_scale/sys_default_set_is_extstate_only`, `key_scale/set_track_default_and_order` | Restore Factory Defaults in Settings: layer 4 |
| `pitch-correct-selection-first.md` | Approved | `clear_sync/selection_follows_arrange`, every `A.act` (values act on the selected notes), `note_edits/reset_selected_and_all` | — |
| `pitch-correct-separation-live.md` | Approved | `analyze/separation_resplit`, `note_edits/tolerance_levels` (Separation on the item) | The live preview while dragging: layer 4 |
| `pitch-correct-shortcuts.md` | Approved | — | Shortcuts are keys: layer 4 (named keys only; letter keys through their menu entries) |
| `pitch-correct-side-panel.md` | Approved | `clear_sync/*` (the list follows clears, removes, undo) | Panel folding and widths: layer 4 |
| `pitch-correct-tighten-tolerance.md` | Approved | `note_edits/tighten_and_slide_in`, `note_edits/tolerance_levels`, `audio_truth/corrected_lands_on_target` (Tighten 100), `edge_load/edge_*` (Tighten 100 on unusual items) | — |
| `pitch-correct-user-scale.md` | Approved | `key_scale/user_scale_toggle`, `key_scale/user_scale_busy_blocks`, `random/*` (user scale steps) | Clicking keys in the scale grid: layer 4 |
| `pitch-correct-value-bar.md` | Approved | `note_edits/tighten_and_slide_in`, `note_edits/tolerance_levels`, `random/*` | HC2/HC3 on the bar (Cmd-drag, double-click reset, Cmd-click entry): layer 4 |
| `pitch-correct-value-levels.md` | Approved (parts superseded, noted in it) | `note_edits/tolerance_levels` (note / item / default), `key_scale/set_track_default_and_order` (track → system → DEFAULTS) | Superseded parts are not used (spec 10) |

Cases that check REAPER behaviour no doc names (layer 1 pins what the script does today): `clear_sync/external_undo_reloads_model`,
`clear_sync/external_item_delete_by_user_action`, `clear_sync/external_item_move_split_glue`,
`clear_sync/save_close_reopen_persists`, `crash_paths/external_item_delete` and `crash_paths/track_deleted` (**F-2**),
`clear_sync/rename_take`, the layer 2 detector and render cases, the layer 5 edge items and load.
