# Progress and groups simplification

Initial UI verification was performed locally on November 28, 2026, before
hosted deployment. Subsequent server deployment is recorded below.

## Behavior

- The progress card shows the declared-work goal, bar, and monthly freeze count.
  Removed rows no longer contribute to its intrinsic height. The main collector
  sizes to its content, and auxiliary panels follow the measured collector height.
- The streak calendar keeps its navigation and day markers. A grey info button
  opens a bounded, scrollable explanation with an earned/frozen/earned example.
- Groups use a shared panel in both the collector and standalone window. The
  group-name chevron reveals switching, create/join, and management actions.
  Forms stay inside the panel; its header and Refresh footer remain outside the
  scrolling content. The fade uses the panel's native background in each appearance.
- Switching group, section, or internal page resets the scroll position. Opening
  the selector also resets it so actions are visible even from the last member.
- Both group streaks use account summaries since group-sync activation. Joining,
  leaving, and rejoining preserve counts; ranks remain group-specific. Guest
  history and legacy membership points remain separate.

## Checks

- Debug macOS `xcodebuild`, with code signing disabled: passed.
- All Swift test programs in `scripts/test.sh`: passed. The initial sandbox run
  stopped at the SwiftUI compiler plugin required by BadgeSharingTests; that test
  and the remaining programs passed in the permitted unsandboxed run.
- `npm --prefix supabase test`: 10 tests passed.
- `npm --prefix supabase run test:database`: passed against isolated PGlite,
  including every migration, account-streak fixtures, existing work/habit rules,
  compact-sync cache behavior, membership privacy, ranks, and account deletion.
- `git diff --check`: passed.

Native visual checks used the production view sources with synthetic controllers
and data, without linking recording or account services. Inspected light/dark
groups, inline management, a long group name with larger-text settings, a
50-member list scrolled to its last row, no-groups and create/join states, partial
and completed progress cards, and the flame → calendar → information popover.
The final member remained readable above the fade and Refresh stayed visible.
The collector's full live recording flow was not opened or modified for this QA.

## Hosted deployment follow-up

The account-wide streak migration and the five missing 2026-11-26 prerequisites
were subsequently deployed to the configured FocusFix project before Build 13.
A whitespace-sensitive guard in the changed-day migration was fixed and covered
with an unindented, compact-loop regression. All 17 checked function bodies
matched source, access controls passed, and rollback-only live checks verified
carryover, real join/leave/rejoin RPCs, ranks, compact sync and outsider isolation.
The temporary fixtures were confirmed removed by rollback. See
`verification/build13-server-migration.json` and `supabase/CURRENT-STREAKS.md`.
