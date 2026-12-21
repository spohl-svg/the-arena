class_name DiagnosticVerdict
extends RefCounted
## A diagnostic verdict record: PASS / FAIL / REFUSE, with triage.
##
## REFUSE is never a pass and never a fault finding. It means no verdict
## could be reached and none is claimed. A REFUSE always carries a
## refuse_reason (mandatory, never empty on a REFUSE).
##
## Triage is the same green / yellow / red the Nurse view uses in the app:
## green = go, yellow = attention soon, red = stop now. Yellow is a FAIL,
## not a pass — a board that needs attention soon has not passed.

enum Verdict { PASS, FAIL, REFUSE }
enum Triage { GREEN, YELLOW, RED }

var run_id: String = ""
var board_id: String = ""
var verdict: Verdict = Verdict.REFUSE
var triage: Triage = Triage.RED
var dtc_code: String = ""
var matched_record: String = ""
var record_verification_status: String = ""
var reasoning: Array = []
var refuse_reason: String = ""
var input_hash: String = ""
var look_to_verdict_ms: int = -1
var recorded_at_utc: String = ""


## Build a REFUSE verdict. refuse_reason is mandatory — a Refuse without a
## reason is a bug, and the engine never guesses on a bad read.
static func make_refuse(
	p_run_id: String,
	p_board_id: String,
	p_reason: String,
	p_input_hash: String
) -> DiagnosticVerdict:
	var v: DiagnosticVerdict = DiagnosticVerdict.new()
	v.run_id = p_run_id
	v.board_id = p_board_id
	v.verdict = Verdict.REFUSE
	v.triage = Triage.RED
	v.refuse_reason = p_reason
	v.input_hash = p_input_hash
	v.recorded_at_utc = _utc_now_iso()
	return v


## Map a matched library record's severity to a verdict and triage.
## severity comes from the record's `severity` field: RED | AMBER | GREEN.
## Unknown severity refuses — the engine never guesses what a severity means.
static func from_record_severity(
	p_run_id: String,
	p_board_id: String,
	p_dtc_code: String,
	p_severity: String,
	p_record_verification_status: String,
	p_input_hash: String
) -> DiagnosticVerdict:
	var v: DiagnosticVerdict = DiagnosticVerdict.new()
	v.run_id = p_run_id
	v.board_id = p_board_id
	v.dtc_code = p_dtc_code
	v.matched_record = p_dtc_code
	v.record_verification_status = p_record_verification_status
	v.input_hash = p_input_hash
	v.recorded_at_utc = _utc_now_iso()
	match p_severity:
		"GREEN":
			v.verdict = Verdict.PASS
			v.triage = Triage.GREEN
			v.reasoning = ["matched record %s" % p_dtc_code, "severity GREEN: no fault found"]
		"AMBER":
			v.verdict = Verdict.FAIL
			v.triage = Triage.YELLOW
			v.reasoning = ["matched record %s" % p_dtc_code, "severity AMBER: fault found, attention soon"]
		"RED":
			v.verdict = Verdict.FAIL
			v.triage = Triage.RED
			v.reasoning = ["matched record %s" % p_dtc_code, "severity RED: fault found, stop now"]
		_:
			v.verdict = Verdict.REFUSE
			v.triage = Triage.RED
			v.refuse_reason = "unknown record severity: %s" % p_severity
	return v


func verdict_string() -> String:
	match verdict:
		Verdict.PASS:
			return "PASS"
		Verdict.FAIL:
			return "FAIL"
	return "REFUSE"


func triage_string() -> String:
	match triage:
		Triage.GREEN:
			return "green"
		Triage.YELLOW:
			return "yellow"
	return "red"


## Serialize for the hub ledger and the viewer screen. Byte-identical inputs
## produce byte-identical records: same run, same packet, same verdict.
func to_dict() -> Dictionary:
	return {
		"run_id": run_id,
		"board_id": board_id,
		"verdict": verdict_string(),
		"triage": triage_string(),
		"dtc_code": dtc_code if dtc_code != "" else null,
		"matched_record": matched_record if matched_record != "" else null,
		"record_verification_status": record_verification_status,
		"reasoning": reasoning,
		"refuse_reason": refuse_reason if refuse_reason != "" else null,
		"input_hash": input_hash,
		"look_to_verdict_ms": look_to_verdict_ms,
		"recorded_at_utc": recorded_at_utc,
	}


func to_json() -> String:
	return JSON.stringify(to_dict())


static func _utc_now_iso() -> String:
	var unix: int = Time.get_unix_time_from_system()
	var dt: Dictionary = Time.get_datetime_dict_from_unix_time(unix, true)
	return "%04d-%02d-%02dT%02d:%02d:%02dZ" % [
		dt["year"], dt["month"], dt["day"], dt["hour"], dt["minute"], dt["second"]
	]
