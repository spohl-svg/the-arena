class_name WorldStateAdapter
extends RefCounted
## World-state adapter (Step 1 scaffold).
##
## Builds the reading packet from Godot world-state values, runs the quality
## gates, and asks the diagnostic library for a verdict. The library call is
## NOT yet wired (see world_state_adapter.md §5): until the binding exists,
## request_verdict() returns REFUSE rather than guessing.
##
## Units are in the field names. A reading without its unit is not a reading.
## No silent unit conversion anywhere in this file.

const SCHEMA_VERSION: int = 1

## Required reading channels. A packet missing one of these refuses.
const REQUIRED_READINGS: Array[String] = ["voltage_v", "continuity_ohms"]

## All known reading channels, in canonical packet order.
const READING_ORDER: Array[String] = [
	"voltage_v",
	"current_a",
	"temperature_c",
	"vibration_rms",
	"continuity_ohms",
	"resistance_ohms",
]

## Channels where a negative value is physically impossible.
const NON_NEGATIVE_READINGS: Array[String] = ["continuity_ohms", "resistance_ohms"]


## Build a reading packet from world-state values.
## readings: Dictionary of channel name -> float (or null for absent optional
##   channels). fault_code: String, or "" when the board carries no code.
## sources: Dictionary of channel name -> source name, when a channel has
##   more than one world-state source.
func build_packet(
	board_id: String,
	run_id: String,
	readings: Dictionary,
	fault_code: String = "",
	sources: Dictionary = {}
) -> Dictionary:
	var packet: Dictionary = {
		"schema_version": SCHEMA_VERSION,
		"board_id": board_id,
		"run_id": run_id,
		"captured_at_utc": _utc_now_iso(),
		"fault_code": fault_code if fault_code != "" else null,
		"readings": {},
		"sources": sources,
	}
	for channel in READING_ORDER:
		if readings.has(channel):
			packet["readings"][channel] = readings[channel]
		else:
			packet["readings"][channel] = null
	return packet


## Run the quality gates, in order. Returns the list of refuse reasons.
## Empty list means the packet passed every gate.
func validate_packet(packet: Dictionary) -> Array[String]:
	var reasons: Array[String] = []

	# Gate 7 (schema) runs first: a packet we cannot read is not a packet.
	if packet.get("schema_version", -1) != SCHEMA_VERSION:
		reasons.append("unknown packet schema")
		return reasons

	# Gate 1 (presence).
	for field in ["board_id", "run_id", "captured_at_utc"]:
		var value = packet.get(field, null)
		if typeof(value) != TYPE_STRING or (value as String).is_empty():
			reasons.append("missing required reading: %s" % field)
	if not packet.has("readings") or typeof(packet["readings"]) != TYPE_DICTIONARY:
		reasons.append("missing required reading: readings")
		return reasons
	for channel in REQUIRED_READINGS:
		if not packet["readings"].has(channel) or packet["readings"][channel] == null:
			reasons.append("missing required reading: %s" % channel)
	if not reasons.is_empty():
		return reasons

	# Gate 2 (finite) and Gate 3 (physical).
	for channel in READING_ORDER:
		var value = packet["readings"].get(channel, null)
		if value == null:
			continue
		if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
			reasons.append("missing required reading: %s (not a number)" % channel)
			continue
		if not is_finite(float(value)):
			reasons.append("non-finite reading: %s" % channel)
		elif channel in NON_NEGATIVE_READINGS and float(value) < 0.0:
			reasons.append("impossible reading: %s is negative" % channel)
	if not reasons.is_empty():
		return reasons

	# Gate 4 (conflict): two sources, one channel, different values.
	var sources: Dictionary = packet.get("sources", {})
	for channel in sources.keys():
		if not packet["readings"].has(channel):
			continue
		# A source entry is "source-a|source-b" when two sources reported.
		var named = str(sources[channel])
		if "|" in named:
			reasons.append("conflicting readings: %s" % channel)
	if not reasons.is_empty():
		return reasons

	# Gate 5 (unknown code) and Gate 6 (synthetic record) need the library.
	# They are checked by the binding in request_verdict(); see §5 of the
	# interface spec. The adapter never guesses a code it has not seen.
	return reasons


## Canonical JSON for the input hash: fixed key order, no whitespace.
## Two packets with the same values produce the same string, so the same
## inputs always produce the same hash. That is how Step 5 checks
## byte-identical repeatability.
func canonical_packet_json(packet: Dictionary) -> String:
	var parts: Array[String] = []
	parts.append('"schema_version":%d' % int(packet.get("schema_version", 0)))
	parts.append('"board_id":%s' % JSON.stringify(str(packet.get("board_id", ""))))
	parts.append('"run_id":%s' % JSON.stringify(str(packet.get("run_id", ""))))
	parts.append('"captured_at_utc":%s' % JSON.stringify(str(packet.get("captured_at_utc", ""))))
	var fault = packet.get("fault_code", null)
	parts.append('"fault_code":%s' % ("null" if fault == null else JSON.stringify(str(fault))))
	var reading_parts: Array[String] = []
	for channel in READING_ORDER:
		var value = packet["readings"].get(channel, null)
		if value == null:
			reading_parts.append('"%s":null' % channel)
		else:
			reading_parts.append('"%s":%s' % [channel, JSON.stringify(float(value))])
	parts.append('"readings":{%s}' % ",".join(reading_parts))
	return "{%s}" % ",".join(parts)


## SHA-256 of the canonical packet JSON, as a hex string.
func input_hash(packet: Dictionary) -> String:
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(canonical_packet_json(packet).to_utf8_buffer())
	return ctx.finish().hex_encode()


## Ask the library for a verdict. Runs the gates first; any failed gate
## ends the run with REFUSE. A packet that passes every gate STILL refuses
## until the library binding is wired — the adapter refuses rather than
## guesses. look_to_verdict_ms is measured from this call's start.
func request_verdict(packet: Dictionary) -> DiagnosticVerdict:
	var started_ms: int = Time.get_ticks_msec()
	var run_id: String = str(packet.get("run_id", ""))
	var board_id: String = str(packet.get("board_id", ""))
	var hash: String = input_hash(packet)

	var reasons: Array[String] = validate_packet(packet)
	if not reasons.is_empty():
		var refused: DiagnosticVerdict = DiagnosticVerdict.make_refuse(
			run_id, board_id, reasons[0], hash
		)
		refused.look_to_verdict_ms = Time.get_ticks_msec() - started_ms
		return refused

	# Gates 5 and 6 (unknown code, synthetic record) live in the binding.
	# The binding does not exist yet, so there is no verdict to give.
	var not_wired: DiagnosticVerdict = DiagnosticVerdict.make_refuse(
		run_id, board_id, "library binding not wired", hash
	)
	not_wired.look_to_verdict_ms = Time.get_ticks_msec() - started_ms
	return not_wired


func _utc_now_iso() -> String:
	var unix: int = Time.get_unix_time_from_system()
	var dt: Dictionary = Time.get_datetime_dict_from_unix_time(unix, true)
	return "%04d-%02d-%02dT%02d:%02d:%02dZ" % [
		dt["year"], dt["month"], dt["day"], dt["hour"], dt["minute"], dt["second"]
	]
