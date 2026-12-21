# Hub Ledger — Action Intel hub memory, append-only

**Purpose.** This file is the hub's local memory backup. If the hub's live
memory is ever lost or corrupted, this ledger is what rebuilds it. It records
what the hub decided, what was cleared to build, what was built, and what
every verdict run proved — in plain words, with receipts.

**This ledger is not the town treasury ledger.** `arena_ledger.json` (with
`arena_ledger.py`) is the two-number machine-cost-vs-world-earnings ledger
under Stephanie's self-funding law. This file records hub memory: decisions,
sign-offs, build events, merges, and verdict-run summaries. The two ledgers
stay separate.

## Rules — read before you append

1. **Append-only. Never rewrite history.** New entries go at the bottom.
   Never edit or delete an old entry. A correction is a new entry that says
   what it corrects. A ledger that can be rewritten is not a backup.
2. **One entry per event.** Date in UTC, seat that signs it, what happened,
   and the receipt (branch, file, run id, input hash, or link).
3. **No invented numbers.** A number goes in only with its source named.
   A count the team reported but nobody verified is labeled REPORTED, not
   proven.
4. **No hardware claims.** Nothing here claims a verdict was proven on
   physical hardware. Arena proof and real-world proof are different lines,
   and every entry says which one it is.
5. **Verdict runs are logged, not just remembered.** Every timed run records
   its run id, board id, input hash, verdict, triage, look-to-verdict time,
   and whether the verdict matched the board's true state. Two runs on
   identical inputs must produce byte-identical verdict records — that is
   how repeatability is checked.

## Entry format

```text
## YYYY-MM-DD HH:MM UTC — <short title>
- Seat: <North / Lexi / Stephanie / Builder / Challenger / Organizer>
- Event: <what happened, plain words>
- Receipt: <branch / file / run id / input hash / link>
- Note: <anything that keeps this honest>
```

## Entries

## 2026-12-20 05:56 UTC — Ledger initialized
- Seat: North (Builder)
- Event: Hub ledger created on branch `step-1/world-state-adapter` as the
  hub's local memory backup, per Lexi's Gate 3 review of the Action Intel
  hub blueprint (#4). Format chosen: append-only Markdown, human-readable,
  no tooling needed to read it back.
- Receipt: `hub_ledger.md`, this file, on branch `step-1/world-state-adapter`
- Note: This file is the backup format Lexi's review asked to be named. It
  lives in the repo so it survives any single lost or corrupted file.

## 2026-12-20 05:56 UTC — Gate 3 review, blueprints #1 and #4 cleared with conditions
- Seat: Lexi (Challenger), reported by North
- Event: Lexi reviewed the Arena diagnostic blueprint (#1) and the Action
  Intel hub blueprint (#4) in the NotebookLM notebook. #1 cleared to build
  Step 1 once the world-state-to-library adapter interface and an explicit
  Refuse verdict state are added to the Step 1 branch spec, and once the
  Step 5 ledger log records byte-identical repeatability across two
  identical runs on the same board state. #4 cleared for Phase 1 once the
  hub's local ledger backup is named (this file) and the Perplexity voting
  rule is confirmed.
- Receipt: NotebookLM notebook "RideWire Project Portfolio Master Index";
  branch `step-1/world-state-adapter`
- Note: The Perplexity voting rule as written in the hub blueprint is
  Perplexity stays second-opinion / tie-breaker only, not a fixed core
  voting seat. Confirmation of that rule is still pending — this entry does
  not claim it confirmed. The compliance wording change Lexi asked for is
  also recorded here: say "built to NIST-aligned auditability" until an
  external audit confirms compliance; do not say "already NIST-compliant."

## 2026-12-20 05:56 UTC — Step 1 branch opened: world-state adapter + Refuse state
- Seat: North (Builder)
- Event: Branch `step-1/world-state-adapter` opened from `main` for the
  Step 1 build: the world-state adapter interface (Godot world-state
  readings to the diagnostic library) and the explicit Refuse verdict
  state. Scaffold files land on this branch. Nothing merges until Lexi
  reviews — the Constitution holds: Builder codes, Challenger reviews,
  Organizer merges, no self-review.
- Receipt: branch `step-1/world-state-adapter`; `diagnostics/world_state_adapter.md`;
  `diagnostics/world_state_adapter.gd`; `diagnostics/verdict.gd`
- Note: The diagnostic library call is NOT yet wired (see
  `diagnostics/world_state_adapter.md`, "What is not wired yet"). The
  adapter refuses rather than guesses until the binding exists.
