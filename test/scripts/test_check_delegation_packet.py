#!/usr/bin/env python3
"""Unit tests for scripts/check_delegation_packet.py (#6900).

Each inconsistency class V-01..V-11 from
docs/DELEGATION_PACKET_SCHEMA_SPEC.md (#6899) must be detected, and a
consistent packet must pass.
"""

from __future__ import annotations

import copy
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[2]
SCRIPTS_DIR = REPO_ROOT / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import check_delegation_packet  # noqa: E402


SCHEMA = json.loads(
    (REPO_ROOT / "docs" / "schemas" / "delegation_packet.schema.json").read_text(
        encoding="utf-8"
    )
)
EXAMPLE = json.loads(
    (
        REPO_ROOT
        / "docs"
        / "schemas"
        / "examples"
        / "delegation_packet.example.json"
    ).read_text(encoding="utf-8")
)

RESULT = {
    "changedFiles": [],
    "validationResult": "design decision recorded",
    "links": ["https://github.com/kanta13jp1/my_web_app/issues/6900"],
    "remainingRisk": "none",
    "nextOwner": "Codex #1",
    "subagentEvidence": "none",
}


def valid_packet() -> dict:
    return copy.deepcopy(EXAMPLE)


def rules(packet: object) -> set[str]:
    return {v.rule for v in check_delegation_packet.validate_packet(packet, SCHEMA)}


