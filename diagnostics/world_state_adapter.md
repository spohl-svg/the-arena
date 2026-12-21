# World-State Adapter — Interface Specification (Step 1)

**Status: SCAFFOLD, IN TESTING, NOT FINISHED.** This file defines the exact
interface between the Godot world and the diagnostic library. The packet
format, the quality gates, and the Refuse rules below are the contract. The
library call itself is not yet wired — see "What is not wired yet."

**Branch:** `step-1/world-state-adapter` · **Godot:** 4.3, Forward Plus ·
**Library:** `~/workspace/ridewire-diagnostic/`, `src/data/deepDtcWriteups.ts`

## 1. The boundary — one library, two homes

The diagnostic library is TypeScript. The Arena world is GDScript (Godot 4).
They do not call each other directly. They talk through one JSON packet,
defined below. The packet is the whole interface. If a field is not in the
packet, the library never sees it. If a reading is not in the world state,
the packet never carries it.

```
Godot world state (board object)
        │  WorldStateAdapter.build_packet()
        ▼
Reading packet (JSON, exact schema in §2)
        │  quality gates (§3) — bad packet → REFUSE, never a guess
        ▼
diagnose(packet) → DiagnosticVerdict (§4)   ← NOT YET WIRED (§5)
        │  verdict record (§6) → hub ledger
        ▼
Viewer screen: readings, verdict, reasoning, clock
```

## 2. The reading packet — exact schema

One packet per look. One look is one drone camera read of one board.

```json
{
  "schema_version": 1,
  "board_id": "board-proving-grounds-01",
  "run_id": "run-2026-12-20-0001",
  "captured_at_utc": "2026-12-20T05:56:00Z",
  "fault_code": "P0300",
  "readings": {
    "voltage_v": 12.4,
    "current_a": 1.8,
    "temperature_c": 21.5,
    "vibration_rms": 0.02,
    "continuity_ohms": 0.4,
    "resistance_ohms": 48.2
  },
  "sources": {
    "voltage_v": "board-sensor-a",
    "continuity_ohms": "board-sensor-a"
  }
}
```

**Field rules:**

| Field | Type | Required | Rule |
|---|---|---|---|
| `schema_version` | int | yes | Must be `1`. Any other version → REFUSE ("unknown packet schema"). |
| `board_id` | string | yes | The board object in world state. Empty → REFUSE. |
| `run_id` | string | yes | Unique per run. Reused run id → REFUSE ("run id already logged"). |
| `captured_at_utc` | string | yes | ISO 8601 UTC. Unparseable → REFUSE. |
| `fault_code` | string or null | no | The code the board carries, if any. `null` means the board carries no code. A code with no matching library record → REFUSE (never guess a code). |
| `readings.voltage_v` | number | yes | Board voltage, volts. |
| `readings.continuity_ohms` | number | yes | Continuity, ohms. |
| `readings.current_a` | number or null | no | Board current, amps. |
| `readings.temperature_c` | number or null | no | Board temperature, Celsius. |
| `readings.vibration_rms` | number or null | no | Vibration, RMS. Unit is recorded with the reading; the unit is part of the packet, not assumed. |
| `readings.resistance_ohms` | number or null | no | Resistance, ohms. |
| `sources` | object | no | Which world-state source produced each reading. Present when a channel has more than one source; used by the conflict gate (§3). |

**Units are in the field names.** A reading without its unit is not a
reading. No silent unit conversion anywhere in the adapter.

## 3. Quality gates — bad read, no verdict

The gates run in order. The first gate that fails ends the run with a
REFUSE verdict and its reason. No gate is ever skipped to get a verdict out.

1. **Presence.** Every required field present and the right type. Missing or
   mistyped → REFUSE ("missing required reading: <field>").
2. **Finite.** Every numeric reading finite — not NaN, not infinite.
   Non-finite → REFUSE ("non-finite reading: <field>").
3. **Physical.** `continuity_ohms >= 0` and `resistance_ohms >= 0`. A
   negative resistance is physically impossible; a negative value means the
   sensor or the world state is wrong, not the board. Negative → REFUSE
   ("impossible reading: <field> is negative").
4. **Conflict.** If `sources` lists two different sources for the same
   channel and their values differ, the readings disagree and the engine
   does not pick a side. Differing duplicate sources → REFUSE
   ("conflicting readings: <field>").
5. **Unknown code.** `fault_code` present but no record in the library with
   that code → REFUSE ("unknown fault code: <code>"). The engine never
   guesses a code it has not seen.
6. **Synthetic record.** The matched library record's `verificationStatus`
   is `SAMPLE` (synthetic / illustrative, not for real-world use) → REFUSE
   ("matched record is a synthetic sample"). A verdict built on a sample is
   not a verdict.
