# Account-wide leaderboard streaks

Work and Healthy habits are current streaks, shared across every group an account
belongs to. Joining, leaving, removal, or rejoining does not reset either streak.
Ranks are calculated separately against each group’s current members.

Apply `migrations/202611280001_account_wide_streaks.sql` after all earlier
migrations. It recalculates existing groups from authoritative `social_days`
summaries, starting at the account’s group-sync activation date in its saved
scoring timezone. Guest history is not imported. No historical progress is deleted.
The main-window flame continues to reflect local personal progress, which can
include guest activity and differ from the synced account streak.

## Rules

- Work: at least 3,600 seconds of declared work earns one day.
- Healthy habits: at least one qualifying completed break earns one day.
- Completed weekends add days; missed weekends do not break streaks or use freezes.
- Today remains provisional until the next local scoring day.
- Each streak has three automatic freezes per month, without rollover. Consecutive
  calendar dates cannot both use a freeze, even across a month boundary.
- A freeze preserves the count without adding a day. An unprotected missed
  weekday resets it. Late-arriving progress deterministically returns unnecessary
  freezes and recalculates counts.

## Compatibility and privacy

The RPC field names remain `workStreak`, `workStreakRank`, `workStreakFrozen`,
`habitsStreak`, `habitsStreakRank`, and `habitsStreakFrozen`. Historical lifetime
point fields and membership-era summaries remain available for older clients;
they are not used as current streaks. Replacement work ingestion is unchanged.
See `DECLARED-WORK-SYNC.md`.

One private evaluator calculates both metrics. Derived caches are keyed by
account and metric, invalidated by account-day changes or scoring metadata
changes, and refreshed on scoring-day rollover. Membership still gates each
group lookup, including cache hits. Existing compact group versions include
updated scores and ranks, so changes invalidate client snapshots normally.

The migration replaces only the derived membership cache. It does not widen RPC
permissions, expose account histories, or alter consent. Deploy the migration
before relying on the new behavior in a hosted service; a local application
build alone does not update the server. The account-wide migration and its five
missing sync/cache prerequisites were deployed to the configured FocusFix project
on November 28, 2026. Seventeen deployed function bodies match the tested source
after ignoring formatting. Rollback-only live checks passed for carryover,
joining/rejoining, ranks, compact sync, corrections, and outsider isolation.
See `verification/build13-server-migration.json`.

## Verification

Run `npm --prefix supabase run test:database`, `npm --prefix supabase test`, and
`bash scripts/test.sh`. Database fixtures cover carryover before joining, multiple
groups, rejoining, cache reuse and invalidation, day rollover, late corrections,
activation/timezone changes, group-specific ranks, outsider isolation, account
deletion, weekends, monthly freezes, and legacy points compatibility. All fixtures
run against an isolated in-memory PostgreSQL database and do not touch live data.

For rollback, use a new forward migration to restore membership-based helpers
and their derived cache, or restore a verified database backup. Do not use the
old 2026-11-07 wrapper rollback: newer RPCs depend on the later wrapper chain.