class CheckDelegationPacketTests(unittest.TestCase):
    def test_checked_in_example_packet_passes(self) -> None:
        self.assertEqual(rules(valid_packet()), set())

    def test_v01_missing_required_field_detected(self) -> None:
        packet = valid_packet()
        del packet["objective"]
        self.assertIn("V-01", rules(packet))

    def test_v01_empty_required_string_detected(self) -> None:
        packet = valid_packet()
        packet["objective"] = "  "
        self.assertIn("V-01", rules(packet))

    def test_v01_bad_types_detected(self) -> None:
        for mutate in (
            lambda p: p.update(issueNumber=0),
            lambda p: p.update(packetId="not-a-uuid"),
            lambda p: p.update(dueDate="2026/12/20"),
            lambda p: p.update(fromLane="L9"),
            lambda p: p.update(allowedWriteSet=[]),
            lambda p: p.update(artifacts=[{"type": "issue"}]),
        ):
            packet = valid_packet()
            mutate(packet)
            with self.subTest(packet=packet):
                self.assertIn("V-01", rules(packet))

    def test_v02_unknown_field_detected(self) -> None:
        packet = valid_packet()
        packet["surpriseField"] = True
        self.assertIn("V-02", rules(packet))

    def test_v02_unknown_nested_field_detected(self) -> None:
        packet = valid_packet()
        packet["artifacts"][0]["surprise"] = 1
        self.assertIn("V-02", rules(packet))

    def test_v03_same_lane_detected(self) -> None:
        packet = valid_packet()
        packet["toLane"] = packet["fromLane"]
        self.assertIn("V-03", rules(packet))

    def test_v04_non_1x_version_detected(self) -> None:
        packet = valid_packet()
        packet["packetVersion"] = "2.0.0"
        self.assertIn("V-04", rules(packet))

    def test_v05_review_result_without_result_detected(self) -> None:
        packet = valid_packet()
        packet["kind"] = "review_result"
        self.assertIn("V-05", rules(packet))
        packet["result"] = copy.deepcopy(RESULT)
        self.assertNotIn("V-05", rules(packet))

    def test_v05_l3_origin_without_result_detected(self) -> None:
        packet = valid_packet()
        packet["fromLane"] = "L3"
        packet["toLane"] = "L2"
        self.assertIn("V-05", rules(packet))

    def test_v06_l1_origin_without_interface_contract_detected(self) -> None:
        packet = valid_packet()
        packet["interfaceContracts"] = []
        self.assertIn("V-06", rules(packet))

    def test_v07_write_set_overlap_detected(self) -> None:
        packet = valid_packet()
        packet["allowedWriteSet"] = ["lib/"]
        packet["prohibitedWriteSet"] = ["lib/"]
        self.assertIn("V-07", rules(packet))

    def test_v07_write_set_prefix_overlap_detected(self) -> None:
        packet = valid_packet()
        packet["allowedWriteSet"] = ["docs/schemas/delegation_packet.schema.json"]
        packet["prohibitedWriteSet"] = ["docs/"]
        self.assertIn("V-07", rules(packet))

    def test_v08_review_request_without_artifacts_detected(self) -> None:
        packet = valid_packet()
        packet["kind"] = "review_request"
        packet["artifacts"] = []
        self.assertIn("V-08", rules(packet))

    def test_v09_rework_request_without_supersedes_detected(self) -> None:
        packet = valid_packet()
        packet["kind"] = "rework_request"
        packet.pop("supersedesPacketId", None)
        self.assertIn("V-09", rules(packet))

    def test_v10_literal_tbd_placeholder_detected(self) -> None:
        packet = valid_packet()
        packet["dueDate"] = "TBD"
        self.assertIn("V-10", rules(packet))

    def test_v10_tbd_without_decision_owner_detected(self) -> None:
        packet = valid_packet()
        packet["tbdFields"] = [{"field": "dueDate", "decisionOwner": ""}]
        self.assertIn("V-10", rules(packet))

    def test_v10_tbd_unknown_field_detected(self) -> None:
        packet = valid_packet()
        packet["tbdFields"] = [{"field": "nope", "decisionOwner": "User"}]
        self.assertIn("V-10", rules(packet))

    def test_v10_well_formed_tbd_passes(self) -> None:
        packet = valid_packet()
        packet["tbdFields"] = [
            {"field": "dueDate", "decisionOwner": "User", "dueDate": "2026-12-25"}
        ]
        self.assertEqual(rules(packet), set())

    def test_v11_self_supersede_detected(self) -> None:
        packet = valid_packet()
        packet["supersedesPacketId"] = packet["packetId"]
        self.assertIn("V-11", rules(packet))

    def test_v11_duplicate_packet_id_across_packets_detected(self) -> None:
        results = check_delegation_packet.validate_packets(
            [valid_packet(), valid_packet()], SCHEMA
        )
        self.assertEqual({v.rule for v in results[0]}, set())
        self.assertIn("V-11", {v.rule for v in results[1]})

    def test_non_object_packet_detected(self) -> None:
        self.assertIn("V-01", rules(["not", "a", "packet"]))

    def test_cli_exit_codes(self) -> None:
        script = SCRIPTS_DIR / "check_delegation_packet.py"
        with tempfile.TemporaryDirectory() as tmp:
            good = Path(tmp) / "good.json"
            good.write_text(json.dumps(valid_packet()), encoding="utf-8")
            bad_packet = valid_packet()
            bad_packet["toLane"] = bad_packet["fromLane"]
            bad = Path(tmp) / "bad.json"
            bad.write_text(json.dumps(bad_packet), encoding="utf-8")
            broken = Path(tmp) / "broken.json"
            broken.write_text("{not json", encoding="utf-8")

            ok_run = subprocess.run(
                [sys.executable, str(script), str(good)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(ok_run.returncode, 0, ok_run.stdout + ok_run.stderr)
            self.assertIn("OK", ok_run.stdout)

            bad_run = subprocess.run(
                [sys.executable, str(script), str(bad)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(bad_run.returncode, 1, bad_run.stdout + bad_run.stderr)
            self.assertIn("[V-03]", bad_run.stdout)

            broken_run = subprocess.run(
                [sys.executable, str(script), str(broken)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(
                broken_run.returncode, 1, broken_run.stdout + broken_run.stderr
            )

    def test_cli_default_validates_checked_in_example(self) -> None:
        script = SCRIPTS_DIR / "check_delegation_packet.py"
        run = subprocess.run(
            [sys.executable, str(script)],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(run.returncode, 0, run.stdout + run.stderr)


if __name__ == "__main__":
    unittest.main()
