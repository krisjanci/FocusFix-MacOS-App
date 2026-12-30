# Finding things in my code

I use `FF:` as a searchable label for a feature. Comments explain what each function
does; `// MARK: -` also gives Swift files section headings in Xcode's jump bar.
These are reading aids, not extra features or code that runs.

## Quick search on my Mac

- **Command-Shift-F** in Xcode or VS Code: search across the open project/workspace.
  Try `FF: RESEARCH SHARING`, `FF: SURVEYS`, or a function name like `beginBreak`.
- **Command-F**: search only the file I'm reading.
- **VS Code: Command-P**: type a filename. **Command-Shift-O**: find a symbol in that file.
- **Xcode: Command-Shift-O**: Open Quickly; type a Swift filename or function name.
  The editor's jump bar also lists types, functions and `MARK` headings.

Xcode normally shows the Swift app project, not its sibling `supabase` folder.
For receiver code and setup files, open the whole FocusFix-MacOS-App folder in VS Code.

## Where each feature lives

All Swift paths below are inside `FocusFix/FocusFix/`.

| Search | Files | What I can find there |
| --- | --- | --- |
| FF: BALANCED START REMINDERS | `StartReminderPolicy.swift`, `StartReminders.swift` | Civil dates, monotonic activity credit, return/snooze rules, token checks and suppression. ActivityTracker forwards lifecycle changes and work starts. |
| Remember to start work | `StartReminderSettings.swift`, `WelcomeView.swift`, `SharingView.swift`, `LoginLaunch.swift`, `MyApp.swift` | First-use/upgrade invitation, General settings, login event, menu silence and quiet login launch |
| Start welcome | `StartWelcome.swift`, `ContentView.swift`, `BreakNotifications.swift` | One-display panel and preview, Projects navigation, shared notification routes and isolated cancellation |
| Automatic lifecycle | `RecordingLifecycle.swift`, `SystemIdleTime.swift`, `ActivityTracker.swift` | Consent/permission/pause/idle/sleep/quit decisions, daily segments and checkpoint-only recovery |
| `FF: TRACKING` | `ActivityTracker.swift`, `InputMonitor.swift` | Passive Input Monitoring tap, start/stop, input events, session clock and coordination with breaks/surveys |
| `FF: RECORDING CONTRACT` | `RecordingContract.swift`, `RECORDING-CONTRACT.md` | Schema 11, independent mode/capture/context/phase, validated atomic label snapshot and local-only research boundary |
| `FF: STORAGE` | `RecordingData.swift`, `SavedSession.swift`, `SessionStorage.swift`, `DailyTimeline.swift` | Active CSV writing, verified lossless archives, mixed-format history, daily chronological exports and source provenance |
| Disabled experimental seam | `ExperimentalActivityPolicy.swift` | Exact seven-rate synthetic parity, descriptive cluster previews and safe fallback; shipped fixed timer stays selected |
| `FF: BREAKS` | `BreakPolicy.swift`, `BreakViews.swift` | 25-minute/idle reminder rules, snooze, actual break duration and break controls |
| Optional study gate | `StudyCheckIns.swift`, `SurveyPreferences.swift` | New explicit scope, reviewed-configuration gate, synthetic-only fixture configuration, rate/quiet budget and immutable context/recall snapshots |
| `FF: SURVEYS` | `SurveyPreferences.swift`, `TimedCheckIn.swift`, `SurveyData.swift`, `CheckInViews.swift` | Saved survey switches, session snapshots, 10-minute opportunities, rating validation, CSV answers and sliders |
| Reminder eligibility | `ReminderEligibility.swift` | Context/work-period tokens, policy version, duplicate/stale actions and rotation-safe cooldown |
| `FF: NOTIFICATIONS` | `NotificationAccess.swift`, `BreakNotifications.swift` | Asking for permission, banners and notification buttons |
| Coverage/status | `RecordingCoverage.swift`, `RecordingPresentation.swift`, `RecordingStatusPanel.swift`, `RecordingHistorySummary.swift` | Observed coverage versus missing time, context/phase duration partitions and shared main/menu status |
| `FF: SESSIONS` | `SessionViews.swift` | Session library and Test tracking window |
| `FF: UI` | `MyApp.swift`, `ContentView.swift` | App windows, main screen, menu bar and appearance |
| `FF: STARTUP` | `LaunchScreen.swift` | Play/pause logo animation and skip/reduced-motion behavior |
| Account services | `AccountAPI.swift`, `AccountController.swift`, `UserProfile.swift` | Supabase authentication, profile sync and account Keychain storage |
| Prepared archive contract | `ResearchArchiveContract.swift` | Version-2 scope/capability/provenance checks, local eligibility snapshots and synthetic-only ZIP verification; real delivery remains off |
| `FF: RESEARCH SHARING` | `ResearchSharing.swift`, `ResearchSharingController.swift`, `AccountViews.swift` | Consent snapshots, ZIP allowlisting, delivery queue, retries and withdrawal |
| Research backend | `supabase/functions/`, `supabase/migrations/` (repository root) | Server consent, private Storage policies, approval and deletion |
| Automatic preferences/login | `AutomaticRecordingPreferences.swift`, `LoginLaunch.swift` | Separate versioned automatic opt-in, persistent pause, stale-callback generation and explicit OS login registration |
| `FF: PRIVACY` | `RecordingNotice.swift`, `RecordingNoticeView.swift`, `PrivacyInfo.xcprivacy` | First-use recording notice, remembered acknowledgement and profile privacy details |
| `FF: RELEASE` | `AboutView.swift`, `scripts/check-release-content.py`, `scripts/verify-release.sh` | Release content and distribution checks on an exported signed/notarized app |

## Some useful exact searches

- `receive(`: how a keyboard, click, scroll or mouse event is handled.
- `move(to`: how cursor travel becomes a summary without saving its path.
- `workDelay`: normal break-reminder delay.
- `schedule(from`: the during-work survey timing.
- `checkDue`: research delivery retries and pending withdrawal synchronization.
- `FocusFixAccountURL`: Supabase service configuration.
- `FocusFixResearchSharingEnabled`: study feature gate, separate from signing in.
- `FocusFixDevelopmentSharingEnabled`: product-development sharing gate; server approval and user consent are also required.
- `ResearchArchive`: per-session ZIP allowlist and size limits.

When changing a limit, check the app, Supabase policies/functions, tests and
user-facing explanation together. A matching number in just one file isn't enough.

For cloud setup, use [research operations](supabase/RESEARCH-OPERATIONS.md).
Historical Cloudflare removal notes are in the local `CS 600/FocusFix-App-Archive-2026-11-10` folder.


Current verification/release boundaries: [REDESIGN-READINESS.md](REDESIGN-READINESS.md)
and [MANUAL-QUALIFICATION.md](MANUAL-QUALIFICATION.md). Older deployment entries are
historical; the redesign has not deployed or enabled new scoring/research contracts.


### Balanced reminder verification

Run `bash scripts/test.sh` from the app repo. The focused suites are StartReminderTests, AutomaticRecordingPreferencesTests and BadgeControllerTests. For offscreen SwiftUI previews with the bundled icon, compile `verification/start-welcome.swift` with `FocusFix/FocusFix/StartWelcome.swift` and `FocusFix/FocusFix/StartReminderPolicy.swift` using `xcrun swiftc -D FOCUSFIX_SYNTHETIC_TESTS` to include synthetic Escape, focus loss and display change checks. Run the resulting executable from the repo root with a temporary output directory argument. See MANUAL-QUALIFICATION.md for signed-device checks.
