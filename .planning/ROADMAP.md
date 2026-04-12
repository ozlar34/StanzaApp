# ROADMAP — Standing Desk Timer v1.1

**Milestone:** v1.1 — Glanceability + Control
**Granularity:** coarse
**Coverage:** 5/5 requirements mapped

## Phases

- [ ] **Phase 1: Glanceable Mode + Cycle Time Control** — Distinct menu bar icons per state and per-cycle time adjust controls in the popover.

## Phase Details

### Phase 1: Glanceable Mode + Cycle Time Control
**Goal**: User can identify the active mode (sitting / standing / paused) at a glance from the menu bar and nudge the current cycle's remaining time up or down from the popover without advancing phases.
**Depends on**: Nothing (brownfield — builds on existing TimerEngine, AppDelegate, MenuView)
**Requirements**: MENU-01, MENU-02, CTRL-01, CTRL-02, CTRL-03
**Success Criteria** (what must be TRUE):
  1. User can distinguish sitting vs standing mode from the menu bar icon alone, without reading text, while working on another window.
  2. User can tell at a glance that the timer is paused (visually distinct from both active modes).
  3. User can add time (e.g., +1 / +5 min) to the current cycle from the popover, and the countdown increases immediately without advancing to the next phase.
  4. User can subtract time (e.g., −1 / −5 min) from the current cycle without the cycle ending early or going negative.
  5. After quitting and relaunching the app, a manually adjusted remaining time resumes correctly from `state.json` (no regression to existing resume-from-state behavior).
**Plans**: 2 plans
  - [ ] 01-01-PLAN.md — Menu bar mode indicator + paused treatment (MENU-01, MENU-02)
  - [ ] 01-02-PLAN.md — TimerEngine adjust method + popover buttons + README update (CTRL-01, CTRL-02, CTRL-03)
**UI hint**: yes

## Progress

| Phase | Plans Complete | Status | Completed |
|-------|----------------|--------|-----------|
| 1. Glanceable Mode + Cycle Time Control | 0/2 | Not started | - |

---
*Created: 2026-04-12*
*Plans written: 2026-04-12*
