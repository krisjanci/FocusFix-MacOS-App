#!/bin/bash
# Isolated native UI regression checks; never links the real tracker or user projects.
set -euo pipefail
cd "$(dirname "$0")/.."
verify_root=$(mktemp -d "${TMPDIR:-/tmp}/focusfix-task-details.XXXXXX")
trap 'rm -rf -- "$verify_root"' EXIT
sources=()
for name in SessionStorage DailyTimeline SavedSession SessionConditions ReminderEligibility StudyCheckIns ResearchArchiveContract RecordingCoverage SessionTags SessionTagViews Projects AIPlanning AIPlanningSpeech AIPlanningView ChecklistPage ChecklistReordering ChecklistReorderRow ProjectColorChooser ProjectsView TaskPopupLayout TaskDetailsPresentation TaskDeadlinePicker SleepTimePicker TaskCalendarView CollectorFooter WorkAssignments RecordingContract ButtonPressFeedback ButtonPressGeometry; do
    sources+=("FocusFix/FocusFix/$name.swift")
done
xcrun swiftc -D FOCUSFIX_TASK_DETAILS_VERIFICATION -module-cache-path "${FOCUSFIX_NATIVE_VERIFY_CACHE:-$verify_root/module-cache}" "${sources[@]}" \
    verification/projects-preview.swift verification/task-details-preview.swift -o "$verify_root/TaskDetailsVerification"
"$verify_root/TaskDetailsVerification" "${1:-/tmp/focusfix-task-details-previews}"