7. **Schema.** `schema_version` is not `1` → REFUSE ("unknown packet
   schema").

No thresholds are invented here. There is no "voltage looks low" rule and
no "temperature looks high" rule in the adapter — those judgments belong to
the library's pinpoint tests, which carry their own expected readings.
The adapter's job is only: is this packet complete, finite, physical, and
uncontested? If not, it refuses.

## 4. The verdict — Pass / Fail / Refuse

```json
{
  "run_id": "run-2026-12-20-0001",
  "board_id": "board-proving-grounds-01",
  "verdict": "PASS",
  "triage": "green",
  "dtc_code": "P0300",
  "matched_record": "P0300",
  "record_verification_status": "TEMPLATE",
  "reasoning": ["matched record P0300", "pinpoint test: expected reading met"],
  "refuse_reason": null,
  "input_hash": "sha256:<hex of canonical packet JSON>",
  "look_to_verdict_ms": 142,
  "recorded_at_utc": "2026-12-20T05:56:01Z"
}
```

**Verdict values:** `PASS` | `FAIL` | `REFUSE`. **Triage values:**
`green` | `yellow` | `red` — the same triage the Nurse view uses in the
app (green = go, yellow = attention soon, red = stop now).

**Mapping from a matched library record** (the record's `severity` field,
`RED` | `AMBER` | `GREEN`):

| Record severity | Verdict | Triage | Meaning |
|---|---|---|---|
| `GREEN` | `PASS` | green | No fault found. |
| `AMBER` | `FAIL` | yellow | Fault found, attention soon. |
| `RED` | `FAIL` | red | Fault found, stop now. |

Yellow is a FAIL, not a pass — in the app's Nurse view, yellow means
"attention soon," and a board that needs attention soon has not passed.

**REFUSE is never a pass and never a fault finding.** It means: no verdict
could be reached, and no verdict is claimed. A REFUSE always carries a
`refuse_reason` (mandatory, never null on a REFUSE) and a null `dtc_code`
unless a code was matched before the refusing gate fired. A REFUSE with
triage `red` means "stop and check the readings" — it does not mean a fault
was found on the board.

**Repeatability.** `input_hash` is the SHA-256 of the canonical JSON of the
input packet (keys sorted, no whitespace). Two runs on identical inputs
must produce byte-identical verdict records — same hash, same verdict,
same reasoning. That is how Step 5 checks repeatability, and it is the
check Lexi's review requires in the ledger log.

**Timing.** `look_to_verdict_ms` is measured from the drone's camera read
to the verdict landing, and shown on screen. The clock is part of the
proof. A verdict without a measured time is an incomplete record.

## 5. What is not wired yet — honest list

- **The library call.** There is no exported verdict function in the
  diagnostic app today (verified by search, Dec 20, 2026: verdicts in the
  app come from `Scenario.triageLevel` plus the matched record's severity
  in the Nurse view). The binding that carries a validated packet into the
  TypeScript library and returns a `DiagnosticVerdict` does not exist yet.
  Until it exists, `WorldStateAdapter.request_verdict()` returns REFUSE
  ("library binding not wired"). The binding is the next build step, and
  its shape — JavaScriptBridge in the web export, or a local bridge
  service — is to be decided and reviewed before Step 3 (Fly the drone).
- **The board object.** Step 2 builds the board in the world. The adapter
  reads world state; it does not create it.
- **The drone.** Step 3 flies the drone. The adapter does not fly.
- **The viewer screen.** Step 4 shows the four-part screen. The adapter
  produces the record the screen shows.
- **Pipe measurement.** Not in this adapter. The pipe quality tool (wall,
  diameters, shrink, length) is a separate module, not yet built.

## 6. The library, as verified — no invented numbers

- The write-ups file `src/data/deepDtcWriteups.ts` holds **13 records**,
  verified by direct count on Dec 20, 2026. The team's reported
  "17-node library" count (Nov 20, 2026) was **not** verified in that file
  and is not claimed here. The adapter reads whatever the file holds.
- Every record's `fixAdviceStatus` is `TEMPLATE` until proven on a real
  vehicle. Every record stays TEMPLATE until a real test earns it off.
  The adapter passes `record_verification_status` through into every
  verdict record so no verdict can hide what its record is standing on.
- Nothing in this interface claims a verdict proven on physical hardware.
  Arena proof and real-world proof are different lines.

## 7. Files in this step

- `diagnostics/world_state_adapter.gd` — the adapter: packet build,
  quality gates, verdict request (REFUSE until the binding is wired).
- `diagnostics/verdict.gd` — the verdict record: PASS / FAIL / REFUSE,
  triage, reasoning, input hash, timing, ledger serialization.
- `diagnostics/world_state_adapter.md` — this file, the contract.
- `hub_ledger.md` — where verdict-run summaries are logged (Step 5).
