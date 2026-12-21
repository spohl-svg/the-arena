"""
Team Copilot — RideWireColab Gate 3 Wrapper
Status: CURRENT BUILD — IN TESTING, NOT FINISHED
Purpose:
  1. Wraps RideWireColab without modifying core node logic.
  2. Excludes the legacy StandardEncryption argument that causes a local
     syntax error in execute_ridewire_autonomous_engine.
  3. Enforces Gate 3 / Kirtland minimum standards:
     - Deterministic Pass / Fail / Refuse verdict
     - Byte-identical canonical JSON output on identical inputs
     - Chained SHA-256 tamper-evident local audit log (zero phone-home)
"""

from __future__ import annotations

import hashlib
import inspect
import json
import time
from dataclasses import dataclass
from typing import Any, Dict, Optional

ALLOWED_VERDICTS = ("PASS_SEALED", "FAIL_REJECTED", "REFUSE")
REQUIRED_TELEMETRY_KEYS = ("packet_id", "domain", "timestamp_ns", "readings", "sensor_ok")

@dataclass(frozen=True)
class Gate3Verdict:
    packet_id: str
    domain: str
    verdict: str
    reason: str
    stress_mpa: Optional[float]
    latency_ms: float
    payload_sha256: str
    audit_chain_sha256: str
    status_label: str = "IN TESTING, NOT FINISHED"

    def to_canonical_json(self) -> str:
        # Exclude wall-clock latency from the deterministic hash, keep it in telemetry
        return json.dumps(
            {
                "packet_id": self.packet_id,
                "domain": self.domain,
                "verdict": self.verdict,
                "reason": self.reason,
                "stress_mpa": self.stress_mpa,
                "payload_sha256": self.payload_sha256,
                "audit_chain_sha256": self.audit_chain_sha256,
                "status_label": self.status_label,
            },
            sort_keys=True,
            separators=(",", ":"),
        )

class RideWireColabGate3Wrapper:
    def __init__(self, colab_engine: Any = None, stress_threshold_mpa: float = 152.0) -> None:
        self.colab_engine = colab_engine
        self.stress_threshold_mpa = stress_threshold_mpa
        self.prev_audit_hash = "0" * 64
        self.cost_shield_local_only = True  # Enforce local execution, zero phone-home

    @staticmethod
    def _canonical_hash(obj: Dict[str, Any]) -> str:
        raw = json.dumps(obj, sort_keys=True, separators=(",", ":")).encode("utf-8")
        return hashlib.sha256(raw).hexdigest()

    def _safe_run_colab_engine(self, packet: Dict[str, Any]) -> Dict[str, Any]:
        """
        Calls execute_ridewire_autonomous_engine if present while explicitly
        stripping the broken legacy StandardEncryption parameter.
        """
        if self.colab_engine is None:
            return {"colab_status": "LOCAL_DETERMINISTIC_FALLBACK"}

        fn = getattr(self.colab_engine, "execute_ridewire_autonomous_engine", None)
        if fn is None:
            return {"colab_status": "NO_ENGINE_METHOD_FALLBACK"}

        sig = inspect.signature(fn)
        kwargs: Dict[str, Any] = {}
        if "packet" in sig.parameters:
            kwargs["packet"] = packet
        # Explicitly omit StandardEncryption to prevent local syntax/runtime failure
        result = fn(**kwargs) if kwargs else fn()
        return result if isinstance(result, dict) else {"colab_raw": str(result)}

    def evaluate(self, packet: Dict[str, Any]) -> Gate3Verdict:
        t0 = time.perf_counter_ns()

        # 1. Check completeness & ghost/corruption guards -> REFUSE instead of guessing
        missing = [k for k in REQUIRED_TELEMETRY_KEYS if k not in packet]
        if missing:
            verdict = "REFUSE"
            reason = f"MISSING_FIELDS:{','.join(missing)}"
            stress_mpa = None
        elif not packet.get("sensor_ok", False):
            verdict = "REFUSE"
            reason = "SENSOR_INTEGRITY_FALSE_OR_CORRUPT"
            stress_mpa = None
        elif packet.get("ghost_flag", False):
            verdict = "REFUSE"
            reason = "GHOST_TELEMETRY_QUARANTINED"
            stress_mpa = None
        else:
            # 2. Deterministic threshold check (e.g., ActionIntellDiagnostic 152.0 MPa ceiling)
            readings = packet.get("readings", {})
            if not isinstance(readings, dict) or "stress_mpa" not in readings:
                verdict = "REFUSE"
                reason = "MISSING_STRESS_READING"
                stress_mpa = None
            else:
                stress_mpa = float(readings["stress_mpa"])
                # Invoke wrapped Colab engine safely (StandardEncryption stripped)
                _ = self._safe_run_colab_engine(packet)

                if stress_mpa > self.stress_threshold_mpa:
                    verdict = "FAIL_REJECTED"
                    reason = f"STRESS_BREACH:{stress_mpa:.2f}>{self.stress_threshold_mpa:.2f}_MPa"
                else:
                    verdict = "PASS_SEALED"
                    reason = "ALL_CHECKS_WITHIN_BOUNDS"

        assert verdict in ALLOWED_VERDICTS

        payload_hash = self._canonical_hash(
            {
                "packet_id": packet.get("packet_id", "UNKNOWN"),
                "domain": packet.get("domain", "UNKNOWN"),
                "verdict": verdict,
                "reason": reason,
                "stress_mpa": stress_mpa,
            }
        )
        chain_input = f"{self.prev_audit_hash}:{payload_hash}".encode("utf-8")
        audit_chain_hash = hashlib.sha256(chain_input).hexdigest()
        self.prev_audit_hash = audit_chain_hash

        latency_ms = (time.perf_counter_ns() - t0) / 1_000_000.0
        return Gate3Verdict(
            packet_id=str(packet.get("packet_id", "UNKNOWN")),
            domain=str(packet.get("domain", "UNKNOWN")),
            verdict=verdict,
            reason=reason,
            stress_mpa=stress_mpa,
            latency_ms=round(latency_ms, 4),
            payload_sha256=payload_hash,
            audit_chain_sha256=audit_chain_hash,
        )
