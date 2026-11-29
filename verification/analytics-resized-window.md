# Analytics in the resized collector

The placeholder charts previously imposed a minimum panel height larger than
the shorter collector, pushing the Analytics header and Badges control outside
the visible window.

The chart region now takes the remaining height and scales its illustrative
charts accordingly. At very short heights, only the chart region scrolls; the
header, title, collapse button, and Badges control remain visible. The badge
collection keeps its existing scroll behavior. Badge details use their natural
size when it fits and a scrolling fallback when it does not, with a visible
close button in either case.

## Validation

- Debug macOS build passed with code signing disabled.
- Native synthetic preview inspected at 525, 490, and 360 points high, at the
  production 359-point panel width, in light and dark appearances.
- At the resized window height, the complete header, Coming soon card, and
  Badges control fit within the panel with padding on both ends.
- At 360 points, the header and Badges stay visible while charts scroll.
- Opened earned and locked badge details, exercised the scrolling fallback,
  reached the final badge in the collection, and closed details successfully.
- The reusable preview supports `bash scripts/preview-badges.sh --panel-only`
  with a height picker for 360, 490, 525, and 620 points.
- `git diff --check` passed.

The preview used synthetic tracker/account stand-ins and separate preferences.
The production app was not launched or installed for this verification. This
source fix has not yet been packaged into a new public release.
