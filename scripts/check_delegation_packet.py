#!/usr/bin/env python3
"""Detect inconsistent Delegation Packets (3-lane design review, #6900).

Implements validation rules V-01 to V-11 from
docs/DELEGATION_PACKET_SCHEMA_SPEC.md (defined by #6899). The required-field
set, the allowed field set, and enum values are read from the machine-readable
schema docs/schemas/delegation_packet.schema.json so this checker cannot drift
from the format definition; the cross-field rules that JSON Schema cannot
express (V-07 write-set disjointness, V-08/V-09 kind conditions, V-10 TBD
expression, V-11 packet identity) are checked here directly.

Standard library only: no jsonschema dependency, so the check runs anywhere
the repository's other scripts/ checks run.

Usage:
    python scripts/check_delegation_packet.py [packet.json ...]
    python scripts/check_delegation_packet.py --schema <schema.json> packet.json

With no packet arguments the checked-in example packet is validated.
Exit code 0 means every packet is consistent, 1 means at least one
inconsistency (or unreadable/invalid JSON) was found, 2 is a usage error.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
import uuid
from datetime import date, datetime
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
DEFAULT_SCHEMA = REPO_ROOT / "docs" / "schemas" / "delegation_packet.schema.json"
DEFAULT_PACKET = (
    REPO_ROOT / "docs" / "schemas" / "examples" / "delegation_packet.example.json"
)

# Nested objects whose sub-schema is checked field by field. The sub-schemas
# themselves come from the schema file; this only names where they live.
NESTED_ARRAY_FIELDS = ("artifacts", "interfaceContracts", "tbdFields")
NESTED_OBJECT_FIELDS = ("result",)


class Violation:
    """One inconsistency, tagged with its spec rule id (V-01 .. V-11)."""

    def __init__(self, rule: str, message: str) -> None:
        self.rule = rule
        self.message = message

    def __str__(self) -> str:
        return f"[{self.rule}] {self.message}"

    def __repr__(self) -> str:  # pragma: no cover - debugging aid
        return f"Violation({self.rule!r}, {self.message!r})"


def _is_non_empty_string(value: object) -> bool:
    return isinstance(value, str) and bool(value.strip())


def _check_scalar(
    violations: list[Violation],
    label: str,
    value: object,
    prop: dict,
    rule: str = "V-01",
) -> None:
    """Check one value against the small JSON Schema subset the packet uses."""
    expected = prop.get("type")
    if expected == "string":
        if not isinstance(value, str):
            violations.append(Violation(rule, f"{label} must be a string"))
            return
        if prop.get("minLength", 0) >= 1 and not value.strip():
            violations.append(Violation(rule, f"{label} must not be empty"))
        enum = prop.get("enum")
        if enum is not None and value not in enum:
            violations.append(
                Violation(rule, f"{label}={value!r} is not one of {enum}")
            )
        pattern = prop.get("pattern")
        if pattern and not re.search(pattern, value):
            violations.append(
                Violation(rule, f"{label}={value!r} does not match {pattern}")
            )
        fmt = prop.get("format")
        if fmt == "uuid":
            try:
                uuid.UUID(value)
            except (ValueError, AttributeError, TypeError):
                violations.append(Violation(rule, f"{label} is not a UUID"))
        elif fmt == "date":
            try:
                date.fromisoformat(value)
            except ValueError:
                violations.append(
                    Violation(rule, f"{label}={value!r} is not a YYYY-MM-DD date")
                )
        elif fmt == "date-time":
            try:
                datetime.fromisoformat(value.replace("Z", "+00:00"))
            except ValueError:
                violations.append(
                    Violation(rule, f"{label}={value!r} is not an ISO 8601 date-time")
                )
    elif expected == "integer":
        if not isinstance(value, int) or isinstance(value, bool):
            violations.append(Violation(rule, f"{label} must be an integer"))
        elif "minimum" in prop and value < prop["minimum"]:
            violations.append(
                Violation(rule, f"{label}={value} is below {prop['minimum']}")
            )
    elif expected == "array":
        if not isinstance(value, list):
            violations.append(Violation(rule, f"{label} must be an array"))
            return
        min_items = prop.get("minItems", 0)
        if len(value) < min_items:
            violations.append(
                Violation(rule, f"{label} must contain at least {min_items} item(s)")
            )
        item_prop = prop.get("items", {})
        if item_prop.get("type") == "string":
            for index, item in enumerate(value):
                _check_scalar(violations, f"{label}[{index}]", item, item_prop, rule)
    elif expected == "object":
        if not isinstance(value, dict):
            violations.append(Violation(rule, f"{label} must be an object"))


def _check_nested_object(
    violations: list[Violation], label: str, value: object, prop: dict
) -> None:
    """V-01/V-02 for one nested object (artifact, contract, result, TBD)."""
    if not isinstance(value, dict):
        violations.append(Violation("V-01", f"{label} must be an object"))
        return
    sub_props = prop.get("properties", {})
    for required in prop.get("required", []):
        if required not in value:
            violations.append(
                Violation("V-01", f"{label} is missing required field {required!r}")
            )
    for key, item in value.items():
        if key not in sub_props:
            violations.append(
                Violation("V-02", f"{label} contains unknown field {key!r}")
            )
        else:
            _check_scalar(violations, f"{label}.{key}", item, sub_props[key])


def _write_set_overlap(allowed: list, prohibited: list) -> list[tuple[str, str]]:
    """V-07: exact matches and directory-prefix overlaps between write sets."""

    def normalize(entry: object) -> str:
        text = str(entry).strip().replace("\\", "/")
        return text.rstrip("/")

    overlaps: list[tuple[str, str]] = []
    for allow in allowed:
        a = normalize(allow)
        if not a:
            continue
        for prohibit in prohibited:
            p = normalize(prohibit)
            if not p:
                continue
            if a == p or a.startswith(p + "/") or p.startswith(a + "/"):
                overlaps.append((str(allow), str(prohibit)))
    return overlaps


def validate_packet(packet: object, schema: dict) -> list[Violation]:
    """Return every V-01..V-11 inconsistency in one packet (empty = valid)."""
    violations: list[Violation] = []
    if not isinstance(packet, dict):
        return [Violation("V-01", "packet must be a JSON object")]

    properties: dict = schema.get("properties", {})

    # V-01: required fields present and non-empty / well-typed.
    for required in schema.get("required", []):
        if required not in packet:
            violations.append(
                Violation("V-01", f"missing required field {required!r}")
            )
    for key, value in packet.items():
        # V-02: unknown fields are invalid (additionalProperties: false).
        if key not in properties:
            violations.append(Violation("V-02", f"unknown field {key!r}"))
            continue
        if key in NESTED_ARRAY_FIELDS:
            if not isinstance(value, list):
                violations.append(Violation("V-01", f"{key} must be an array"))
                continue
            item_prop = properties[key].get("items", {})
            for index, item in enumerate(value):
                _check_nested_object(violations, f"{key}[{index}]", item, item_prop)
        elif key in NESTED_OBJECT_FIELDS:
            _check_nested_object(violations, key, value, properties[key])
        else:
            _check_scalar(violations, key, value, properties[key])

    from_lane = packet.get("fromLane")
    to_lane = packet.get("toLane")
    kind = packet.get("kind")

    # V-03: a packet never stays inside one lane.
    if from_lane is not None and from_lane == to_lane:
        violations.append(
            Violation("V-03", f"fromLane and toLane are both {from_lane!r}")
        )

    # V-04: packetVersion is 1.x, matching this schema's major version.
    version = packet.get("packetVersion")
    if isinstance(version, str) and not re.match(r"^1\.[0-9]+\.[0-9]+$", version):
        violations.append(
            Violation("V-04", f"packetVersion {version!r} is not a 1.x version")
        )

    # V-05: review_result and every L3-origin packet carry a result.
    if (kind == "review_result" or from_lane == "L3") and "result" not in packet:
        violations.append(
            Violation(
                "V-05",
                "result is required for review_result and L3-origin packets",
            )
        )

    # V-06: L1-origin packets carry at least one interface contract.
    if from_lane == "L1":
        contracts = packet.get("interfaceContracts")
        if not isinstance(contracts, list) or len(contracts) < 1:
            violations.append(
                Violation(
                    "V-06",
                    "L1-origin packet must carry at least one interfaceContracts entry",
                )
            )

    # V-07: allowed and prohibited write sets must not overlap.
    allowed = packet.get("allowedWriteSet")
    prohibited = packet.get("prohibitedWriteSet")
    if isinstance(allowed, list) and isinstance(prohibited, list):
        for allow, prohibit in _write_set_overlap(allowed, prohibited):
            violations.append(
                Violation(
                    "V-07",
                    f"allowedWriteSet {allow!r} overlaps prohibitedWriteSet {prohibit!r}",
                )
            )

    # V-08: a review request names at least one review target.
    if kind == "review_request":
        artifacts = packet.get("artifacts")
        if not isinstance(artifacts, list) or len(artifacts) < 1:
            violations.append(
                Violation(
                    "V-08",
                    "review_request must carry at least one artifacts entry",
                )
            )

    # V-09: a rework request points at the packet it replaces.
    if kind == "rework_request" and not _is_non_empty_string(
        packet.get("supersedesPacketId")
    ):
        violations.append(
            Violation("V-09", "rework_request must set supersedesPacketId")
        )

    # V-10: TBD values are expressed via tbdFields with a decision owner,
    # never as a literal "TBD" placeholder or a silently missing field
    # (a missing required field is already reported under V-01).
    for key, value in packet.items():
        if isinstance(value, str) and value.strip() == "TBD":
            violations.append(
                Violation(
                    "V-10",
                    f"{key} holds a literal 'TBD' placeholder; list it in "
                    "tbdFields with a decisionOwner instead",
                )
            )
    tbd_fields = packet.get("tbdFields")
    if isinstance(tbd_fields, list):
        seen_tbd: set[str] = set()
        for index, entry in enumerate(tbd_fields):
            if not isinstance(entry, dict):
                continue  # shape already reported under V-01
            field = entry.get("field")
            if _is_non_empty_string(field):
                if field not in properties:
                    violations.append(
                        Violation(
                            "V-10",
                            f"tbdFields[{index}].field {field!r} is not a packet field",
                        )
                    )
                if field in seen_tbd:
                    violations.append(
                        Violation(
                            "V-10", f"tbdFields lists {field!r} more than once"
                        )
                    )
                seen_tbd.add(str(field))
            if not _is_non_empty_string(entry.get("decisionOwner")):
                violations.append(
                    Violation(
                        "V-10",
                        f"tbdFields[{index}] has no decisionOwner for the TBD decision",
                    )
                )

    # V-11: replacement uses a new packetId; a packet never supersedes itself.
    packet_id = packet.get("packetId")
    supersedes = packet.get("supersedesPacketId")
    if packet_id is not None and supersedes is not None and packet_id == supersedes:
        violations.append(
            Violation("V-11", "supersedesPacketId must differ from packetId")
        )

    return violations


def validate_packets(packets: list[object], schema: dict) -> list[list[Violation]]:
    """Validate several packets, adding the cross-packet half of V-11."""
    results = [validate_packet(packet, schema) for packet in packets]
    seen: dict[str, int] = {}
    for index, packet in enumerate(packets):
        if not isinstance(packet, dict):
            continue
        packet_id = packet.get("packetId")
        if not _is_non_empty_string(packet_id):
            continue
        if packet_id in seen:
            results[index].append(
                Violation(
                    "V-11",
                    f"packetId {packet_id!r} is also used by packet "
                    f"#{seen[packet_id] + 1}; each handoff needs a unique packetId",
                )
            )
        else:
            seen[str(packet_id)] = index
    return results


def load_json(path: Path) -> object:
    with path.open(encoding="utf-8") as handle:
        return json.load(handle)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Check Delegation Packet JSON files for V-01..V-11 "
        "inconsistencies (docs/DELEGATION_PACKET_SCHEMA_SPEC.md)."
    )
    parser.add_argument(
        "packets",
        nargs="*",
        type=Path,
        help="packet JSON files (default: the checked-in example packet)",
    )
    parser.add_argument(
        "--schema",
        type=Path,
        default=DEFAULT_SCHEMA,
        help="Delegation Packet JSON Schema (default: %(default)s)",
    )
    args = parser.parse_args(argv)

    try:
        schema = load_json(args.schema)
    except (OSError, json.JSONDecodeError) as error:
        print(f"ERROR: cannot read schema {args.schema}: {error}", file=sys.stderr)
        return 2
    if not isinstance(schema, dict):
        print(f"ERROR: schema {args.schema} is not a JSON object", file=sys.stderr)
        return 2

    paths = args.packets or [DEFAULT_PACKET]
    packets: list[object] = []
    load_errors: dict[int, str] = {}
    for index, path in enumerate(paths):
        try:
            packets.append(load_json(path))
        except (OSError, json.JSONDecodeError) as error:
            packets.append(None)
            load_errors[index] = str(error)

    results = validate_packets(packets, schema)
    failed = False
    for index, path in enumerate(paths):
        if index in load_errors:
            failed = True
            print(f"FAIL {path}: [V-01] not readable as JSON: {load_errors[index]}")
            continue
        violations = results[index]
        if violations:
            failed = True
            for violation in violations:
                print(f"FAIL {path}: {violation}")
        else:
            print(f"OK {path}: consistent Delegation Packet")
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
