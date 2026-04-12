# Requirements — Standing Desk Timer v1.1 (Glanceability + Control)

Milestone goal: make the current mode visible at a glance from the menu bar, and let the user adjust the remaining time on the current cycle without switching phases.

## v1.1 Requirements

### Menu Bar

- [ ] **MENU-01**: Menu bar icon visually distinguishes sitting vs standing mode (different SF Symbol per mode) so the user can tell the active mode at a glance without reading text.
- [ ] **MENU-02**: Menu bar icon reflects paused state with a clear visual cue (e.g., a paused variant or dimmed icon) distinct from both active modes.

### Time Control

- [ ] **CTRL-01**: User can add time to the current cycle's remaining countdown from the popover (e.g., +1 / +5 minutes) without advancing to the next phase.
- [ ] **CTRL-02**: User can subtract time from the current cycle's remaining countdown from the popover (e.g., −1 / −5 minutes) without ending the cycle early (minimum clamp at 0 or a small positive value).
- [ ] **CTRL-03**: Manual time adjustments persist across app restart via the existing state.json mechanism (no regression to resume-from-state behavior).

## v1.2+ (Deferred)

- Settings popover for adjusting base cycle durations (currently hardcoded constants in TimerEngine.swift)
- Custom alarm sound picker
- Smart desk API integration (auto-detect desk position)

## Out of Scope

- Changing default durations (30/15) — base durations stay as-is; only per-cycle adjust is in scope.
- New app icon asset — current `icon.png` remains. Only menu bar template icons are changing.
- Replacing the alarm sound.

## Traceability

<!-- Filled in by roadmap. REQ-ID → Phase mapping. -->

| REQ-ID | Phase |
|--------|-------|
| MENU-01 | — |
| MENU-02 | — |
| CTRL-01 | — |
| CTRL-02 | — |
| CTRL-03 | — |
