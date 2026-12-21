"""
Team Copilot — Gate 3 Wrapper 3-Case Self-Check
Status: CURRENT BUILD — IN TESTING, NOT FINISHED

Save to: tests/test_ridewire_colab_gate3_wrapper.py
Run from repo root:
    python3 -m unittest tests/test_ridewire_colab_gate3_wrapper.py -v
"""

from __future__ import annotations

import unittest
from typing import Any, Dict

from src.gate3.ridewire_colab_gate3_wrapper import (
    ALLOWED_VERDICTS,
    RideWireColabGate3Wrapper,
)

class MockRideWireColabEngine:
    """Simulates RideWireColab without the legacy StandardEncryption parameter."""

    def __init__(self) -> None:
        self.calls: int = 0

    def execute_ridewire_autonomous_engine(self, packet: Dict[str, Any]) -> Dict[str, Any]:
        self.calls += 1
        return {"status": "OK", "packet_id": packet.get("packet_id")}

class TestRideWireColabGate3Wrapper(unittest.TestCase):
    def setUp(self) -> None:
        self.engine = MockRideWireColabEngine()
        self.wrapper = RideWireColabGate3Wrapper(
            colab_engine=self.engine,
            stress_threshold_mpa=152.0,
        )

    def test_case_1_pass_sealed_and_byte_identical_replay(self) -> None:
        packet = {
            "packet_id": "PKT-001",
            "domain": "DRONE",
            "timestamp_ns": 1766298000000000000,
            "sensor_ok": True,
            "ghost_flag": False,
            "readings": {"stress_mpa": 140.0},
        }

        res1 = self.wrapper.evaluate(packet)
        self.assertEqual(res1.verdict, "PASS_SEALED")
        self.assertIn(res1.verdict, ALLOWED_VERDICTS)
        self.assertEqual(res1.reason, "ALL_CHECKS_WITHIN_BOUNDS")
        self.assertEqual(res1.stress_mpa, 140.0)
        self.assertEqual(self.engine.calls, 1)

        # Byte-identical replay check on a fresh wrapper instance with identical input
        twin_wrapper = RideWireColabGate3Wrapper(
            colab_engine=MockRideWireColabEngine(),
            stress_threshold_mpa=152.0,
        )
        res2 = twin_wrapper.evaluate(packet)
        self.assertEqual(res1.to_canonical_json(), res2.to_canonical_json())
        self.assertEqual(res1.payload_sha256, res2.payload_sha256)
        self.assertEqual(res1.audit_chain_sha256, res2.audit_chain_sha256)

    def test_case_2_fail_rejected_at_152_50_mpa(self) -> None:
        packet = {
            "packet_id": "PKT-002",
            "domain": "TANK",
            "timestamp_ns": 1766298001000000000,
            "sensor_ok": True,
            "ghost_flag": False,
            "readings": {"stress_mpa": 152.50},
        }

        res = self.wrapper.evaluate(packet)
        self.assertEqual(res.verdict, "FAIL_REJECTED")
        self.assertIn(res.verdict, ALLOWED_VERDICTS)
        self.assertEqual(res.reason, "STRESS_BREACH:152.50>152.00_MPa")
        self.assertEqual(res.stress_mpa, 152.50)

    def test_case_3_refuse_on_ghost_or_corrupt_telemetry(self) -> None:
        # 3a: Ghost telemetry flagged -> REFUSE (must not invoke colab engine)
        ghost_packet = {
            "packet_id": "PKT-003A",
            "domain": "DRONE",
            "timestamp_ns": 1766298002000000000,
            "sensor_ok": True,
            "ghost_flag": True,
            "readings": {"stress_mpa": 120.0},
        }
        res_ghost = self.wrapper.evaluate(ghost_packet)
        self.assertEqual(res_ghost.verdict, "REFUSE")
        self.assertEqual(res_ghost.reason, "GHOST_TELEMETRY_QUARANTINED")
        self.assertIsNone(res_ghost.stress_mpa)

        # 3b: Corrupt / unhealthy sensor -> REFUSE
        corrupt_packet = {
            "packet_id": "PKT-003B",
            "domain": "UNIFORM",
            "timestamp_ns": 1766298003000000000,
            "sensor_ok": False,
            "ghost_flag": False,
            "readings": {"stress_mpa": 110.0},
        }
        res_corrupt = self.wrapper.evaluate(corrupt_packet)
        self.assertEqual(res_corrupt.verdict, "REFUSE")
        self.assertEqual(res_corrupt.reason, "SENSOR_INTEGRITY_FALSE_OR_CORRUPT")
        self.assertIsNone(res_corrupt.stress_mpa)

        # 3c: Missing required fields -> REFUSE
        incomplete_packet = {
            "packet_id": "PKT-003C",
            "domain": "SHIP",
        }
        res_missing = self.wrapper.evaluate(incomplete_packet)
        self.assertEqual(res_missing.verdict, "REFUSE")
        self.assertTrue(res_missing.reason.startswith("MISSING_FIELDS:"))
        self.assertIsNone(res_missing.stress_mpa)

        # Confirm engine was never called on refused packets
        self.assertEqual(self.engine.calls, 0)

if __name__ == "__main__":
    unittest.main()
