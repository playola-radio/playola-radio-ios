# 003 — Song intro uploads — Owner answers

## Blocker — "demo env does not enable this feature": the record-intro page can't be reached in the app on develop, so no UX evidence could be recorded

Expected, and not a defect in PR 1. The record-intro screen's only entry point is
the mic button in `LibraryPageView` (`LibraryPageModel.recordIntroButtonTapped`), and
`LibraryPageView` is no longer presented anywhere on `develop` since the broadcast-mode
3-tab redesign (`c9beb95b`). Re-homing Library is Step 3 of the "Artist 3-tab IA" effort
in `LONG_RUNNING.md`, which is still pending. `Design.md` assumed "Station tab → Library
(existing LibraryPage) … as today," but the code no longer has that path.

**Decision: defer.** Do not add an entry point in this feature. The record-intro page
becomes reachable when Step 3 of the 3-tab IA re-homes Library; this feature will be
demoed and evidenced then. Waive UX evidence for now — record it on the PR as:

> UX evidence: none — demo env does not enable this feature; the record-intro page is
> unreachable on develop until the pending 3-tab Library re-home (LONG_RUNNING.md
> "Artist 3-tab IA", Step 3). Deferred by owner.

Proceed to open PR 1 without evidence.

## Blocker — "needs owner": how do curators reach the record-intro page?

Out of scope for 003. It rides on the pending 3-tab Library re-home, **not** an interim
entry point. Build only what PR 1's section of the plan asks for and open the PR.

## The two failed checks are not PR 1's to fix — proceed anyway

- `xcodebuild test … ListeningHistoryPageTests/detailJoinsAnInFlightLibraryRequest`
  hangs on a pre-existing flaky test this branch does not touch (its stub yields
  `started` before storing the continuation). Skip it on the command line as before;
  do not treat it as a blocker for this PR.
- `make demo-env` failing with "Unable to find application named 'Simulator'" is a local
  environment issue, not a problem with this change. It does not block opening the PR,
  since UX evidence is waived above.
