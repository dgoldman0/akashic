# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Focused pure checks for the physical Desktop acceptance runner."""

from __future__ import annotations

import hashlib
import json
import inspect
import os
import re
import subprocess
import sys
import time
from dataclasses import replace
from pathlib import Path
from types import SimpleNamespace

import pytest

import akashic_tui  # noqa: F401  Ensures the selected MegaPad tree is importable.
import mixed_text
import styled_text
import rich_terminal_desktop_acceptance as acceptance_runner
from rich_terminal import text_rules
from rich_terminal.pygame_view import (
    ControlHitTarget,
    ControlIdentity,
    ControlSurface,
    DialogHitTarget,
    PixelRect,
    RegionOcclusion,
    TextHitTarget,
)
from rich_terminal.retained_model import ResourceFormat
from rich_terminal.retained_scene import (
    ControlKind,
    ControlState,
    ImageClip,
    ImageFit,
    ObjectBounds,
    RGBA,
    StatusSeverity,
)
from rich_terminal.semantic_dialogs import ButtonContent, ButtonFlag, DialogContent, DialogFlag
from rich_terminal.semantic_fields import (
    FieldChoice, FieldContent, FieldFlag, FieldKind, FieldRect,
)
from rich_terminal.semantic_content import (
    SemanticContentFlag,
    SemanticTextContent,
    SemanticTextItem,
    SemanticTextRole,
    SemanticTextState,
)
from rich_terminal.semantic_documents import (
    BlockKind,
    DocumentBlock,
    DocumentContent,
    DocumentFlag,
)
from rich_terminal.semantic_items import (
    ItemColumn,
    ItemColumnKind,
    ItemField,
    ItemRole,
    ItemState,
    ItemViewContent,
    ItemViewFlag,
    ItemViewRole,
    ViewItem,
)
from rich_terminal.retained_view import (
    ButtonDraw,
    DialogDraw,
    DisplayScope,
    DocumentDraw,
    GlyphRunDraw,
    ImageDraw,
    ImageResourceManifest,
    ItemViewDraw,
    MeterDraw,
    MenuBarDraw,
    MenuDraw,
    MenuItemDraw,
    MenuSeparatorDraw,
    ReadoutDraw,
    RetainedDrawPlane,
    RetainedRegionDraw,
    StatusDraw,
    StatusFieldDraw,
    TabDraw,
    TabSetDraw,
    TextAreaDraw,
    TextGridDraw,
)
from shared.session import (
    TerminalCell,
    TerminalDisplayOffer,
    TerminalSnapshot,
)

from rich_terminal_desktop_acceptance import (
    AcceptedInputEvidence,
    DAYBOOK_ACCEPTANCE_TASK,
    DAYBOOK_FOCUS_MARKER,
    DAYBOOK_PROMPT_MARKER,
    DesktopAcceptanceJourney,
    PAD_ACCEPTANCE_TEXT,
    PAD_FOCUS_MARKER,
    PhysicalDesktopAcceptanceError,
    PresentedFrameEvidence,
    RichScreenProjection,
    reconstruct_retained_screen,
    write_acceptance_manifest,
)


UINT64_MAX = 0xFFFFFFFFFFFFFFFF
TEST_TASKBAR = "[1:Akashic Pad] [2:File Explorer] [3:Daybook] [6:Sound Lab]"
TEST_DAYBOOK_INITIAL_DATE = "2026-09-02"
TEST_DAYBOOK_NEXT_DATE = "2026-09-03"


def _performance_status_fixture() -> dict:
    return {
        "generation": 3,
        "steps": 12_345,
        "batches": 17,
        "revision": 9,
        "rich_terminal": {
            "machine_publications": 7,
            "machine_publication_bytes": 700,
            "frames": 5,
            "frame_bytes": 500,
            "frames_by_type": {"0x0101": 4, "0x0110": 1},
            "frame_bytes_by_type": {"0x0101": 444, "0x0110": 56},
            "decoder_buffered_bytes": 0,
            "presents_committed": {"DELTA": 2, "REPLACE_START": 1},
        },
    }


def _phase_event(sequence: int, phase: int) -> int:
    return (sequence << 8) | phase


def _phase_transition(
    previous_sequence: int,
    previous_phase: int,
    sequence: int,
    phase: int,
    lower: int,
    upper: int,
    *,
    sample_index: int,
    batch_index: int,
    generation: int = 23,
) -> dict:
    return {
        "machine_generation": generation,
        "sample_index": sample_index,
        "source": "batch",
        "batch_index": batch_index,
        "step_lower_bound": lower,
        "step_upper_bound": upper,
        "previous_event": _phase_event(previous_sequence, previous_phase),
        "previous_sequence": previous_sequence,
        "previous_phase": previous_phase,
        "event": _phase_event(sequence, phase),
        "sequence": sequence,
        "phase": phase,
        "coalesced_transitions": sequence - previous_sequence - 1,
    }


def _phase_observer(
    transitions: list[dict],
    *,
    status: str = "stopped",
    generation: int = 23,
    address: int = 0x100,
    started_steps: int = 100,
    started_batches: int = 10,
    current_steps: int = 220,
    current_batches: int = 22,
    initial_sequence: int = 10,
    initial_phase: int = 0,
) -> dict:
    if transitions:
        last_sequence = transitions[-1]["sequence"]
        last_phase = transitions[-1]["phase"]
        successful_samples = transitions[-1]["sample_index"] + 1
    else:
        last_sequence = initial_sequence
        last_phase = initial_phase
        successful_samples = 1
    observed_transitions = last_sequence - initial_sequence
    return {
        "schema": acceptance_runner.GUEST_PHASE_PROFILE_SCHEMA,
        "schema_version": acceptance_runner.GUEST_PHASE_PROFILE_SCHEMA_VERSION,
        "status": status,
        "machine_generation": generation,
        "address": address,
        "encoding": acceptance_runner.GUEST_PHASE_PROFILE_ENCODING,
        "batch_step_bound": 100,
        "max_events": 32,
        "started_steps": started_steps,
        "started_batches": started_batches,
        "current_steps": current_steps,
        "current_batches": current_batches,
        "last_sample_steps": current_steps,
        "last_sample_batches": current_batches,
        "stopped_steps": None if status == "active" else current_steps,
        "stopped_batches": None if status == "active" else current_batches,
        "initial": {
            "event": _phase_event(initial_sequence, initial_phase),
            "sequence": initial_sequence,
            "phase": initial_phase,
        },
        "last": {
            "event": _phase_event(last_sequence, last_phase),
            "sequence": last_sequence,
            "phase": last_phase,
        },
        "sample_attempts": successful_samples,
        "successful_samples": successful_samples,
        "observed_transitions": observed_transitions,
        "coalesced_transitions": observed_transitions - len(transitions),
        "dropped_records": 0,
        "dropped_transitions": 0,
        "error": None,
        "transitions": transitions,
    }


class _PhaseProfileClient:
    def __init__(
        self,
        observer: dict,
        *,
        address: int = 0x100,
        resolved_event: int | None = None,
    ):
        self.observer = observer
        self.address = address
        self.resolved_event = resolved_event
        self.calls: list[tuple[str, dict]] = []

    def request(self, method: str, **params):
        self.calls.append((method, params))
        if method == "forth":
            initial = self.observer["initial"]
            return {
                "words": {
                    acceptance_runner.GUEST_PHASE_PROFILE_WORD: {
                        "name": acceptance_runner.GUEST_PHASE_PROFILE_WORD,
                        "data_address": self.address,
                        "value": (
                            initial["event"]
                            if self.resolved_event is None
                            else self.resolved_event
                        ),
                    }
                }
            }
        if method in {"start_phase_profile", "stop_phase_profile"}:
            return self.observer
        raise AssertionError(f"unexpected request {method!r}")


def test_performance_status_snapshot_copies_exact_transport_counters() -> None:
    status = _performance_status_fixture()

    snapshot = acceptance_runner._performance_status_snapshot(status)

    assert snapshot == status
    status["rich_terminal"]["frames_by_type"]["0x0101"] = 99
    status["rich_terminal"]["frame_bytes_by_type"] = {}
    assert snapshot["rich_terminal"]["frames_by_type"]["0x0101"] == 4
    assert snapshot["rich_terminal"]["frame_bytes_by_type"] == {
        "0x0101": 444,
        "0x0110": 56,
    }

    missing_optional = _performance_status_fixture()
    del missing_optional["rich_terminal"]["frame_bytes_by_type"]
    assert acceptance_runner._performance_status_snapshot(missing_optional)[
        "rich_terminal"
    ]["frame_bytes_by_type"] is None


def test_performance_trace_writes_ordered_relative_events(tmp_path) -> None:
    now = [10_000]
    trace = acceptance_runner._PerformanceTrace(
        tmp_path,
        clock_ns=lambda: now[0],
    )
    now[0] = 10_025
    trace.mark("offer_observed", status=_performance_status_fixture(), offer_id=4)
    started_ns = trace.now()
    now[0] = 10_065
    trace.mark(
        "offer_acknowledged",
        started_ns=started_ns,
        offer_id=4,
        compose_duration_ns=11,
    )
    guest_profile = {
        "available": True,
        "summary_available": True,
        "phase_summary": {"lifecycle_complete": True},
    }
    trace.set_guest_phase_profile(guest_profile)

    path = trace.write("pass")

    assert path == tmp_path / "performance-trace.json"
    payload = json.loads(path.read_text(encoding="utf-8"))
    assert payload["schema"] == "akashic-rich-terminal-performance-v2"
    assert payload["normative"] is False
    assert payload["clock"] == "time.monotonic_ns"
    assert payload["origin_ns"] == 10_000
    assert payload["outcome"] == "pass"
    assert [event["sequence"] for event in payload["events"]] == [0, 1]
    assert [event["elapsed_ns"] for event in payload["events"]] == [25, 65]
    assert payload["events"][0]["counters"]["steps"] == 12_345
    assert payload["events"][1]["duration_ns"] == 40
    assert payload["events"][1]["compose_duration_ns"] == 11
    assert payload["guest_phase_profile"] == guest_profile
    assert path.read_bytes().endswith(b"\n")


def test_process_cpu_seconds_reads_this_process_and_refuses_missing_ones() -> None:
    used = acceptance_runner._process_cpu_seconds(os.getpid())
    assert used is not None and used >= 0.0
    # Above the kernel's largest possible pid, so no such process exists.
    assert acceptance_runner._process_cpu_seconds((1 << 31) - 1) is None


def test_idle_hold_records_the_server_share_of_a_host_core(
    tmp_path, monkeypatch,
) -> None:
    now = [0]
    trace = acceptance_runner._PerformanceTrace(tmp_path, clock_ns=lambda: now[0])
    monkeypatch.setattr(acceptance_runner, "_process_cpu_seconds", lambda pid: 4.25)
    now[0] = 10_000_000_000

    acceptance_runner._record_idle_hold(trace, 77, 4.0, 0)

    event = trace.events[-1]
    assert event["event"] == "post_pass_idle_hold"
    assert event["server_cpu_available"] is True
    assert event["server_cpu_seconds"] == 0.25
    assert event["wall_seconds"] == 10.0
    assert event["server_cpu_fraction"] == 0.025
    assert event["duration_ns"] == 10_000_000_000


def test_idle_hold_without_cpu_time_is_recorded_as_unavailable(
    tmp_path, monkeypatch,
) -> None:
    trace = acceptance_runner._PerformanceTrace(tmp_path, clock_ns=lambda: 5)
    monkeypatch.setattr(acceptance_runner, "_process_cpu_seconds", lambda pid: None)

    acceptance_runner._record_idle_hold(trace, 77, 1.0, 0)

    event = trace.events[-1]
    assert event["event"] == "post_pass_idle_hold"
    assert event["server_cpu_available"] is False
    assert "server_cpu_fraction" not in event


def test_performance_trace_write_failure_is_non_normative(tmp_path) -> None:
    missing_root = tmp_path / "missing"
    trace = acceptance_runner._PerformanceTrace(
        missing_root,
        clock_ns=lambda: 1,
    )
    trace.mark("acceptance_started")

    assert trace.write("failure") is None
    missing_root.mkdir()
    assert trace.write("failure") == missing_root / "performance-trace.json"
    payload = json.loads(trace.path.read_text(encoding="utf-8"))
    assert payload["guest_phase_profile"] is None


def test_phase_profile_start_is_generation_and_first_offer_bound() -> None:
    observer = _phase_observer(
        [],
        status="active",
        address=0x103,
        started_steps=120,
        started_batches=12,
        current_steps=120,
        current_batches=12,
        initial_phase=3,
    )
    client = _PhaseProfileClient(
        observer,
        address=0x103,
        resolved_event=_phase_event(9, 0),
    )
    first_offer_status = {
        "generation": 23,
        "steps": 100,
        "batches": 10,
        "revision": 7,
    }

    capture = acceptance_runner._start_guest_phase_profile(
        client,
        max_events=32,
        machine_generation=23,
        first_offer_status=first_offer_status,
    )

    assert client.calls == [
        (
            "forth",
            {"names": [acceptance_runner.GUEST_PHASE_PROFILE_WORD]},
        ),
        (
            "start_phase_profile",
            {"generation": 23, "address": 0x103, "max_events": 32},
        ),
    ]
    assert capture["first_offer_status_identity"] == {
        "generation": 23,
        "steps": 100,
        "batches": 10,
    }
    assert capture["first_offer_status_revision"] == 7
    assert capture["observer_attach_lag_steps"] == 20
    assert capture["observer_attach_lag_batches"] == 2
    assert capture["resolved_word"]["event"] == _phase_event(9, 0)
    assert capture["observer_start"]["initial"]["event"] == _phase_event(10, 3)


@pytest.mark.parametrize(
    ("started_steps", "started_batches"),
    ((90, 10), (100, 9)),
)
def test_phase_profile_start_rejects_attachment_before_first_offer_status(
    started_steps: int,
    started_batches: int,
) -> None:
    observer = _phase_observer(
        [],
        status="active",
        started_steps=started_steps,
        started_batches=started_batches,
        current_steps=started_steps,
        current_batches=started_batches,
    )
    client = _PhaseProfileClient(observer)

    with pytest.raises(ValueError, match="precedes first-offer status"):
        acceptance_runner._start_guest_phase_profile(
            client,
            max_events=32,
            machine_generation=23,
            first_offer_status={
                "generation": 23,
                "steps": 100,
                "batches": 10,
                "revision": 7,
            },
        )

    assert client.calls[-1] == ("stop_phase_profile", {})


@pytest.mark.parametrize(
    ("resolved_event", "error"),
    (
        (_phase_event(11, 0), "sequence regressed"),
        (_phase_event(10, 1), "without advancing"),
    ),
)
def test_phase_profile_start_rejects_impossible_event_order(
    resolved_event: int,
    error: str,
) -> None:
    observer = _phase_observer([], status="active")
    client = _PhaseProfileClient(observer, resolved_event=resolved_event)

    with pytest.raises(ValueError, match=error):
        acceptance_runner._start_guest_phase_profile(
            client,
            max_events=32,
            machine_generation=23,
        )

    assert client.calls[-1] == ("stop_phase_profile", {})


def test_phase_profile_start_rejects_capacity_above_megapad_bound() -> None:
    client = _PhaseProfileClient(_phase_observer([], status="active"))

    with pytest.raises(ValueError, match="max_events"):
        acceptance_runner._start_guest_phase_profile(
            client,
            max_events=acceptance_runner.GUEST_PHASE_PROFILE_MAX_EVENTS + 1,
            machine_generation=23,
        )

    assert client.calls == []


def test_guest_phase_summary_computes_batch_bounded_residency() -> None:
    transitions = [
        _phase_transition(10, 0, 11, 1, 110, 120, sample_index=2, batch_index=11),
        _phase_transition(11, 1, 12, 0, 150, 170, sample_index=3, batch_index=12),
    ]
    observer = _phase_observer(
        transitions,
        address=0x103,
        current_steps=200,
        current_batches=20,
    )

    summary = acceptance_runner._guest_phase_summary(
        observer,
        expected_generation=23,
        window_end_steps=200,
    )

    assert summary["lifecycle_complete"] is True
    assert summary["attribution_complete"] is True
    assert summary["window_end_phase"] == 0
    assert summary["residencies"] == [
        {
            "phase": 1,
            "name": "uidl_aggregate",
            "kind": "closed",
            "start_step_lower_bound": 110,
            "start_step_upper_bound": 120,
            "end_step_lower_bound": 150,
            "end_step_upper_bound": 170,
            "retired_steps_lower_bound": 30,
            "retired_steps_upper_bound": 60,
            "start_coalesced_transitions": 0,
            "end_coalesced_transitions": 0,
        }
    ]
    assert summary["phases"]["1"]["visits"] == 1
    assert summary["phases"]["1"]["retired_steps_lower_bound"] == 30
    assert summary["phases"]["1"]["retired_steps_upper_bound"] == 60
    assert summary["phases"]["0"]["retired_steps_lower_bound"] == 40
    assert summary["phases"]["0"]["retired_steps_upper_bound"] == 70


def test_guest_phase_summary_accepts_boundaries_without_a_fixed_size() -> None:
    transitions = [
        _phase_transition(10, 0, 11, 1, 110, 120, sample_index=2, batch_index=11),
        _phase_transition(11, 1, 12, 0, 150, 420, sample_index=3, batch_index=12),
    ]
    bounded = _phase_observer(json.loads(json.dumps(transitions)), current_steps=500)
    with pytest.raises(ValueError, match="configured batch bound"):
        acceptance_runner._guest_phase_summary(
            bounded, expected_generation=23, window_end_steps=500
        )

    unbounded = _phase_observer(json.loads(json.dumps(transitions)), current_steps=500)
    unbounded["batch_step_bound"] = None
    summary = acceptance_runner._guest_phase_summary(
        unbounded, expected_generation=23, window_end_steps=500
    )
    assert summary["observer_identity"]["batch_step_bound"] is None
    assert summary["phases"]["1"]["retired_steps_lower_bound"] == 30
    assert summary["phases"]["1"]["retired_steps_upper_bound"] == 310


def test_guest_phase_summary_bounds_phase_open_at_attachment() -> None:
    observer = _phase_observer(
        [
            _phase_transition(
                10,
                3,
                11,
                0,
                110,
                120,
                sample_index=2,
                batch_index=11,
            )
        ],
        initial_phase=3,
        current_steps=200,
        current_batches=20,
    )

    summary = acceptance_runner._guest_phase_summary(
        observer,
        expected_generation=23,
        window_end_steps=200,
    )

    assert summary["lifecycle_complete"] is True
    assert summary["attribution_complete"] is True
    assert summary["initial_phase"] == 3
    assert summary["initial_residency_truncated"] is True
    assert summary["residencies"] == [
        {
            "phase": 3,
            "name": "control_plan",
            "kind": "initial-window-open",
            "start_step_lower_bound": 100,
            "start_step_upper_bound": 100,
            "end_step_lower_bound": 110,
            "end_step_upper_bound": 120,
            "retired_steps_lower_bound": 10,
            "retired_steps_upper_bound": 20,
            "start_coalesced_transitions": 0,
            "end_coalesced_transitions": 0,
        }
    ]


def test_guest_phase_summary_rejects_malformed_events_and_intervals() -> None:
    transitions = [
        _phase_transition(10, 0, 11, 1, 110, 120, sample_index=2, batch_index=11),
        _phase_transition(11, 1, 12, 0, 150, 170, sample_index=3, batch_index=12),
    ]
    malformed = []

    packed_mismatch = _phase_observer(json.loads(json.dumps(transitions)))
    packed_mismatch["transitions"][0]["event"] += 1
    malformed.append(packed_mismatch)

    coalesced_mismatch = _phase_observer(json.loads(json.dumps(transitions)))
    coalesced_mismatch["transitions"][0]["coalesced_transitions"] = 1
    malformed.append(coalesced_mismatch)

    reversed_interval = _phase_observer(json.loads(json.dumps(transitions)))
    reversed_interval["transitions"][0]["step_lower_bound"] = 121
    malformed.append(reversed_interval)

    overlapping_interval = _phase_observer(json.loads(json.dumps(transitions)))
    overlapping_interval["transitions"][1]["step_lower_bound"] = 119
    malformed.append(overlapping_interval)

    for observer in malformed:
        with pytest.raises(ValueError):
            acceptance_runner._guest_phase_summary(
                observer,
                expected_generation=23,
                window_end_steps=200,
            )


def test_guest_phase_summary_marks_window_straddling_transition_ambiguous() -> None:
    transitions = [
        _phase_transition(10, 0, 11, 1, 110, 120, sample_index=2, batch_index=11),
        _phase_transition(11, 1, 12, 0, 190, 210, sample_index=3, batch_index=20),
    ]
    observer = _phase_observer(transitions)

    summary = acceptance_runner._guest_phase_summary(
        observer,
        expected_generation=23,
        window_end_steps=200,
    )

    assert summary["lifecycle_complete"] is False
    assert summary["attribution_complete"] is False
    assert summary["window_end_state_known"] is False
    assert summary["window_end_phase"] is None
    assert summary["straddling_transition"]["step_upper_bound"] == 210
    residency = summary["residencies"][0]
    assert residency["kind"] == "window-end-ambiguous"
    assert residency["end_step_lower_bound"] == 190
    assert residency["end_step_upper_bound"] == 200
    assert residency["retired_steps_lower_bound"] == 70
    assert residency["retired_steps_upper_bound"] == 90


def test_guest_phase_summary_bounds_phase_that_may_open_across_window_end() -> None:
    observer = _phase_observer(
        [
            _phase_transition(
                10,
                0,
                11,
                1,
                190,
                210,
                sample_index=2,
                batch_index=20,
            )
        ]
    )

    summary = acceptance_runner._guest_phase_summary(
        observer,
        expected_generation=23,
        window_end_steps=200,
    )

    assert summary["window_end_state_known"] is False
    assert summary["residencies"][0]["kind"] == "window-end-possible"
    assert summary["residencies"][0]["retired_steps_lower_bound"] == 0
    assert summary["residencies"][0]["retired_steps_upper_bound"] == 10
    assert summary["phases"]["1"]["visits"] == 0
    assert summary["phases"]["1"]["possible_visits"] == 1


def test_guest_phase_summary_closes_terminal_open_phase_at_exact_end() -> None:
    observer = _phase_observer(
        [
            _phase_transition(
                10,
                0,
                11,
                1,
                110,
                120,
                sample_index=2,
                batch_index=11,
            )
        ],
        current_steps=200,
        current_batches=20,
    )

    summary = acceptance_runner._guest_phase_summary(
        observer,
        expected_generation=23,
        window_end_steps=200,
    )

    assert summary["lifecycle_complete"] is False
    assert summary["attribution_complete"] is False
    assert summary["incomplete_open_phase"] == 1
    assert summary["window_end_phase"] == 1
    residency = summary["residencies"][0]
    assert residency["kind"] == "terminal-open"
    assert residency["end_step_lower_bound"] == 200
    assert residency["end_step_upper_bound"] == 200
    assert residency["retired_steps_lower_bound"] == 80
    assert residency["retired_steps_upper_bound"] == 90
    assert summary["phases"]["0"]["retired_steps_lower_bound"] == 10
    assert summary["phases"]["0"]["retired_steps_upper_bound"] == 20


def test_guest_phase_observer_error_remains_non_normative() -> None:
    observer = _phase_observer([], status="read_error")
    observer["error"] = {
        "kind": "MemoryError",
        "message": "diagnostic read failed",
    }

    summary = acceptance_runner._guest_phase_summary(
        observer,
        expected_generation=23,
        window_end_steps=200,
    )

    assert summary["observer_status"] == "read_error"
    assert summary["observer_error"] == observer["error"]
    assert summary["lifecycle_complete"] is False
    assert summary["attribution_complete"] is False


def test_phase_profile_finish_preserves_raw_snapshot_on_summary_failure() -> None:
    transition = _phase_transition(
        10,
        0,
        11,
        1,
        121,
        120,
        sample_index=2,
        batch_index=11,
    )
    raw_observer = _phase_observer([transition])
    client = _PhaseProfileClient(raw_observer)

    result = acceptance_runner._finish_guest_phase_profile(
        client,
        {
            "available": True,
            "expected_machine_generation": 23,
        },
        window_end_steps=200,
    )

    assert result["observer"] is raw_observer
    assert result["phase_summary"] is None
    assert result["summary_available"] is False
    assert result["profile_error"]["stage"] == "summarize"
    assert result["profile_error"]["kind"] == "ValueError"
    assert result["phase_names"]["1"] == "uidl_aggregate"


def test_hybrid_producer_diagnostic_schema_matches_the_forth_layout() -> None:
    source = (
        Path(acceptance_runner.__file__).resolve().parents[1]
        / "akashic/tui/rich-terminal/hybrid-screen-producer.f"
    ).read_text(encoding="utf-8")
    _pointer, cell_count, fields = acceptance_runner._GUEST_FAILURE_RECORDS[
        "hybrid_producer"
    ]
    size = re.search(r"(?m)^(\d+) CONSTANT RTHP-SIZE$", source)
    assert size is not None
    assert cell_count == int(size[1]) // 8
    expected_accessors = {
        "magic": "MAGIC",
        "size": "SIZE",
        "self": "SELF",
        "adapter": "ADAPTER",
        "facade": "FACADE",
        "max_records": "MAX-RECORDS",
        "max_text": "MAX-TEXT",
        "max_cols": "MAX-COLS",
        "max_rows": "MAX-ROWS",
        "owner": "OWNER",
        "owner_generation": "OWNER-GEN",
        "region": "REGION",
        "first_object": "FIRST-OBJECT",
        "phase": "PHASE",
        "fault_status": "FAULT",
        "cols": "COLS",
        "rows": "ROWS",
        "surface_generation": "SURFACE-GEN",
        "candidate_attempt": "ATTEMPT",
        "source_generation": "SOURCE-GEN",
        "source_draw": "SOURCE-DRAW",
        "source_record_bytes": "SOURCE-USED",
        "source_text_bytes": "SOURCE-TEXT-USED",
        "claim_bytes": "CLAIMS-USED",
        "glyph_text_bytes": "GLYPH-TEXT-USED",
        "control_count": "CONTROL-COUNT",
        "glyph_count": "GLYPH-COUNT",
        "physical_generation": "PHYSICAL-GEN",
        "target_active_address": "TARGET-ACTIVE",
        "target_pending_address": "TARGET-PENDING",
        "next_region": "NEXT-REGION",
        "next_object": "NEXT-OBJECT",
        "active_draw": "ACTIVE-DRAW",
        "max_documents": "MAX-DOCUMENTS",
        "source_directory_bytes": "SOURCE-DIR-USED",
        "document_count": "DOCUMENT-COUNT",
        "row_damage_address": "ROW-DAMAGE-A",
        "row_damage_bytes": "ROW-DAMAGE-U",
        "glyph_id_map_address": "GLYPH-ID-MAP-A",
        "glyph_id_map_bytes": "GLYPH-ID-MAP-U",
        "delta_plan_valid": "DELTA-PLAN-VALID",
        "delta_plan_active_address": "DELTA-PLAN-ACTIVE",
        "delta_plan_pending_address": "DELTA-PLAN-PENDING",
        "delta_plan_active_draw": "DELTA-PLAN-ACTIVE-DRAW",
        "delta_plan_pending_draw": "DELTA-PLAN-PENDING-DRAW",
        "delta_plan_control_count": "DELTA-PLAN-CONTROLS",
        "delta_plan_glyph_count": "DELTA-PLAN-GLYPHS",
        "delta_plan_attempt": "DELTA-PLAN-ATTEMPT",
        "delta_plan_source_generation": "DELTA-PLAN-SOURCE-GEN",
        "delta_plan_pending_content": "DELTA-PLAN-PENDING-CONTENT",
        "delta_plan_active_content": "DELTA-PLAN-ACTIVE-CONTENT",
        "source_content_epoch": "SOURCE-CONTENT-EPOCH",
        "max_collection_native": "MAX-COLLECTION-NATIVE",
        "max_collections": "MAX-COLLECTIONS",
        "max_controls": "MAX-CONTROLS",
        "source_menu_text_bytes": "SOURCE-MENU-TEXT-USED",
        "collection_descriptor_bytes": "COLLECTION-DESCRIPTORS-USED",
        "collection_native_bytes": "COLLECTION-NATIVE-USED",
        "source_collection_count": "SOURCE-COLLECTION-COUNT",
        "menu_control_count": "MENU-CONTROL-COUNT",
        "collection_count": "COLLECTION-COUNT",
        "collection_items": "COLLECTION-ITEMS",
        "collection_utf8": "COLLECTION-UTF8",
        "max_collection_descriptors": "MAX-COLLECTION-DESCRIPTORS",
        "max_data_graphics_native": "MAX-DGRAPH-NATIVE",
        "max_data_graphics_descriptors": "MAX-DGRAPH-DESCRIPTORS",
        "max_instrument_regions": "MAX-INSTRUMENT-REGIONS",
        "max_instruments": "MAX-INSTRUMENTS",
        "data_graphics_descriptor_bytes": "DGRAPH-DESCRIPTORS-USED",
        "data_graphics_native_bytes": "DGRAPH-NATIVE-USED",
        "source_data_graphics_count": "SOURCE-DGRAPH-COUNT",
        "instrument_unit_bytes": "INSTRUMENT-UNITS-USED",
        "instrument_region_count": "INSTRUMENT-REGION-COUNT",
        "instrument_count": "INSTRUMENT-COUNT",
        "instrument_claim_count": "INSTRUMENT-CLAIM-COUNT",
        "base_claim_bytes": "BASE-CLAIMS-USED",
        "menu_claim_count": "MENU-CLAIMS",
        "active_facts_bank": "ACTIVE-FACTS",
        "pending_facts_bank": "PENDING-FACTS",
        "refused_draw": "REFUSED-DRAW",
        "max_status_native": "MAX-STATUS-NATIVE",
        "max_statics": "MAX-STATICS",
        "status_descriptor_bytes": "STATUS-DESCRIPTORS-USED",
        "status_native_bytes": "STATUS-NATIVE-USED",
        "static_text_bytes": "STATIC-TEXT-USED",
        "static_count": "STATIC-COUNT",
        "static_last": "STATIC-LAST",
        "static_base_claim_bytes": "STATIC-BASE-CLAIMS",
        "max_field_native": "MAX-FIELD-NATIVE",
        "max_fields": "MAX-FIELDS",
        "field_descriptor_bytes": "FIELD-DESCRIPTORS-USED",
        "field_native_bytes": "FIELD-NATIVE-USED",
        "field_count": "FIELD-COUNT",
        "field_items": "FIELD-ITEMS",
        "field_utf8": "FIELD-UTF8",
        "field_refused": "FIELD-REFUSED",
        "max_series": "MAX-SERIES",
        "series_address": "SERIES-A",
        "series_bytes": "SERIES-U",
        "series_samples_address": "SERIES-SAMPLES-A",
        "series_samples_bytes": "SERIES-SAMPLES-U",
        "series_samples_used": "SERIES-SAMPLES-USED",
        "series_count": "SERIES-COUNT",
        "series_last": "SERIES-LAST",
        "series_slots": "SERIES-SLOTS",
        "series_chunks": "SERIES-CHUNKS",
        "series_history_max": "SERIES-HISTORY-MAX",
        "series_chunk_max": "SERIES-CHUNK-MAX",
        "series_chunk_bytes_max": "SERIES-CHUNK-BYTES-MAX",
        "waveform_count": "WAVEFORM-COUNT",
        "first_series": "FIRST-SERIES",
        "next_series": "NEXT-SERIES",
        "omitted_graphs_used": "OMITTED-GRAPHS-USED",
        "extension_address": "EXTENSION",
        "open_queued": "OPEN-QUEUED",
        "resume_phase": "RESUME-PHASE",
        "space_refused_draw": "SPACE-REFUSED-DRAW",
        "fallbacks": "FALLBACKS",
        "fallback_draw": "FALLBACK-DRAW",
        "fallback_parts": "FALLBACK-PARTS",
        "fallback_reason": "FALLBACK-REASON",
        "fallback_bytes_needed": "FALLBACK-BYTES-ASKED",
        "fallback_bytes_held": "FALLBACK-BYTES-HELD",
        "arena_bytes": "ARENA-U",
        "memory": "MEMORY",
        "kept_arena_bytes": "KEPT-ARENA-U",
        "max_pictures": "MAX-PICTURES",
        "picture_count": "PICTURE-COUNT",
        "picture_pixel_width": ("PICTURE-ASK", 2),
        "picture_pixel_height": ("PICTURE-ASK", 3),
        "resource_table_bytes": "RESOURCES-U",
        "next_resource": "NEXT-RESOURCE",
        "picture_job": "LANE-JOB",
        "picture_job_entry": "LANE-ENTRY",
        "picture_chunk_bytes": "CHUNK-U",
        "picture_epoch": "PICTURE-EPOCH",
        "picture_hold_draw": "LANE-HOLD-DRAW",
        "picture_refused": "LANE-REFUSED",
        "picture_budget": "LANE-BUDGET",
        "picture_shrink": "LANE-SHRINK",
        "picture_resize": "LANE-RESIZE",
        "picture_failed": "LANE-FAILED",
        "glyph_draw": "GLYPH-DRAW",
        "glyph_runs": "GLYPH-RUNS",
        "pending_seal": "PENDING-SEAL",
        "active_seal": "ACTIVE-SEAL",
        "shell_built": "SHELL-BUILT",
        "base_z": "BASE-Z",
        "xblock0_address": "XBLOCK0-A",
        "xblock0_bytes": "XBLOCK0-U",
        "xblock1_address": "XBLOCK1-A",
        "xblock1_bytes": "XBLOCK1-U",
        "shell_controls": "SHELL-CONTROLS",
        "xscratch_address": "XSCRATCH-A",
        "xscratch_bytes": "XSCRATCH-U",
    }
    # Eight-cell quota sets: each name is one quota within its set.
    quotas = ("regions", "resources", "objects", "series",
              "resource_bytes", "utf8_bytes", "sample_slots", "path_points")
    for prefix, accessor in (("need", "NEED"), ("held", "HELD"), ("ask", "ASK"),
                             ("fallback_needed", "FALLBACK-ASKED"),
                             ("fallback_held", "FALLBACK-HELD")):
        for index, quota in enumerate(quotas):
            expected_accessors[f"{prefix}_{quota}"] = (accessor, index)
    assert fields.keys() == expected_accessors.keys()
    for name, accessor in expected_accessors.items():
        accessor, index = accessor if isinstance(accessor, tuple) else (accessor, 0)
        match = re.search(
            r"(?m)^: _RTHP\." + re.escape(accessor)
            + r"\s+\([^)]*\)\s*(?:(\d+)\s+\+\s*)?;", source,
        )
        assert match is not None, accessor
        assert fields[name] * 8 == int(match[1] or 0) + index * 8, name
    assert len(set(fields.values())) == len(fields)
    assert all(0 <= index < cell_count for index in fields.values())


def test_publisher_diagnostic_schema_matches_the_forth_layout() -> None:
    """The publisher record is the screen backend's publisher record
    followed by the rich adapter's fields, each where its accessor says."""

    root = Path(acceptance_runner.__file__).resolve().parents[1] / "akashic/tui"
    backend = (root / "screen-backend-apt1.f").read_text(encoding="utf-8")
    adapter = (root / "rich-terminal/screen-adapter-apt1.f").read_text(encoding="utf-8")
    pointer, count, fields = acceptance_runner._GUEST_FAILURE_RECORDS["publisher"]
    assert pointer == "_A1D-FAILURE-PUBLISHER-A"
    base = int(re.search(r"(?m)^(\d+) CONSTANT APTSCB-PUBLISHER-SIZE$", backend)[1])
    base_fields = {
        name: int(value)
        for value, name in re.findall(r"(?m)^\s*(\d+) CONSTANT _APTSCBP-O-(\S+)$", backend)
    }
    rich_fields = {
        name: base + int(value or 0)
        for value, name in re.findall(
            r"(?m)^APTSCB-PUBLISHER-SIZE(?: (\d+) \+)? CONSTANT _RTAPTSCB-O-(\S+)$",
            adapter,
        )
    }
    size = re.search(r"(?m)^APTSCB-PUBLISHER-SIZE (\d+) \+ CONSTANT RTAPTSCB-SIZE$",
                     adapter)
    assert count == (base + int(size[1])) // 8
    for name, index in fields.items():
        if name in ("session", "context", "base_magic"):
            expected = base_fields[{"base_magic": "MAGIC"}.get(name, name.upper())]
        else:
            accessor = {"rich_magic": "MAGIC", "producer_bytes": "PRODUCER-U"}.get(
                name, name.upper().replace("_", "-"))
            expected = rich_fields[accessor]
        assert index * 8 == expected, name


def test_pt_session_diagnostic_schema_matches_forth_and_failure_capture() -> None:
    source = (akashic_tui.MEGAPAD_ROOT / "rich-terminal.f").read_text(encoding="utf-8")
    pointer, count, fields = acceptance_runner._GUEST_FAILURE_RECORDS["pt_session"]
    assert pointer == "_A1D-FAILURE-SESSION-A"
    assert count == 139
    assert re.search(r"(?m)^1112 CONSTANT /PT-SESSION$", source)
    aliases = {
        "tx_sequence": "TX-SEQ", "rx_sequence": "RX-SEQ", "tx_open": "TX-OPEN?",
        "spans": "TX-SPANS", "cells": "TX-CELLS", "spans_done": "TX-SPANS-DONE",
        "cells_done": "TX-CELLS-DONE", "await": "AWAIT?", "retained_state": "RET-STATE",
        "cell_mode": "TX-CELL-MODE", "retained_mode": "TX-RET-MODE",
        "retained_ops": "TX-RET-OPS", "retained_ops_done": "TX-RET-OPS-DONE",
        "retained_bytes": "TX-RET-BYTES", "retained_bytes_done": "TX-RET-BYTES-DONE",
        "completion_status": "COMP-STATUS", "completion_detail": "COMP-DETAIL",
        "completion_txid": "COMP-TXID", "completion_revision": "COMP-REVISION",
        "close_pending": "CLOSE-PENDING?",
    }
    for name, index in fields.items():
        accessor = aliases.get(name, name.upper().replace("_", "-"))
        match = re.search(
            r"(?m)^: _PT\.S\." + re.escape(accessor)
            + r"\s+\([^)]*\)\s+(\d+)\s+\+\s*;", source,
        )
        assert match is not None, accessor
        assert index * 8 == int(match[1]), name
    # No record is larger than the producer's.
    largest = acceptance_runner._GUEST_FAILURE_RECORDS["hybrid_producer"][1]
    for pointer, count, fields in acceptance_runner._GUEST_FAILURE_RECORDS.values():
        assert pointer in acceptance_runner._GUEST_DIAGNOSTIC_WORDS
        assert 0 < count <= largest
        assert all(0 <= index < count for index in fields.values())

    desk = (
        Path(acceptance_runner.__file__).resolve().parents[1] / "akashic/tui/desk-apt1.f"
    ).read_text(encoding="utf-8")
    capture = re.search(r"(?ms)^: _A1D-CAPTURE-FAILURE\s.*?;", desk)[0]
    assert capture.index("MS@ _A1D-FAILURE-MS !") < capture.index(
        "_A1D-SESSION _A1D-FAILURE-SESSION PT-SESSION-SIZE MOVE"
    ) < capture.index("-1 _A1D-FAILURE-VALID !")
    run = re.search(r"(?ms)^: APT1-DESK-RUN\s.*?;", desk)[0]
    assert run.index("_A1D-CAPTURE-FAILURE") < run.index("_A1D-UNINSTALL")


def _glyph_run(
    object_id: int,
    row: int,
    col: int,
    text: str,
    *,
    cols: int,
    rows: int,
) -> GlyphRunDraw:
    assert text
    assert 0 <= row < rows
    assert 0 <= col and col + len(text) <= cols
    return GlyphRunDraw(
        object_id,
        0,
        ObjectBounds(col, row, len(text), 1),
        RGBA(255, 255, 255, 255),
        RGBA(0, 0, 0, 255),
        0,
        text,
    )


def _glyph_draws_outside(
    cols: int,
    rows: int,
    gaps: set[tuple[int, int]],
) -> tuple[GlyphRunDraw, ...]:
    """Build coalesced full-screen fixture glyphs outside exact claim gaps."""

    draws: list[GlyphRunDraw] = []
    object_id = 1
    for row in range(rows):
        col = 0
        while col < cols:
            while col < cols and (col, row) in gaps:
                col += 1
            start = col
            while col < cols and (col, row) not in gaps:
                col += 1
            if start < col:
                text = "." * (col - start)
                draws.append(
                    _glyph_run(
                        object_id,
                        row,
                        start,
                        text,
                        cols=cols,
                        rows=rows,
                    )
                )
                object_id += 1
    return tuple(draws)


def _canonical_pad_file_entries() -> tuple[
    MenuItemDraw | MenuSeparatorDraw,
    ...,
]:
    ordinary = ControlState.VISIBLE | ControlState.ENABLED
    selected = ordinary | ControlState.SELECTED
    visible = ControlState.VISIBLE
    return (
        MenuItemDraw(10_100, selected, 0, "New File", "Ctrl+N"),
        MenuItemDraw(10_101, ordinary, 1, "Open File", "Ctrl+O"),
        MenuSeparatorDraw(10_102, visible, 2),
        MenuItemDraw(10_103, ordinary, 3, "Save", "Ctrl+S"),
        MenuItemDraw(10_104, ordinary, 4, "Save As", "Ctrl+Shift+S"),
        MenuItemDraw(10_105, ordinary, 5, "Save All", ""),
        MenuItemDraw(10_106, ordinary, 6, "Post", "Ctrl+Shift+P"),
        MenuSeparatorDraw(10_107, visible, 7),
        MenuItemDraw(10_108, ordinary, 8, "Close Tab", "Ctrl+W"),
        MenuItemDraw(10_109, ordinary, 9, "Close All", ""),
        MenuSeparatorDraw(10_110, visible, 10),
        MenuItemDraw(10_111, ordinary, 11, "Quit", "Ctrl+Q"),
    )


def _offer(
    text: str,
    *,
    offer_id: int = 1,
    pad_menu: bool = False,
    file_open: bool = False,
) -> TerminalDisplayOffer:
    lines = text.split("\n")
    rows = len(lines)
    cols = len(lines[0])
    assert rows > 0 and cols > 0
    assert all(len(line) == cols for line in lines)
    cells = tuple(
        tuple(TerminalCell(char, (255, 255, 255), (0, 0, 0), 0) for char in line)
        for line in lines
    )
    snapshot = TerminalSnapshot(cols, rows, cells, 0, 0, True, True)
    draws = []
    object_id = 1
    for row, line in enumerate(lines):
        # Menus retain the ordinary underlay beneath their own rendering.
        draws.append(
            _glyph_run(
                object_id,
                row,
                0,
                line,
                cols=cols,
                rows=rows,
            )
        )
        object_id += 1
    if pad_menu:
        file_state = ControlState.VISIBLE | ControlState.ENABLED
        file_entries = ()
        if file_open:
            file_state |= ControlState.OPEN | ControlState.SELECTED
            file_entries = _canonical_pad_file_entries()
        menus = tuple(
            MenuDraw(
                10_001 + order,
                file_state
                if label == "File"
                else ControlState.VISIBLE | ControlState.ENABLED,
                order,
                label,
                file_entries if label == "File" else (),
            )
            for order, label in enumerate(acceptance_runner.PAD_MENU_SIGNATURE)
        )
    else:
        menus = (
            MenuDraw(
                10_001,
                ControlState.VISIBLE | ControlState.ENABLED,
                0,
                "File",
                (),
            ),
        )
    draws.append(
        MenuBarDraw(
            10_000,
            ControlState.VISIBLE | ControlState.ENABLED,
            0,
            0,
            ObjectBounds(0, 0, cols, 1),
            menus,
        )
    )
    plane = RetainedDrawPlane(
        True,
        True,
        (
            RetainedRegionDraw(
                1,
                1,
                1,
                0,
                0,
                cols,
                rows,
                0,
                0,
                0,
                0,
                0,
                False,
                tuple(draws),
            ),
        ),
    )
    scope = DisplayScope(1, 1, 0, offer_id, 0, offer_id, offer_id)
    return TerminalDisplayOffer(offer_id, scope, snapshot, plane)


def _offer_with_instruments() -> tuple[
    TerminalDisplayOffer,
    set[tuple[int, int]],
]:
    """Build one base plane plus clipped and unclipped instrument regions."""

    cols = 12
    rows = 7
    offer = _offer("\n".join("." * cols for _ in range(rows)))
    base_region = offer.retained.regions[0]
    menu = base_region.draws[-1]
    clipped_draws = (
        ReadoutDraw(
            100_000,
            0,
            ObjectBounds(-1, 0, 4, 1),
            RGBA(255, 255, 255, 255),
            RGBA(0, 0, 0, 255),
            "42%",
            (
                ObjectBounds(1, 1, 7, 4),
                ObjectBounds(0, -1, 7, 4),
            ),
        ),
        MeterDraw(
            100_001,
            1,
            ObjectBounds(2, 1, 4, 1),
            RGBA(0, 255, 0, 255),
            RGBA(0, 0, 0, 255),
            False,
            True,
            0,
            100,
            42,
        ),
        StatusDraw(
            100_002,
            2,
            ObjectBounds(5, 2, 2, 2),
            RGBA(64, 64, 64, 255),
            RGBA(0, 255, 0, 255),
            1,
            0,
        ),
    )
    clipped_region = RetainedRegionDraw(
        owner_id=base_region.owner_id,
        owner_generation=base_region.owner_generation,
        region_id=2,
        logical_x=2,
        logical_y=1,
        logical_cols=8,
        logical_rows=4,
        clip_x=4,
        clip_y=1,
        clip_cols=4,
        clip_rows=4,
        z_order=1,
        clipped=True,
        draws=clipped_draws,
    )
    full_readout = ReadoutDraw(
        100_003,
        0,
        ObjectBounds(0, 0, 2, 1),
        RGBA(255, 255, 255, 255),
        RGBA(0, 0, 0, 255),
        "OK",
    )
    full_region = RetainedRegionDraw(
        owner_id=base_region.owner_id,
        owner_generation=base_region.owner_generation,
        region_id=3,
        logical_x=8,
        logical_y=5,
        logical_cols=2,
        logical_rows=1,
        clip_x=0,
        clip_y=0,
        clip_cols=0,
        clip_rows=0,
        z_order=2,
        clipped=False,
        draws=(full_readout,),
    )
    instrument_cells = (
        {(column, 1) for column in range(4, 6)}
        | {(column, 2) for column in range(4, 8)}
        | {(7, row) for row in range(3, 5)}
        | {(column, 5) for column in range(8, 10)}
    )
    base_region = replace(
        base_region,
        draws=(
            _glyph_draws_outside(cols, rows, instrument_cells)
            + (menu,)
        ),
    )
    return (
        replace(
            offer,
            retained=replace(
                offer.retained,
                regions=(base_region, clipped_region, full_region),
            ),
        ),
        instrument_cells,
    )


def _synthetic_content_state(
    text: tuple[str, ...] = (),
    *,
    primary_key: int = 0,
    primary_offset: int = 0,
    anchor_key: int = 0,
    anchor_offset: int = 0,
) -> tuple[object, ...]:
    """Build one STX1 value without retained-wire ControlIdentity."""

    scalar_text = " ".join(part for part in text if part)
    columns = max(1, len(scalar_text))
    content = SemanticTextContent(
        1,
        2,
        columns,
        0,
        0,
        2,
        columns,
        SemanticContentFlag(0),
        primary_key,
        primary_offset,
        anchor_key,
        anchor_offset,
        (
            SemanticTextItem(
                1,
                0,
                0,
                1,
                columns,
                SemanticTextRole.CONTENT,
                SemanticTextState(0),
                scalar_text,
            ),
            SemanticTextItem(
                2,
                1,
                0,
                1,
                columns,
                SemanticTextRole.CONTENT,
                SemanticTextState(0),
                "",
            ),
        ),
    )
    return acceptance_runner._semantic_text_content_state(content)


def _projection(text: str) -> RichScreenProjection:
    source_lines = tuple(text.split("\n"))
    columns = max(
        acceptance_runner.CANONICAL_DESKTOP_COLS,
        *(len(line) for line in source_lines),
    )
    rows = max(acceptance_runner.CANONICAL_DESKTOP_ROWS, len(source_lines))
    lines = tuple(
        (
            source_lines[row]
            if row < len(source_lines)
            else ""
        ).ljust(columns)
        for row in range(rows)
    )
    projection = RichScreenProjection(
        columns,
        rows,
        lines,
        sum(map(len, lines)),
        menu_bar_count=len(acceptance_runner.DESKTOP_MENU_SIGNATURES),
        menu_signatures=acceptance_runner.DESKTOP_MENU_SIGNATURES,
        menu_bar_identities=tuple(
            ControlIdentity(1, 1, 50_000 + index)
            for index in range(len(acceptance_runner.DESKTOP_MENU_SIGNATURES))
        ),
    )
    pad_left, pad_top, pad_right, pad_bottom = (
        acceptance_runner._desktop_tile_bounds(
            projection,
            acceptance_runner.PAD_DESKTOP_TILE,
        )
    )
    daybook_left, daybook_top, daybook_right, daybook_bottom = (
        acceptance_runner._desktop_tile_bounds(
            projection,
            acceptance_runner.DAYBOOK_DESKTOP_TILE,
        )
    )
    pad_visible_text = tuple(
        line[pad_left:pad_right]
        for line in lines[pad_top:pad_bottom]
        if line[pad_left:pad_right].strip()
    )
    pad_height = pad_bottom - pad_top
    if pad_height >= 2:
        output_top = min(
            pad_bottom - 1,
            pad_top + max(1, pad_height * 4 // 5),
        )
        editor_bottom = output_top
    else:
        editor_bottom = pad_bottom
        output_top = pad_top
    pad_revision = 2 if any(
        PAD_ACCEPTANCE_TEXT in line for line in pad_visible_text
    ) else 1
    if any(PAD_ACCEPTANCE_TEXT in line for line in pad_visible_text):
        pad_content = (PAD_ACCEPTANCE_TEXT,)
    elif any(
        acceptance_runner.DAYBOOK_SHARED_SOURCE_MARKER in line
        for line in pad_visible_text
    ):
        pad_content = (
            acceptance_runner.DAYBOOK_SHARED_SOURCE_MARKER,
            DAYBOOK_ACCEPTANCE_TASK,
        )
    else:
        pad_content = ()
    pad_root_state = ControlState.VISIBLE | ControlState.ENABLED
    if PAD_FOCUS_MARKER in text:
        pad_root_state |= ControlState.SELECTED
    return replace(
        projection,
        semantic_collection_claims=(
            acceptance_runner._SemanticCollectionClaim(
                ControlKind.TEXT_AREA,
                ControlIdentity(1, 1, 20_000),
                pad_left,
                pad_top,
                pad_right,
                editor_bottom,
                visible_text=pad_visible_text,
                content_revision=pad_revision,
                content_state=_synthetic_content_state(pad_content),
                state=pad_root_state,
            ),
            acceptance_runner._SemanticCollectionClaim(
                ControlKind.TEXT_AREA,
                ControlIdentity(1, 1, 20_002),
                pad_left,
                output_top,
                pad_right,
                pad_bottom,
                visible_text=(),
                content_revision=1,
                content_state=_synthetic_content_state(),
            ),
            acceptance_runner._SemanticCollectionClaim(
                ControlKind.TEXT_GRID,
                ControlIdentity(1, 1, 20_001),
                daybook_left,
                daybook_top,
                daybook_right,
                daybook_bottom,
                content_revision=1,
                primary_key=1,
                content_state=_synthetic_content_state(primary_key=1),
            ),
        ),
        semantic_tabset_claims=(
            _pad_tabset_claim(projection),
        ),
    )


def _pad_tabset_claim(
    projection: RichScreenProjection,
    *,
    labels: tuple[str, ...] = ("Untitled",),
    selected: int = 0,
    identity_base: int = 30_000,
    tile: int = acceptance_runner.PAD_DESKTOP_TILE,
) -> acceptance_runner._SemanticTabSetClaim:
    left, top, right, bottom = acceptance_runner._desktop_tile_bounds(projection, tile)
    return acceptance_runner._SemanticTabSetClaim(
        ControlIdentity(1, 1, identity_base),
        ControlState.VISIBLE | ControlState.ENABLED,
        left,
        top,
        right,
        bottom,
        tuple(
            acceptance_runner._SemanticTabClaim(
                ControlIdentity(1, 1, identity_base + 1 + order),
                ControlState.VISIBLE
                | ControlState.ENABLED
                | (
                    ControlState.SELECTED
                    if order == selected
                    else ControlState(0)
                ),
                order,
                label,
                "",
            )
            for order, label in enumerate(labels)
        ),
    )


def _desktop_projection(
    *placements: tuple[int, int, str],
) -> RichScreenProjection:
    lines = [
        " " * acceptance_runner.CANONICAL_DESKTOP_COLS
        for _ in range(acceptance_runner.CANONICAL_DESKTOP_ROWS)
    ]
    for row, col, value in placements:
        line = lines[row]
        lines[row] = line[:col] + value + line[col + len(value) :]
    return _projection("\n".join(lines))


PROMPT_CONTROL_ID = 59_000


def _with_tile_prompt(
    projection: RichScreenProjection,
    label: str,
    tile: int,
    menu_signature: tuple[str, ...],
    typed: str = "",
    *,
    caret: int | None = None,
    anchor: int | None = None,
    row: int | None = None,
    control: int = PROMPT_CONTROL_ID,
) -> RichScreenProjection:
    """PROJECTION with LABEL's prompt open over TILE's status row, or ROW: a
    TEXT field in a modal region holding TYPED, with the applet's menu bar
    and every control in the tile inactive beneath it.  CONTROL is its wire
    identity, which a complete START renumbers."""

    left, top, right, bottom = acceptance_runner._desktop_tile_bounds(projection, tile)
    row = bottom - 1 if row is None else row
    start = len(label) + 2
    caret = len(typed) if caret is None else caret
    content = FieldContent(
        1 + len(typed),
        FieldKind.TEXT,
        FieldFlag(0),
        FieldRect(1, 0, len(label), 1),
        FieldRect(start, 0, right - left - start, 1),
        text=typed,
        caret=caret,
        anchor=caret if anchor is None else anchor,
    )
    prompt = acceptance_runner._SemanticFieldClaim(
        ControlIdentity(1, 1, control), left, row, right, row + 1, label,
        ControlState.VISIBLE | ControlState.ENABLED | ControlState.SELECTED,
        content, modal=True,
    )
    return replace(
        projection,
        semantic_field_claims=projection.semantic_field_claims + (prompt,),
        inactive_controls=projection.inactive_controls
        | _tile_held(projection, tile, menu_signature),
    )


def _tile_held(
    projection: RichScreenProjection,
    tile: int,
    menu_signature: tuple[str, ...],
) -> frozenset[ControlIdentity]:
    """The applet's menu bar and every control in TILE: what its prompt or
    dialog holds inactive beneath it."""

    left, top, right, bottom = acceptance_runner._desktop_tile_bounds(projection, tile)
    inactive = {
        projection.menu_bar_identities[projection.menu_signatures.index(menu_signature)]
    }
    for claims in (
        projection.semantic_collection_claims,
        projection.semantic_item_view_claims,
        projection.semantic_document_claims,
        projection.semantic_tabset_claims,
        projection.semantic_field_claims,
    ):
        inactive.update(
            claim.identity
            for claim in claims
            if left <= claim.left and claim.right <= right
            and top <= claim.top and claim.bottom <= bottom
        )
    return frozenset(inactive)


QUESTION_ID = 59_100
QUESTION_ROW, QUESTION_COL = 16, 101
DELETE_BUTTONS = (
    (acceptance_runner.FEXPLORER_DELETE, ButtonFlag.DESTRUCTIVE),
    (acceptance_runner.CONFIRM_CANCEL, ButtonFlag.DEFAULT | ButtonFlag.CANCEL),
)


def _with_tile_question(
    projection: RichScreenProjection,
    message: str,
    buttons: tuple[tuple[str, ButtonFlag], ...],
    tile: int,
    menu_signature: tuple[str, ...],
) -> RichScreenProjection:
    """PROJECTION with an applet's question open in TILE: MESSAGE on one
    line from QUESTION_ROW, QUESTION_COL, then BUTTONS, each (label, flags),
    along its last row, in a modal region, with the applet's menu bar and
    every control in the tile inactive beneath it."""

    col, row = QUESTION_COL, QUESTION_ROW
    width = max(len(message) + 4, 12 * len(buttons) + 4)
    content = DialogContent(1, DialogFlag(0), 3, FieldRect(2, 0, 7, 1),
                            FieldRect(2, 2, len(message), 1), message=message)
    state = ControlState.VISIBLE | ControlState.ENABLED
    claims = tuple(
        acceptance_runner._SemanticButtonClaim(
            ControlIdentity(1, 1, QUESTION_ID + 1 + index),
            col + 2 + 12 * index, row + 4, col + 12 + 12 * index, row + 5, label,
            state | (ControlState.SELECTED if flags & ButtonFlag.DEFAULT else 0),
            ButtonContent(flags),
        )
        for index, (label, flags) in enumerate(buttons)
    )
    dialog = acceptance_runner._SemanticDialogClaim(
        ControlIdentity(1, 1, QUESTION_ID), col, row, col + width, row + 6, "Confirm",
        ControlState.VISIBLE, content, modal=True, buttons=claims,
    )
    return replace(
        projection,
        semantic_dialog_claims=projection.semantic_dialog_claims + (dialog,),
        inactive_controls=projection.inactive_controls
        | _tile_held(projection, tile, menu_signature),
    )


def _desk_notice(message: str, severity: StatusSeverity = StatusSeverity.NEUTRAL):
    """The app shell's notice saying MESSAGE, centred on the bottom row, its
    bar four cells wider than its text."""

    cols, rows = acceptance_runner.CANONICAL_DESKTOP_COLS, acceptance_runner.CANONICAL_DESKTOP_ROWS
    width = len(message) + 4
    left = (cols - width) // 2
    content = DialogContent(1, DialogFlag.NOTICE, severity, FieldRect(0, 0, 0, 0),
                            FieldRect(2, 0, len(message), 1), message=message)
    return acceptance_runner._SemanticDialogClaim(
        ControlIdentity(1, 1, 40_000), left, rows - 1, left + width, rows, "",
        ControlState.VISIBLE, content)


def _daybook_prompt_projection(
    *,
    task_visible: bool = False,
    focused: bool = True,
) -> RichScreenProjection:
    """Daybook's prompt open over its tile, Daybook rich and inactive
    beneath it."""

    placements = [(83, 0, DAYBOOK_FOCUS_MARKER)] if focused else []
    return _with_tile_prompt(
        _desktop_projection(*placements),
        DAYBOOK_PROMPT_MARKER,
        acceptance_runner.DAYBOOK_DESKTOP_TILE,
        acceptance_runner.DAYBOOK_MENU_SIGNATURE,
        DAYBOOK_ACCEPTANCE_TASK if task_visible else "",
    )


def _daybook_projection(
    *,
    task_visible: bool,
    pad_tab_identity_base: int = 30_000,
    date: str | None = None,
) -> RichScreenProjection:
    if date is None:
        date = (
            TEST_DAYBOOK_INITIAL_DATE
            if task_visible
            else TEST_DAYBOOK_NEXT_DATE
        )
    placements = [
        (0, 190, DAYBOOK_FOCUS_MARKER),
        (1, 190, date),
    ]
    if task_visible:
        placements.append((5, 190, DAYBOOK_ACCEPTANCE_TASK))
    projection = _desktop_projection(*placements)
    projection = replace(
        projection,
        semantic_tabset_claims=(
            _pad_tabset_claim(
                projection,
                labels=("Untitled*",),
                identity_base=pad_tab_identity_base,
            ),
        ),
    )
    if task_visible:
        return projection
    return replace(
        projection,
        semantic_collection_claims=tuple(
            replace(
                claim,
                content_revision=2,
                primary_key=2,
                content_state=_synthetic_content_state(primary_key=2),
            )
            if claim.kind is ControlKind.TEXT_GRID
            else claim
            for claim in projection.semantic_collection_claims
        ),
    )


def _handoff_projection(
    *,
    pad_tile: bool,
    pad_tab_identity_base: int = 30_000,
) -> RichScreenProjection:
    placements = [(0, 1, PAD_FOCUS_MARKER)]
    if pad_tile:
        placements.extend(
            (
                (4, 4, acceptance_runner.DAYBOOK_SHARED_SOURCE_MARKER),
                (5, 4, DAYBOOK_ACCEPTANCE_TASK),
            )
        )
    else:
        placements.extend(
            (
                (50, 190, acceptance_runner.DAYBOOK_SHARED_SOURCE_MARKER),
                (51, 190, DAYBOOK_ACCEPTANCE_TASK),
            )
        )
    projection = _desktop_projection(*placements)
    return replace(
        projection,
        semantic_collection_claims=tuple(
            replace(claim, content_revision=3)
            if (
                pad_tile
                and claim.kind is ControlKind.TEXT_AREA
                and claim.identity.control_id == 20_000
            )
            else claim
            for claim in projection.semantic_collection_claims
        ),
        semantic_tabset_claims=(
            _pad_tabset_claim(
                projection,
                labels=("Untitled*", "/daybook.md"),
                selected=1,
                identity_base=pad_tab_identity_base,
            ),
        ),
    )


def _activated_pad_tab_projection(
    *,
    pad_tab_identity_base: int = 30_000,
) -> RichScreenProjection:
    projection = _desktop_projection(
        (0, 1, PAD_FOCUS_MARKER),
        (4, 4, PAD_ACCEPTANCE_TEXT),
    )
    projection = replace(
        projection,
        semantic_collection_claims=tuple(
            replace(claim, content_revision=4)
            if (
                claim.kind is ControlKind.TEXT_AREA
                and claim.identity.control_id == 20_000
            )
            else replace(
                claim,
                content_revision=2,
                primary_key=2,
                content_state=_synthetic_content_state(primary_key=2),
            )
            if claim.kind is ControlKind.TEXT_GRID
            else claim
            for claim in projection.semantic_collection_claims
        ),
    )
    return replace(
        projection,
        semantic_tabset_claims=(
            _pad_tabset_claim(
                projection,
                labels=("Untitled*", "/daybook.md"),
                selected=0,
                identity_base=pad_tab_identity_base,
            ),
        ),
    )


LAUNCHER_ID = 58_000


def _desk_launcher_claim(
    selected_title: str,
    titles: tuple[str, ...] = acceptance_runner.DESKTOP_LAUNCHER_TITLES,
) -> acceptance_runner._SemanticItemViewClaim:
    """Desk's launcher item view: one row per title, keyed 1 upward, with
    SELECTED_TITLE selected."""

    items = tuple(
        ViewItem(
            index + 1,
            0,
            index,
            0,
            ItemState.SELECTED if title == selected_title else ItemState(0),
            ItemRole.ITEM,
            (ItemField(title), ItemField("ready")),
        )
        for index, title in enumerate(titles)
    )
    return acceptance_runner._SemanticItemViewClaim(
        ControlIdentity(1, 1, LAUNCHER_ID),
        106,
        36,
        174,
        46,
        ItemViewContent(
            1,
            ItemViewRole.TABLE,
            ItemViewFlag(0),
            (ItemColumn(ItemColumnKind.TEXT), ItemColumn(ItemColumnKind.TEXT)),
            len(items),
            0,
            len(items),
            items,
        ),
    )


def _desk_launcher_projection(
    selected_title: str, *, modal: bool = True,
) -> RichScreenProjection:
    """The canonical Desktop with Desk's launcher open across the divider
    between two tiles: its dialog around its list in an overlay pane, in the
    shell's frame, with the taskbar and every applet's controls inactive
    beneath its modal scope.  Without MODAL, the base frame without it."""

    assert selected_title in acceptance_runner.DESKTOP_LAUNCHER_TITLES
    projection = _desktop_projection()
    view = _desk_launcher_claim(selected_title)
    if not modal:
        return replace(projection, semantic_item_view_claims=(view,))
    box = acceptance_runner._LogicalRectangle(106, 35, 174, 49)
    message = "\n".join(acceptance_runner.DESK_LAUNCHER_MESSAGE)
    dialog = acceptance_runner._SemanticDialogClaim(
        ControlIdentity(1, 1, LAUNCHER_ID + 1), box.left, box.top, box.right, box.bottom,
        acceptance_runner.DESK_LAUNCHER_TITLE, ControlState.VISIBLE,
        DialogContent(1, DialogFlag(0), 0, FieldRect(2, 0, 7, 1),
                      FieldRect(1, 1, 60, 2), message=message),
        modal=True)
    pane = acceptance_runner._SemanticPaneClaim(1, 1, 40_000, 1, 2, box, box, "", False)
    rows, cols = projection.rows, projection.cols
    bar = acceptance_runner._SemanticTaskBarClaim(
        ControlIdentity(1, 1, 30_200), ControlState.VISIBLE,
        acceptance_runner._LogicalRectangle(0, rows - 1, cols, rows), ())
    beneath = {bar.identity, *projection.menu_bar_identities} | {
        claim.identity
        for claims in (
            projection.semantic_collection_claims,
            projection.semantic_document_claims,
            projection.semantic_tabset_claims,
            projection.semantic_field_claims,
        )
        for claim in claims
    }
    return replace(
        projection,
        semantic_item_view_claims=(view,),
        semantic_dialog_claims=(dialog,),
        semantic_pane_claims=(pane,),
        semantic_taskbar_claims=(bar,),
        inactive_controls=frozenset(beneath),
    )


SOUNDLAB_FIELD_ID = 45_000


def _soundlab_field_claims(frequency: int) -> tuple:
    """Sound Lab's four setting fields in its tile, Frequency showing
    FREQUENCY."""

    state = ControlState.VISIBLE | ControlState.ENABLED
    settings = (
        ("Waveform", FieldKind.CHOICE, 0, (FieldChoice(0, "sine"), FieldChoice(1, "square"))),
        ("Frequency (Hz)", FieldKind.INTEGER, frequency, ()),
        ("Amplitude (%)", FieldKind.INTEGER, 50, ()),
        ("Duration (ms)", FieldKind.INTEGER, 500, ()),
    )
    return tuple(
        acceptance_runner._SemanticFieldClaim(
            ControlIdentity(1, 1, SOUNDLAB_FIELD_ID + index), 188, 50 + index, 270,
            51 + index, label, state,
            FieldContent(1, kind, FieldFlag(0), FieldRect(1, 0, len(label), 1),
                         FieldRect(60, 0, 20, 1), value=value, minimum=0,
                         maximum=2000 if choices == () else 0, step=1 if choices == () else 0,
                         choices=choices),
        )
        for index, (label, kind, value, choices) in enumerate(settings)
    )


def _soundlab_prompt(
    projection: RichScreenProjection,
    typed: str,
    *,
    anchor: int | None = None,
) -> RichScreenProjection:
    """PROJECTION with Sound Lab's frequency prompt open over its tile's
    status row, holding TYPED with the caret at its end and the anchor at
    ANCHOR, by default the caret."""

    return _with_tile_prompt(
        projection,
        acceptance_runner.SOUNDLAB_FREQUENCY_PROMPT,
        acceptance_runner.SOUNDLAB_DESKTOP_TILE,
        acceptance_runner.SOUNDLAB_MENU_SIGNATURE,
        typed,
        anchor=anchor,
    )


def _exercised_desktop_projection(
    *,
    pad_tab_identity_base: int = 30_000,
    daybook_date: str = TEST_DAYBOOK_NEXT_DATE,
    taskbar: str = TEST_TASKBAR,
    extra_lines: tuple[tuple[int, int, str], ...] = (),
) -> RichScreenProjection:
    """The Desktop once Pad's edit and tabs and Daybook's navigation are done,
    with EXTRA_LINES drawn and TASKBAR as its last row."""

    projection = _desktop_projection(
        (4, 4, PAD_ACCEPTANCE_TEXT),
        (1, 190, daybook_date),
        *extra_lines,
        (83, 0, taskbar),
    )
    return replace(
        projection,
        semantic_collection_claims=tuple(
            replace(claim, content_revision=5)
            if (
                claim.kind is ControlKind.TEXT_AREA
                and claim.identity.control_id == 20_000
            )
            else replace(
                claim,
                content_revision=5,
                primary_key=2,
                content_state=_synthetic_content_state(primary_key=2),
            )
            if claim.kind is ControlKind.TEXT_GRID
            else claim
            for claim in projection.semantic_collection_claims
        ),
        semantic_tabset_claims=(
            _pad_tabset_claim(
                projection,
                labels=("Untitled*", "/daybook.md"),
                selected=0,
                identity_base=pad_tab_identity_base,
            ),
        ),
    )


def _soundlab_desktop_projection(
    *,
    pad_tab_identity_base: int = 30_000,
    daybook_date: str = TEST_DAYBOOK_NEXT_DATE,
    frequency: int = 440,
) -> RichScreenProjection:
    projection = _exercised_desktop_projection(
        pad_tab_identity_base=pad_tab_identity_base,
        daybook_date=daybook_date,
        taskbar=TEST_TASKBAR.replace("Sound Lab]", "Sound Lab*]"),
        extra_lines=((44, 190, "SOUND LAB"),),
    )
    kinds = ("READOUT",) * 8 + ("METER",) * 2 + ("STATUS",) * 3
    claims = tuple(
        acceptance_runner._InstrumentClaim(
            kind,
            1,
            1,
            40_000 + index,
            190 + index,
            44,
            191 + index,
            45,
        )
        for index, kind in enumerate(kinds)
    ) + _soundlab_landmark_claims(frequency)
    return replace(
        projection,
        menu_bar_count=len(acceptance_runner.DESKTOP_MENU_SIGNATURES) + 1,
        menu_signatures=(
            acceptance_runner.DESKTOP_MENU_SIGNATURES
            + (acceptance_runner.SOUNDLAB_MENU_SIGNATURE,)
        ),
        menu_bar_identities=projection.menu_bar_identities + (
            ControlIdentity(1, 1, 50_000 + len(acceptance_runner.DESKTOP_MENU_SIGNATURES)),
        ),
        region_count=2,
        instrument_region_count=1,
        instrument_cell_count=len(claims),
        instrument_claims=claims,
        semantic_field_claims=projection.semantic_field_claims
        + _soundlab_field_claims(frequency),
    )


# Sound Lab's frequency landmarks in its canonical tile: a line from 0 Hz to
# 4 kHz across row 73, with the pitch mark at FREQUENCY and the centroid's
# two columns on.
SOUNDLAB_LANDMARK_ROW = 73
SOUNDLAB_LANDMARK_LEFT = 188
SOUNDLAB_LANDMARK_RIGHT = 276


def _soundlab_landmark_claims(frequency: int) -> tuple:
    half, one = 0x7FFFFFFF, 0xFFFFFFFF
    row, left, right = (SOUNDLAB_LANDMARK_ROW, SOUNDLAB_LANDMARK_LEFT,
                        SOUNDLAB_LANDMARK_RIGHT)
    pitch = left + frequency * (right - left - 1) // 4000

    def line(identity, column, width, color, points):
        return acceptance_runner._InstrumentClaim(
            "POLYLINE", 1, 1, identity, column, row, column + width, row + 1,
            color, points)

    return (
        line(40_050, left, right - left, (0x80, 0x80, 0x80, 0xFF), ((0, half), (one, half))),
        line(40_051, pitch, 1, (0x5F, 0xD7, 0xFF, 0xFF), ((half, 0), (half, one))),
        line(40_052, pitch + 2, 1, (0xFF, 0xD7, 0x00, 0xFF), ((half, 0), (half, one))),
    )


def _rebase_semantic_control_ids(
    projection: RichScreenProjection,
    offset: int,
) -> RichScreenProjection:
    """Model fresh graph IDs assigned by complete RET_REPLACE_START."""

    def rebased(identity: ControlIdentity) -> ControlIdentity:
        return ControlIdentity(
            identity.owner_id,
            identity.owner_generation,
            identity.control_id + offset,
        )

    return replace(
        projection,
        semantic_collection_claims=tuple(
            replace(claim, identity=rebased(claim.identity))
            for claim in projection.semantic_collection_claims
        ),
        semantic_tabset_claims=tuple(
            replace(
                tabset,
                identity=rebased(tabset.identity),
                tabs=tuple(
                    replace(tab, identity=rebased(tab.identity))
                    for tab in tabset.tabs
                ),
            )
            for tabset in projection.semantic_tabset_claims
        ),
    )


def _uidl_attribute(source: str, name: str) -> str:
    match = re.search(
        rf"\b{re.escape(name)}=(?:\"([^\"]*)\"|([^\s/>]+))",
        source,
    )
    assert match is not None, (name, source)
    return next(value for value in match.groups() if value is not None)


def _pad_file_target(offer: TerminalDisplayOffer) -> ControlHitTarget:
    region = offer.retained.regions[0]
    return ControlHitTarget(
        ControlIdentity(region.owner_id, region.owner_generation, 10_001),
        ControlKind.MENU,
        PixelRect(2, 2, 42, 20),
    )


_ORDINARY_MENU_BARS = {
    # capture key: (bar control ID, left column inside its Desk tile)
    "fexplorer-view": (70_000, 94),
    "daybook-go": (71_000, 187),
}


def _ordinary_menus_offer(
    offer_id: int,
    *,
    focus_marker: str,
    open_key: str | None = None,
    checked: frozenset[str] | None = None,
) -> TerminalDisplayOffer:
    """Model canonical 280x84 File Explorer and Daybook menu bars in tiles,
    the open popup checking CHECKED, by default the capture's own."""

    cols = acceptance_runner.CANONICAL_DESKTOP_COLS
    rows = acceptance_runner.CANONICAL_DESKTOP_ROWS
    lines = [" " * cols for _ in range(rows)]
    lines[-1] = focus_marker + " " * (cols - len(focus_marker))
    cells = tuple(
        tuple(TerminalCell(char, (255, 255, 255), (0, 0, 0), 0) for char in line)
        for line in lines
    )
    snapshot = TerminalSnapshot(cols, rows, cells, 0, 0, True, True)
    ordinary = ControlState.VISIBLE | ControlState.ENABLED
    draws = []
    for key, (bar_id, left) in _ORDINARY_MENU_BARS.items():
        capture = acceptance_runner.ORDINARY_MENU_CAPTURES[key]
        menus = []
        for order, label in enumerate(capture.signature):
            control_id = bar_id + 1 + order * 100
            state = ordinary
            entries = ()
            if label == capture.label and open_key == key:
                state |= ControlState.OPEN | ControlState.SELECTED
                entries = tuple(
                    MenuSeparatorDraw(
                        control_id + 1 + index,
                        ControlState.VISIBLE,
                        index,
                    )
                    if entry is None
                    else MenuItemDraw(
                        control_id + 1 + index,
                        ordinary | (
                            ControlState.CHECKED
                            if entry[0] in (
                                capture.checked if checked is None else checked
                            )
                            else 0
                        ),
                        index,
                        entry[0],
                        entry[1],
                    )
                    for index, entry in enumerate(capture.entries)
                )
            menus.append(MenuDraw(control_id, state, order, label, entries))
        draws.append(
            MenuBarDraw(
                bar_id,
                ordinary,
                0,
                0,
                ObjectBounds(left, 0, 40, 1),
                tuple(menus),
            )
        )
    plane = RetainedDrawPlane(
        True,
        True,
        (
            RetainedRegionDraw(
                1, 1, 1, 0, 0, cols, rows, 0, 0, 0, 0, 0, False, tuple(draws)
            ),
        ),
    )
    scope = DisplayScope(1, 1, 0, offer_id, 0, offer_id, offer_id)
    return TerminalDisplayOffer(offer_id, scope, snapshot, plane)


def _ordinary_menu_targets(
    offer: TerminalDisplayOffer,
    key: str,
) -> tuple[ControlHitTarget, ...]:
    """Return non-overlapping title and item targets for one capture."""

    region = offer.retained.regions[0]
    capture = acceptance_runner.ORDINARY_MENU_CAPTURES[key]
    bar = next(
        draw
        for draw in region.draws
        if isinstance(draw, MenuBarDraw)
        and draw.control_id == _ORDINARY_MENU_BARS[key][0]
    )
    menu = next(menu for menu in bar.menus if menu.label == capture.label)
    controls = [(menu, ControlKind.MENU)] + [
        (entry, ControlKind.MENU_ITEM)
        for entry in menu.entries
        if isinstance(entry, MenuItemDraw)
    ]
    return tuple(
        ControlHitTarget(
            ControlIdentity(
                region.owner_id,
                region.owner_generation,
                control.control_id,
            ),
            kind,
            PixelRect(10, 10 + 20 * index, 90, 28 + 20 * index),
        )
        for index, (control, kind) in enumerate(controls)
    )


def _offer_with_pad_tabs(
    *,
    offer_id: int,
) -> tuple[TerminalDisplayOffer, tuple[ControlHitTarget, ...]]:
    cols = 12
    rows = 7
    offer = _offer(
        "\n".join("." * cols for _ in range(rows)),
        offer_id=offer_id,
        pad_menu=True,
    )
    region = offer.retained.regions[0]
    ordinary = ControlState.VISIBLE | ControlState.ENABLED
    tabset = TabSetDraw(
        30_000,
        ordinary,
        0,
        1,
        ObjectBounds(0, 1, 4, 2),
        (
            TabDraw(30_001, ordinary, 0, "Untitled*", ""),
            TabDraw(
                30_002,
                ordinary | ControlState.SELECTED,
                1,
                "/daybook.md",
                "",
            ),
        ),
    )
    offer = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                replace(region, draws=region.draws + (tabset,)),
            ),
        ),
    )
    identities = tuple(
        ControlIdentity(
            region.owner_id,
            region.owner_generation,
            tab.control_id,
        )
        for tab in tabset.tabs
    )
    targets = (
        ControlHitTarget(
            identities[0],
            ControlKind.TAB,
            PixelRect(2, 20, 42, 40),
        ),
        ControlHitTarget(
            identities[1],
            ControlKind.TAB,
            PixelRect(44, 20, 90, 40),
        ),
    )
    return offer, targets


def _acknowledged_hit_state(
    offer: TerminalDisplayOffer,
    *targets: ControlHitTarget,
    generation: int = 9,
):
    state = acceptance_runner._RetainedDisplayState()
    state.stage(offer, generation)
    state.stage_frame_hit_map(offer, targets)
    assert state.finish_presentation(
        {
            "status": "presented",
            "presented": True,
            "revision": offer.scope.model_revision,
        }
    ) == offer.scope.model_revision
    return state, (offer.offer_id, offer.scope)


def test_an_item_view_is_one_claimed_root_with_its_carried_items() -> None:
    offer = _offer("\n".join("." * 12 for _ in range(6)))
    region = offer.retained.regions[0]

    def row(key: int, name: str, state: ItemState = ItemState(0)) -> ViewItem:
        return ViewItem(key, 0, key - 1, 0, state, ItemRole.ITEM,
                        (ItemField(name), ItemField("file")))

    table = ItemViewDraw(
        40_000,
        ControlState.VISIBLE | ControlState.ENABLED,
        0,
        1,
        ObjectBounds(0, 1, 12, 4),
        ItemViewContent(
            1,
            ItemViewRole.TABLE,
            ItemViewFlag(0),
            (ItemColumn(ItemColumnKind.TEXT, "Name"),
             ItemColumn(ItemColumnKind.TEXT, "Type")),
            5,
            0,
            3,
            (row(1, "a.txt"), row(2, "b.txt", ItemState.SELECTED), row(3, "c.txt")),
        ),
    )
    # The view claims rows 1 to 4, so no residual glyph run covers them.
    residual = tuple(
        draw
        for draw in region.draws
        if not isinstance(draw, GlyphRunDraw) or not 1 <= draw.bounds.cell_y <= 4
    )
    offer = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(replace(region, draws=residual + (table,)),),
        ),
    )

    projection = reconstruct_retained_screen(offer)
    (claim,) = projection.semantic_item_view_claims
    assert claim.identity == ControlIdentity(
        region.owner_id, region.owner_generation, 40_000
    )
    assert (claim.left, claim.top, claim.right, claim.bottom) == (0, 1, 12, 5)
    assert claim.named("b.txt") is claim.selected
    assert claim.named("d.txt") is None
    assert claim.value(2) == f"{region.owner_id},{region.owner_generation},40000,2"


def test_full_screen_projection_reconstructs_coalesced_glyphs_and_menus() -> None:
    offer = _offer("AB\nCD")
    projection = reconstruct_retained_screen(offer)
    assert projection.cols == 2
    assert projection.rows == 2
    assert projection.draw_count == 3
    assert projection.glyph_cell_count == 4
    assert projection.menu_bar_count == 1
    assert projection.lines == ("AB", "CD")
    assert projection.semantic_lines == ("File",)
    assert projection.text == "AB\nCD\nFile"

    bar_underlay, glyph, menu = offer.retained.regions[0].draws
    missing = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                replace(
                    offer.retained.regions[0],
                    draws=(
                        bar_underlay,
                        _glyph_run(99, 1, 0, "C", cols=2, rows=2),
                        menu,
                    ),
                ),
            ),
        ),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="uncovered"):
        reconstruct_retained_screen(missing)

    hidden = replace(
        offer,
        retained=RetainedDrawPlane(True, False, ()),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="visible initialized"):
        reconstruct_retained_screen(hidden)


def test_projection_gives_each_character_of_a_glyph_run_its_cells() -> None:
    # "a", a wide Han character, e with a combining acute, and "b" take
    # five cells, as the viewer draws them.
    mixed = "a\u4e2de\u0301b"
    offer = _offer("xxxxx\nyyyyy")
    first, second, menu = offer.retained.regions[0].draws
    run = replace(first, bounds=ObjectBounds(0, 0, 5, 1), text=mixed)
    offer = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                replace(
                    offer.retained.regions[0],
                    draws=(run, second, menu),
                ),
            ),
        ),
    )
    projection = reconstruct_retained_screen(offer)
    assert projection.cells[0] == ("a", "\u4e2d", "", "e\u0301", "b")
    assert projection.lines[0] == mixed
    assert projection.glyph_cell_count == 10
    # Columns count cells, not string offsets.
    assert projection.row_text(0, 3, 5) == "e\u0301b"
    assert projection.find_cells("e\u0301b", 0) == [3]
    assert projection.cell_line(0) == "a\u4e2d\ufffd\ufffdb"

    # A run whose cells do not match its characters' widths is rejected.
    short = replace(run, bounds=ObjectBounds(0, 0, 4, 1))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="character run"):
        reconstruct_retained_screen(
            replace(
                offer,
                retained=replace(
                    offer.retained,
                    regions=(
                        replace(
                            offer.retained.regions[0],
                            draws=(short, second, menu),
                        ),
                    ),
                ),
            )
        )


def test_projection_accepts_cell_rect_instruments_across_clipped_regions() -> None:
    offer, instrument_cells = _offer_with_instruments()

    projection = reconstruct_retained_screen(offer)

    assert projection.region_count == 3
    assert projection.instrument_region_count == 2
    assert projection.clipped_region_count == 1
    assert projection.instrument_cell_count == len(instrument_cells) == 10
    assert projection.readout_count == 2
    assert projection.meter_count == 1
    assert projection.status_count == 1
    assert tuple(
        (
            claim.kind,
            claim.object_id,
            claim.left,
            claim.top,
            claim.right,
            claim.bottom,
        )
        for claim in projection.instrument_claims
    ) == (
        ("READOUT", 100_000, 4, 1, 6, 2),
        ("METER", 100_001, 4, 2, 8, 3),
        ("STATUS", 100_002, 7, 3, 8, 5),
        ("READOUT", 100_003, 8, 5, 10, 6),
    )
    assert projection.draw_count == sum(
        len(region.draws) for region in offer.retained.regions
    )
    assert "OK" not in projection.text
    assert "42%" not in projection.text
    assert DesktopAcceptanceJourney._offer_lineage(offer, 9)[-2:] == (1, 1)

    base_region, clipped_region, full_region = offer.retained.regions
    instrument_underlay = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                replace(clipped_region, z_order=0),
                replace(base_region, z_order=1),
                full_region,
            ),
        ),
    )
    underlay_projection = reconstruct_retained_screen(instrument_underlay)
    assert underlay_projection.lines == projection.lines
    assert underlay_projection.instrument_claims == projection.instrument_claims

    invalid_clip = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                base_region,
                replace(clipped_region, clip_x=1),
                full_region,
            ),
        ),
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="outside its logical/surface intersection",
    ):
        reconstruct_retained_screen(invalid_clip)


def test_projection_rejects_residual_glyphs_under_instrument_claims() -> None:
    offer, _instrument_cells = _offer_with_instruments()
    base_region, *instrument_regions = offer.retained.regions
    menu = base_region.draws[-1]
    overlap = _glyph_run(90_000, 1, 4, ".", cols=12, rows=7)
    base_region = replace(
        base_region,
        draws=base_region.draws[:-1] + (overlap, menu),
    )
    crossed = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(base_region, *instrument_regions),
        ),
    )

    with pytest.raises(PhysicalDesktopAcceptanceError, match="instrument claims"):
        reconstruct_retained_screen(crossed)


def test_projection_rejects_instrument_region_from_another_owner() -> None:
    offer, _instrument_cells = _offer_with_instruments()
    base_region, clipped_region, full_region = offer.retained.regions
    mixed_owner = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                base_region,
                replace(clipped_region, owner_id=2),
                full_region,
            ),
        ),
    )

    with pytest.raises(PhysicalDesktopAcceptanceError, match="one retained owner"):
        DesktopAcceptanceJourney._offer_lineage(mixed_owner, 9)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="aggregate owner"):
        reconstruct_retained_screen(mixed_owner)


def test_projection_rejects_invalid_run_coverage_and_requires_semantics() -> None:
    offer = _offer("AB\nCD")
    region = offer.retained.regions[0]
    _bar_underlay, glyph, menu = region.draws

    mismatch = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(replace(region, draws=(replace(glyph, text="C"), menu)),),
        ),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="geometry"):
        reconstruct_retained_screen(mismatch)

    overlap = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                replace(
                    region,
                    draws=(glyph, replace(glyph, object_id=99), menu),
                ),
            ),
        ),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="overlaps"):
        reconstruct_retained_screen(overlap)

    crossing = replace(
        glyph,
        bounds=ObjectBounds(
            glyph.bounds.cell_x,
            0,
            glyph.bounds.cell_cols,
            2,
        ),
    )
    crossed = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(replace(region, draws=(crossing, menu)),),
        ),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="geometry"):
        reconstruct_retained_screen(crossed)

    partially_offscreen_glyph = replace(
        glyph,
        bounds=replace(glyph.bounds, cell_x=-1),
    )
    partial_glyph_offer = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                replace(
                    region,
                    draws=(partially_offscreen_glyph, menu),
                ),
            ),
        ),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="wholly inside"):
        reconstruct_retained_screen(partial_glyph_offer)

    partially_offscreen_menu = replace(
        menu,
        bounds=replace(menu.bounds, cell_x=-1),
    )
    partial_menu_offer = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                replace(
                    region,
                    draws=(glyph, partially_offscreen_menu),
                ),
            ),
        ),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="wholly inside"):
        reconstruct_retained_screen(partial_menu_offer)

    no_menu = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(replace(region, draws=(glyph,)),),
        ),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="semantic menu"):
        reconstruct_retained_screen(no_menu)


def test_semantic_menu_bounds_require_opaque_underlay_below_the_bar() -> None:
    offer = _offer("AB\nCD")
    region = offer.retained.regions[0]
    bar_underlay, glyph, menu = region.draws
    missing_underlay = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(replace(region, draws=(glyph, menu)),),
        ),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="opaque underlay"):
        reconstruct_retained_screen(missing_underlay)

    projection = reconstruct_retained_screen(offer)
    assert projection.lines == ("AB", "CD")
    assert projection.semantic_lines == ("File",)
    assert projection.glyph_cell_count == 4
    assert projection.renderer_owned_gap_cells == 0

    transparent_underlay = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                replace(
                    region,
                    draws=(
                        replace(bar_underlay, background=RGBA(0, 0, 0, 254)),
                        glyph,
                        menu,
                    ),
                ),
            ),
        ),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="opaque background"):
        reconstruct_retained_screen(transparent_underlay)

    late_underlay = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                replace(
                    region,
                    draws=(glyph, menu, replace(bar_underlay, z_order=1)),
                ),
            ),
        ),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="above its semantic bar"):
        reconstruct_retained_screen(late_underlay)


@pytest.mark.parametrize(
    ("foreground_alpha", "background_alpha", "complete"),
    ((254, 255, False), (255, 254, True), (255, 255, True)),
)
def test_reversed_glyph_coverage_uses_the_effective_background(
    foreground_alpha: int, background_alpha: int, complete: bool,
) -> None:
    offer = _offer("AB\nCD")
    region = offer.retained.regions[0]
    underlay, glyph, menu = region.draws
    reversed_underlay = replace(
        underlay,
        attributes=acceptance_runner.ATTR_REVERSE,
        foreground=RGBA(255, 255, 255, foreground_alpha),
        background=RGBA(0, 0, 0, background_alpha),
    )
    candidate = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(replace(region, draws=(reversed_underlay, glyph, menu)),),
        ),
    )
    if complete:
        assert reconstruct_retained_screen(candidate).glyph_cell_count == 4
    else:
        with pytest.raises(PhysicalDesktopAcceptanceError, match="opaque background"):
            reconstruct_retained_screen(candidate)


def test_semantic_text_claims_complete_coverage_and_feed_tile_text() -> None:
    cols = 12
    rows = 7
    offer = _offer("\n".join("." * cols for _ in range(rows)))
    region = offer.retained.regions[0]
    menu = region.draws[-1]
    visible_enabled = ControlState.VISIBLE | ControlState.ENABLED
    area_content = SemanticTextContent(
        1,
        2,
        4,
        0,
        0,
        2,
        4,
        SemanticContentFlag(0),
        1,
        4,
        0,
        0,
        (
            SemanticTextItem(
                1,
                0,
                0,
                1,
                4,
                SemanticTextRole.CONTENT,
                SemanticTextState(0),
                "~abc",
            ),
            SemanticTextItem(
                2,
                1,
                0,
                1,
                4,
                SemanticTextRole.CONTENT,
                SemanticTextState(0),
                "pad",
            ),
        ),
    )
    grid_content = SemanticTextContent(
        1,
        2,
        2,
        0,
        0,
        2,
        2,
        SemanticContentFlag(0),
        12,
        0,
        0,
        0,
        (
            SemanticTextItem(
                10,
                0,
                0,
                1,
                2,
                SemanticTextRole.COLUMN_HEADER,
                SemanticTextState(0),
                "Aug",
            ),
            SemanticTextItem(
                11,
                1,
                0,
                1,
                1,
                SemanticTextRole.CONTENT,
                SemanticTextState(0),
                "31",
            ),
            SemanticTextItem(
                12,
                1,
                1,
                1,
                1,
                SemanticTextRole.CONTENT,
                SemanticTextState.CURRENT,
                "^",
            ),
        ),
    )
    area = TextAreaDraw(
        20_000,
        visible_enabled | ControlState.SELECTED,
        0,
        1,
        ObjectBounds(0, 1, 4, 2),
        area_content,
    )
    grid = TextGridDraw(
        20_001,
        visible_enabled | ControlState.SELECTED,
        0,
        1,
        ObjectBounds(8, 1, 4, 2),
        grid_content,
    )
    claim_cells = {
        (col, row)
        for row in range(1, 3)
        for col in range(cols)
        if col < 4 or col >= 8
    }
    claimed = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                replace(
                    region,
                    draws=(
                        *_glyph_draws_outside(cols, rows, claim_cells),
                        menu,
                        area,
                        grid,
                    ),
                ),
            ),
        ),
    )

    projection = reconstruct_retained_screen(claimed)
    assert projection.text_area_count == 1
    assert projection.text_grid_count == 1
    assert "~abc" in projection.text
    assert "Aug" not in projection.text
    assert "^" not in projection.text
    area_claim = next(
        claim
        for claim in projection.semantic_collection_claims
        if claim.kind is ControlKind.TEXT_AREA
    )
    grid_claim = next(
        claim
        for claim in projection.semantic_collection_claims
        if claim.kind is ControlKind.TEXT_GRID
    )
    assert area_claim.content_state == (
        2,
        4,
        0,
        0,
        2,
        4,
        0,
        1,
        4,
        0,
        0,
        (
            (
                1,
                0,
                0,
                1,
                4,
                int(SemanticTextRole.CONTENT),
                0,
                "~abc",
            ),
            (
                2,
                1,
                0,
                1,
                4,
                int(SemanticTextRole.CONTENT),
                0,
                "pad",
            ),
        ),
    )
    assert area_claim.state == visible_enabled | ControlState.SELECTED
    assert grid_claim.visible_text == ()
    assert grid_claim.content_revision == 1
    assert grid_claim.primary_key == 12
    assert grid_claim.current_item_keys == (12,)
    assert grid_claim.content_state == (
        2,
        2,
        0,
        0,
        2,
        2,
        0,
        12,
        0,
        0,
        0,
        (
            (
                10,
                0,
                0,
                1,
                2,
                int(SemanticTextRole.COLUMN_HEADER),
                0,
                "Aug",
            ),
            (
                11,
                1,
                0,
                1,
                1,
                int(SemanticTextRole.CONTENT),
                0,
                "31",
            ),
            (
                12,
                1,
                1,
                1,
                1,
                int(SemanticTextRole.CONTENT),
                int(SemanticTextState.CURRENT),
                "^",
            ),
        ),
    )
    assert grid_claim.state == visible_enabled | ControlState.SELECTED
    assert acceptance_runner._desktop_tile_contains(projection, "~", 0)
    assert not acceptance_runner._desktop_tile_contains(projection, "^", 2)
    assert not acceptance_runner._desktop_tile_contains(projection, "^", 0)

    instrument = ReadoutDraw(
        90_000,
        0,
        ObjectBounds(0, 0, 1, 1),
        RGBA(255, 255, 255, 255),
        RGBA(0, 0, 0, 255),
        "cover",
    )
    covering_region = RetainedRegionDraw(
        region.owner_id,
        region.owner_generation,
        2,
        0,
        1,
        1,
        1,
        0,
        0,
        0,
        0,
        1,
        False,
        (instrument,),
    )
    covered = replace(
        claimed,
        retained=replace(
            claimed.retained,
            regions=(claimed.retained.regions[0], covering_region),
        ),
    )
    covered_projection = reconstruct_retained_screen(covered)
    assert covered_projection.text_area_count == 0
    assert covered_projection.text_grid_count == 1
    assert "~abc" not in covered_projection.text
    assert "cover" not in covered_projection.text

    lower_region = replace(covering_region, z_order=-1)
    revealed = replace(
        claimed,
        retained=replace(
            claimed.retained,
            regions=(lower_region, claimed.retained.regions[0]),
        ),
    )
    revealed_projection = reconstruct_retained_screen(revealed)
    assert revealed_projection.text_area_count == 1
    assert revealed_projection.text_grid_count == 1
    assert "~abc" in revealed_projection.text
    assert not revealed_projection.instrument_claims


def _status_field_offer(*fields: StatusFieldDraw) -> TerminalDisplayOffer:
    cols, rows = 12, 4
    offer = _offer("\n".join((" " * cols,) * rows))
    region = offer.retained.regions[0]
    gaps = set()
    for field in fields:
        logical = acceptance_runner._draw_logical_rectangle(region, field)
        gaps.update(acceptance_runner._rectangle_cells(logical))
    return replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(replace(region, draws=(
                *_glyph_draws_outside(cols, rows, gaps), *fields, region.draws[-1],
            )),),
        ),
    )


def test_status_fields_claim_exact_opaque_slots_without_visible_text_inference() -> None:
    field = StatusFieldDraw(
        90_000, 0, ObjectBounds(2, 1, 8, 1),
        "LONG LABEL BEYOND SLOT", "VALUE TAIL BEYOND SLOT", 3,
        StatusSeverity.WARNING, True,
    )
    offer = _status_field_offer(field)
    projection = reconstruct_retained_screen(offer)
    assert projection.status_field_count == 1
    assert projection.status_count == 0
    assert projection.glyph_cell_count == 12 * 4 - 8
    claim, = projection.semantic_status_field_claims
    region = offer.retained.regions[0]
    assert (claim.owner_id, claim.owner_generation, claim.object_id) == (
        region.owner_id, region.owner_generation, 90_000,
    )
    assert claim.label_bounds == (2, 1, 5, 2)
    assert claim.value_bounds == (5, 1, 10, 2)
    assert (claim.label, claim.value) == (field.label, field.value)
    assert claim.severity is StatusSeverity.WARNING
    assert claim.emphasized is True
    assert acceptance_runner._status_field_claims_in(projection, (2, 1, 10, 2)) == (claim,)
    assert acceptance_runner._status_field_claims_in(projection, (3, 1, 10, 2)) == ()
    assert projection.row_text(1, 2, 10) == " " * 8
    assert "LONG LABEL" not in projection.text
    assert "VALUE TAIL" not in projection.text
    assert acceptance_runner._marker_status(projection.text, ("VALUE TAIL",)) == (
        False, ("VALUE TAIL",),
    )


def test_status_fields_accept_adjacent_endpoints_and_empty_label_or_value_slots() -> None:
    first = StatusFieldDraw(90_000, 0, ObjectBounds(0, 1, 6, 1), "", "left", 0)
    second = StatusFieldDraw(90_001, 0, ObjectBounds(6, 1, 6, 1), "right", "", 6)
    projection = reconstruct_retained_screen(_status_field_offer(first, second))
    one, two = projection.semantic_status_field_claims
    assert one.label_bounds == (0, 1, 0, 2)
    assert one.value_bounds == (0, 1, 6, 2)
    assert two.label_bounds == (6, 1, 12, 2)
    assert two.value_bounds == (12, 1, 12, 2)
    assert projection.glyph_cell_count == 36


@pytest.mark.parametrize("bounds", (
    ObjectBounds(-1, 1, 4, 1), ObjectBounds(10, 1, 4, 1), ObjectBounds(2, 4, 4, 1),
))
def test_status_field_requires_its_entire_rectangle_on_screen(bounds) -> None:
    field = StatusFieldDraw(90_000, 0, bounds, "", "state", 0)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="physical screen"):
        reconstruct_retained_screen(_status_field_offer(field))


def test_status_field_parent_origin_is_resolved_before_claiming_slots() -> None:
    field = StatusFieldDraw(
        90_000, 0, ObjectBounds(1, 0, 4, 1), "", "state", 0,
        parent_bounds=(ObjectBounds(3, 2, 8, 1),),
    )
    claim, = reconstruct_retained_screen(_status_field_offer(field)).semantic_status_field_claims
    assert claim.value_bounds == (4, 2, 8, 3)


def test_status_field_rejects_semantic_and_residual_overlap() -> None:
    field = StatusFieldDraw(90_000, 0, ObjectBounds(2, 1, 4, 1), "", "state", 0)
    other = replace(field, object_id=90_001, bounds=ObjectBounds(5, 1, 4, 1))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="semantic root claims overlap"):
        reconstruct_retained_screen(_status_field_offer(field, other))
    offer = _status_field_offer(field)
    region = offer.retained.regions[0]
    duplicate = _glyph_run(90_002, 1, 2, "x", cols=12, rows=4)
    offer = replace(offer, retained=replace(offer.retained, regions=(
        replace(region, draws=(*region.draws[:-1], duplicate, region.draws[-1])),
    )))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="residual glyphs overlap semantic"):
        reconstruct_retained_screen(offer)


def _image_offer(*images: ImageDraw, glyph_over: tuple[int, int] | None = None
                 ) -> TerminalDisplayOffer:
    cols, rows = 12, 4
    offer = _offer("\n".join((" " * cols,) * rows))
    region = offer.retained.regions[0]
    gaps = set()
    for image in images:
        gaps.update(acceptance_runner._rectangle_cells(
            acceptance_runner._draw_logical_rectangle(region, image)))
    extra = () if glyph_over is None else (
        _glyph_run(90_009, glyph_over[1], glyph_over[0], "x", cols=cols, rows=rows),)
    resources = tuple(sorted({
        ImageResourceManifest(region.owner_id, region.owner_generation, image.resource_id,
                              ResourceFormat(1), 4, 2, 32)
        for image in images}, key=lambda manifest: manifest.key))
    return replace(offer, retained=replace(
        offer.retained, resources=resources,
        regions=(replace(region, draws=(
            *_glyph_draws_outside(cols, rows, gaps), *images, *extra, region.draws[-1],
        )),),
    ))


def test_an_image_claims_its_whole_rectangle_and_names_its_resource() -> None:
    image = ImageDraw(90_000, 0, ObjectBounds(2, 1, 6, 2), 7, ImageFit.CONTAIN, 255,
                      backdrop=True)
    offer = _image_offer(image)
    projection = reconstruct_retained_screen(offer)
    assert projection.image_count == 1
    assert projection.glyph_cell_count == 12 * 4 - 12
    claim, = projection.semantic_image_claims
    region = offer.retained.regions[0]
    assert (claim.owner_id, claim.owner_generation, claim.object_id) == (
        region.owner_id, region.owner_generation, 90_000)
    assert (claim.left, claim.top, claim.right, claim.bottom) == (2, 1, 8, 3)
    assert (claim.resource_id, claim.fit, claim.opacity) == (7, ImageFit.CONTAIN, 255)
    assert projection.row_text(1, 2, 8) == " " * 6


def test_an_image_without_a_backdrop_or_under_a_glyph_is_refused() -> None:
    bare = ImageDraw(90_000, 0, ObjectBounds(2, 1, 6, 2), 7, ImageFit.CONTAIN, 255)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="no backdrop"):
        reconstruct_retained_screen(_image_offer(bare))
    image = replace(bare, backdrop=True)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="residual glyphs overlap semantic"):
        reconstruct_retained_screen(_image_offer(image, glyph_over=(3, 2)))


def _figure_offer(*draws, gaps: set[tuple[int, int]]) -> TerminalDisplayOffer:
    """A 12 by 8 screen whose one region carries DRAWS over glyphs outside
    GAPS, with the menu bar on row 0: objects, then controls, in paint
    order."""

    cols, rows = 12, 8
    offer = _offer("\n".join((" " * cols,) * rows))
    region = offer.retained.regions[0]
    images = tuple(draw for draw in draws if isinstance(draw, ImageDraw))
    controls = tuple(draw for draw in draws if not isinstance(draw, ImageDraw))
    resources = tuple(sorted({
        ImageResourceManifest(region.owner_id, region.owner_generation, image.resource_id,
                              ResourceFormat(1), 4, 2, 32)
        for image in images}, key=lambda manifest: manifest.key))
    return replace(offer, retained=replace(
        offer.retained, resources=resources,
        regions=(replace(region, draws=(
            *_glyph_draws_outside(cols, rows, gaps), *images, region.draws[-1], *controls,
        )),),
    ))


def _cells(left: int, top: int, right: int, bottom: int) -> set[tuple[int, int]]:
    return acceptance_runner._rectangle_cells(
        acceptance_runner._LogicalRectangle(left, top, right, bottom))


# A DOCUMENT over rows 1 to 6 whose figure has a blank row before it, three
# picture rows and its caption.
FIGURE_DOCUMENT_CELLS = _cells(0, 1, 12, 7)


def _figure_document(viewport_row: int = 0) -> DocumentDraw:
    figure = DocumentBlock(2, BlockKind.FIGURE, "fig", rows_before=1, picture_rows=3)
    blocks = (figure,) if viewport_row else (
        DocumentBlock(1, BlockKind.HEADING, "Doc", level=1), figure)
    return DocumentDraw(91_000, ControlState.VISIBLE | ControlState.ENABLED, 0, 0,
                        ObjectBounds(0, 1, 12, 6),
                        DocumentContent(1, DocumentFlag(0), blocks, viewport_row))


def test_a_figure_paints_the_picture_rows_its_document_leaves_it() -> None:
    """A figure's IMAGE fills the picture rows its DOCUMENT leaves unpainted
    and lies inside the document's claim, so the two do not overlap; its
    claim names the document and the figure's block."""

    image = ImageDraw(90_000, 0, ObjectBounds(0, 3, 12, 3), 7, ImageFit.CONTAIN, 255,
                      backdrop=True)
    projection = reconstruct_retained_screen(
        _figure_offer(image, _figure_document(), gaps=FIGURE_DOCUMENT_CELLS))
    claim, = projection.semantic_image_claims
    assert claim.figure == (ControlIdentity(1, 1, 91_000), 2)
    assert (claim.left, claim.top, claim.right, claim.bottom) == (0, 3, 12, 6)
    assert claim.whole is None and not claim.clipped
    document, = projection.semantic_document_claims
    whole = acceptance_runner._LogicalRectangle(0, 3, 12, 6)
    assert document.figures == ((2, whole, whole),)


def test_a_figure_scrolled_partly_out_paints_only_the_part_its_document_shows() -> None:
    """Three rows down, the figure's first two picture rows lie above the
    document: its IMAGE keeps the whole rectangle, off the document's top,
    and paints only the row the document shows.  Painting more is refused."""

    document = _figure_document(viewport_row=3)
    image = ImageDraw(90_000, 0, ObjectBounds(0, -1, 12, 3), 7, ImageFit.CONTAIN, 255,
                      backdrop=True, clip=ImageClip(0, 2, 12, 1))
    projection = reconstruct_retained_screen(
        _figure_offer(image, document, gaps=FIGURE_DOCUMENT_CELLS))
    claim, = projection.semantic_image_claims
    assert (claim.left, claim.top, claim.right, claim.bottom) == (0, 1, 12, 2)
    assert claim.whole == (0, -1, 12, 2) and claim.clipped
    assert claim.figure == (ControlIdentity(1, 1, 91_000), 2)
    over = replace(image, clip=ImageClip(0, 1, 12, 2))
    with pytest.raises(PhysicalDesktopAcceptanceError,
                       match="does not paint the part of figure 2 its document shows"):
        reconstruct_retained_screen(_figure_offer(over, document, gaps=FIGURE_DOCUMENT_CELLS))


def test_an_element_picture_partly_hidden_claims_only_the_part_painted() -> None:
    """A picture whose top row is hidden keeps its whole rectangle, which
    reaches under the menu bar, and claims only the rows it paints."""

    image = ImageDraw(90_000, 0, ObjectBounds(2, 0, 6, 3), 7, ImageFit.CONTAIN, 255,
                      backdrop=True, clip=ImageClip(0, 1, 6, 2))
    projection = reconstruct_retained_screen(_figure_offer(image, gaps=_cells(2, 1, 8, 3)))
    claim, = projection.semantic_image_claims
    assert (claim.left, claim.top, claim.right, claim.bottom) == (2, 1, 8, 3)
    assert claim.whole == (2, 0, 8, 3) and claim.figure is None


def test_foreground_instrument_withholds_the_whole_status_field_claim() -> None:
    field = StatusFieldDraw(90_000, 0, ObjectBounds(2, 1, 8, 1), "", "state", 0)
    offer = _status_field_offer(field)
    region = offer.retained.regions[0]
    cover = RetainedRegionDraw(
        region.owner_id, region.owner_generation, 2, 4, 1, 1, 1,
        0, 0, 0, 0, 1, False,
        (ReadoutDraw(90_001, 0, ObjectBounds(0, 0, 1, 1),
                     RGBA(255, 255, 255, 255), RGBA(0, 0, 0, 255), "cover"),),
    )
    projection = reconstruct_retained_screen(replace(
        offer, retained=replace(offer.retained, regions=(region, cover)),
    ))
    assert projection.status_field_count == 0
    assert projection.instrument_cell_count == 1
    assert "state" not in projection.text


def test_pad_caret_uses_exact_status_field_state_only_in_the_status_row() -> None:
    claim = acceptance_runner._SemanticStatusFieldClaim(
        1, 1, 90_000, 0, 3, 20, 4, 0, "", "Ln 8, Col 13",
        StatusSeverity.NEUTRAL, False,
    )
    projection = RichScreenProjection(
        20, 4, (" " * 20,) * 4, 1, semantic_status_field_claims=(claim,),
    )
    bounds = (0, 0, 20, 4)
    assert acceptance_runner._pad_caret_readout(projection, bounds) == (8, 13)
    assert "Ln 8" not in projection.text
    for decoy in (
        replace(claim, top=2, bottom=3),
        replace(claim, value="prefix Ln 8, Col 13"),
        replace(claim, label="Ln", label_cols=2),
    ):
        assert acceptance_runner._pad_caret_readout(
            replace(projection, semantic_status_field_claims=(decoy,)), bounds,
        ) is None
    with pytest.raises(PhysicalDesktopAcceptanceError, match="more than one caret"):
        acceptance_runner._pad_caret_readout(replace(
            projection, semantic_status_field_claims=(claim, replace(claim, object_id=90_001)),
        ), bounds)


def test_a_tile_prompt_leaves_no_status_field_under_its_row() -> None:
    projection = _daybook_prompt_projection(task_visible=False)
    require = lambda frame: acceptance_runner._require_tile_prompt(  # noqa: E731
        frame,
        DAYBOOK_PROMPT_MARKER,
        acceptance_runner.DAYBOOK_DESKTOP_TILE,
        acceptance_runner.DAYBOOK_MENU_SIGNATURE,
        "Daybook",
    )
    require(projection)
    left, _top, right, bottom = acceptance_runner._desktop_tile_bounds(
        projection, acceptance_runner.DAYBOOK_DESKTOP_TILE,
    )
    claim = acceptance_runner._SemanticStatusFieldClaim(
        1, 1, 90_000, left, bottom - 1, right, bottom, 0, "", "Ready",
        StatusSeverity.NEUTRAL, False,
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="status field remains"):
        require(replace(projection, semantic_status_field_claims=(claim,)))
    # A status field on another row of the tile is not under the prompt.
    require(replace(projection, semantic_status_field_claims=(
        replace(claim, top=bottom - 2, bottom=bottom - 1),
    )))


def test_semantic_tabset_claims_complete_coverage_and_preserve_tab_state() -> None:
    cols = 12
    rows = 7
    offer = _offer("\n".join("." * cols for _ in range(rows)))
    region = offer.retained.regions[0]
    menu = region.draws[-1]
    ordinary = ControlState.VISIBLE | ControlState.ENABLED
    tabset = TabSetDraw(
        30_000,
        ordinary,
        0,
        1,
        ObjectBounds(0, 1, 4, 2),
        (
            TabDraw(30_001, ordinary, 0, "Untitled", ""),
            TabDraw(
                30_002,
                ordinary | ControlState.SELECTED,
                1,
                "/daybook.md",
                "Ctrl+2",
            ),
        ),
    )
    claim_cells = {
        (col, row)
        for row in range(1, 3)
        for col in range(4)
    }
    claimed = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                replace(
                    region,
                    draws=_glyph_draws_outside(cols, rows, claim_cells)
                    + (menu, tabset),
                ),
            ),
        ),
    )

    projection = reconstruct_retained_screen(claimed)
    assert projection.tabset_count == 1
    assert projection.tab_signatures == (("Untitled", "/daybook.md"),)
    assert projection.selected_tab_labels == (("/daybook.md",),)
    assert projection.selected_tab_identities == (
        (ControlIdentity(region.owner_id, region.owner_generation, 30_002),),
    )
    assert "Untitled [/daybook.md] (Ctrl+2)" in projection.text
    claim = projection.semantic_tabset_claims[0]
    assert (claim.left, claim.top, claim.right, claim.bottom) == (0, 1, 4, 3)
    assert claim.selected_tabs[0].control_id == 30_002

    overlapped = replace(
        claimed,
        retained=replace(
            claimed.retained,
            regions=(
                replace(
                    claimed.retained.regions[0],
                    draws=(
                        claimed.retained.regions[0].draws[:-2]
                        + (
                            _glyph_run(
                                90_000,
                                1,
                                0,
                                ".",
                                cols=cols,
                                rows=rows,
                            ),
                        )
                        + claimed.retained.regions[0].draws[-2:]
                    ),
                ),
            ),
        ),
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="overlap semantic root claims",
    ):
        reconstruct_retained_screen(overlapped)


def test_open_pad_popup_requires_complete_independent_underlay() -> None:
    cols = 20
    rows = 15
    offer = _offer(
        "\n".join("." * cols for _ in range(rows)),
        pad_menu=True,
        file_open=True,
    )
    region = offer.retained.regions[0]
    menu = region.draws[-1]
    popup_claim = {
        (col, row)
        for row in range(1, 14)
        for col in range(1, 14)
    }
    projection = reconstruct_retained_screen(offer)
    assert projection.renderer_owned_gap_cells == 0
    assert projection.glyph_cell_count == cols * rows
    assert projection.menu_signatures == (acceptance_runner.PAD_MENU_SIGNATURE,)

    # An opaque collection can supply the underlay; its cells must still be
    # absent from residual glyphs even when a menu is open over that area.
    underlay_content = SemanticTextContent(
        1, 13, 13, 0, 0, 13, 13, SemanticContentFlag(0), 1, 0, 0, 0,
        (
            SemanticTextItem(
                1, 0, 0, 1, 13, SemanticTextRole.CONTENT,
                SemanticTextState(0), "underlay",
            ),
        ),
    )
    underlay = TextAreaDraw(
        9_000,
        ControlState.VISIBLE | ControlState.ENABLED,
        0,
        0,
        ObjectBounds(1, 1, 13, 13),
        underlay_content,
    )
    semantic_underlay = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                replace(
                    region,
                    draws=_glyph_draws_outside(cols, rows, popup_claim)
                    + (underlay, menu),
                ),
            ),
        ),
    )
    underlay_projection = reconstruct_retained_screen(semantic_underlay)
    assert underlay_projection.renderer_owned_gap_cells == 0
    assert underlay_projection.text_area_count == 1
    assert "underlay" in underlay_projection.text

    # The former exact popup hole is now invalid, as is a single missing
    # underlay cell.  The physical popup's font metrics cannot fill that hole.
    for gaps in (popup_claim, {(1, 1)}, {(14, 1)}):
        incomplete = replace(
            offer,
            retained=replace(
                offer.retained,
                regions=(
                    replace(
                        region,
                        draws=_glyph_draws_outside(cols, rows, gaps) + (menu,),
                    ),
                ),
            ),
        )
        with pytest.raises(PhysicalDesktopAcceptanceError, match="uncovered"):
            reconstruct_retained_screen(incomplete)

    duplicated_underlay = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                replace(region, draws=region.draws[:-1] + (underlay, menu)),
            ),
        ),
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError, match="overlap semantic root claims"
    ):
        reconstruct_retained_screen(duplicated_underlay)

    closed_menu = replace(
        menu,
        menus=tuple(
            replace(item, state=item.state & ~ControlState.OPEN, entries=())
            if item.label == "File" else item
            for item in menu.menus
        ),
    )
    closed = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(replace(region, draws=region.draws[:-1] + (closed_menu,)),),
        ),
    )
    assert reconstruct_retained_screen(closed).lines == projection.lines

    undersized = _offer(
        "\n".join("." * 14 for _ in range(13)),
        pad_menu=True,
        file_open=True,
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="does not fit"):
        reconstruct_retained_screen(undersized)


def test_open_nonfirst_menu_uses_uidl_title_offset_and_byte_width() -> None:
    cols = 32
    rows = 10
    ordinary = ControlState.VISIBLE | ControlState.ENABLED
    opened = ordinary | ControlState.OPEN | ControlState.SELECTED
    entries = (
        MenuItemDraw(10_200, ordinary | ControlState.SELECTED, 0, "É", ""),
        MenuSeparatorDraw(10_201, ControlState.VISIBLE, 1),
    )
    menu_bar = MenuBarDraw(
        10_000,
        ordinary,
        0,
        0,
        ObjectBounds(0, 0, cols, 1),
        (
            MenuDraw(10_001, ordinary, 0, "Fïle", ()),
            MenuDraw(10_002, opened, 1, "Edit", entries),
        ),
    )
    # UIDL-TUI advances by the five UTF-8 bytes in "Fïle", then two
    # padding cells.  The two-byte item label and its row's two-cell mark
    # column make an eight-cell popup.
    expected_gap = {
        (col, row)
        for row in range(1, 5)
        for col in range(8, 16)
    }
    offer = _offer("\n".join("." * cols for _ in range(rows)))
    region = offer.retained.regions[0]
    exact = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                replace(
                    region,
                    draws=_glyph_draws_outside(
                        cols,
                        rows,
                        set(),
                    )
                    + (menu_bar,),
                ),
            ),
        ),
    )
    projection = reconstruct_retained_screen(exact)
    assert projection.renderer_owned_gap_cells == 0
    assert acceptance_runner._menu_popup_source_claim(
        menu_bar, menu_bar.menus[1], bar_left=0, bar_right=cols,
        bar_top=0, screen_rows=rows,
    ) == expected_gap

    shifted_gap = {(col + 1, row) for col, row in expected_gap}
    shifted = replace(
        exact,
        retained=replace(
            exact.retained,
            regions=(
                replace(
                    region,
                    draws=_glyph_draws_outside(
                        cols,
                        rows,
                        shifted_gap,
                    )
                    + (menu_bar,),
                ),
            ),
        ),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="uncovered"):
        reconstruct_retained_screen(shifted)


def test_source_claim_gate_accepts_two_simultaneously_open_menu_bars() -> None:
    cols = 40
    rows = 15
    ordinary = ControlState.VISIBLE | ControlState.ENABLED
    opened = ordinary | ControlState.OPEN | ControlState.SELECTED
    bar_one = MenuBarDraw(
        20_000,
        ordinary,
        0,
        0,
        ObjectBounds(0, 0, 20, 1),
        (
            MenuDraw(
                20_001,
                opened,
                0,
                "File",
                (MenuItemDraw(20_100, ordinary, 0, "One", ""),),
            ),
        ),
    )
    bar_two = MenuBarDraw(
        30_000,
        ordinary,
        0,
        0,
        ObjectBounds(20, 7, 20, 1),
        (
            MenuDraw(30_001, ordinary, 0, "A", ()),
            MenuDraw(
                30_002,
                opened,
                1,
                "Tools",
                (MenuItemDraw(30_100, ordinary, 0, "Inspect", ""),),
            ),
        ),
    )
    first_gap = {
        (col, row)
        for row in range(1, 4)
        for col in range(1, 10)
    }
    second_gap = {
        (col, row)
        for row in range(8, 11)
        for col in range(24, 37)
    }
    offer = _offer("\n".join("." * cols for _ in range(rows)))
    region = offer.retained.regions[0]
    exact = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                replace(
                    region,
                    draws=_glyph_draws_outside(cols, rows, set())
                    + (bar_one, bar_two),
                ),
            ),
        ),
    )
    projection = reconstruct_retained_screen(exact)
    assert projection.renderer_owned_gap_cells == 0
    assert projection.glyph_cell_count == cols * rows
    assert acceptance_runner._menu_popup_source_claim(
        bar_one, bar_one.menus[0], bar_left=0, bar_right=20,
        bar_top=0, screen_rows=rows,
    ) == first_gap
    assert acceptance_runner._menu_popup_source_claim(
        bar_two, bar_two.menus[1], bar_left=20, bar_right=40,
        bar_top=7, screen_rows=rows,
    ) == second_gap
    assert projection.menu_bar_count == 2


@pytest.mark.parametrize("missing", ("menu", "row"))
def test_popup_source_claim_refuses_detectably_incomplete_visible_order(
    missing: str,
) -> None:
    ordinary = ControlState.VISIBLE | ControlState.ENABLED
    opened = ordinary | ControlState.OPEN
    row_order = 1 if missing == "row" else 0
    menu_order = 1 if missing == "menu" else 0
    menu = MenuDraw(
        40_001,
        opened,
        menu_order,
        "File",
        (MenuItemDraw(40_100, ordinary, row_order, "Open", ""),),
    )
    menu_bar = MenuBarDraw(
        40_000,
        ordinary,
        0,
        0,
        ObjectBounds(0, 0, 20, 1),
        (menu,),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="source-order"):
        acceptance_runner._menu_popup_source_claim(
            menu_bar,
            menu,
            bar_left=0,
            bar_right=20,
            bar_top=0,
            screen_rows=8,
        )


def test_canonical_menu_aggregate_requires_each_visible_applet_once() -> None:
    projection = _projection("READY")
    acceptance_runner._require_canonical_menu_aggregate(projection)
    acceptance_runner._require_canonical_desktop_semantics(projection)

    missing = replace(
        projection,
        menu_signatures=projection.menu_signatures[:-1],
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="every canonical"):
        acceptance_runner._require_canonical_menu_aggregate(missing)

    duplicate = replace(
        projection,
        menu_signatures=projection.menu_signatures
        + (acceptance_runner.PAD_MENU_SIGNATURE,),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="every canonical"):
        acceptance_runner._require_canonical_menu_aggregate(duplicate)

    unexpected = replace(
        projection,
        menu_bar_count=projection.menu_bar_count + 1,
        menu_signatures=projection.menu_signatures
        + (("Unexpected",),),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="unexpected applet"):
        acceptance_runner._require_canonical_menu_aggregate(unexpected)

    with pytest.raises(PhysicalDesktopAcceptanceError, match="TEXT_AREA"):
        acceptance_runner._require_canonical_desktop_semantics(
            replace(
                projection,
                semantic_collection_claims=tuple(
                    claim
                    for claim in projection.semantic_collection_claims
                    if claim.kind is not ControlKind.TEXT_AREA
                ),
            )
        )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="TEXT_GRID"):
        acceptance_runner._require_canonical_desktop_semantics(
            replace(
                projection,
                semantic_collection_claims=tuple(
                    claim
                    for claim in projection.semantic_collection_claims
                    if claim.kind is not ControlKind.TEXT_GRID
                ),
            )
        )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="visibly enabled"):
        acceptance_runner._require_canonical_desktop_semantics(
            replace(
                projection,
                semantic_collection_claims=tuple(
                    replace(claim, state=claim.state & ~ControlState.ENABLED)
                    if claim.kind is ControlKind.TEXT_AREA
                    else claim
                    for claim in projection.semantic_collection_claims
                ),
            )
        )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="visibly enabled"):
        acceptance_runner._require_canonical_desktop_semantics(
            replace(
                projection,
                semantic_collection_claims=tuple(
                    replace(claim, state=claim.state & ~ControlState.ENABLED)
                    if claim.kind is ControlKind.TEXT_GRID
                    else claim
                    for claim in projection.semantic_collection_claims
                ),
            )
        )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="TABSET"):
        acceptance_runner._require_canonical_desktop_semantics(
            replace(projection, semantic_tabset_claims=())
        )

    pad_tabset = projection.semantic_tabset_claims[0]
    with pytest.raises(PhysicalDesktopAcceptanceError, match="selected tab"):
        acceptance_runner._require_canonical_desktop_semantics(
            replace(
                projection,
                semantic_tabset_claims=(
                    replace(
                        pad_tabset,
                        tabs=tuple(
                            replace(
                                tab,
                                state=tab.state & ~ControlState.SELECTED,
                            )
                            for tab in pad_tabset.tabs
                        ),
                    ),
                ),
            )
        )

    pad_claims = tuple(
        claim
        for claim in projection.semantic_collection_claims
        if claim.kind is ControlKind.TEXT_AREA
    )
    assert len(pad_claims) == 2
    pad_claim = next(
        claim for claim in pad_claims if claim.identity.control_id == 20_000
    )
    daybook_claim = next(
        claim
        for claim in projection.semantic_collection_claims
        if claim.kind is ControlKind.TEXT_GRID
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="exactly one TEXT_GRID",
    ):
        acceptance_runner._require_canonical_desktop_semantics(
            replace(
                projection,
                semantic_collection_claims=projection.semantic_collection_claims
                + (
                    replace(
                        daybook_claim,
                        identity=ControlIdentity(1, 1, 21_001),
                    ),
                ),
            )
        )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="Pad tile"):
        acceptance_runner._require_canonical_desktop_semantics(
            replace(
                projection,
                semantic_collection_claims=tuple(
                    replace(
                        claim,
                        left=daybook_claim.left,
                        right=daybook_claim.right,
                    )
                    if claim.kind is ControlKind.TEXT_AREA
                    else claim
                    for claim in projection.semantic_collection_claims
                ),
            )
        )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="Daybook tile"):
        acceptance_runner._require_canonical_desktop_semantics(
            replace(
                projection,
                semantic_collection_claims=tuple(
                    replace(
                        claim,
                        left=pad_claim.left,
                        right=pad_claim.right,
                    )
                    if claim.kind is ControlKind.TEXT_GRID
                    else claim
                    for claim in projection.semantic_collection_claims
                ),
            )
        )

    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    journey.after_present(
        _offer("X", offer_id=1, pad_menu=True),
        1,
        projection,
        lambda *_args: "progress",
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="every canonical"):
        journey.after_present(
            _offer("X", offer_id=2, pad_menu=True),
            1,
            missing,
            lambda *_args: "progress",
        )


def test_daybook_prompt_gate_holds_daybook_alone_modal() -> None:
    prompt = _daybook_prompt_projection()

    def require(frame):
        return acceptance_runner._require_tile_prompt(
            frame,
            DAYBOOK_PROMPT_MARKER,
            acceptance_runner.DAYBOOK_DESKTOP_TILE,
            acceptance_runner.DAYBOOK_MENU_SIGNATURE,
            "Daybook",
        )

    acceptance_runner._require_canonical_desktop_semantics(prompt)
    assert require(prompt).identity.control_id == PROMPT_CONTROL_ID

    field = prompt.semantic_field_claims[-1]
    with pytest.raises(PhysicalDesktopAcceptanceError, match="is not a field inside"):
        require(replace(prompt, semantic_field_claims=()))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="modal region"):
        require(replace(prompt, semantic_field_claims=(replace(field, modal=False),)))

    grid = next(
        claim
        for claim in prompt.semantic_collection_claims
        if claim.kind is ControlKind.TEXT_GRID
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="beneath it active"):
        require(replace(
            prompt, inactive_controls=prompt.inactive_controls - {grid.identity},
        ))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="withheld its menu bar"):
        require(replace(
            prompt,
            menu_bar_count=prompt.menu_bar_count - 1,
            menu_signatures=tuple(
                signature for signature in prompt.menu_signatures
                if signature != acceptance_runner.DAYBOOK_MENU_SIGNATURE
            ),
            menu_bar_identities=tuple(
                identity for signature, identity in zip(
                    prompt.menu_signatures, prompt.menu_bar_identities)
                if signature != acceptance_runner.DAYBOOK_MENU_SIGNATURE
            ),
        ))

    pad_area = next(
        claim
        for claim in prompt.semantic_collection_claims
        if claim.kind is ControlKind.TEXT_AREA
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="another applet inactive"):
        require(replace(
            prompt, inactive_controls=prompt.inactive_controls | {pad_area.identity},
        ))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="is inactive"):
        require(replace(
            prompt, inactive_controls=prompt.inactive_controls | {field.identity},
        ))


def test_journey_types_the_daybook_task_only_into_its_open_prompt() -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    journey.stage = 6
    actions: list[tuple[str, str, int]] = []
    rollover_initial = "2026-12-31"
    rollover_next = "2027-01-01"

    def sender(method, value, offer, _generation):
        actions.append((method, value, offer.offer_id))
        return "progress"

    journey.after_present(
        _offer("X", offer_id=1, pad_menu=True),
        9,
        _projection(DAYBOOK_FOCUS_MARKER),
        sender,
    )
    assert journey.stage == 6
    assert actions == []

    journey.after_present(
        _offer("X", offer_id=2, pad_menu=True),
        9,
        _daybook_prompt_projection(),
        sender,
    )
    assert journey.stage == 7
    assert actions == [("send_text", DAYBOOK_ACCEPTANCE_TASK, 2)]

    journey.after_present(
        _offer("X", offer_id=3, pad_menu=True),
        9,
        _daybook_prompt_projection(task_visible=True),
        sender,
    )
    assert journey.stage == 8
    assert actions[-1] == ("send_key", "enter", 3)

    journey.after_present(
        _offer("X", offer_id=4, pad_menu=True),
        9,
        _daybook_prompt_projection(task_visible=True),
        sender,
    )
    assert journey.stage == 8
    assert len(actions) == 2

    progress = journey.after_present(
        _offer("X", offer_id=5, pad_menu=True),
        9,
        _daybook_projection(task_visible=True, date=rollover_initial),
        sender,
    )
    assert progress.milestone == "daybook-task-added"
    assert journey.stage == 9
    assert actions[-1] == ("send_key", "right", 5)
    assert journey._daybook_initial_date == rollover_initial
    assert journey._daybook_next_date == rollover_next
    # The final CELL gate binds the date one calendar wheel step reaches
    # from this one, beside the pointer selection.
    assert acceptance_runner._iso_date_after(rollover_next, 7) == "2027-01-08"
    journey._pointer_text_key = 15
    journey._daybook_wheel_date = "2027-01-08"
    journey._mixed_daybook_text = mixed_text.DAYBOOK_TASK
    journey._followed_text = styled_text.EXAMPLE_LINE
    journey._picture_shown = True
    assert journey.final_cell_markers == (
        acceptance_runner.CELL_FINAL_STATIC_MARKERS
        + (
            acceptance_runner.SOUNDLAB_CELL_FINAL_MARKER,
            "2027-01-08",
            mixed_text.visual(mixed_text.DAYBOOK_TASK),
            styled_text.EXAMPLE_LINE,
            acceptance_runner.FEXPLORER_PICTURE_FACTS,
        )
    )
    journey._pointer_text_key = None
    journey._daybook_wheel_date = None
    journey._mixed_daybook_text = None
    journey._followed_text = None
    journey._picture_shown = False

    progress = journey.after_present(
        _offer("X", offer_id=6, pad_menu=True),
        9,
        _daybook_projection(task_visible=False, date=rollover_next),
        sender,
    )
    assert progress.milestone == "daybook-date-advanced"
    assert journey.stage == 10
    assert actions[-1] == ("send_key", "ctrl+o", 6)

    # A prompt with Daybook's label in another tile is not Daybook's.
    outside = _with_tile_prompt(
        _desktop_projection((83, 0, DAYBOOK_FOCUS_MARKER)),
        DAYBOOK_PROMPT_MARKER,
        acceptance_runner.PAD_DESKTOP_TILE,
        acceptance_runner.PAD_MENU_SIGNATURE,
    )
    wrong_tile = DesktopAcceptanceJourney(("READY",), soundlab=True)
    wrong_tile.stage = 6
    sent = len(actions)
    wrong_tile.after_present(
        _offer("X", offer_id=1, pad_menu=True), 9, outside, sender,
    )
    assert wrong_tile.stage == 6 and len(actions) == sent


def test_collection_transition_matches_bounds_across_rebased_wire_ids() -> None:
    before = _projection(PAD_FOCUS_MARKER)
    prior = acceptance_runner._collection_states_in_tile(
        before,
        ControlKind.TEXT_AREA,
        acceptance_runner.PAD_DESKTOP_TILE,
    )
    assert len(prior) == 2

    edited = _rebase_semantic_control_ids(
        _projection(PAD_FOCUS_MARKER + PAD_ACCEPTANCE_TEXT),
        40_000,
    )
    matches = acceptance_runner._collection_claims_advanced_containing(
        edited,
        ControlKind.TEXT_AREA,
        acceptance_runner.PAD_DESKTOP_TILE,
        prior,
        PAD_ACCEPTANCE_TEXT,
        require_position_change=False,
    )

    assert len(matches) == 1
    assert matches[0].identity.control_id == 60_000


def test_collection_preservation_accepts_nonregressing_repacked_state() -> None:
    baseline = _daybook_projection(task_visible=False)
    prior = acceptance_runner._collection_states_in_tile(
        baseline,
        ControlKind.TEXT_GRID,
        acceptance_runner.DAYBOOK_DESKTOP_TILE,
    )
    assert len(prior) == 1

    equal_revision = _rebase_semantic_control_ids(baseline, 40_000)
    equal_matches = acceptance_runner._collection_claims_preserving_state(
        equal_revision,
        ControlKind.TEXT_GRID,
        acceptance_runner.DAYBOOK_DESKTOP_TILE,
        prior,
    )
    assert len(equal_matches) == 1
    assert equal_matches[0].identity.control_id == 60_001

    higher_rebase = _rebase_semantic_control_ids(baseline, 50_000)
    higher_revision = replace(
        higher_rebase,
        semantic_collection_claims=tuple(
            replace(claim, content_revision=5)
            if claim.kind is ControlKind.TEXT_GRID
            else claim
            for claim in higher_rebase.semantic_collection_claims
        ),
    )
    higher_matches = acceptance_runner._collection_claims_preserving_state(
        higher_revision,
        ControlKind.TEXT_GRID,
        acceptance_runner.DAYBOOK_DESKTOP_TILE,
        prior,
    )
    assert len(higher_matches) == 1
    assert higher_matches[0].content_revision == 5


def test_daybook_acceptance_dates_are_exact_tile_evidence() -> None:
    initial = _daybook_projection(task_visible=True)
    assert acceptance_runner._daybook_dates(initial) == (
        TEST_DAYBOOK_INITIAL_DATE,
    )
    assert (
        acceptance_runner._require_daybook_date(initial)
        == TEST_DAYBOOK_INITIAL_DATE
    )
    assert acceptance_runner._daybook_date_is(
        initial,
        TEST_DAYBOOK_INITIAL_DATE,
    )
    assert not acceptance_runner._daybook_date_is(
        initial,
        TEST_DAYBOOK_NEXT_DATE,
    )

    advanced = _daybook_projection(task_visible=False)
    assert acceptance_runner._daybook_date_is(
        advanced,
        TEST_DAYBOOK_NEXT_DATE,
    )
    assert not acceptance_runner._daybook_date_is(
        advanced,
        TEST_DAYBOOK_INITIAL_DATE,
    )

    wrong = _daybook_projection(task_visible=False, date="2026-09-04")
    assert not acceptance_runner._daybook_date_is(
        wrong,
        TEST_DAYBOOK_NEXT_DATE,
    )
    assert acceptance_runner._daybook_date_is(wrong, "2026-09-04")

    for malformed in ("2026-02-30", "2026-9-4"):
        with pytest.raises(ValueError, match="valid canonical ISO date"):
            acceptance_runner._daybook_date_is(advanced, malformed)
        malformed_header = _daybook_projection(
            task_visible=True,
            date=malformed,
        )
        assert acceptance_runner._daybook_dates(malformed_header) == ()
        assert not acceptance_runner._daybook_date_is(
            malformed_header,
            TEST_DAYBOOK_INITIAL_DATE,
        )
        with pytest.raises(
            PhysicalDesktopAcceptanceError,
            match="exactly one valid ISO calendar date",
        ):
            acceptance_runner._require_daybook_date(malformed_header)

    assert acceptance_runner._next_iso_date("2028-02-29") == "2028-03-01"
    assert acceptance_runner._next_iso_date("2026-12-31") == "2027-01-01"

    left, top, right, bottom = acceptance_runner._desktop_tile_bounds(
        initial,
        acceptance_runner.DAYBOOK_DESKTOP_TILE,
    )
    extra_date = "2026-09-04"
    entry_lines = list(initial.lines)
    entry_row = top + 10
    entry_line = entry_lines[entry_row]
    entry_lines[entry_row] = (
        entry_line[: left + 1]
        + extra_date
        + entry_line[left + 1 + len(extra_date) :]
    )
    entry_date = replace(initial, lines=tuple(entry_lines))
    assert acceptance_runner._daybook_dates(entry_date) == (
        TEST_DAYBOOK_INITIAL_DATE,
    )

    ambiguous_lines = list(initial.lines)
    ambiguous_row = top + acceptance_runner.DAYBOOK_DATE_HEADER_ROW_OFFSET
    ambiguous_line = ambiguous_lines[ambiguous_row]
    extra_date_column = left + 20
    ambiguous_lines[ambiguous_row] = (
        ambiguous_line[:extra_date_column]
        + extra_date
        + ambiguous_line[extra_date_column + len(extra_date) :]
    )
    ambiguous = replace(initial, lines=tuple(ambiguous_lines))
    assert acceptance_runner._daybook_dates(ambiguous) == (
        TEST_DAYBOOK_INITIAL_DATE,
        extra_date,
    )
    assert not acceptance_runner._daybook_date_is(
        ambiguous,
        TEST_DAYBOOK_INITIAL_DATE,
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="exactly one valid ISO calendar date",
    ):
        acceptance_runner._require_daybook_date(ambiguous)

    # Semantic agenda ITEM_VIEW column header with zero residual glyphs on the row.
    blank_lines = list(initial.lines)
    blank_lines[ambiguous_row] = " " * initial.cols
    agenda_claim = acceptance_runner._SemanticItemViewClaim(
        identity=ControlIdentity(1, 1, 900),
        left=left + 26,
        top=ambiguous_row,
        right=right,
        bottom=bottom - 1,
        content=ItemViewContent(
            content_revision=1,
            role=ItemViewRole.LIST,
            flags=0,
            columns=(
                ItemColumn(ItemColumnKind.TEXT, TEST_DAYBOOK_INITIAL_DATE),
                ItemColumn(ItemColumnKind.NUMBER, "1"),
            ),
            item_total=0,
            viewport_first=0,
            viewport_count=0,
            items=(),
        ),
        state=ControlState.VISIBLE | ControlState.ENABLED,
    )
    semantic_agenda = replace(
        initial,
        lines=tuple(blank_lines),
        semantic_item_view_claims=initial.semantic_item_view_claims + (agenda_claim,),
    )
    assert acceptance_runner._daybook_dates(semantic_agenda) == (
        TEST_DAYBOOK_INITIAL_DATE,
    )
    assert acceptance_runner._require_daybook_date(semantic_agenda) == (
        TEST_DAYBOOK_INITIAL_DATE
    )


def test_final_cell_markers_require_the_acknowledged_daybook_date() -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="no acknowledged Daybook wheel date",
    ):
        _ = journey.final_cell_markers
    journey._daybook_wheel_date = TEST_DAYBOOK_NEXT_DATE
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="no acknowledged pointer selection",
    ):
        _ = journey.final_cell_markers


def test_escape_is_a_plain_key_where_no_pad_menu_forest_shows() -> None:
    # Desk holding another applet alone shows no Pad menu; Escape there, as
    # in a prompt, is an ordinary key with no menu evidence.
    offer = _offer("READY", offer_id=3)
    assert not acceptance_runner._shows_pad_menu_forest(offer)
    state, display_ack = _acknowledged_hit_state(offer)

    class Client:
        def request(self, method, **params):
            assert (method, params["key"]) == ("send_key", "escape")
            return {"status": "progress", "accepted_events": 1}

    status, evidence = acceptance_runner._request_acceptance_input(
        Client(), "send_key", "escape", offer, 9,
        display_state=state, display_ack=display_ack,
    )
    assert status == "progress" and evidence.semantic_target is None


def test_open_pad_file_requires_normal_uidl_selection_state() -> None:
    offer = _offer("READY", offer_id=3, pad_menu=True, file_open=True)
    assert acceptance_runner._pad_file_menu_is_open(offer)
    region = offer.retained.regions[0]
    *glyphs, menu_bar = region.draws
    file_menu, *other_menus = menu_bar.menus

    unselected_menu = replace(
        file_menu,
        state=file_menu.state & ~ControlState.SELECTED,
    )
    wrong_menu_state = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                replace(
                    region,
                    draws=(
                        *glyphs,
                        replace(
                            menu_bar,
                            menus=(unselected_menu, *other_menus),
                        ),
                    ),
                ),
            ),
        ),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="selected state"):
        acceptance_runner._pad_file_menu_is_open(wrong_menu_state)

    first, *remaining = file_menu.entries
    unselected_first = replace(
        first,
        state=first.state & ~ControlState.SELECTED,
    )
    wrong_item_state = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                replace(
                    region,
                    draws=(
                        *glyphs,
                        replace(
                            menu_bar,
                            menus=(
                                replace(
                                    file_menu,
                                    entries=(unselected_first, *remaining),
                                ),
                                *other_menus,
                            ),
                        ),
                    ),
                ),
            ),
        ),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="order and state"):
        acceptance_runner._pad_file_menu_is_open(wrong_item_state)


def test_pad_file_acceptance_signature_matches_the_ordinary_uidl_source() -> None:
    uidl = (
        Path(acceptance_runner.__file__).resolve().parents[1]
        / "akashic/tui/applets/pad/pad.uidl"
    ).read_text(encoding="utf-8")
    file_menu = uidl.split("<menu label=File>", 1)[1].split("</menu>", 1)[0]
    signature = []
    for kind, attributes in re.findall(
        r"<(item|separator)\b([^>]*)/>",
        file_menu,
    ):
        if kind == "separator":
            signature.append(("SEPARATOR", "", ""))
            continue
        shortcut = (
            _uidl_attribute(attributes, "key")
            if re.search(r"\bkey=", attributes)
            else ""
        )
        signature.append(
            ("ITEM", _uidl_attribute(attributes, "text"), shortcut)
        )

    assert tuple(signature) == acceptance_runner.PAD_FILE_ENTRY_SIGNATURE


def test_open_pad_file_signature_failure_reports_the_actual_source_values() -> None:
    offer = _offer("READY", offer_id=3, pad_menu=True, file_open=True)
    region = offer.retained.regions[0]
    *glyphs, menu_bar = region.draws
    file_menu, *other_menus = menu_bar.menus
    first, *remaining = file_menu.entries
    wrong_label = replace(first, label="New_File")
    mismatched = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                replace(
                    region,
                    draws=(
                        *glyphs,
                        replace(
                            menu_bar,
                            menus=(
                                replace(
                                    file_menu,
                                    entries=(wrong_label, *remaining),
                                ),
                                *other_menus,
                            ),
                        ),
                    ),
                ),
            ),
        ),
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match=r"actual=.*New_File",
    ):
        acceptance_runner._pad_file_menu_is_open(mismatched)


def test_physical_event_pump_routes_mouse_without_discarding_action_delay_input(
) -> None:
    class Events:
        @staticmethod
        def get():
            return [
                SimpleNamespace(type=2, pos=(12, 8), mod=0),
                SimpleNamespace(type=3, button=3, pos=(12, 8), mod=0),
                SimpleNamespace(type=4, button=3, pos=(12, 8), mod=0x10),
                SimpleNamespace(type=7, x=0, y=1, flipped=True, mod=0),
                SimpleNamespace(type=5),
            ]

    class Pygame:
        QUIT = 1
        MOUSEMOTION = 2
        MOUSEBUTTONDOWN = 3
        MOUSEBUTTONUP = 4
        WINDOWFOCUSLOST = 5
        WINDOWFOCUSGAINED = 6
        MOUSEWHEEL = 7
        KMOD_SHIFT = 0x10
        KMOD_CTRL = 0x20
        KMOD_ALT = 0x40
        KMOD_GUI = 0x80
        KMOD_CAPS = 0x100
        KMOD_NUM = 0x200
        mouse = SimpleNamespace(get_pos=lambda: (30, 40))
        event = Events()

    class Pointer:
        def __init__(self):
            self.calls = []

        def move(self, position, extent, *, modifiers):
            self.calls.append(("move", position, extent, modifiers))

        def button_down(self, button, position, extent, *, modifiers):
            self.calls.append(("down", button, position, extent, modifiers))

        def button_up(self, button, position, extent, *, modifiers):
            self.calls.append(("up", button, position, extent, modifiers))

        def wheel(self, steps_x, steps_y, position, extent, *, modifiers):
            self.calls.append(
                ("wheel", steps_x, steps_y, position, extent, modifiers)
            )

        def cancel(self):
            self.calls.append(("cancel",))

        def flush(self):
            self.calls.append(("flush",))

    class Keyboard:
        resets = 0
        flushes = 0

        def reset(self):
            self.resets += 1

        def flush_pending(self):
            self.flushes += 1

    pointer = Pointer()
    keyboard = Keyboard()
    extent = (2800, 1680)

    assert acceptance_runner._pump_physical_viewer_events(
        Pygame,
        pointer,
        keyboard,
        extent,
        closing_is_error=True,
    )
    # Every button reaches the router, and flipped host wheel steps flip.
    assert pointer.calls == [
        ("move", (12, 8), extent, 0),
        ("down", 3, (12, 8), extent, 0),
        ("up", 3, (12, 8), extent, 1),
        ("wheel", 0, -1, (30, 40), extent, 0),
        ("cancel",),
        ("flush",),
    ]
    assert keyboard.resets == 1
    assert keyboard.flushes == 1


def test_scripted_event_pump_and_rpc_guard_fail_closed_on_manual_input(
    tmp_path: Path,
) -> None:
    class Events:
        @staticmethod
        def get():
            return [SimpleNamespace(type=2, pos=(12, 8))]

    class Pygame:
        QUIT = 1
        MOUSEMOTION = 2
        MOUSEBUTTONDOWN = 3
        MOUSEBUTTONUP = 4
        WINDOWFOCUSLOST = 5
        WINDOWFOCUSGAINED = 6
        event = Events()

    class Pointer:
        def move(self, *_args):
            raise AssertionError("rejected pointer event reached the interactor")

    class Keyboard:
        pending_events = 0
        last_error = None

        def flush_pending(self):
            raise AssertionError("rejected pointer event reached input flush")

    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="refuses manual pointer input",
    ):
        acceptance_runner._pump_physical_viewer_events(
            Pygame,
            Pointer(),
            Keyboard(),
            (2800, 1680),
            closing_is_error=True,
            reject_pointer_input=True,
        )

    class Client:
        @staticmethod
        def request(_method, **_params):
            return {"status": "progress"}

    trace = acceptance_runner._PerformanceTrace(tmp_path)
    traced = acceptance_runner._ManualInputTraceClient(Client(), trace)
    acceptance_runner._require_no_manual_scripted_input(traced)
    traced.request("send_key", generation=1, key="right")
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="manual viewer input.*rpc-count=1",
    ):
        acceptance_runner._require_no_manual_scripted_input(traced)


def test_scripted_pointer_input_is_blocked_and_startup_motion_is_cleared() -> None:
    class Events:
        calls = []

        @classmethod
        def set_blocked(cls, event_types):
            cls.calls.append(("blocked", tuple(event_types)))

        @classmethod
        def clear(cls, event_types):
            cls.calls.append(("cleared", tuple(event_types)))

    class Pygame:
        MOUSEMOTION = 2
        MOUSEBUTTONDOWN = 3
        MOUSEBUTTONUP = 4
        event = Events

    acceptance_runner._isolate_scripted_pointer_input(Pygame)
    assert Events.calls == [
        ("blocked", (2, 3, 4)),
        ("cleared", (2, 3, 4)),
    ]

    source = inspect.getsource(
        acceptance_runner.run_physical_desktop_acceptance
    )
    # The viewer opens its window through open_viewer_window and resizes it
    # with set_mode.
    set_modes = [
        match.start()
        for match in re.finditer(
            "open_viewer_window\\(\\s*pygame|pygame.display.set_mode\\(", source
        )
    ]
    isolates = [
        match.start()
        for match in re.finditer(
            "_isolate_scripted_pointer_input\\(pygame\\)", source
        )
    ]
    scripted_loop = source.index("while time.monotonic() < deadline:")
    assert len(set_modes) == len(isolates) == 2
    assert all(set_mode < isolate for set_mode, isolate in zip(set_modes, isolates))
    assert isolates[0] < scripted_loop < set_modes[1]


# Opens the viewer's window under SDL's dummy driver, resizes it three times
# as the viewer does when the terminal's size changes, and prints each window
# event's window: its type and whether it is the Window the viewer keeps.
# Collecting garbage and allocating over it first gives freed memory a new
# use, as a long run does.
_VIEWER_WINDOW_CHILD = r"""
import gc
import os

os.environ["SDL_VIDEODRIVER"] = "dummy"
os.environ["PYGAME_HIDE_SUPPORT_PROMPT"] = "1"
import akashic_tui  # noqa: F401
import pygame
import rich_terminal_desktop_acceptance as runner

pygame.display.init()
runner.open_viewer_window(pygame, (320, 200), "viewer window check")
kept = getattr(runner, "_viewer_sdl_window", None)
gc.collect()
junk = [bytearray(64) for _ in range(20000)]
for size in ((400, 300), (500, 320), (360, 240)):
    pygame.display.set_mode(size)
    for event in pygame.event.get():
        if hasattr(event, "window"):
            print(
                "event",
                pygame.event.event_name(event.type),
                type(event.window).__name__,
                event.window is kept,
                flush=True,
            )
runner.close_viewer_display(pygame)
print("closed", flush=True)
"""


def test_the_viewer_keeps_its_pygame_window_while_its_events_name_it(
    tmp_path,
) -> None:
    # pygame records a pointer to the display's Window in the SDL window
    # without holding a reference, and puts it in every window event it
    # reads.  The child runs alone, so that a crash fails this test, and
    # under Python's debug allocator, which marks freed memory, so that a
    # Window let go too early cannot pass for a live one.
    script = tmp_path / "viewer_window_child.py"
    script.write_text(_VIEWER_WINDOW_CHILD)
    local_testing = str(Path(acceptance_runner.__file__).resolve().parent)
    env = dict(os.environ, PYTHONMALLOC="debug")
    env["PYTHONPATH"] = os.pathsep.join(
        path for path in (local_testing, os.environ.get("PYTHONPATH")) if path
    )
    result = subprocess.run(
        [sys.executable, str(script)],
        cwd=tmp_path,
        env=env,
        capture_output=True,
        text=True,
        timeout=300,
    )
    detail = (result.returncode, result.stdout[-3000:], result.stderr[-3000:])
    assert result.returncode == 0, detail
    lines = result.stdout.splitlines()
    events = [line.split() for line in lines if line.startswith("event ")]
    # Each resize reports at least the window's new size.
    assert len(events) >= 3, detail
    assert all(event[2:] == ["Window", "True"] for event in events), detail
    assert lines[-1] == "closed", detail


def test_manual_pointer_trace_records_exact_target_and_backpressure_result(
    tmp_path,
) -> None:
    class Events:
        items = []

        @classmethod
        def get(cls):
            return list(cls.items)

    class Pygame:
        QUIT = 1
        MOUSEMOTION = 2
        MOUSEBUTTONDOWN = 3
        MOUSEBUTTONUP = 4
        WINDOWFOCUSLOST = 5
        WINDOWFOCUSGAINED = 6
        KMOD_SHIFT = 0x10
        KMOD_CTRL = 0x20
        KMOD_ALT = 0x40
        KMOD_GUI = 0x80
        KMOD_CAPS = 0x100
        KMOD_NUM = 0x200
        event = Events

    class Client:
        def __init__(self):
            self.statuses = ["backpressured", "progress"]

        def request(self, method, **params):
            assert method == "send_control_event"
            return {"status": self.statuses.pop(0)}

    now = [1_000]
    trace = acceptance_runner._PerformanceTrace(
        tmp_path,
        clock_ns=lambda: now.__setitem__(0, now[0] + 1) or now[0],
    )
    traced_client = acceptance_runner._ManualInputTraceClient(Client(), trace)
    offer = _offer("READY", offer_id=7, pad_menu=True)
    target = _pad_file_target(offer)
    display_state, display_ack = _acknowledged_hit_state(offer, target)
    keyboard = acceptance_runner._GuestKeyboardForwarder(
        Pygame,
        traced_client,
        generation=9,
        display_required=True,
    )
    keyboard.acknowledge_display_offer(*display_ack)
    pointer = acceptance_runner._PointerRouter(
        display_state,
        keyboard,
        cell_width=10,
        cell_height=20,
    )
    Events.items = [
        SimpleNamespace(
            type=Pygame.MOUSEBUTTONDOWN,
            button=1,
            pos=(12, 8),
            mod=0,
        ),
        SimpleNamespace(
            type=Pygame.MOUSEBUTTONUP,
            button=1,
            pos=(12, 8),
            mod=Pygame.KMOD_SHIFT,
        ),
    ]

    assert acceptance_runner._pump_physical_viewer_events(
        Pygame,
        pointer,
        keyboard,
        (100, 80),
        closing_is_error=True,
        trace=trace,
    )

    events = trace.events
    assert [item["event"] for item in events] == [
        "manual_pointer_down",
        "manual_input_rpc",
        "manual_pointer_up",
        "manual_input_rpc",
    ]
    expected_identity = {
        "owner_id": target.identity.owner_id,
        "owner_generation": target.identity.owner_generation,
        "control_id": target.identity.control_id,
    }
    assert events[0]["semantic_target"] == expected_identity
    assert events[0]["result"] == "targeted"
    assert events[1]["semantic_target"] == expected_identity
    assert events[1]["result"] == "backpressured"
    assert events[2]["pressed_target"] == expected_identity
    assert events[2]["semantic_target"] == expected_identity
    assert events[2]["result"] == "rpc_submitted"
    assert events[2]["pending_events"] == 1
    assert events[3]["result"] == "progress"
    assert keyboard.pending_events == 0


def test_manual_pointer_trace_names_offer_supersession_drop_reason(
    tmp_path,
) -> None:
    class Pygame:
        KMOD_SHIFT = 0x10
        KMOD_CTRL = 0x20
        KMOD_ALT = 0x40
        KMOD_GUI = 0x80
        KMOD_CAPS = 0x100
        KMOD_NUM = 0x200

    class Client:
        @staticmethod
        def request(method, **params):
            return {"status": "backpressured"}

    trace = acceptance_runner._PerformanceTrace(tmp_path)
    traced_client = acceptance_runner._ManualInputTraceClient(Client(), trace)
    offer = _offer("READY", offer_id=7, pad_menu=True)
    target = _pad_file_target(offer)
    display_state, display_ack = _acknowledged_hit_state(offer, target)
    keyboard = acceptance_runner._GuestKeyboardForwarder(
        Pygame,
        traced_client,
        generation=9,
        display_required=True,
    )
    keyboard.acknowledge_display_offer(*display_ack)
    pointer = acceptance_runner._PointerRouter(
        display_state,
        keyboard,
        cell_width=10,
        cell_height=20,
    )
    down = SimpleNamespace(type=3, button=1, pos=(12, 8), mod=0)
    up = SimpleNamespace(type=4, button=1, pos=(12, 8), mod=0)
    Pygame.MOUSEMOTION = 2
    Pygame.MOUSEBUTTONDOWN = 3
    Pygame.MOUSEBUTTONUP = 4
    Pygame.WINDOWFOCUSLOST = 5
    Pygame.WINDOWFOCUSGAINED = 6

    assert acceptance_runner._dispatch_physical_pointer_event(
        Pygame,
        pointer,
        keyboard,
        down,
        (100, 80),
        trace=trace,
    )
    assert acceptance_runner._dispatch_physical_pointer_event(
        Pygame,
        pointer,
        keyboard,
        up,
        (100, 80),
        trace=trace,
    )
    assert keyboard.pending_events == 1

    pending_before = keyboard.pending_events
    keyboard.begin_display_offer()
    acceptance_runner._trace_pending_input_drop(
        trace,
        keyboard,
        pending_before,
        reason="new_display_offer",
        offer_id=8,
    )

    dropped = trace.events[-1]
    assert dropped["event"] == "manual_input_dropped"
    assert dropped["reason"] == "new_display_offer"
    assert dropped["dropped_events"] == 1
    assert dropped["pending_before"] == 1
    assert dropped["pending_after"] == 0
    assert dropped["offer_id"] == 8


def test_an_ordinary_popup_must_check_exactly_its_captures_items() -> None:
    marker = acceptance_runner.FEXPLORER_FOCUS_MARKER
    capture = acceptance_runner.ORDINARY_MENU_CAPTURES["fexplorer-view"]
    assert capture.checked == frozenset({"Sort: Name"})
    opened = _ordinary_menus_offer(61, focus_marker=marker, open_key="fexplorer-view")
    acceptance_runner._require_ordinary_menu_state(opened, capture, True)
    for checked in (frozenset(), frozenset({"Sort: Name", "Show Hidden"})):
        wrong = _ordinary_menus_offer(
            61, focus_marker=marker, open_key="fexplorer-view", checked=checked,
        )
        with pytest.raises(PhysicalDesktopAcceptanceError, match="popup checks"):
            acceptance_runner._require_ordinary_menu_state(wrong, capture, True)


def test_ordinary_menu_inputs_bind_exact_acknowledged_targets() -> None:
    marker = acceptance_runner.FEXPLORER_FOCUS_MARKER
    requests = []

    class Client:
        def request(self, method, **params):
            requests.append((method, params))
            return {"status": "progress", "accepted_events": 1}

    closed = _ordinary_menus_offer(60, focus_marker=marker)
    title = _ordinary_menu_targets(closed, "fexplorer-view")
    assert len(title) == 1
    display_state, display_ack = _acknowledged_hit_state(closed, *title)
    status, evidence = acceptance_runner._request_acceptance_input(
        Client(),
        "activate_ordinary_menu",
        "fexplorer-view",
        closed,
        9,
        display_state=display_state,
        display_ack=display_ack,
    )
    assert status == "progress"
    method, params = requests[-1]
    assert method == "send_control_event"
    assert params["control_id"] == title[0].identity.control_id
    assert params["modifiers"] == 0
    assert params["display_offer_id"] == 60
    assert evidence.semantic_target["label"] == "View"

    opened = _ordinary_menus_offer(
        61,
        focus_marker=marker,
        open_key="fexplorer-view",
    )
    popup = _ordinary_menu_targets(opened, "fexplorer-view")
    assert len(popup) == 1 + 6
    display_state, display_ack = _acknowledged_hit_state(opened, *popup)
    status, evidence = acceptance_runner._request_acceptance_input(
        Client(),
        "close_ordinary_menu",
        "fexplorer-view",
        opened,
        9,
        display_state=display_state,
        display_ack=display_ack,
    )
    assert status == "progress"
    method, params = requests[-1]
    assert (method, params["key"]) == ("send_key", "escape")
    assert evidence.value == "escape"
    assert evidence.semantic_target["kind"] == "MENU_POPUP"
    assert [target["label"] for target in evidence.semantic_target["targets"]] == [
        "View",
        "Show Hidden",
        "Sort: Name",
        "Sort: Size",
        "Sort: Type",
        "Expand All",
        "Collapse All",
    ]

    sent = len(requests)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="acknowledged hit map"):
        acceptance_runner._request_acceptance_input(
            Client(),
            "close_ordinary_menu",
            "fexplorer-view",
            opened,
            9,
            display_state=display_state,
            display_ack=None,
        )
    unfocused = _ordinary_menus_offer(62, focus_marker=DAYBOOK_FOCUS_MARKER)
    display_state, display_ack = _acknowledged_hit_state(
        unfocused,
        *_ordinary_menu_targets(unfocused, "fexplorer-view"),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="not focused"):
        acceptance_runner._request_acceptance_input(
            Client(),
            "activate_ordinary_menu",
            "fexplorer-view",
            unfocused,
            9,
            display_state=display_state,
            display_ack=display_ack,
        )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="unknown ordinary menu"):
        acceptance_runner._request_acceptance_input(
            Client(),
            "activate_ordinary_menu",
            "grid-data",
            unfocused,
            9,
            display_state=display_state,
            display_ack=display_ack,
        )
    assert len(requests) == sent


def test_pad_file_activation_uses_exact_acknowledged_hit_identity() -> None:
    offer = _offer("READY", offer_id=7, pad_menu=True)
    target = _pad_file_target(offer)
    display_state, display_ack = _acknowledged_hit_state(offer, target)
    requests = []

    class Client:
        def request(self, method, **params):
            requests.append((method, params))
            return {"status": "progress", "accepted_events": 1}

    status, evidence = acceptance_runner._request_acceptance_input(
        Client(),
        "activate_pad_file_menu",
        acceptance_runner.PAD_FILE_MENU_EVIDENCE,
        offer,
        9,
        display_state=display_state,
        display_ack=display_ack,
    )
    assert status == "progress"
    assert requests == [
        (
            "send_control_event",
            {
                "generation": 9,
                "display_offer_id": offer.offer_id,
                "display_scope": acceptance_runner.display_scope_to_wire(
                    offer.scope
                ),
                "owner_id": target.identity.owner_id,
                "owner_generation": target.identity.owner_generation,
                "control_id": target.identity.control_id,
                "modifiers": 0,
            },
        )
    ]
    assert evidence is not None
    assert evidence.method == "send_control_event"
    assert evidence.semantic_target == {
        "owner_id": target.identity.owner_id,
        "owner_generation": target.identity.owner_generation,
        "control_id": target.identity.control_id,
        "kind": "MENU",
        "label": acceptance_runner.PAD_FILE_MENU_EVIDENCE,
        "pixel_rect": {
            "left": target.rect.left,
            "top": target.rect.top,
            "right": target.rect.right,
            "bottom": target.rect.bottom,
        },
    }
    assert evidence.to_dict()["semantic_target"] == evidence.semantic_target


def test_pad_file_activation_preserves_zero_acceptance_backpressure() -> None:
    offer = _offer("READY", offer_id=8, pad_menu=True)
    target = _pad_file_target(offer)
    display_state, display_ack = _acknowledged_hit_state(offer, target)

    class Client:
        def request(self, method, **params):
            assert method == "send_control_event"
            return {"status": "backpressured", "accepted_events": 0}

    status, evidence = acceptance_runner._request_acceptance_input(
        Client(),
        "activate_pad_file_menu",
        acceptance_runner.PAD_FILE_MENU_EVIDENCE,
        offer,
        9,
        display_state=display_state,
        display_ack=display_ack,
    )
    assert status == "backpressured"
    assert evidence is None


def _offer_with_question(*, offer_id: int, cancel_state: ControlState | None = None):
    """A question over the screen: its message, then Discard and Cancel."""

    offer = _offer("\n".join("." * 12 for _ in range(7)), offer_id=offer_id, pad_menu=True)
    region = offer.retained.regions[0]
    ordinary = ControlState.VISIBLE | ControlState.ENABLED
    dialog = DialogDraw(31_000, ControlState.VISIBLE, 0, 255, ObjectBounds(0, 2, 12, 4), "",
                        DialogContent(1, DialogFlag(0), 3, FieldRect(0, 0, 0, 0),
                                      FieldRect(1, 0, 10, 1), message="Discard?"))
    discard = ButtonDraw(31_001, ordinary, 0, 255, ObjectBounds(1, 4, 5, 1), "Discard", "",
                         ButtonContent(ButtonFlag.DESTRUCTIVE))
    cancel = ButtonDraw(31_002, ordinary | ControlState.SELECTED if cancel_state is None
                        else cancel_state, 0, 255, ObjectBounds(6, 4, 5, 1), "Cancel", "",
                        ButtonContent(ButtonFlag.DEFAULT | ButtonFlag.CANCEL))
    offer = replace(offer, retained=replace(offer.retained, regions=(
        replace(region, draws=region.draws + (dialog, discard, cancel)),)))
    target = ControlHitTarget(
        ControlIdentity(region.owner_id, region.owner_generation, 31_002),
        ControlKind.BUTTON, PixelRect(60, 80, 110, 100),
    )
    return offer, target


def test_button_activation_uses_the_exact_acknowledged_button_target() -> None:
    offer, target = _offer_with_question(offer_id=9)
    display_state, display_ack = _acknowledged_hit_state(offer, target)
    requests = []

    class Client:
        def request(self, method, **params):
            requests.append((method, params))
            return {"status": "progress", "accepted_events": 1}

    identity = target.identity
    value = f"{identity.owner_id},{identity.owner_generation},{identity.control_id}"
    status, evidence = acceptance_runner._request_acceptance_input(
        Client(), "activate_button", value, offer, 11,
        display_state=display_state, display_ack=display_ack,
    )
    assert status == "progress"
    assert requests == [(
        "send_control_event",
        {
            "generation": 11,
            "display_offer_id": offer.offer_id,
            "display_scope": acceptance_runner.display_scope_to_wire(offer.scope),
            "owner_id": identity.owner_id,
            "owner_generation": identity.owner_generation,
            "control_id": identity.control_id,
            "modifiers": 0,
        },
    )]
    assert evidence is not None and evidence.value == value
    assert evidence.semantic_target["kind"] == "BUTTON"
    assert evidence.semantic_target["label"] == "Cancel"
    other = f"{identity.owner_id},{identity.owner_generation},31001"
    with pytest.raises(PhysicalDesktopAcceptanceError, match="one acknowledged control target"):
        acceptance_runner._request_acceptance_input(
            Client(), "activate_button", other, offer, 11,
            display_state=display_state, display_ack=display_ack,
        )


def test_button_activation_refuses_a_disabled_button() -> None:
    offer, target = _offer_with_question(offer_id=9, cancel_state=ControlState.VISIBLE)
    display_state, display_ack = _acknowledged_hit_state(offer, target)

    class Client:
        def request(self, method, **params):
            raise AssertionError("no input may be sent")

    identity = target.identity
    with pytest.raises(PhysicalDesktopAcceptanceError, match="not an enabled button"):
        acceptance_runner._request_acceptance_input(
            Client(), "activate_button",
            f"{identity.owner_id},{identity.owner_generation},{identity.control_id}",
            offer, 11, display_state=display_state, display_ack=display_ack,
        )


def test_pad_tab_activation_uses_exact_acknowledged_generic_tab_target() -> None:
    offer, targets = _offer_with_pad_tabs(offer_id=9)
    display_state, display_ack = _acknowledged_hit_state(offer, *targets)
    requests = []

    class Client:
        def request(self, method, **params):
            requests.append((method, params))
            return {"status": "progress", "accepted_events": 1}

    status, evidence = acceptance_runner._request_acceptance_input(
        Client(),
        "activate_pad_tab",
        str(targets[0].identity.control_id),
        offer,
        11,
        display_state=display_state,
        display_ack=display_ack,
    )

    assert status == "progress"
    assert requests == [
        (
            "send_control_event",
            {
                "generation": 11,
                "display_offer_id": offer.offer_id,
                "display_scope": acceptance_runner.display_scope_to_wire(
                    offer.scope
                ),
                "owner_id": targets[0].identity.owner_id,
                "owner_generation": targets[0].identity.owner_generation,
                "control_id": targets[0].identity.control_id,
                "modifiers": 0,
            },
        )
    ]
    assert evidence is not None
    assert evidence.method == "send_control_event"
    assert evidence.value == str(targets[0].identity.control_id)
    assert evidence.semantic_target == {
        "owner_id": targets[0].identity.owner_id,
        "owner_generation": targets[0].identity.owner_generation,
        "control_id": targets[0].identity.control_id,
        "kind": "TAB",
        "label": "Untitled*",
        "pixel_rect": {
            "left": targets[0].rect.left,
            "top": targets[0].rect.top,
            "right": targets[0].rect.right,
            "bottom": targets[0].rect.bottom,
        },
    }

    with pytest.raises(PhysicalDesktopAcceptanceError, match="unselected tab"):
        acceptance_runner._request_acceptance_input(
            Client(),
            "activate_pad_tab",
            str(targets[1].identity.control_id),
            offer,
            11,
            display_state=display_state,
            display_ack=display_ack,
        )

    missing_state, missing_ack = _acknowledged_hit_state(offer, targets[0])
    with pytest.raises(PhysicalDesktopAcceptanceError, match="exactly match"):
        acceptance_runner._request_acceptance_input(
            Client(),
            "activate_pad_tab",
            str(targets[0].identity.control_id),
            offer,
            11,
            display_state=missing_state,
            display_ack=missing_ack,
        )


def test_pad_file_activation_rejects_unacknowledged_ambiguous_or_occluded_hits(
) -> None:
    offer = _offer("READY", offer_id=4, pad_menu=True)
    target = _pad_file_target(offer)

    region = offer.retained.regions[0]
    *glyphs, menu_bar = region.draws
    file_menu, *other_menus = menu_bar.menus
    selected_closed = replace(
        offer,
        retained=replace(
            offer.retained,
            regions=(
                replace(
                    region,
                    draws=(
                        *glyphs,
                        replace(
                            menu_bar,
                            menus=(
                                replace(
                                    file_menu,
                                    state=(
                                        file_menu.state
                                        | ControlState.SELECTED
                                    ),
                                ),
                                *other_menus,
                            ),
                        ),
                    ),
                ),
            ),
        ),
    )
    selected_target = _pad_file_target(selected_closed)
    selected_state, selected_ack = _acknowledged_hit_state(
        selected_closed,
        selected_target,
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="exact closed"):
        acceptance_runner._pad_file_hit_target(
            selected_closed,
            selected_state,
            selected_ack,
        )

    unacknowledged = acceptance_runner._RetainedDisplayState()
    unacknowledged.stage(offer, 3)
    unacknowledged.stage_frame_hit_map(offer, (target,))
    with pytest.raises(PhysicalDesktopAcceptanceError, match="exact acknowledged"):
        acceptance_runner._pad_file_hit_target(
            offer,
            unacknowledged,
            (offer.offer_id, offer.scope),
        )

    acknowledged, _ack = _acknowledged_hit_state(offer, target)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="exact acknowledged"):
        acceptance_runner._pad_file_hit_target(
            offer,
            acknowledged,
            (offer.offer_id - 1, offer.scope),
        )

    ambiguous, ambiguous_ack = _acknowledged_hit_state(offer, target, target)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="one Pad File"):
        acceptance_runner._pad_file_hit_target(
            offer,
            ambiguous,
            ambiguous_ack,
        )

    occluding = ControlHitTarget(
        ControlIdentity(1, 1, 99_999),
        ControlKind.MENU,
        target.rect,
    )
    occluded, occluded_ack = _acknowledged_hit_state(
        offer,
        target,
        occluding,
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="painter-order"):
        acceptance_runner._pad_file_hit_target(
            offer,
            occluded,
            occluded_ack,
        )


def test_open_pad_file_popup_requires_exact_enabled_item_hit_map() -> None:
    offer = _offer("READY", offer_id=5, pad_menu=True, file_open=True)
    region = offer.retained.regions[0]
    menu_bar = region.draws[-1]
    file_menu = menu_bar.menus[0]
    item_entries = tuple(
        entry
        for entry in file_menu.entries
        if isinstance(entry, MenuItemDraw)
    )
    title_target = _pad_file_target(offer)
    item_targets = tuple(
        ControlHitTarget(
            ControlIdentity(
                region.owner_id,
                region.owner_generation,
                entry.control_id,
            ),
            ControlKind.MENU_ITEM,
            PixelRect(4, 24 + index * 20, 94, 42 + index * 20),
        )
        for index, entry in enumerate(item_entries)
    )
    state, display_ack = _acknowledged_hit_state(
        offer,
        title_target,
        *item_targets,
    )
    validated = acceptance_runner._require_pad_file_popup_hits(
        offer,
        state,
        display_ack,
    )
    assert validated == (title_target, *item_targets)

    class Client:
        def request(self, method, **params):
            assert method == "send_key"
            assert params["key"] == "escape"
            return {"status": "progress", "accepted_events": 1}

    status, evidence = acceptance_runner._request_acceptance_input(
        Client(),
        "send_key",
        "escape",
        offer,
        9,
        display_state=state,
        display_ack=display_ack,
    )
    assert status == "progress"
    assert evidence is not None
    assert evidence.method == "send_key"
    assert evidence.semantic_target is not None
    assert evidence.semantic_target["kind"] == "MENU_POPUP"
    assert evidence.semantic_target["label"] == (
        acceptance_runner.PAD_FILE_MENU_EVIDENCE
    )
    semantic_targets = evidence.semantic_target["targets"]
    assert isinstance(semantic_targets, list)
    assert [target["label"] for target in semantic_targets] == [
        "File",
        *(entry.label for entry in item_entries),
    ]
    assert [target["control_id"] for target in semantic_targets] == [
        title_target.identity.control_id,
        *(target.identity.control_id for target in item_targets),
    ]

    missing, missing_ack = _acknowledged_hit_state(
        offer,
        title_target,
        *item_targets[:-1],
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="exactly match"):
        acceptance_runner._require_pad_file_popup_hits(
            offer,
            missing,
            missing_ack,
        )

    duplicate, duplicate_ack = _acknowledged_hit_state(
        offer,
        title_target,
        item_targets[0],
        *item_targets,
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="exactly match"):
        acceptance_runner._require_pad_file_popup_hits(
            offer,
            duplicate,
            duplicate_ack,
        )

    swapped, swapped_ack = _acknowledged_hit_state(
        offer,
        title_target,
        item_targets[1],
        item_targets[0],
        *item_targets[2:],
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="semantic painter"):
        acceptance_runner._require_pad_file_popup_hits(
            offer,
            swapped,
            swapped_ack,
        )

    with pytest.raises(PhysicalDesktopAcceptanceError, match="exact acknowledged"):
        acceptance_runner._require_pad_file_popup_hits(
            offer,
            state,
            (offer.offer_id - 1, offer.scope),
        )

    occluding = ControlHitTarget(
        ControlIdentity(region.owner_id, region.owner_generation, 99_999),
        ControlKind.MENU,
        item_targets[0].rect,
    )
    occluded, occluded_ack = _acknowledged_hit_state(
        offer,
        title_target,
        *item_targets,
        occluding,
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="painter-order"):
        acceptance_runner._require_pad_file_popup_hits(
            offer,
            occluded,
            occluded_ack,
        )


def test_physical_runner_stages_hits_from_the_exact_composited_frame() -> None:
    source = inspect.getsource(acceptance_runner.run_physical_desktop_acceptance)
    geometry_index = source.index("_require_canonical_desktop_geometry(")
    draw_index = source.index("def draw_frame()")
    compose_index = source.index("compose_terminal_frame_changes(", draw_index)
    stage_index = source.index("display_state.stage_frame_hit_map(", compose_index)
    present_index = source.index("presentation = draw_flip_and_present(", stage_index)
    finish_index = source.index("display_state.finish_presentation(", present_index)
    ack_index = source.index("keyboard.acknowledge_display_offer(", finish_index)
    initial_cell_index = source.index(
        'initial_cell = _require_cell_fallback_evidence(', ack_index
    )
    journey_index = source.index("journey.after_present(", initial_cell_index)
    final_cell_index = source.index(
        'final_cell = _require_cell_fallback_evidence(', journey_index
    )
    manifest_index = source.index(
        "manifest = write_acceptance_manifest(", final_cell_index
    )

    assert "control_font=chrome_font" in source[compose_index:stage_index]
    # The complete map, not only its controls: text roots, control surfaces,
    # and region barriers decide where pointer input may go.
    assert "frame_result.hit_entries" in source[stage_index:present_index]
    assert "reject_pointer_input=closing_is_error" in source
    assert source.count("_require_no_manual_scripted_input(") >= 3
    assert "manual_input_rpc_count=manual_input_client.request_count" in source
    assert (
        "tuple(ready_markers) + journey.final_cell_markers"
        in source[final_cell_index:manifest_index]
    )
    assert source.index("keyboard.set_input_enabled(False)", manifest_index) > (
        manifest_index
    )
    assert (
        geometry_index
        < compose_index
        < stage_index
        < present_index
        < finish_index
        < ack_index
        < initial_cell_index
        < journey_index
        < final_cell_index
        < manifest_index
    )


def test_physical_runner_in_safe_mode_requires_its_notice_before_it_passes() -> None:
    """Each acknowledged frame is looked at for the safe-mode notice before
    the journey sees it, and a run that never saw it fails before its final
    CELL evidence is taken."""

    source = inspect.getsource(acceptance_runner.run_physical_desktop_acceptance)
    ack_index = source.index("keyboard.acknowledge_display_offer(")
    notice_index = source.index(
        "_shows_safe_mode_notice(frame_offer, frame_projection, safe_mode)", ack_index
    )
    journey_index = source.index("progress = journey.after_present(", notice_index)
    required_index = source.index("no frame showed its notice", journey_index)
    final_cell_index = source.index(
        "final_cell = _require_cell_fallback_evidence(", required_index
    )
    assert ack_index < notice_index < journey_index < required_index < final_cell_index


def test_physical_runner_profiles_only_inside_exact_offer_backpressure() -> None:
    source = inspect.getsource(acceptance_runner.run_physical_desktop_acceptance)
    projection_index = source.index("_require_canonical_desktop_geometry(")
    profile_start_index = source.index(
        "phase_capture = _start_guest_phase_profile(", projection_index
    )
    present_index = source.index(
        "presentation = draw_flip_and_present(", profile_start_index
    )
    journey_index = source.index("progress = journey.after_present(", present_index)
    profile_stop_index = source.index(
        "profile_result = _finish_guest_phase_profile(", journey_index
    )
    artifact_index = source.index("recorded_frame = _record_frame(", profile_stop_index)
    manifest_index = source.index(
        "manifest = write_acceptance_manifest(", artifact_index
    )
    hold_index = source.index("_keep_window_visible(", manifest_index)

    assert "first_offer_status=status" in source[
        profile_start_index:present_index
    ]
    assert "last_status.get(\"steps\")" in source[
        journey_index:profile_stop_index
    ]
    assert (
        projection_index
        < profile_start_index
        < present_index
        < journey_index
        < profile_stop_index
        < artifact_index
        < manifest_index
        < hold_index
    )


def test_physical_runner_rejects_noncanonical_terminal_geometry(
    tmp_path: Path,
) -> None:
    assert acceptance_runner.CANONICAL_DESKTOP_COLS == (
        akashic_tui.DESKTOP_ACCEPTANCE_COLS
    )
    assert acceptance_runner.CANONICAL_DESKTOP_ROWS == (
        akashic_tui.DESKTOP_ACCEPTANCE_ROWS
    )
    with pytest.raises(ValueError, match="canonical 280x84 geometry"):
        acceptance_runner.run_physical_desktop_acceptance(
            "/tmp/not-opened.sock",
            tmp_path,
            expected_server_pid=1,
            cols=100,
            rows=32,
            ready_markers=("READY",),
            timeout=1.0,
        )

    with pytest.raises(TypeError, match="phase_profile must be a boolean"):
        acceptance_runner.run_physical_desktop_acceptance(
            "/tmp/not-opened.sock",
            tmp_path,
            expected_server_pid=1,
            cols=acceptance_runner.CANONICAL_DESKTOP_COLS,
            rows=acceptance_runner.CANONICAL_DESKTOP_ROWS,
            ready_markers=("READY",),
            timeout=1.0,
            phase_profile=1,
        )
    with pytest.raises(ValueError, match="phase_profile_max_events"):
        acceptance_runner.run_physical_desktop_acceptance(
            "/tmp/not-opened.sock",
            tmp_path,
            expected_server_pid=1,
            cols=acceptance_runner.CANONICAL_DESKTOP_COLS,
            rows=acceptance_runner.CANONICAL_DESKTOP_ROWS,
            ready_markers=("READY",),
            timeout=1.0,
            phase_profile=True,
            phase_profile_max_events=(
                acceptance_runner.GUEST_PHASE_PROFILE_MAX_EVENTS + 1
            ),
        )

    canonical = RichScreenProjection(
        acceptance_runner.CANONICAL_DESKTOP_COLS,
        acceptance_runner.CANONICAL_DESKTOP_ROWS,
        (),
        0,
    )
    acceptance_runner._require_canonical_desktop_geometry(canonical)
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="observed retained frame geometry 279x84",
    ):
        acceptance_runner._require_canonical_desktop_geometry(
            replace(canonical, cols=279)
        )


def _journey_to_pad_tab_activation(*, soundlab: bool):
    """Walk the canonical journey through Pad's tab activation at stage 11,
    which the Desktop with and without Sound Lab share.  Returns the journey,
    the inputs it sent, its sender, the activated frame's projection and the
    tab identity base of the handoff."""

    journey = DesktopAcceptanceJourney(("READY",), soundlab=soundlab)
    actions: list[tuple[str, str, int, int]] = []

    def sender(method, value, offer, generation):
        actions.append((method, value, offer.offer_id, generation))
        return "progress"

    first = _offer("X", offer_id=1, pad_menu=True)
    progress = journey.after_present(
        first, 9, _projection("READY"), sender
    )
    assert progress.milestone == "desk-complete"
    assert actions == [("send_key", "alt+1", 1, 9)]

    journey.after_present(first, 9, _projection(PAD_FOCUS_MARKER), sender)
    assert len(actions) == 1
    second = _offer("X", offer_id=2, pad_menu=True)
    progress = journey.after_present(
        second,
        9,
        _projection(PAD_FOCUS_MARKER),
        sender,
    )
    assert progress.milestone == "pad-file-menu-activation-source"
    third = _offer("X", offer_id=3, pad_menu=True, file_open=True)
    progress = journey.after_present(
        third, 9, _projection(PAD_FOCUS_MARKER), sender
    )
    assert progress.milestone == "pad-file-menu-open"
    fourth = _offer("X", offer_id=4, pad_menu=True)
    progress = journey.after_present(
        fourth,
        9,
        _projection(PAD_FOCUS_MARKER),
        sender,
    )
    assert progress.milestone == "pad-file-menu-closed"
    fifth = _offer("X", offer_id=5, pad_menu=True)
    progress = journey.after_present(
        fifth,
        9,
        _projection(PAD_FOCUS_MARKER + PAD_ACCEPTANCE_TEXT),
        sender,
    )
    assert progress.milestone == "pad-edited"
    sixth = _offer("X", offer_id=6, pad_menu=True)
    journey.after_present(sixth, 9, _projection(DAYBOOK_FOCUS_MARKER), sender)
    seventh = _offer("X", offer_id=7, pad_menu=True)
    journey.after_present(
        seventh,
        9,
        _daybook_prompt_projection(),
        sender,
    )
    eighth = _offer("X", offer_id=8, pad_menu=True)
    journey.after_present(
        eighth,
        9,
        _daybook_prompt_projection(task_visible=True),
        sender,
    )
    ninth = _offer("X", offer_id=9, pad_menu=True)
    progress = journey.after_present(
        ninth,
        9,
        _daybook_projection(task_visible=True),
        sender,
    )
    assert progress.milestone == "daybook-task-added"
    assert not progress.complete
    assert journey._daybook_initial_date == TEST_DAYBOOK_INITIAL_DATE
    assert journey._daybook_next_date == TEST_DAYBOOK_NEXT_DATE
    # A complete retained replacement necessarily assigns fresh retained-wire
    # IDs.  Make the pre-handoff graph differ from the initial frame and then
    # rebase every semantic control again at the successful handoff.
    handoff_tab_identity_base = 31_000
    wrong_date = _offer("X", offer_id=10, pad_menu=True)
    progress = journey.after_present(
        wrong_date,
        9,
        _daybook_projection(
            task_visible=False,
            pad_tab_identity_base=handoff_tab_identity_base,
            date=TEST_DAYBOOK_INITIAL_DATE,
        ),
        sender,
    )
    assert progress.milestone is None
    assert not progress.complete
    assert journey.stage == 9
    assert actions[-1] == ("send_key", "right", 9, 9)

    navigated = _offer("X", offer_id=11, pad_menu=True)
    progress = journey.after_present(
        navigated,
        9,
        _daybook_projection(
            task_visible=False,
            pad_tab_identity_base=handoff_tab_identity_base,
        ),
        sender,
    )
    assert progress.milestone == "daybook-date-advanced"
    assert not progress.complete
    outside_pad = _offer("X", offer_id=12, pad_menu=True)
    progress = journey.after_present(
        outside_pad,
        9,
        _handoff_projection(pad_tile=False),
        sender,
    )
    assert progress.milestone is None
    assert not progress.complete
    assert journey.stage == 10
    handoff_projection = _handoff_projection(
        pad_tile=True,
        pad_tab_identity_base=handoff_tab_identity_base,
    )
    moved_root_projection = replace(
        handoff_projection,
        semantic_tabset_claims=(
            replace(
                handoff_projection.semantic_tabset_claims[0],
                right=handoff_projection.semantic_tabset_claims[0].right - 1,
            ),
        ),
    )

    def next_owner(identity: ControlIdentity) -> ControlIdentity:
        return ControlIdentity(
            identity.owner_id,
            identity.owner_generation + 1,
            identity.control_id,
        )

    owner_replaced_projection = replace(
        handoff_projection,
        semantic_collection_claims=tuple(
            replace(claim, identity=next_owner(claim.identity))
            for claim in handoff_projection.semantic_collection_claims
        ),
        semantic_tabset_claims=tuple(
            replace(
                tabset,
                identity=next_owner(tabset.identity),
                tabs=tuple(
                    replace(tab, identity=next_owner(tab.identity))
                    for tab in tabset.tabs
                ),
            )
            for tabset in handoff_projection.semantic_tabset_claims
        ),
    )
    owner_replaced_offer = _offer("X", offer_id=12, pad_menu=True)
    owner_replaced_offer = replace(
        owner_replaced_offer,
        retained=replace(
            owner_replaced_offer.retained,
            regions=(
                replace(
                    owner_replaced_offer.retained.regions[0],
                    owner_generation=(
                        owner_replaced_offer.retained.regions[0].owner_generation
                        + 1
                    ),
                ),
            ),
        ),
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="left its original session lineage",
    ):
        journey.after_present(
            owner_replaced_offer,
            9,
            owner_replaced_projection,
            sender,
        )

    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="moved the canonical TABSET root",
    ):
        journey.after_present(
            _offer("X", offer_id=13, pad_menu=True),
            9,
            moved_root_projection,
            sender,
        )

    relabeled_tab_projection = replace(
        handoff_projection,
        semantic_tabset_claims=(
            replace(
                handoff_projection.semantic_tabset_claims[0],
                tabs=(
                    replace(
                        handoff_projection.semantic_tabset_claims[0].tabs[0],
                        label="Scratch*",
                    ),
                    handoff_projection.semantic_tabset_claims[0].tabs[1],
                ),
            ),
        ),
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="replaced, reordered, or relabeled an existing canonical tab",
    ):
        journey.after_present(
            _offer("X", offer_id=14, pad_menu=True),
            9,
            relabeled_tab_projection,
            sender,
        )

    editor_claim = next(
        claim
        for claim in handoff_projection.semantic_collection_claims
        if claim.identity.control_id == 20_000
    )
    wrong_handoff_root = replace(
        handoff_projection,
        semantic_collection_claims=tuple(
            replace(claim, visible_text=())
            if claim.identity.control_id == 20_000
            else replace(
                claim,
                visible_text=editor_claim.visible_text,
                content_revision=editor_claim.content_revision,
                primary_key=editor_claim.primary_key,
                current_item_keys=editor_claim.current_item_keys,
                content_state=editor_claim.content_state,
            )
            if claim.identity.control_id == 20_002
            else claim
            for claim in handoff_projection.semantic_collection_claims
        ),
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="moved away from or did not advance",
    ):
        journey.after_present(
            _offer("X", offer_id=15, pad_menu=True),
            9,
            wrong_handoff_root,
            sender,
        )

    rebased_handoff_projection = _rebase_semantic_control_ids(
        handoff_projection,
        50_000,
    )
    handoff = _offer("X", offer_id=16, pad_menu=True)
    progress = journey.after_present(
        handoff,
        9,
        rebased_handoff_projection,
        sender,
    )
    assert progress.milestone == "daybook-source-opened-in-pad"
    assert not progress.complete
    assert journey.stage == acceptance_runner.DESKTOP_ACCEPTANCE_PAD_TAB_STAGE
    activated_projection = _rebase_semantic_control_ids(
        _activated_pad_tab_projection(
            pad_tab_identity_base=handoff_tab_identity_base,
        ),
        70_000,
    )
    activated_editor = next(
        claim
        for claim in activated_projection.semantic_collection_claims
        if claim.kind is ControlKind.TEXT_AREA
        and any(PAD_ACCEPTANCE_TEXT in line for line in claim.visible_text)
    )
    assert activated_editor.state & ControlState.SELECTED
    corrupted_target = replace(
        activated_projection,
        semantic_collection_claims=tuple(
            replace(
                claim,
                primary_key=1,
                content_state=_synthetic_content_state(
                    (PAD_ACCEPTANCE_TEXT,),
                    primary_key=1,
                    primary_offset=1,
                ),
            )
            if (
                claim.kind is ControlKind.TEXT_AREA
                and any(
                    PAD_ACCEPTANCE_TEXT in line
                    for line in claim.visible_text
                )
            )
            else claim
            for claim in activated_projection.semantic_collection_claims
        ),
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="exact edited STX1 state",
    ):
        journey.after_present(
            _offer("X", offer_id=17, pad_menu=True),
            9,
            corrupted_target,
            sender,
        )
    activated = _offer("X", offer_id=18, pad_menu=True)
    progress = journey.after_present(
        activated,
        9,
        activated_projection,
        sender,
    )
    assert progress.milestone == "pad-tab-activated"
    assert not progress.complete
    return journey, actions, sender, activated_projection, handoff_tab_identity_base


def test_journey_advances_only_across_new_physically_presented_frames() -> None:
    # The Desktop composing Sound Lab: Desk's launcher opens it after Pad.
    journey, actions, sender, activated_projection, handoff_tab_identity_base = (
        _journey_to_pad_tab_activation(soundlab=True))
    assert journey.stage == acceptance_runner.DESKTOP_ACCEPTANCE_LAUNCHER_OPEN_STAGE
    intervening = _offer("X", offer_id=19, pad_menu=True)
    progress = journey.after_present(
        intervening,
        9,
        activated_projection,
        sender,
    )
    assert progress.milestone is None
    assert not progress.complete
    assert journey.stage == acceptance_runner.DESKTOP_ACCEPTANCE_LAUNCHER_OPEN_STAGE
    launcher = _offer("X", offer_id=20, pad_menu=True)
    progress = journey.after_present(
        launcher,
        9,
        _desk_launcher_projection("Akashic Pad"),
        sender,
    )
    assert progress.milestone == "desk-launcher-open"
    assert not progress.complete
    stale_launcher = _offer("X", offer_id=21, pad_menu=True)
    progress = journey.after_present(
        stale_launcher,
        9,
        _desk_launcher_projection("Akashic Pad"),
        sender,
    )
    assert progress.milestone is None
    assert not progress.complete
    launcher_end = _offer("X", offer_id=22, pad_menu=True)
    progress = journey.after_present(
        launcher_end,
        9,
        _desk_launcher_projection("Streams"),
        sender,
    )
    assert progress.milestone is None
    assert not progress.complete
    stale_end = _offer("X", offer_id=23, pad_menu=True)
    progress = journey.after_present(
        stale_end,
        9,
        _desk_launcher_projection("Streams"),
        sender,
    )
    assert progress.milestone is None
    assert not progress.complete
    soundlab_selected = _offer("X", offer_id=24, pad_menu=True)
    progress = journey.after_present(
        soundlab_selected,
        9,
        _desk_launcher_projection("Sound Lab"),
        sender,
    )
    assert progress.milestone == "soundlab-launch-source"
    assert not progress.complete
    soundlab_projection = _rebase_semantic_control_ids(
        _soundlab_desktop_projection(
            pad_tab_identity_base=handoff_tab_identity_base,
        ),
        90_000,
    )
    final_pad_editor = next(
        claim
        for claim in soundlab_projection.semantic_collection_claims
        if claim.kind is ControlKind.TEXT_AREA
        and any(PAD_ACCEPTANCE_TEXT in line for line in claim.visible_text)
    )
    assert not (final_pad_editor.state & ControlState.SELECTED)
    wrong_final_date = _rebase_semantic_control_ids(
        _soundlab_desktop_projection(
            pad_tab_identity_base=handoff_tab_identity_base,
            daybook_date=TEST_DAYBOOK_INITIAL_DATE,
        ),
        90_000,
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="Daybook navigation state",
    ):
        journey.after_present(
            _offer("X", offer_id=25, pad_menu=True),
            9,
            wrong_final_date,
            sender,
        )

    reset_tabset = replace(
        soundlab_projection,
        semantic_tabset_claims=(
            _pad_tabset_claim(
                soundlab_projection,
                labels=("Untitled*",),
                identity_base=handoff_tab_identity_base + 90_000,
            ),
        ),
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="two-tab signature graph",
    ):
        journey.after_present(
            _offer("X", offer_id=25, pad_menu=True),
            9,
            reset_tabset,
            sender,
        )

    reset_daybook = replace(
        soundlab_projection,
        semantic_collection_claims=tuple(
            replace(
                claim,
                content_revision=6,
                primary_key=1,
                content_state=_synthetic_content_state(primary_key=1),
            )
            if claim.kind is ControlKind.TEXT_GRID
            else claim
            for claim in soundlab_projection.semantic_collection_claims
        ),
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="Daybook navigation state",
    ):
        journey.after_present(
            _offer("X", offer_id=26, pad_menu=True),
            9,
            reset_daybook,
            sender,
        )

    reset_pad = replace(
        soundlab_projection,
        semantic_collection_claims=tuple(
            replace(
                claim,
                content_revision=6,
                primary_key=1,
                content_state=_synthetic_content_state(
                    (PAD_ACCEPTANCE_TEXT,),
                    primary_key=1,
                    primary_offset=1,
                ),
            )
            if (
                claim.kind is ControlKind.TEXT_AREA
                and any(
                    PAD_ACCEPTANCE_TEXT in line
                    for line in claim.visible_text
                )
            )
            else claim
            for claim in soundlab_projection.semantic_collection_claims
        ),
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="Pad editor state and accepted text",
    ):
        journey.after_present(
            _offer("X", offer_id=27, pad_menu=True),
            9,
            reset_pad,
            sender,
        )

    rollback_pad = replace(
        soundlab_projection,
        semantic_collection_claims=tuple(
            replace(claim, content_revision=3)
            if (
                claim.kind is ControlKind.TEXT_AREA
                and any(
                    PAD_ACCEPTANCE_TEXT in line
                    for line in claim.visible_text
                )
            )
            else claim
            for claim in soundlab_projection.semantic_collection_claims
        ),
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="Pad editor state and accepted text",
    ):
        journey.after_present(
            _offer("X", offer_id=28, pad_menu=True),
            9,
            rollback_pad,
            sender,
        )

    wrong_selected_tab = replace(
        soundlab_projection,
        semantic_tabset_claims=(
            _pad_tabset_claim(
                soundlab_projection,
                labels=("Untitled*", "/daybook.md"),
                selected=1,
                identity_base=handoff_tab_identity_base + 90_000,
            ),
        ),
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="activated original tab",
    ):
        journey.after_present(
            _offer("X", offer_id=29, pad_menu=True),
            9,
            wrong_selected_tab,
            sender,
        )

    moved_final_tabset = replace(
        soundlab_projection,
        semantic_tabset_claims=(
            replace(
                soundlab_projection.semantic_tabset_claims[0],
                right=soundlab_projection.semantic_tabset_claims[0].right - 1,
            ),
        ),
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="root bounds",
    ):
        journey.after_present(
            _offer("X", offer_id=30, pad_menu=True),
            9,
            moved_final_tabset,
            sender,
        )

    moved_final_pad = replace(
        soundlab_projection,
        semantic_collection_claims=tuple(
            replace(claim, right=claim.right - 1)
            if (
                claim.kind is ControlKind.TEXT_AREA
                and any(
                    PAD_ACCEPTANCE_TEXT in line
                    for line in claim.visible_text
                )
            )
            else claim
            for claim in soundlab_projection.semantic_collection_claims
        ),
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="Pad editor state and accepted text",
    ):
        journey.after_present(
            _offer("X", offer_id=31, pad_menu=True),
            9,
            moved_final_pad,
            sender,
        )

    moved_final_daybook = replace(
        soundlab_projection,
        semantic_collection_claims=tuple(
            replace(claim, right=claim.right - 1)
            if claim.kind is ControlKind.TEXT_GRID
            else claim
            for claim in soundlab_projection.semantic_collection_claims
        ),
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="Daybook navigation state",
    ):
        journey.after_present(
            _offer("X", offer_id=32, pad_menu=True),
            9,
            moved_final_daybook,
            sender,
        )

    rollback_daybook = replace(
        soundlab_projection,
        semantic_collection_claims=tuple(
            replace(claim, content_revision=1)
            if claim.kind is ControlKind.TEXT_GRID
            else claim
            for claim in soundlab_projection.semantic_collection_claims
        ),
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="Daybook navigation state",
    ):
        journey.after_present(
            _offer("X", offer_id=33, pad_menu=True),
            9,
            rollback_daybook,
            sender,
        )

    disabled_final_pad = replace(
        soundlab_projection,
        semantic_collection_claims=tuple(
            replace(claim, state=claim.state & ~ControlState.ENABLED)
            if (
                claim.kind is ControlKind.TEXT_AREA
                and any(
                    PAD_ACCEPTANCE_TEXT in line
                    for line in claim.visible_text
                )
            )
            else claim
            for claim in soundlab_projection.semantic_collection_claims
        ),
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="Pad editor state and accepted text",
    ):
        journey.after_present(
            _offer("X", offer_id=34, pad_menu=True),
            9,
            disabled_final_pad,
            sender,
        )

    soundlab = _offer("X", offer_id=35, pad_menu=True)
    progress = journey.after_present(
        soundlab,
        9,
        soundlab_projection,
        sender,
    )
    assert progress.milestone == "soundlab-instruments-live"
    assert not progress.complete
    assert journey.stage == acceptance_runner.DESKTOP_ACCEPTANCE_SOUNDLAB_LIVE_STAGE + 1

    def focused(marker: str) -> RichScreenProjection:
        taskbar = marker + " " * (acceptance_runner.CANONICAL_DESKTOP_COLS - len(marker))
        return replace(
            soundlab_projection,
            lines=soundlab_projection.lines[:-1] + (taskbar,),
        )

    fexplorer = focused(acceptance_runner.FEXPLORER_FOCUS_MARKER)
    daybook = focused(DAYBOOK_FOCUS_MARKER)
    fe_marker = acceptance_runner.FEXPLORER_FOCUS_MARKER
    # A frame still focused on Sound Lab does not advance the menu stage.
    progress = journey.after_present(
        _ordinary_menus_offer(36, focus_marker=fe_marker),
        9,
        soundlab_projection,
        sender,
    )
    assert progress == acceptance_runner.JourneyProgress()
    menu_frames = (
        (37, fexplorer, fe_marker, None, "fexplorer-view-focused"),
        (38, fexplorer, fe_marker, "fexplorer-view", "fexplorer-view-open"),
        (39, fexplorer, fe_marker, None, "fexplorer-view-closed"),
        (40, daybook, DAYBOOK_FOCUS_MARKER, None, "daybook-go-focused"),
        (41, daybook, DAYBOOK_FOCUS_MARKER, "daybook-go", "daybook-go-open"),
        (42, daybook, DAYBOOK_FOCUS_MARKER, None, "daybook-go-closed"),
    )
    for offer_id, projection, marker, open_key, milestone in menu_frames:
        if open_key is not None:
            # An open stage ignores a frame whose menu has not opened yet.
            stale = journey.after_present(
                _ordinary_menus_offer(offer_id * 100, focus_marker=marker),
                9,
                projection,
                sender,
            )
            assert stale == acceptance_runner.JourneyProgress()
        progress = journey.after_present(
            _ordinary_menus_offer(
                offer_id * 100 + 1,
                focus_marker=marker,
                open_key=open_key,
            ),
            9,
            projection,
            sender,
        )
        assert progress.milestone == milestone
        assert not progress.complete
    progress = journey.after_present(
        _offer("X", offer_id=5000, pad_menu=True),
        9,
        soundlab_projection,
        sender,
    )
    assert progress.milestone == "soundlab-restored-after-menus"
    assert not progress.complete
    assert journey.stage == acceptance_runner.DESKTOP_ACCEPTANCE_SOUNDLAB_PROMPT_STAGE
    # Activating Sound Lab's Frequency field opens its exact-value prompt.
    frequency = f"1,1,{SOUNDLAB_FIELD_ID + 1}"
    assert actions.pop() == ("field_activate", frequency, 5000, 9)
    label = acceptance_runner.SOUNDLAB_FREQUENCY_PROMPT
    prompted = _cell_offer(5100, ((81, 187, f"{label} 440"),))
    for offer_id, projection, milestone, action in (
        # The prompt has not opened yet.
        (5001, soundlab_projection, None, None),
        (5100, _soundlab_prompt(soundlab_projection, "440"), "soundlab-prompt-opened",
         ("send_key", "ctrl+a")),
        (5101, _soundlab_prompt(soundlab_projection, "440"), None, None),
        (5102, _soundlab_prompt(soundlab_projection, "440", anchor=0),
         "soundlab-value-selected", ("send_text", "880")),
        # The guest may paint between typed digits.
        (5103, _soundlab_prompt(soundlab_projection, "88"), None, None),
        (5104, _soundlab_prompt(soundlab_projection, "880"), "soundlab-value-typed",
         ("send_key", "enter")),
        # The field has not taken the value yet.
        (5105, soundlab_projection, None, None),
    ):
        offer = (replace(prompted, offer_id=offer_id) if offer_id == 5100
                 else _offer("X", offer_id=offer_id, pad_menu=True))
        progress = journey.after_present(offer, 9, projection, sender)
        assert progress.milestone == milestone, offer_id
        if action is not None:
            assert actions.pop() == (*action, offer_id, 9)
    rendered = replace(
        soundlab_projection,
        semantic_field_claims=soundlab_projection.semantic_field_claims[:-4]
        + _soundlab_field_claims(880),
        instrument_claims=_soundlab_desktop_projection(frequency=880).instrument_claims,
    )
    # The new setting leaves the analysis stale: Sound Lab withdraws its
    # readouts and meters until F5 renders it again.
    stale = replace(
        rendered,
        instrument_cell_count=3,
        instrument_claims=tuple(claim for claim in rendered.instrument_claims
                                if claim.kind == "STATUS"),
    )
    progress = journey.after_present(
        _offer("X", offer_id=5200, pad_menu=True), 9, stale, sender,
    )
    assert progress.milestone == "soundlab-frequency-set"
    assert actions.pop() == ("send_key", "f5", 5200, 9)
    progress = journey.after_present(
        _offer("X", offer_id=5201, pad_menu=True), 9, stale, sender,
    )
    assert progress == acceptance_runner.JourneyProgress()
    progress = journey.after_present(
        _offer("X", offer_id=5300, pad_menu=True), 9, rendered, sender,
    )
    assert progress.milestone == "soundlab-rerendered"
    assert (
        journey.stage
        == acceptance_runner.DESKTOP_ACCEPTANCE_FEXPLORER_CLICKED_STAGE
    )
    # A click inside the taskbar's File Explorer button starts the pointer
    # journey, which its own test follows to completion.
    button = TEST_TASKBAR.index(acceptance_runner.FEXPLORER_TASKBAR_BUTTON)
    assert actions.pop() == ("pointer_click", f"{button + 1},83", 5300, 9)
    assert actions[-7:] == [
        ("send_key", "alt+2", 35, 9),
        ("activate_ordinary_menu", "fexplorer-view", 3701, 9),
        ("close_ordinary_menu", "fexplorer-view", 3801, 9),
        ("send_key", "alt+3", 3901, 9),
        ("activate_ordinary_menu", "daybook-go", 4001, 9),
        ("close_ordinary_menu", "daybook-go", 4101, 9),
        ("send_key", "alt+6", 4201, 9),
    ]
    del actions[-7:]
    assert actions == [
        ("send_key", "alt+1", 1, 9),
        (
            "activate_pad_file_menu",
            acceptance_runner.PAD_FILE_MENU_EVIDENCE,
            2,
            9,
        ),
        ("send_key", "escape", 3, 9),
        ("send_text", PAD_ACCEPTANCE_TEXT, 4, 9),
        ("send_key", "alt+3", 5, 9),
        ("send_key", "ctrl+n", 6, 9),
        ("send_text", DAYBOOK_ACCEPTANCE_TASK, 7, 9),
        ("send_key", "enter", 8, 9),
        ("send_key", "right", 9, 9),
        ("send_key", "ctrl+o", 11, 9),
        ("activate_pad_tab", "81001", 16, 9),
        ("send_key", "alt+h", 18, 9),
        # Keys still reach the launcher's list; its entries take item events.
        ("send_key", "end", 20, 9),
        ("item_select", f"1,1,{LAUNCHER_ID},6", 22, 9),
        ("item_open", f"1,1,{LAUNCHER_ID},6", 24, 9),
    ]


POINTER_FIXTURE_LINES = tuple(
    f"Large fixture line {line:03d}: Pad crosses MP64FS sector boundaries."
    for line in range(1, 49)
)
POINTER_VIEW_ROWS = 36
FEXPLORER_BUTTON = "[2:File Explorer]"
PAD_BUTTON = "[1:Akashic Pad]"


def _pointer_fixture_state(
    viewport_row: int,
    primary: tuple[int, int],
    anchor: tuple[int, int] = (0, 0),
    lines: tuple[str, ...] = POINTER_FIXTURE_LINES,
) -> tuple[object, ...]:
    """The STX1 value Pad publishes for large.txt at one view and caret."""

    carried = set(range(viewport_row, viewport_row + POINTER_VIEW_ROWS))
    carried.update(key - 1 for key, _offset in (primary, anchor) if key)
    content = SemanticTextContent(
        1,
        len(lines),
        61,
        viewport_row,
        0,
        POINTER_VIEW_ROWS,
        61,
        SemanticContentFlag(0),
        primary[0],
        primary[1],
        anchor[0],
        anchor[1],
        tuple(
            SemanticTextItem(
                line + 1,
                line,
                0,
                1,
                61,
                SemanticTextRole.CONTENT,
                SemanticTextState(0),
                lines[line],
            )
            for line in sorted(carried)
        ),
    )
    return acceptance_runner._semantic_text_content_state(content)


FEXPLORER_TABLE_ID = 22_000
FEXPLORER_TABLE_ROWS = 30
FEXPLORER_TABLE_TOTAL = 40
# large.txt sorts eleventh in File Explorer's root, so its key is 11, the
# sample document is among the first rows the table shows, and the sample
# picture sits below them.
FEXPLORER_LARGE_ORDINAL = 10
FEXPLORER_DOCUMENT_ORDINAL = 20
FEXPLORER_PICTURE_ORDINAL = 35


def _fexplorer_table(
    first: int,
    selected: int | None,
    picture: int = FEXPLORER_PICTURE_ORDINAL,
    large: str = "large.txt",
) -> acceptance_runner._SemanticItemViewClaim:
    """File Explorer's detail table showing rows FIRST onward, with SELECTED
    the key of the selected row, carried wherever it is, the sample picture
    at ordinal PICTURE, and the large fixture named LARGE."""

    def name(ordinal: int) -> str:
        if ordinal == FEXPLORER_LARGE_ORDINAL:
            return large
        if ordinal == picture:
            return acceptance_runner.FEXPLORER_PICTURE
        if ordinal == FEXPLORER_DOCUMENT_ORDINAL:
            return acceptance_runner.FEXPLORER_DOCUMENT
        return f"source-{ordinal:02}.src"

    ordinals = set(range(first, first + FEXPLORER_TABLE_ROWS))
    if selected is not None:
        ordinals.add(selected - 1)
    items = tuple(
        ViewItem(
            ordinal + 1,
            0,
            ordinal,
            0,
            ItemState.SELECTED if ordinal + 1 == selected else ItemState(0),
            ItemRole.ITEM,
            (ItemField(name(ordinal)), ItemField("2K"), ItemField("file")),
        )
        for ordinal in sorted(ordinals)
    )
    return acceptance_runner._SemanticItemViewClaim(
        ControlIdentity(1, 1, FEXPLORER_TABLE_ID),
        100,
        3,
        180,
        3 + FEXPLORER_TABLE_ROWS,
        ItemViewContent(
            1,
            ItemViewRole.TABLE,
            ItemViewFlag(0),
            (
                ItemColumn(ItemColumnKind.TEXT, "Name"),
                ItemColumn(ItemColumnKind.NUMBER, "Size"),
                ItemColumn(ItemColumnKind.TEXT, "Type"),
            ),
            FEXPLORER_TABLE_TOTAL,
            first,
            FEXPLORER_TABLE_ROWS,
            items,
        ),
    )


def _table_value(key: int) -> str:
    return f"1,1,{FEXPLORER_TABLE_ID},{key}"


def _pointer_frame(
    focused_button: str,
    *,
    table: tuple[int, int | None] | None = None,
    status: str | None = None,
    semantic_status: bool = False,
    prompt: str | None = None,
    prompt_caret: int | None = None,
    prompt_anchor: int | None = None,
    prompt_control: int = PROMPT_CONTROL_ID,
    readout: tuple[int, int] | None = None,
    daybook_date: str = TEST_DAYBOOK_NEXT_DATE,
    extra: tuple[tuple[int, int, str], ...] = (),
    pad: tuple[int, tuple[int, int], tuple[int, int]] | None = None,
    pad_revision: int = 10,
    pad_tabs: tuple[str, ...] = ("Untitled*", "/daybook.md"),
    pad_lines: tuple[str, ...] = POINTER_FIXTURE_LINES,
    large: str = "large.txt",
    notice: str | None = None,
    question: bool = False,
) -> RichScreenProjection:
    """A launched-Sound-Lab Desktop frame during the pointer journey.

    ``table`` is File Explorer's detail table as (first shown row,
    selected key), its large fixture named ``large``.  ``prompt`` is the
    text of File Explorer's rename prompt, a TEXT field in a modal region
    over its tile with the caret at ``prompt_caret`` and the anchor at
    ``prompt_anchor``; ``question`` opens its delete question there instead.
    File Explorer stays rich and inactive beneath either.  ``notice`` is the
    app shell's neutral notice on the bottom row.  Pad's caret readout uses
    the ordinary menu/body/status layout's row 40, flush above row 41's
    horizontal Desk divider.
    """

    projection = _soundlab_desktop_projection(daybook_date=daybook_date)
    lines = list(projection.lines)

    def place(row: int, col: int, value: str) -> None:
        line = lines[row]
        lines[row] = line[:col] + value + line[col + len(value) :]

    taskbar = TEST_TASKBAR.replace(focused_button, focused_button[:-1] + "*]")
    place(83, 0, taskbar.ljust(len(lines[83])))
    status_claims = []

    def status_value(col: int, right: int, value: str) -> None:
        if semantic_status:
            status_claims.append(acceptance_runner._SemanticStatusFieldClaim(
                1, 1, 90_000 + col, col, 40, right, 41, 0, "", value,
                StatusSeverity.NEUTRAL, False,
            ))
        else:
            place(40, col, value)

    if status is not None:
        status_value(100, 180, status)
    if readout is not None:
        status_value(50, 90, "Ln {}, Col {}".format(*readout))
    for row, col, value in extra:
        place(row, col, value)
    claims = []
    for claim in projection.semantic_collection_claims:
        if (
            pad is not None
            and claim.kind is ControlKind.TEXT_AREA
            and claim.identity.control_id == 20_000
        ):
            viewport_row, primary, _anchor = pad
            claim = replace(
                claim,
                visible_text=pad_lines[
                    viewport_row : viewport_row + POINTER_VIEW_ROWS
                ],
                content_revision=pad_revision,
                primary_key=primary[0],
                content_state=_pointer_fixture_state(*pad, lines=pad_lines),
            )
        claims.append(claim)
    item_views = ()
    if table is not None:
        item_views = (_fexplorer_table(*table, large=large),)
    projection = replace(
        projection,
        lines=tuple(lines),
        semantic_collection_claims=tuple(claims),
        semantic_item_view_claims=item_views,
        semantic_status_field_claims=tuple(status_claims),
    )
    projection = replace(
        projection,
        semantic_tabset_claims=(
            _pad_tabset_claim(
                projection,
                labels=pad_tabs,
                selected=len(pad_tabs) - 1 if len(pad_tabs) > 2 else 0,
            ),
        ),
    )
    if prompt is not None:
        projection = _with_tile_prompt(
            projection,
            acceptance_runner.RENAME_PROMPT_LABEL,
            acceptance_runner.FEXPLORER_DESKTOP_TILE,
            acceptance_runner.FEXPLORER_MENU_SIGNATURE,
            prompt,
            caret=prompt_caret,
            anchor=prompt_anchor,
            control=prompt_control,
        )
    if question:
        projection = _with_tile_question(
            projection,
            acceptance_runner.FEXPLORER_DELETE_QUESTION,
            DELETE_BUTTONS,
            acceptance_runner.FEXPLORER_DESKTOP_TILE,
            acceptance_runner.FEXPLORER_MENU_SIGNATURE,
        )
    if notice is not None:
        projection = replace(
            projection,
            semantic_dialog_claims=projection.semantic_dialog_claims + (_desk_notice(notice),),
        )
    return projection


LARGE_PAD_TABS = ("Untitled*", "/daybook.md", "/notes.txt")


def test_journey_without_soundlab_goes_from_pad_to_the_menus_and_the_pointer() -> None:
    # The first release's Desktop does not compose Sound Lab (decision 35 of
    # the release plan).  After Pad's tab activation the ordinary menus come
    # next, from File Explorer, and closing Daybook's menu hands over to File
    # Explorer's task, which starts the pointer journey.
    journey, actions, sender, _, handoff_tab_identity_base = (
        _journey_to_pad_tab_activation(soundlab=False))
    assert journey.stage == acceptance_runner.DESKTOP_ACCEPTANCE_MENUS_FIRST_STAGE
    assert actions[-1] == ("send_key", "alt+2", 18, 9)

    def focused(marker: str) -> RichScreenProjection:
        tasks = ("[1:Akashic Pad]", "[2:File Explorer]", "[3:Daybook]")
        row = " ".join(task[:-1] + "*]" if task[:-1] + "*]" == marker else task
                       for task in tasks)
        assert marker in row
        return _rebase_semantic_control_ids(
            _exercised_desktop_projection(
                pad_tab_identity_base=handoff_tab_identity_base, taskbar=row),
            90_000,
        )

    fe_marker = acceptance_runner.FEXPLORER_FOCUS_MARKER
    for offer_id, marker, open_key, milestone in (
        (37, fe_marker, None, "fexplorer-view-focused"),
        (38, fe_marker, "fexplorer-view", "fexplorer-view-open"),
        (39, fe_marker, None, "fexplorer-view-closed"),
        (40, DAYBOOK_FOCUS_MARKER, None, "daybook-go-focused"),
        (41, DAYBOOK_FOCUS_MARKER, "daybook-go", "daybook-go-open"),
        (42, DAYBOOK_FOCUS_MARKER, None, "daybook-go-closed"),
    ):
        if milestone == "daybook-go-closed":
            # The handover checks that Pad's and Daybook's exercised state
            # came through the menus, as Sound Lab's restore stage does.
            lost = _rebase_semantic_control_ids(
                _exercised_desktop_projection(
                    pad_tab_identity_base=handoff_tab_identity_base,
                    daybook_date=TEST_DAYBOOK_INITIAL_DATE,
                    taskbar=focused(marker).row_text(acceptance_runner.CANONICAL_DESKTOP_ROWS - 1),
                ),
                90_000,
            )
            with pytest.raises(PhysicalDesktopAcceptanceError,
                               match="Daybook navigation state"):
                journey.after_present(
                    _ordinary_menus_offer(offer_id * 100 + 1, focus_marker=marker),
                    9, lost, sender)
        # No Sound Lab instruments are on screen, and none are asked for.
        progress = journey.after_present(
            _ordinary_menus_offer(offer_id * 100 + 1, focus_marker=marker,
                                  open_key=open_key),
            9,
            focused(marker),
            sender,
        )
        assert progress.milestone == milestone
        assert not progress.complete
    assert journey.stage == acceptance_runner.DESKTOP_ACCEPTANCE_FEXPLORER_CLICKED_STAGE
    button = TEST_TASKBAR.index(acceptance_runner.FEXPLORER_TASKBAR_BUTTON)
    assert actions[-7:] == [
        ("send_key", "alt+2", 18, 9),
        ("activate_ordinary_menu", "fexplorer-view", 3701, 9),
        ("close_ordinary_menu", "fexplorer-view", 3801, 9),
        ("send_key", "alt+3", 3901, 9),
        ("activate_ordinary_menu", "daybook-go", 4001, 9),
        ("close_ordinary_menu", "daybook-go", 4101, 9),
        ("pointer_click", f"{button + 1},83", 4201, 9),
    ]


def test_final_cell_evidence_names_sound_lab_only_when_the_desktop_composes_it() -> None:
    for soundlab in (False, True):
        journey = DesktopAcceptanceJourney(("READY",), soundlab=soundlab)
        journey._daybook_wheel_date = TEST_DAYBOOK_NEXT_DATE
        journey._pointer_text_key = 1
        journey._mixed_daybook_text = "task"
        journey._followed_text = "followed"
        journey._picture_shown = True
        markers = journey.final_cell_markers
        assert (acceptance_runner.SOUNDLAB_CELL_FINAL_MARKER in markers) == soundlab
        assert acceptance_runner.PAD_FOCUS_MARKER in markers


@pytest.mark.parametrize("semantic_status", [False, True])
def test_pointer_journey_drives_prompt_editor_readout_and_calendar(semantic_status) -> None:
    def build_frame(*args, **kwargs):
        return _pointer_frame(*args, semantic_status=semantic_status, **kwargs)

    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    journey.stage = acceptance_runner.DESKTOP_ACCEPTANCE_FEXPLORER_CLICKED_STAGE
    journey.frame_barrier = 100
    journey._daybook_next_date = TEST_DAYBOOK_NEXT_DATE
    actions: list[tuple[str, str, int]] = []

    def sender(method, value, offer, generation):
        assert generation == 9
        actions.append((method, value, offer.offer_id))
        return "progress"

    fe, pad = FEXPLORER_BUTTON, PAD_BUTTON
    tabs = {"pad_tabs": LARGE_PAD_TABS}
    renamed = {"table": (3, 11), "status": "/notes.txt", "large": "notes.txt"}
    noticed = ((83, 136, "Renamed"),)
    asked = ((QUESTION_ROW + 2, QUESTION_COL + 2,
              acceptance_runner.FEXPLORER_DELETE_QUESTION),)
    week_later = "2026-09-10"
    # Each step is a frame, the milestone it reaches and the input it sends,
    # and, where the journey reads CELL, what CELL shows.
    steps = (
        (
            build_frame(fe, table=(0, None)),
            "fexplorer-taskbar-clicked",
            ("item_scroll", _table_value(1)),
        ),
        # The table has not scrolled yet.
        (build_frame(fe, table=(0, None)), None, None),
        (
            build_frame(fe, table=(3, None)),
            "fexplorer-list-wheel-scrolled",
            ("item_select", _table_value(11)),
        ),
        # The path alone is not enough; the row must be selected too.
        (build_frame(fe, table=(3, None), status="/large.txt"), None, None),
        # The selection alone is not enough; the status must show its path.
        (build_frame(fe, table=(3, 11)), None, None),
        (
            build_frame(fe, table=(3, 11), status="/large.txt"),
            "fexplorer-list-row-clicked",
            ("send_key", "f2"),
        ),
        (build_frame(fe, table=(3, 11), status="/large.txt"), None, None),
        # The viewer turns a drag across the stem into a PLACE at its start
        # and an EXTEND to its end, in the prompt's field.
        (
            build_frame(fe, table=(3, 11), prompt="large.txt"),
            "fexplorer-rename-prompt-opened",
            ("text_place", f"1,1,{PROMPT_CONTROL_ID},0,0"),
        ),
        # The caret has not moved yet.
        (build_frame(fe, table=(3, 11), prompt="large.txt"), None, None),
        # A complete START renumbered the prompt; the EXTEND names it anew.
        (
            build_frame(fe, table=(3, 11), prompt="large.txt", prompt_caret=0,
                        prompt_control=PROMPT_CONTROL_ID + 7),
            "fexplorer-rename-caret-placed",
            ("text_extend", f"1,1,{PROMPT_CONTROL_ID + 7},0,5"),
        ),
        (
            build_frame(fe, table=(3, 11), prompt="large.txt", prompt_caret=5,
                        prompt_anchor=0),
            "fexplorer-rename-stem-dragged",
            ("send_text", "notes"),
        ),
        # The guest may paint between typed scalars.
        (build_frame(fe, table=(3, 11), prompt="no.txt"), None, None),
        (
            build_frame(fe, table=(3, 11), prompt="notes.txt"),
            "fexplorer-rename-stem-replaced",
            ("send_key", "enter"),
        ),
        (build_frame(fe, table=(3, 11), prompt="notes.txt"), None, None),
        # The renamed file stays selected; the journey waits for the notice
        # that says so.
        (build_frame(fe, **renamed), None, None),
        (
            build_frame(fe, notice="Renamed", **renamed),
            "fexplorer-renamed",
            ("send_key", "delete"),
            noticed,
        ),
        (build_frame(fe, **renamed), None, None),
        (
            build_frame(fe, question=True, **renamed),
            "fexplorer-delete-asked",
            ("send_key", "alt+1"),
            asked,
        ),
        # Desk keeps running while the question waits: Pad takes focus, and
        # File Explorer's question stays open and holds it alone.
        (build_frame(fe, question=True, **renamed), None, None, asked),
        (
            build_frame(pad, question=True, **renamed),
            "pad-focused-while-asked",
            ("send_key", "alt+2"),
            asked,
        ),
        (build_frame(pad, question=True, **renamed), None, None, asked),
        (
            build_frame(fe, question=True, **renamed),
            "fexplorer-delete-returned",
            ("activate_button", f"1,1,{QUESTION_ID + 2}"),
            asked,
        ),
        (build_frame(fe, question=True, **renamed), None, None, asked),
        (
            build_frame(fe, **renamed),
            "fexplorer-delete-cancelled",
            ("item_open", _table_value(11)),
        ),
        # Loaded text puts the caret at its end, so Pad opens at the bottom
        # and one detent scrolls up.
        (
            build_frame(pad, pad=(12, (48, 61), (0, 0)), **tabs),
            "pad-fixture-opened",
            ("text_scroll", "1,1,20000,-1"),
        ),
        (build_frame(pad, pad=(12, (48, 61), (0, 0)), **tabs), None, None),
        # The caret followed into view and the readout with it; the view's
        # sixth row is line 15.
        (
            build_frame(pad, pad=(9, (45, 61), (0, 0)), readout=(45, 62), **tabs),
            "pad-wheel-scrolled",
            ("text_place", "1,1,20000,15,6"),
        ),
        (
            build_frame(pad, pad=(9, (45, 61), (0, 0)), readout=(45, 62), **tabs),
            None,
            None,
        ),
        (
            build_frame(pad, pad=(9, (15, 6), (0, 0)), readout=(15, 7), **tabs),
            "pad-caret-placed",
            ("text_extend", "1,1,20000,15,13"),
        ),
        (
            build_frame(pad, pad=(9, (15, 13), (15, 6)), readout=(15, 14), **tabs),
            "pad-text-selected",
            ("send_key", "right"),
        ),
        (
            build_frame(pad, pad=(9, (15, 13), (15, 6)), readout=(15, 14), **tabs),
            None,
            None,
        ),
        # Daybook's calendar is TEXT_GRID 20001; one detent down is a week.
        (
            build_frame(pad, pad=(9, (15, 14), (0, 0)), readout=(15, 15), **tabs),
            "pad-caret-moved-by-key",
            ("text_scroll", "1,1,20001,1"),
        ),
        (
            build_frame(pad, pad=(9, (15, 14), (0, 0)), readout=(15, 15), **tabs),
            None,
            None,
        ),
    )
    for index, (frame, milestone, action, *cells) in enumerate(steps):
        offer_id = 101 + index
        sent_before = len(actions)
        progress = journey.after_present(
            _cell_offer(offer_id, cells[0]) if cells
            else _offer("X", offer_id=offer_id, pad_menu=True),
            9,
            frame,
            sender,
        )
        assert progress == acceptance_runner.JourneyProgress(milestone), index
        assert actions[sent_before:] == (
            [] if action is None else [(*action, offer_id)]
        ), index

    progress = journey.after_present(
        _offer("X", offer_id=200, pad_menu=True),
        9,
        build_frame(
            pad,
            pad=(9, (15, 14), (0, 0)),
            readout=(15, 15),
            daybook_date=week_later,
            **tabs,
        ),
        sender,
    )
    # The mixed text stages follow in Pad, which keeps the keyboard.
    assert progress == acceptance_runner.JourneyProgress(
        "daybook-calendar-wheel-scrolled"
    )
    assert actions[-1] == ("send_key", "end", 200)
    assert journey.stage == acceptance_runner.DESKTOP_ACCEPTANCE_MIXED_LINE_END_STAGE
    assert journey._daybook_wheel_date == week_later


def test_with_the_user_volume_the_pointer_journey_reads_paths_in_documents() -> None:
    """With the user volume File Explorer opens on the documents place, and
    its status bar names the selected file after that place's label.  The
    journey then waits for that exact path, as it waits for the path alone
    over the linked build's one place, and takes neither form's path for
    the other's."""

    actions: list[tuple[str, str, int]] = []

    def sender(method, value, offer, generation):
        assert generation == 9
        actions.append((method, value, offer.offer_id))
        return "progress"

    documents = acceptance_runner.USER_VOLUME_PLACE_LABELS[0]
    for user_volume, path, other in (
        (True, f"{documents}/large.txt", "/large.txt"),
        (False, "/large.txt", f"{documents}/large.txt"),
    ):
        journey = DesktopAcceptanceJourney(
            ("READY",), soundlab=True, user_volume=user_volume
        )
        assert journey._fexplorer_path("/guide.md") == (
            f"{documents}/guide.md" if user_volume else "/guide.md")
        journey.stage = acceptance_runner.DESKTOP_ACCEPTANCE_LIST_ROW_STAGE
        journey.frame_barrier = 100
        journey._daybook_next_date = TEST_DAYBOOK_NEXT_DATE
        del actions[:]
        for offer_id, status, milestone in ((101, other, None),
                                            (102, path, "fexplorer-list-row-clicked")):
            progress = journey.after_present(
                _offer("X", offer_id=offer_id, pad_menu=True),
                9,
                _pointer_frame(FEXPLORER_BUTTON, table=(3, 11), status=status,
                               semantic_status=True),
                sender,
            )
            assert progress == acceptance_runner.JourneyProgress(milestone)
        assert actions == [("send_key", "f2", 102)]
        assert journey.stage == acceptance_runner.DESKTOP_ACCEPTANCE_RENAME_PROMPT_STAGE


def test_exact_desk_content_bounds_reserve_dividers_and_assign_remainders() -> None:
    projection = RichScreenProjection(280, 84, (), 1)
    assert tuple(acceptance_runner._desktop_pane_content_bounds(projection, tile)
                 for tile in range(6)) == (
        (0, 0, 92, 41), (93, 0, 185, 41), (186, 0, 280, 41),
        (0, 42, 92, 83), (93, 42, 185, 83), (186, 42, 280, 83),
    )
    assert acceptance_runner._menu_body_status_bounds((93, 0, 185, 41)) == (93, 40, 185, 41)
    assert acceptance_runner._menu_body_status_bounds((0, 0, 280, 83)) == (0, 82, 280, 83)



def test_selected_path_uses_exact_typed_status_in_its_authored_row() -> None:
    projection = _pointer_frame(
        FEXPLORER_BUTTON, table=(3, 11), status="/large.txt", semantic_status=True,
    )
    assert "/large.txt" not in projection.text
    assert not acceptance_runner._desktop_tile_contains(
        projection, "/large.txt", acceptance_runner.FEXPLORER_DESKTOP_TILE,
    )
    assert acceptance_runner._fexplorer_selected_path_is(projection, "/large.txt")
    claim, = projection.semantic_status_field_claims
    # Even a narrow value slot proves typed state, without claiming readable text.
    assert acceptance_runner._fexplorer_selected_path_is(replace(
        projection, semantic_status_field_claims=(replace(claim, right=101),),
    ), "/large.txt")
    for decoy in (
        replace(claim, value="prefix /large.txt"),
        replace(claim, value="/large.txt.bak"),
        replace(claim, label="Path", label_cols=4),
        replace(claim, top=39, bottom=40),
        replace(claim, left=0, right=80),
        replace(claim, right=200),
    ):
        assert not acceptance_runner._fexplorer_selected_path_is(replace(
            projection, semantic_status_field_claims=(decoy,),
        ), "/large.txt")



# The mixed text journey: Pad's new line and a Daybook task.

DAYBOOK_BUTTON = "[3:Daybook]"
MIXED_WEEK_LATER = "2026-09-10"
MIXED_LINE = 16  # the key of the line opened after line 15
MIXED_PROMPT_ROW = 40
MIXED_PROMPT_COL = 187
MIXED_TASK_COL = MIXED_PROMPT_COL + len("New task: ")


def _mixed_lines(text: str | None) -> tuple[str, ...]:
    """The fixture's lines with TEXT opened after line 15, or none."""

    if text is None:
        return POINTER_FIXTURE_LINES
    return POINTER_FIXTURE_LINES[:15] + (text,) + POINTER_FIXTURE_LINES[15:]


def _place_cells(
    projection: RichScreenProjection, row: int, col: int, text: str
) -> RichScreenProjection:
    """PROJECTION with TEXT's characters in their cells of ROW from COL, as
    the reconstruction gives them: a wide character's text in its lead cell
    and none in its continuation."""

    cells = [list(projection._row_cells(line)) for line in range(len(projection.lines))]
    column = col
    for character in text_rules.characters(text):
        width = text_rules.char_width(character)
        for part in range(width):
            cells[row][column + part] = "" if part else character
        column += width
    rows = tuple(tuple(line) for line in cells)
    return replace(projection, cells=rows, lines=tuple("".join(line) for line in rows))


def _cell_offer(
    offer_id: int,
    placements: tuple[tuple[int, int, str], ...],
    reversed_cells: tuple[tuple[int, int], ...] = (),
) -> TerminalDisplayOffer:
    """An offer whose CELL snapshot shows each (row, col, text) in its cells."""

    white, black = (255, 255, 255), (0, 0, 0)
    grid = [
        [TerminalCell(" ", white, black, 0) for _ in range(280)] for _ in range(84)
    ]
    for row, col, text in placements:
        column = col
        for character in text_rules.characters(text):
            width = text_rules.char_width(character)
            if width:
                grid[row][column] = TerminalCell(character, white, black, 0)
                if width == 2:
                    grid[row][column + 1] = TerminalCell("", white, black, 0)
            column += width
    for row, col in reversed_cells:
        grid[row][col] = replace(grid[row][col], attrs=grid[row][col].attrs | 0x20)
    snapshot = TerminalSnapshot(280, 84, tuple(map(tuple, grid)), 0, 0, True, True)
    return replace(_offer("X", offer_id=offer_id, pad_menu=True), cell=snapshot)


def _mixed_pad_frame(
    primary: tuple[int, int],
    readout: tuple[int, int],
    text: str | None,
    scrolled: int = 0,
) -> RichScreenProjection:
    """Pad's editor with TEXT opened after line 15, its view scrolled
    SCROLLED cells to the right."""

    lines = _mixed_lines(text)
    frame = _pointer_frame(
        PAD_BUTTON,
        pad=(9, primary, (0, 0)),
        readout=readout,
        daybook_date=MIXED_WEEK_LATER,
        pad_tabs=LARGE_PAD_TABS,
        pad_lines=lines,
    )
    if not scrolled:
        return frame
    return replace(
        frame,
        semantic_collection_claims=tuple(
            replace(
                claim,
                visible_text=tuple(line[scrolled:] for line in claim.visible_text),
            )
            if claim.identity.control_id == 20_000
            else claim
            for claim in frame.semantic_collection_claims
        ),
    )


def _mixed_daybook_frame(
    prompt: str | None = None, agenda: str | None = None, caret: int | None = None
) -> RichScreenProjection:
    frame = _pointer_frame(
        DAYBOOK_BUTTON,
        daybook_date=MIXED_WEEK_LATER,
        pad=(9, (16, 12), (0, 0)),
        pad_tabs=LARGE_PAD_TABS,
        pad_lines=_mixed_lines(mixed_text.PAD_TEXT),
    )
    if agenda is not None:
        frame = _place_cells(frame, 10, 196, "[ ] " + mixed_text.visual(agenda))
    if prompt is None:
        return frame
    # The prompt holds Daybook alone modal, Daybook rich beneath it.
    return _with_tile_prompt(
        frame,
        DAYBOOK_PROMPT_MARKER,
        acceptance_runner.DAYBOOK_DESKTOP_TILE,
        acceptance_runner.DAYBOOK_MENU_SIGNATURE,
        prompt,
        caret=caret,
        row=MIXED_PROMPT_ROW,
    )


def _pad_editor_bounds() -> tuple[int, int, int, int]:
    """The bounds the pointer stages record for Pad's editor."""

    claim = next(
        claim
        for claim in _mixed_pad_frame((15, 0), (15, 1), None).semantic_collection_claims
        if claim.identity.control_id == 20_000
    )
    return claim.left, claim.top, claim.right, claim.bottom


def _characters_before(text: str, offset: int) -> int:
    return len(text_rules.characters(text[:offset], keep_tab=True))


def test_mixed_text_journey_types_clicks_and_adds_a_daybook_task() -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    journey.stage = acceptance_runner.DESKTOP_ACCEPTANCE_MIXED_LINE_END_STAGE
    journey.frame_barrier = 300
    journey._pointer_text_key = 15
    journey._pad_pointer_viewport = 12
    journey._pad_pointer_bounds = _pad_editor_bounds()
    journey._daybook_next_date = TEST_DAYBOOK_NEXT_DATE
    journey._daybook_wheel_date = MIXED_WEEK_LATER
    actions: list[tuple[str, str, int]] = []

    def sender(method, value, offer, generation):
        assert generation == 9
        actions.append((method, value, offer.offer_id))
        return "progress"

    mixed = mixed_text.PAD_TEXT
    cluster = mixed.index(mixed_text.PAD_CLUSTER)
    hebrew = mixed.index(mixed_text.PAD_HEBREW) + 1
    task = mixed_text.DAYBOOK_TASK
    han = mixed_text.DAYBOOK_HAN
    inserted = mixed_text.DAYBOOK_ENTRY
    visual_task = mixed_text.visual(task)
    han_column = MIXED_TASK_COL + sum(
        text_rules.char_width(character)
        for character in text_rules.characters(visual_task[: visual_task.index(han)])
    )

    def pad(primary, text=mixed, scrolled=0):
        line_text = "" if text is None else text
        before = (
            _characters_before(line_text, primary[1])
            if primary[0] == MIXED_LINE
            else primary[1]
        )
        return _mixed_pad_frame(primary, (primary[0], before + 1), text, scrolled)

    typed_offer = _cell_offer(1, ((10, 6, mixed_text.visual(mixed)),))
    prompt_offer = _cell_offer(
        1, ((MIXED_PROMPT_ROW, MIXED_TASK_COL, mixed_text.visual(task)),)
    )
    steps = (
        # End puts the caret at line 15's end, past the view's right edge,
        # which scrolls the fixture's marker out of sight; Enter opens line 16.
        (
            pad((15, 61), None, scrolled=7),
            None,
            "pad-caret-at-line-end",
            ("send_key", "enter"),
        ),
        (pad((16, 0), ""), None, "pad-line-opened", ("send_text", mixed)),
        # The guest may paint between typed characters.
        (pad((16, 4), mixed[:4]), None, None, None),
        (
            pad((16, len(mixed))),
            typed_offer,
            "pad-mixed-text-typed",
            ("text_place", f"1,1,20000,16,{cluster}"),
        ),
        (pad((16, len(mixed))), None, None, None),
        (
            pad((16, cluster)),
            None,
            "pad-caret-placed-on-cluster",
            ("send_key", "right"),
        ),
        (
            pad((16, cluster + 2)),
            None,
            "pad-caret-moved-over-cluster",
            ("text_place", f"1,1,20000,16,{hebrew}"),
        ),
        (pad((16, hebrew)), None, "pad-caret-placed-in-hebrew", ("send_key", "alt+3")),
        (
            _mixed_daybook_frame(),
            None,
            "daybook-focused-for-mixed-task",
            ("send_key", "ctrl+n"),
        ),
        (
            _mixed_daybook_frame(prompt=""),
            None,
            "daybook-mixed-prompt-opened",
            ("send_text", task),
        ),
        (_mixed_daybook_frame(prompt=task[:5]), None, None, None),
        (
            _mixed_daybook_frame(prompt=task),
            prompt_offer,
            "daybook-mixed-task-typed",
            ("text_place", f"1,1,{PROMPT_CONTROL_ID},0,{task.index(han)}"),
        ),
        # The caret has not reached the Han character yet.
        (_mixed_daybook_frame(prompt=task), prompt_offer, None, None),
        (
            _mixed_daybook_frame(prompt=task, caret=task.index(han)),
            _cell_offer(
                1,
                ((MIXED_PROMPT_ROW, MIXED_TASK_COL, mixed_text.visual(task)),),
                ((MIXED_PROMPT_ROW, han_column),),
            ),
            "daybook-prompt-caret-on-han",
            ("send_text", mixed_text.DAYBOOK_INSERT),
        ),
        (
            _mixed_daybook_frame(prompt=inserted),
            None,
            "daybook-prompt-text-inserted-at-click",
            ("send_key", "enter"),
        ),
        (_mixed_daybook_frame(prompt=inserted), None, None, None),
    )
    for index, (frame, cell_offer, milestone, action) in enumerate(steps):
        offer_id = 301 + index
        offer = (
            _offer("X", offer_id=offer_id, pad_menu=True)
            if cell_offer is None
            else replace(cell_offer, offer_id=offer_id)
        )
        sent_before = len(actions)
        progress = journey.after_present(offer, 9, frame, sender)
        assert progress == acceptance_runner.JourneyProgress(milestone), index
        assert actions[sent_before:] == (
            [] if action is None else [(*action, offer_id)]
        ), index

    added_frame = _mixed_daybook_frame(agenda=inserted)
    progress = journey.after_present(
        _cell_offer(400, ((10, 200, mixed_text.visual(inserted)),)),
        9,
        added_frame,
        sender,
    )
    # Adding the task hands on to File Explorer, which previews the sample
    # document and then the sample picture.
    assert progress == acceptance_runner.JourneyProgress("daybook-mixed-task-added")
    assert actions[-1] == ("send_key", "alt+2", 400)
    assert journey.stage == acceptance_runner.DESKTOP_ACCEPTANCE_DOCUMENT_FOCUS_STAGE
    assert journey._mixed_daybook_text == inserted


FEXPLORER_TABS_ID = 31_000
PICTURE_RECT = (104, 6, 176, 30)


def _picture_frame(
    *,
    table: tuple[int, int | None] | None = None,
    status: str | None = None,
    preview: bool = False,
    pictures: int = 0,
    selected_tab: int | None = None,
) -> RichScreenProjection:
    """File Explorer focused, with its Details and Preview tabs: the detail
    table while Details is selected, and PICTURES IMAGE claims over the
    preview once Preview is.  SELECTED_TAB overrides which tab is selected."""

    frame = _pointer_frame(
        FEXPLORER_BUTTON,
        table=None if preview else table,
        status=status,
        semantic_status=True,
        daybook_date=MIXED_WEEK_LATER,
    )
    tabs = _pad_tabset_claim(
        frame,
        labels=("Details", "Preview"),
        selected=(1 if preview else 0) if selected_tab is None else selected_tab,
        identity_base=FEXPLORER_TABS_ID,
        tile=acceptance_runner.FEXPLORER_DESKTOP_TILE,
    )
    left, top, right, bottom = PICTURE_RECT
    return replace(
        frame,
        semantic_tabset_claims=frame.semantic_tabset_claims + (tabs,),
        semantic_image_claims=tuple(
            acceptance_runner._SemanticImageClaim(
                1, 1, 40_000 + index, left, top + index, right, bottom,
                index + 1, ImageFit.CONTAIN, 255,
            )
            for index in range(pictures)
        ),
    )


def _picture_facts(offer_id: int, *, blocks: bool = False) -> TerminalDisplayOffer:
    """CELL saying what the picture is inside PICTURE_RECT, and with BLOCKS
    drawing its half blocks there too."""

    left, top, _right, _bottom = PICTURE_RECT
    placements = [(top + 2, left + 4, acceptance_runner.FEXPLORER_PICTURE_FACTS)]
    if blocks:
        placements.append((top + 3, left + 4, acceptance_runner.PICTURE_HALF_BLOCK * 8))
    return _cell_offer(offer_id, tuple(placements))


def _document_frame(*, viewport_row: int = 0, **changes) -> RichScreenProjection:
    """File Explorer's Preview tab carrying the sample document as one
    DOCUMENT over PICTURE_RECT, VIEWPORT_ROW rows into its first heading."""

    frame = _picture_frame(preview=True, **changes)
    left, top, right, bottom = PICTURE_RECT
    content = DocumentContent(
        1,
        DocumentFlag(0),
        (
            DocumentBlock(1, BlockKind.HEADING, acceptance_runner.FEXPLORER_DOCUMENT_HEADING,
                          level=1),
            DocumentBlock(2, BlockKind.PARAGRAPH, "Akashic is a library of Forth modules.",
                          rows_before=1),
        ),
        viewport_row,
    )
    return replace(
        frame,
        semantic_document_claims=(
            acceptance_runner._SemanticDocumentClaim(
                ControlIdentity(1, 1, 41_000), left, top, right, bottom, content,
            ),
        ),
    )


def _document_cell(offer_id: int) -> TerminalDisplayOffer:
    """CELL drawing the sample document's first heading in PICTURE_RECT."""

    left, top, _right, _bottom = PICTURE_RECT
    return _cell_offer(
        offer_id, ((top, left, acceptance_runner.FEXPLORER_DOCUMENT_HEADING),)
    )


def test_the_sample_document_is_the_one_previewed() -> None:
    assert akashic_tui.SAMPLE_DOCUMENT_NAME == acceptance_runner.FEXPLORER_DOCUMENT
    assert akashic_tui.SAMPLE_DOCUMENT.decode().startswith(
        "# " + acceptance_runner.FEXPLORER_DOCUMENT_HEADING + "\n"
    )


def test_document_journey_previews_the_sample_rich_then_goes_back_to_details() -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    journey.stage = acceptance_runner.DESKTOP_ACCEPTANCE_DOCUMENT_FOCUS_STAGE
    journey.frame_barrier = 450
    actions: list[tuple[str, str, int]] = []

    def sender(method, value, offer, generation):
        assert generation == 9
        actions.append((method, value, offer.offer_id))
        return "progress"

    key = FEXPLORER_DOCUMENT_ORDINAL + 1
    path = "/" + acceptance_runner.FEXPLORER_DOCUMENT
    steps = (
        # Still on Daybook: wait for Alt+2 to reach File Explorer.
        (_mixed_daybook_frame(agenda=mixed_text.DAYBOOK_ENTRY), None, None, None),
        (_picture_frame(table=(10, 11)), None, "fexplorer-focused-for-document",
         ("item_select", _table_value(key))),
        # Selected, but the status bar does not name it yet.
        (_picture_frame(table=(10, key)), None, None, None),
        (_picture_frame(table=(10, key), status=path), None, "fexplorer-document-selected",
         ("activate_tab", f"1,1,{FEXPLORER_TABS_ID + 2}")),
        # Preview shows CELL until the document is carried rich.
        (_picture_frame(status=path, preview=True), None, None, None),
        (_document_frame(status=path), _document_cell(1), "fexplorer-document-shown-rich",
         ("activate_tab", f"1,1,{FEXPLORER_TABS_ID + 1}")),
    )
    for index, (frame, cell_offer, milestone, action) in enumerate(steps):
        offer_id = 451 + index
        offer = (
            _offer("X", offer_id=offer_id, pad_menu=True)
            if cell_offer is None
            else replace(cell_offer, offer_id=offer_id)
        )
        sent_before = len(actions)
        progress = journey.after_present(offer, 9, frame, sender)
        assert progress == acceptance_runner.JourneyProgress(milestone), index
        assert actions[sent_before:] == (
            [] if action is None else [(*action, offer_id)]
        ), index
    assert journey.stage == acceptance_runner.DESKTOP_ACCEPTANCE_PICTURE_FOCUS_STAGE


@pytest.mark.parametrize(
    ("frame", "cell", "message"),
    (
        # A preview scrolled away from its first heading.
        (lambda: _document_frame(viewport_row=1), True, "first heading"),
        # The rich document with CELL beneath not drawing it.
        (lambda: _document_frame(), False, "CELL does not show"),
    ),
)
def test_document_journey_refuses_what_is_not_the_sample(frame, cell, message) -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    journey.stage = acceptance_runner.DESKTOP_ACCEPTANCE_DOCUMENT_PREVIEW_STAGE
    journey.frame_barrier = 450

    def sender(method, value, offer, generation):
        return "progress"

    offer = _document_cell(451) if cell else _offer("X", offer_id=451, pad_menu=True)
    with pytest.raises(PhysicalDesktopAcceptanceError, match=message):
        journey.after_present(offer, 9, frame(), sender)


def test_the_sample_picture_facts_are_its_own() -> None:
    sample = akashic_tui.SAMPLE_PICTURE
    width, height = (int.from_bytes(sample[at:at + 4], "big") for at in (4, 8))
    assert akashic_tui.SAMPLE_PICTURE_NAME == acceptance_runner.FEXPLORER_PICTURE
    assert acceptance_runner.FEXPLORER_PICTURE_FACTS == f"QOI, {width} \u00d7 {height}"


def test_picture_journey_previews_the_sample_rich_over_what_cell_says_it_is() -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    journey.stage = acceptance_runner.DESKTOP_ACCEPTANCE_PICTURE_FOCUS_STAGE
    journey.frame_barrier = 450
    actions: list[tuple[str, str, int]] = []

    def sender(method, value, offer, generation):
        assert generation == 9
        actions.append((method, value, offer.offer_id))
        return "progress"

    key = FEXPLORER_PICTURE_ORDINAL + 1
    path = "/" + acceptance_runner.FEXPLORER_PICTURE
    steps = (
        # Still on Daybook: wait for Alt+2 to reach File Explorer.
        (_mixed_daybook_frame(agenda=mixed_text.DAYBOOK_ENTRY), None, None, None),
        # The picture's row is below the rows shown: one detent toward it.
        (_picture_frame(table=(0, 11)), None, "fexplorer-scrolled-to-picture",
         ("item_scroll", _table_value(1))),
        (_picture_frame(table=(10, 11)), None, "fexplorer-focused-for-picture",
         ("item_select", _table_value(key))),
        # Selected, but the status bar does not name it yet.
        (_picture_frame(table=(10, key)), None, None, None),
        (_picture_frame(table=(10, key), status=path), None, "fexplorer-picture-selected",
         ("activate_tab", f"1,1,{FEXPLORER_TABS_ID + 2}")),
        # Preview shows CELL until the terminal holds the picture.
        (_picture_frame(status=path, preview=True), None, None, None),
        (_picture_frame(status=path, preview=True, pictures=1), _picture_facts(1),
         "fexplorer-picture-shown-rich", ("send_key", "alt+1")),
    )
    for index, (frame, cell_offer, milestone, action) in enumerate(steps):
        offer_id = 451 + index
        offer = (
            _offer("X", offer_id=offer_id, pad_menu=True)
            if cell_offer is None
            else replace(cell_offer, offer_id=offer_id)
        )
        sent_before = len(actions)
        progress = journey.after_present(offer, 9, frame, sender)
        assert progress == acceptance_runner.JourneyProgress(milestone), index
        assert actions[sent_before:] == (
            [] if action is None else [(*action, offer_id)]
        ), index
    assert journey.stage == acceptance_runner.DESKTOP_ACCEPTANCE_STYLED_FOCUS_STAGE
    assert journey._picture_shown


@pytest.mark.parametrize(
    ("stage", "frame", "cell", "message"),
    (
        # A picture row above the rows shown is scrolled back toward.
        (acceptance_runner.DESKTOP_ACCEPTANCE_PICTURE_FOCUS_STAGE,
         lambda: _picture_frame(table=(10, 3, 2)), None, None),
        (acceptance_runner.DESKTOP_ACCEPTANCE_PICTURE_SELECTED_STAGE,
         lambda: _pointer_frame(PAD_BUTTON, daybook_date=MIXED_WEEK_LATER), None,
         "lost focus"),
        (acceptance_runner.DESKTOP_ACCEPTANCE_PICTURE_SELECTED_STAGE,
         lambda: _picture_frame(table=(10, FEXPLORER_PICTURE_ORDINAL + 1),
                                status="/" + acceptance_runner.FEXPLORER_PICTURE,
                                selected_tab=1),
         None, "before it was activated"),
        (acceptance_runner.DESKTOP_ACCEPTANCE_PICTURE_PREVIEW_STAGE,
         lambda: _picture_frame(preview=True, pictures=2), "facts", "2 pictures"),
        # The rich picture with nothing beneath it saying what it is.
        (acceptance_runner.DESKTOP_ACCEPTANCE_PICTURE_PREVIEW_STAGE,
         lambda: _picture_frame(preview=True, pictures=1), None, "CELL does not show"),
        # CELL drawing the picture while it shows rich.
        (acceptance_runner.DESKTOP_ACCEPTANCE_PICTURE_PREVIEW_STAGE,
         lambda: _picture_frame(preview=True, pictures=1), "blocks", "draws the picture"),
    ),
)
def test_picture_journey_refuses_what_is_not_the_preview(stage, frame, cell, message) -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    journey.stage = stage
    journey.frame_barrier = 450
    actions: list[tuple[str, str]] = []

    def sender(method, value, offer, generation):
        actions.append((method, value))
        return "progress"

    offer = (_offer("X", offer_id=451, pad_menu=True) if cell is None
             else _picture_facts(451, blocks=cell == "blocks"))
    if message is None:
        journey.after_present(offer, 9, frame(), sender)
        assert actions == [("item_scroll", _table_value(-1))]
        return
    with pytest.raises(PhysicalDesktopAcceptanceError, match=message):
        journey.after_present(offer, 9, frame(), sender)


# Pad's editor while it shows notes.md or example.f, with their style runs.
def _styled_pad_frame(lines: tuple[str, ...], runs) -> RichScreenProjection:
    padded = lines + ("",) * (POINTER_VIEW_ROWS - len(lines))
    frame = _pointer_frame(
        PAD_BUTTON,
        pad=(0, (len(lines), 0), (0, 0)),
        daybook_date=MIXED_WEEK_LATER,
        pad_tabs=LARGE_PAD_TABS + ("/notes.md",),
        pad_lines=padded,
    )
    return replace(
        frame,
        semantic_collection_claims=tuple(
            replace(claim, style_runs=runs)
            if claim.identity.control_id == 20_000
            else claim
            for claim in frame.semantic_collection_claims
        ),
    )


def _pad_prompt_frame(typed: str) -> RichScreenProjection:
    """Pad's Open prompt over its tile, with Pad's menu, tabs, and text
    areas rich and inactive beneath it."""

    return _with_tile_prompt(
        _styled_pad_frame((styled_text.EXAMPLE_LINE,), ()),
        acceptance_runner.PAD_OPEN_PROMPT_MARKER,
        acceptance_runner.PAD_DESKTOP_TILE,
        acceptance_runner.PAD_MENU_SIGNATURE,
        typed,
        row=39,
    )


def _keyed(key: int, runs) -> tuple[tuple[int, int, int, int], ...]:
    return tuple((key, start, length, meaning) for start, length, meaning in runs)


def test_styled_text_journey_opens_markdown_and_follows_its_link() -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    journey.stage = acceptance_runner.DESKTOP_ACCEPTANCE_STYLED_FOCUS_STAGE
    journey.frame_barrier = 500
    journey._pointer_text_key = 15
    journey._pad_pointer_bounds = _pad_editor_bounds()
    journey._daybook_wheel_date = MIXED_WEEK_LATER
    journey._mixed_daybook_text = mixed_text.DAYBOOK_ENTRY
    journey._picture_shown = True
    actions: list[tuple[str, str, int]] = []

    def sender(method, value, offer, generation):
        assert generation == 9
        actions.append((method, value, offer.offer_id))
        return "progress"

    notes = _styled_pad_frame(
        (styled_text.NOTES_HEADING, styled_text.NOTES_LINE, ""),
        _keyed(1, styled_text.NOTES_HEADING_RUNS)
        + _keyed(2, styled_text.NOTES_LINE_RUNS),
    )
    example = _styled_pad_frame(
        (styled_text.EXAMPLE_LINE, "9 SQUARE .", ""),
        _keyed(1, styled_text.EXAMPLE_LINE_RUNS),
    )
    follow = styled_text.NOTES_LINE.index(styled_text.NOTES_LINK_WORD) + 2
    steps = (
        # Not Pad yet: wait for Alt+1 to reach it.
        (_mixed_daybook_frame(agenda=mixed_text.DAYBOOK_ENTRY), None, None, None),
        (
            _styled_pad_frame((styled_text.EXAMPLE_LINE,), ()),
            None,
            "pad-focused-for-link",
            ("send_key", "ctrl+o"),
        ),
        (
            _pad_prompt_frame(""),
            None,
            "pad-open-prompt-shown",
            ("send_text", styled_text.NOTES_PATH),
        ),
        (_pad_prompt_frame("/no"), None, None, None),
        (
            _pad_prompt_frame(styled_text.NOTES_PATH),
            None,
            "pad-notes-path-typed",
            ("send_key", "enter"),
        ),
        (_pad_prompt_frame(styled_text.NOTES_PATH), None, None, None),
        (
            notes,
            None,
            "pad-markdown-styled",
            ("text_follow", f"1,1,20000,2,{follow}"),
        ),
        # notes.md again: the FOLLOW has not been applied yet.
        (notes, None, None, None),
    )
    for index, (frame, cell_offer, milestone, action) in enumerate(steps):
        offer_id = 501 + index
        offer = (
            _offer("X", offer_id=offer_id, pad_menu=True)
            if cell_offer is None
            else replace(cell_offer, offer_id=offer_id)
        )
        sent_before = len(actions)
        progress = journey.after_present(offer, 9, frame, sender)
        assert progress == acceptance_runner.JourneyProgress(milestone), index
        assert actions[sent_before:] == (
            [] if action is None else [(*action, offer_id)]
        ), index

    progress = journey.after_present(
        _cell_offer(600, ((4, 10, styled_text.EXAMPLE_LINE),)), 9, example, sender
    )
    assert progress == acceptance_runner.JourneyProgress(
        "pad-link-followed-to-forth", True
    )
    assert journey.stage == acceptance_runner.DESKTOP_ACCEPTANCE_FINAL_STAGE
    # The final CELL gate names the focus the journey ends with, the Daybook
    # task, the Forth file the link opened, and what the rich picture is.
    assert journey.final_cell_markers == (
        acceptance_runner.PAD_FOCUS_MARKER,
        "SOUND LAB",
        MIXED_WEEK_LATER,
        mixed_text.visual(mixed_text.DAYBOOK_ENTRY),
        styled_text.EXAMPLE_LINE,
        acceptance_runner.FEXPLORER_PICTURE_FACTS,
    )
    assert journey.final_cell_markers[0] in journey._taskbar_line(example)


def test_styled_text_journey_refuses_missing_runs_and_leaked_semantics() -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    journey.stage = acceptance_runner.DESKTOP_ACCEPTANCE_STYLED_NOTES_STAGE
    journey.frame_barrier = 500
    journey._pad_pointer_bounds = _pad_editor_bounds()

    def sender(method, value, offer, generation):
        return "progress"

    unstyled = _styled_pad_frame(
        (styled_text.NOTES_HEADING, styled_text.NOTES_LINE, ""), ()
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="style runs"):
        journey.after_present(_offer("X", offer_id=501, pad_menu=True), 9, unstyled, sender)

    # A prompt that leaves Pad's editor active beneath it is refused.
    journey.stage = acceptance_runner.DESKTOP_ACCEPTANCE_STYLED_PATH_STAGE
    leaky = replace(_pad_prompt_frame(""), inactive_controls=frozenset())
    with pytest.raises(PhysicalDesktopAcceptanceError, match="beneath it active"):
        journey.after_present(_offer("X", offer_id=502, pad_menu=True), 9, leaky, sender)


@pytest.mark.parametrize(
    ("stage", "frame", "message"),
    (
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_MIXED_CLUSTER_PLACED_STAGE,
            lambda: _mixed_pad_frame((16, 2), (16, 3), mixed_text.PAD_TEXT),
            "combined accent",
        ),
        # Right stopped inside the combined accent.
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_MIXED_CLUSTER_RIGHT_STAGE,
            lambda: _mixed_pad_frame(
                (16, mixed_text.PAD_TEXT.index("e\u0301") + 1),
                (16, 7),
                mixed_text.PAD_TEXT,
            ),
            "both scalars",
        ),
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_MIXED_TYPED_STAGE,
            lambda: _mixed_pad_frame((16, 3), (16, 4), "Hx "),
            "diverged",
        ),
    ),
)
def test_mixed_text_journey_refuses_wrong_results(stage, frame, message) -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    journey.stage = stage
    journey.frame_barrier = 300
    journey._pointer_text_key = 15
    journey._pad_pointer_viewport = 12
    journey._pad_pointer_bounds = _pad_editor_bounds()
    journey._daybook_next_date = TEST_DAYBOOK_NEXT_DATE

    def sender(*_args):
        raise AssertionError("no input may be sent")

    with pytest.raises(PhysicalDesktopAcceptanceError, match=message):
        journey.after_present(
            _offer("X", offer_id=301, pad_menu=True), 9, frame(), sender
        )


RENAMED_FRAME = {"table": (3, 11), "status": "/notes.txt", "large": "notes.txt"}


def _also_inactive(projection: RichScreenProjection, identity: ControlIdentity):
    """PROJECTION with IDENTITY's control inactive too."""

    return replace(projection, inactive_controls=projection.inactive_controls | {identity})


@pytest.mark.parametrize(
    ("stage", "setup", "frame", "message"),
    (
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_LIST_WHEEL_STAGE,
            {"_pointer_list_first": 0},
            lambda: _pointer_frame(FEXPLORER_BUTTON, table=(1, None)),
            "exactly 3 rows",
        ),
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_PAD_OPENED_STAGE,
            {},
            lambda: _pointer_frame(PAD_BUTTON, pad=(0, (1, 0), (0, 0))),
            "append and select one Pad tab",
        ),
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_PAD_OPENED_STAGE,
            {},
            lambda: _pointer_frame(
                PAD_BUTTON,
                pad=(0, (1, 0), (0, 0)),
                pad_tabs=LARGE_PAD_TABS,
            ),
            "caret at the end",
        ),
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_PAD_WHEEL_STAGE,
            {"_pad_pointer_viewport": 12},
            lambda: _pointer_frame(
                PAD_BUTTON,
                pad=(9, (48, 61), (0, 0)),
                pad_tabs=LARGE_PAD_TABS,
            ),
            "caret kept in view",
        ),
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_PAD_WHEEL_STAGE,
            {"_pad_pointer_viewport": 12},
            lambda: _pointer_frame(
                PAD_BUTTON,
                pad=(10, (45, 61), (0, 0)),
                pad_tabs=LARGE_PAD_TABS,
            ),
            "exactly 3 lines",
        ),
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_PAD_EXTEND_STAGE,
            {"_pad_pointer_viewport": 12, "_pointer_text_key": 15},
            lambda: _pointer_frame(
                PAD_BUTTON,
                pad=(9, (15, 13), (0, 0)),
                pad_tabs=LARGE_PAD_TABS,
            ),
            "lost its anchor",
        ),
        # A readout one frame behind its caret fails where the caret moved.
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_PAD_WHEEL_STAGE,
            {"_pad_pointer_viewport": 12},
            lambda: _pointer_frame(
                PAD_BUTTON,
                pad=(9, (45, 61), (0, 0)),
                readout=(48, 62),
                pad_tabs=LARGE_PAD_TABS,
            ),
            "did not follow its caret",
        ),
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_PAD_EXTEND_STAGE,
            {"_pad_pointer_viewport": 12, "_pointer_text_key": 15},
            lambda: _pointer_frame(
                PAD_BUTTON,
                pad=(9, (15, 13), (15, 6)),
                readout=(15, 7),
                pad_tabs=LARGE_PAD_TABS,
            ),
            "did not follow its caret",
        ),
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_PAD_KEY_STAGE,
            {
                "_pad_pointer_viewport": 12,
                "_pointer_text_key": 15,
                "_daybook_next_date": TEST_DAYBOOK_NEXT_DATE,
            },
            lambda: _pointer_frame(
                PAD_BUTTON,
                pad=(9, (15, 14), (15, 6)),
                readout=(15, 15),
                pad_tabs=LARGE_PAD_TABS,
            ),
            "Right did not move",
        ),
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_DAYBOOK_WHEEL_STAGE,
            {
                "_pad_pointer_viewport": 12,
                "_pointer_text_key": 15,
                "_daybook_next_date": TEST_DAYBOOK_NEXT_DATE,
            },
            lambda: _pointer_frame(
                PAD_BUTTON,
                pad=(9, (15, 14), (0, 0)),
                readout=(15, 15),
                daybook_date="2026-09-04",
                pad_tabs=LARGE_PAD_TABS,
            ),
            "exactly 7 days",
        ),
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_RENAME_PROMPT_STAGE,
            {},
            lambda: _pointer_frame(FEXPLORER_BUTTON, table=(3, 11), prompt="large.txt.bak"),
            "exactly the selected file's name",
        ),
        # While the prompt shows, File Explorer stays rich but inactive.
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_RENAME_PROMPT_STAGE,
            {},
            lambda: replace(
                _pointer_frame(FEXPLORER_BUTTON, table=(3, 11), prompt="large.txt"),
                inactive_controls=frozenset(),
            ),
            "beneath it active",
        ),
        # The selection held more or less than the stem.
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_RENAME_TYPED_STAGE,
            {},
            lambda: _pointer_frame(FEXPLORER_BUTTON, table=(3, 11), prompt="noteslarge.txt"),
            "typing over the selected stem",
        ),
        # The prompt closed before the rename was typed.
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_RENAME_DRAGGED_STAGE,
            {},
            lambda: _pointer_frame(FEXPLORER_BUTTON, table=(3, 11), status="/large.txt"),
            "closed during the rename",
        ),
        # The rename lost the file's selection, or its notice means more
        # than a rename.
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_RENAMED_STAGE,
            {"_renamed": True},
            lambda: _pointer_frame(FEXPLORER_BUTTON, table=(3, None),
                                   status="/notes.txt", large="notes.txt"),
            "keep the renamed file selected",
        ),
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_RENAMED_STAGE,
            {},
            lambda: replace(
                _pointer_frame(FEXPLORER_BUTTON, **RENAMED_FRAME),
                semantic_dialog_claims=(_desk_notice("Renamed", StatusSeverity.WARNING),),
            ),
            "means WARNING, not NEUTRAL",
        ),
        # Delete must be destructive.
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_DELETE_ASKED_STAGE,
            {},
            lambda: _with_tile_question(
                _pointer_frame(FEXPLORER_BUTTON, **RENAMED_FRAME),
                acceptance_runner.FEXPLORER_DELETE_QUESTION,
                ((acceptance_runner.FEXPLORER_DELETE, ButtonFlag(0)),
                 (acceptance_runner.CONFIRM_CANCEL, ButtonFlag.DEFAULT | ButtonFlag.CANCEL)),
                acceptance_runner.FEXPLORER_DESKTOP_TILE,
                acceptance_runner.FEXPLORER_MENU_SIGNATURE,
            ),
            "is not destructive, or is the default",
        ),
        # While the question waits, it holds File Explorer alone: Pad, with
        # focus, stays active, and the question stays open.
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_DELETE_WAITING_STAGE,
            {},
            lambda: _also_inactive(
                _pointer_frame(PAD_BUTTON, question=True, **RENAMED_FRAME),
                ControlIdentity(1, 1, 20_000),
            ),
            "dialog made another applet inactive",
        ),
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_DELETE_WAITING_STAGE,
            {},
            lambda: _pointer_frame(PAD_BUTTON, **RENAMED_FRAME),
            "closed while it waited",
        ),
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_DELETE_CANCELLED_STAGE,
            {},
            lambda: _pointer_frame(FEXPLORER_BUTTON, table=(3, 11),
                                   status="/notes.txt", large="other.txt"),
            "deleted notes.txt",
        ),
        (
            acceptance_runner.DESKTOP_ACCEPTANCE_PAD_PLACE_STAGE,
            {"_pad_pointer_viewport": 12, "_pointer_text_key": 15},
            lambda: _pointer_frame(
                FEXPLORER_BUTTON,
                pad=(9, (15, 6), (0, 0)),
                pad_tabs=LARGE_PAD_TABS,
            ),
            "Pad lost focus",
        ),
    ),
)
def test_pointer_journey_refuses_wrong_results(stage, setup, frame, message) -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    journey.stage = stage
    journey._pad_tabset_before_pointer_open = acceptance_runner._tabset_state(
        acceptance_runner._canonical_pad_tabset_claim(_pointer_frame(FEXPLORER_BUTTON))
    )
    for name, value in setup.items():
        setattr(journey, name, value)

    def sender(*_args):
        raise AssertionError("a refused frame sent input")

    with pytest.raises(PhysicalDesktopAcceptanceError, match=message):
        journey.after_present(
            _offer("X", offer_id=5, pad_menu=True),
            9,
            frame(),
            sender,
        )


@pytest.mark.parametrize("stage,frame,message", (
    # The prompt must open holding the frequency the field shows.
    (acceptance_runner.DESKTOP_ACCEPTANCE_SOUNDLAB_PROMPT_STAGE,
     lambda: _soundlab_prompt(_soundlab_desktop_projection(), "441"),
     "opened holding '441'"),
    # Sound Lab stays inactive beneath its prompt.
    (acceptance_runner.DESKTOP_ACCEPTANCE_SOUNDLAB_PROMPT_STAGE,
     lambda: replace(_soundlab_prompt(_soundlab_desktop_projection(), "440"),
                     inactive_controls=frozenset()),
     "beneath it active"),
    # Its fields stay rich beneath it.
    (acceptance_runner.DESKTOP_ACCEPTANCE_SOUNDLAB_PROMPT_STAGE,
     lambda: replace(_soundlab_prompt(_soundlab_desktop_projection(), "440"),
                     semantic_field_claims=_soundlab_prompt(
                         _soundlab_desktop_projection(), "440").semantic_field_claims[1:]),
     "left its fields"),
    (acceptance_runner.DESKTOP_ACCEPTANCE_SOUNDLAB_VALUE_SELECTED_STAGE,
     lambda: _soundlab_desktop_projection(),
     "closed before its value was set"),
    (acceptance_runner.DESKTOP_ACCEPTANCE_SOUNDLAB_VALUE_TYPED_STAGE,
     lambda: _soundlab_prompt(_soundlab_desktop_projection(), "4408"),
     "typing over the selected value gave '4408'"),
    # The set value holds while Sound Lab renders.
    (acceptance_runner.DESKTOP_ACCEPTANCE_SOUNDLAB_RENDERED_STAGE,
     lambda: _soundlab_desktop_projection(frequency=440),
     "frequency changed while it rendered"),
))
def test_soundlab_prompt_refuses_wrong_results(stage, frame, message) -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    journey.stage = stage
    journey._soundlab_frequency_before = 440
    journey._soundlab_frequency = 880

    def sender(*_args):
        raise AssertionError("a refused frame sent input")

    with pytest.raises(PhysicalDesktopAcceptanceError, match=message):
        journey.after_present(_cell_offer(5, ((81, 187, "Frequency (40-2000 Hz): 440"),)),
                              9, frame(), sender)


def test_owed_click_release_precedes_any_other_input() -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    journey.stage = acceptance_runner.DESKTOP_ACCEPTANCE_SOUNDLAB_RENDERED_STAGE
    journey._soundlab_frequency = 880
    journey._soundlab_landmarks_before = acceptance_runner._soundlab_landmarks(
        _soundlab_desktop_projection(), (186, 42, 280, 83))
    # The exercised-state proof has its own test; this one follows the click
    # on File Explorer's taskbar button that starts the pointer journey.
    journey._require_exercised_state_survives = lambda _projection: None
    actions: list[tuple[str, str, int]] = []
    statuses = {
        "pointer_click": ["release_owed"],
        "pointer_release": ["backpressured", "backpressured", "progress"],
        "item_scroll": ["progress"],
    }

    def sender(method, value, offer, generation):
        actions.append((method, value, offer.offer_id))
        return statuses[method].pop(0)

    restored = _offer("X", offer_id=1, pad_menu=True)
    progress = journey.after_present(
        restored,
        9,
        _soundlab_desktop_projection(frequency=880),
        sender,
    )
    assert progress.milestone == "soundlab-rerendered"
    assert (
        journey.stage == acceptance_runner.DESKTOP_ACCEPTANCE_FEXPLORER_CLICKED_STAGE
    )
    assert journey.has_pending_input
    # With no newer frame the release retries against the same frame.
    assert journey.retry_pending_current(restored, 9, sender)
    assert journey.has_pending_input
    focused = _pointer_frame(FEXPLORER_BUTTON, table=(0, None))
    # A newer frame still waits while the release stays backpressured.
    assert journey.after_present(
        _offer("X", offer_id=2, pad_menu=True),
        9,
        focused,
        sender,
    ) == acceptance_runner.JourneyProgress()
    progress = journey.after_present(
        _offer("X", offer_id=3, pad_menu=True),
        9,
        focused,
        sender,
    )
    assert progress.milestone == "fexplorer-taskbar-clicked"
    assert not journey.has_pending_input
    click = f"{TEST_TASKBAR.index(acceptance_runner.FEXPLORER_TASKBAR_BUTTON) + 1},83"
    assert actions == [
        ("pointer_click", click, 1),
        ("pointer_release", click, 1),
        ("pointer_release", click, 2),
        ("pointer_release", click, 3),
        ("item_scroll", _table_value(1), 3),
    ]

    other = DesktopAcceptanceJourney(("READY",), soundlab=True)
    other.stage = acceptance_runner.DESKTOP_ACCEPTANCE_FEXPLORER_CLICKED_STAGE
    with pytest.raises(PhysicalDesktopAcceptanceError, match="cannot owe"):
        other.after_present(
            _offer("X", offer_id=1, pad_menu=True),
            9,
            focused,
            lambda *_args: "release_owed",
        )


def test_file_explorer_task_waits_for_soundlab_notice_to_end() -> None:
    """The render's notice ends in a frame that gives every control a new
    identity, and the guest drops a press it reads after that frame, so the
    press on File Explorer's task waits until no notice shows."""

    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    journey.stage = acceptance_runner.DESKTOP_ACCEPTANCE_SOUNDLAB_RENDERED_STAGE
    journey._soundlab_frequency = 880
    journey._soundlab_landmarks_before = acceptance_runner._soundlab_landmarks(
        _soundlab_desktop_projection(), (186, 42, 280, 83))
    journey._require_exercised_state_survives = lambda _projection: None
    sent = []

    def sender(method, value, offer, generation):
        sent.append(method)
        return "progress"

    rendered = _soundlab_desktop_projection(frequency=880)
    noticed = replace(rendered, semantic_dialog_claims=rendered.semantic_dialog_claims
                      + (_desk_notice("Signal rendered and analyzed"),))
    progress = journey.after_present(_offer("X", offer_id=1, pad_menu=True), 9, noticed, sender)
    assert progress == acceptance_runner.JourneyProgress()
    assert sent == [] and "notice" in journey.waiting
    progress = journey.after_present(_offer("X", offer_id=2, pad_menu=True), 9, rendered, sender)
    assert progress.milestone == "soundlab-rerendered"
    assert sent == ["pointer_click"]


def test_owed_drag_finishes_its_move_and_release_before_other_input() -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    journey.stage = acceptance_runner.DESKTOP_ACCEPTANCE_RENAME_PROMPT_STAGE
    actions: list[tuple[str, str, int]] = []
    statuses = {
        "pointer_drag": ["drag_owed"],
        "pointer_drag_rest": ["backpressured", "release_owed"],
        "pointer_release": ["progress"],
        "text_place": ["progress"],
    }

    def sender(method, value, offer, generation):
        actions.append((method, value, offer.offer_id))
        return statuses[method].pop(0)

    prompt = _pointer_frame(FEXPLORER_BUTTON, table=(3, 11), prompt="large.txt")
    first = _offer("X", offer_id=1, pad_menu=True)
    # A raw drag over residual cells whose move and release the terminal
    # could not take yet.
    journey._send("pointer_drag", "102,40,107,40", journey.stage, first, 9, sender)
    assert journey.has_pending_input
    # The move and release retry against the same frame; once the move is
    # in, only the release is owed.
    assert journey.retry_pending_current(first, 9, sender)
    assert journey.retry_pending_current(first, 9, sender)
    assert journey.has_pending_input
    # The next frame finishes the release before the stage sends its own input.
    progress = journey.after_present(
        _offer("X", offer_id=2, pad_menu=True),
        9,
        prompt,
        sender,
    )
    assert progress.milestone == "fexplorer-rename-prompt-opened"
    assert not journey.has_pending_input
    assert actions == [
        ("pointer_drag", "102,40,107,40", 1),
        ("pointer_drag_rest", "107,40", 1),
        ("pointer_drag_rest", "107,40", 1),
        ("pointer_release", "107,40", 2),
        ("text_place", f"1,1,{PROMPT_CONTROL_ID},0,0", 2),
    ]


class _PointerClient:
    def __init__(self, *statuses: str):
        self.statuses = list(statuses)
        self.requests: list[tuple[str, dict]] = []

    def request(self, method, **params):
        self.requests.append((method, params))
        status = self.statuses.pop(0)
        return {
            "status": status,
            "accepted_events": 1 if status == "progress" else 0,
        }


def test_pointer_input_sends_raw_gestures_only_at_proven_residual_cells() -> None:
    offer = _offer("READY", offer_id=7, pad_menu=True)
    barrier = RegionOcclusion(1, 1, 1, PixelRect(0, 0, 2800, 1680))
    display_state, display_ack = _acknowledged_hit_state(offer, barrier)
    common = {
        "generation": 9,
        "display_offer_id": 7,
        "display_scope": acceptance_runner.display_scope_to_wire(offer.scope),
        "x": 16,
        "y": 83,
        "modifiers": 0,
        "wheel_x": 0,
    }

    def send(client, method, value, **geometry):
        return acceptance_runner._request_acceptance_input(
            client,
            method,
            value,
            offer,
            9,
            display_state=display_state,
            display_ack=display_ack,
            **geometry,
        )

    client = _PointerClient("progress", "progress")
    status, evidence = send(
        client, "pointer_click", "16,83", cell_width=10, cell_height=20
    )
    assert status == "progress"
    assert client.requests == [
        ("send_pointer", dict(common, buttons=1, kind=2, wheel_y=0)),
        ("send_pointer", dict(common, buttons=0, kind=3, wheel_y=0)),
    ]
    assert evidence == AcceptedInputEvidence(
        "send_pointer",
        "pointer_click 16,83",
        7,
        9,
        common["display_scope"],
        {
            "kind": "RESIDUAL",
            "cell": [16, 83],
            "pixel": [165, 1670],
            "events": ["press", "release"],
        },
    )

    # A backpressured press sends nothing more; a backpressured release is
    # owed, because the guest has seen its press.
    client = _PointerClient("backpressured")
    assert send(
        client, "pointer_click", "16,83", cell_width=10, cell_height=20
    ) == ("backpressured", None)
    assert len(client.requests) == 1
    client = _PointerClient("progress", "backpressured")
    status, evidence = send(
        client, "pointer_click", "16,83", cell_width=10, cell_height=20
    )
    assert status == "release_owed"
    assert evidence.semantic_target["events"] == ["press"]

    # A drag is a press, one move with the button held, and a release.
    client = _PointerClient("progress", "progress", "progress")
    status, evidence = send(
        client, "pointer_drag", "14,83,16,83", cell_width=10, cell_height=20
    )
    assert status == "progress"
    assert client.requests == [
        ("send_pointer", dict(common, x=14, buttons=1, kind=2, wheel_y=0)),
        ("send_pointer", dict(common, buttons=1, kind=1, wheel_y=0)),
        ("send_pointer", dict(common, buttons=0, kind=3, wheel_y=0)),
    ]
    assert evidence.semantic_target == {
        "kind": "RESIDUAL",
        "cell": [16, 83],
        "pixel": [165, 1670],
        "events": ["press", "move", "release"],
        "start_cell": [14, 83],
        "start_pixel": [145, 1670],
    }
    # After its press the rest of a drag is owed.
    client = _PointerClient("progress", "backpressured")
    status, evidence = send(
        client, "pointer_drag", "14,83,16,83", cell_width=10, cell_height=20
    )
    assert status == "drag_owed"
    assert evidence.semantic_target["events"] == ["press"]
    client = _PointerClient("progress", "progress", "backpressured")
    status, _evidence = send(
        client, "pointer_drag", "14,83,16,83", cell_width=10, cell_height=20
    )
    assert status == "release_owed"
    client = _PointerClient("progress", "backpressured")
    status, _evidence = send(
        client, "pointer_drag_rest", "16,83", cell_width=10, cell_height=20
    )
    assert status == "release_owed"
    assert client.requests[0] == (
        "send_pointer",
        dict(common, buttons=1, kind=1, wheel_y=0),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="does not move"):
        send(
            _PointerClient(),
            "pointer_drag",
            "16,83,16,83",
            cell_width=10,
            cell_height=20,
        )

    client = _PointerClient("progress")
    status, evidence = send(
        client, "pointer_wheel", "16,83,1", cell_width=10, cell_height=20
    )
    assert status == "progress"
    assert client.requests == [
        ("send_pointer", dict(common, buttons=0, kind=4, wheel_y=1)),
    ]
    assert evidence.semantic_target["wheel_y"] == 1

    with pytest.raises(PhysicalDesktopAcceptanceError, match="cell geometry"):
        send(_PointerClient(), "pointer_click", "16,83")
    with pytest.raises(PhysicalDesktopAcceptanceError, match="noncanonical"):
        send(
            _PointerClient(),
            "pointer_click",
            "16,083",
            cell_width=10,
            cell_height=20,
        )
    covered_state, covered_ack = _acknowledged_hit_state(
        offer,
        barrier,
        ControlSurface(1, 1, 5, PixelRect(0, 1660, 2800, 1680)),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="not residual"):
        acceptance_runner._request_acceptance_input(
            _PointerClient(),
            "pointer_click",
            "16,83",
            offer,
            9,
            display_state=covered_state,
            display_ack=covered_ack,
            cell_width=10,
            cell_height=20,
        )


def _fixture_text_target(control_id: int = 20_000) -> TextHitTarget:
    """Pad's editor painted at 10x20 cells from pixel (40, 60), view row 3."""

    return TextHitTarget(
        ControlIdentity(1, 1, control_id),
        ControlKind.TEXT_AREA,
        PixelRect(40, 60, 650, 780),
        40,
        60,
        610,
        720,
        7,
        3,
        0,
        POINTER_VIEW_ROWS,
        61,
        rows=tuple((line, line + 1, "x" * 61) for line in range(3, 39)),
    )


def test_text_events_take_positions_from_the_viewer_layout() -> None:
    offer = _offer("READY", offer_id=7, pad_menu=True)
    target = _fixture_text_target()
    display_state, display_ack = _acknowledged_hit_state(offer, target)
    common = {
        "generation": 9,
        "display_offer_id": 7,
        "display_scope": acceptance_runner.display_scope_to_wire(offer.scope),
        "owner_id": 1,
        "owner_generation": 1,
        "control_id": 20_000,
        "modifiers": 0,
    }

    def send(method, value, state=display_state, ack=display_ack):
        client = _PointerClient("progress")
        status, evidence = acceptance_runner._request_acceptance_input(
            client,
            method,
            value,
            offer,
            9,
            display_state=state,
            display_ack=ack,
            cell_width=10,
            cell_height=20,
        )
        assert status == "progress"
        return client.requests, evidence

    requests, evidence = send("text_place", "1,1,20000,11,6")
    assert requests == [
        (
            "send_text_event",
            dict(
                common,
                event_kind=2,
                content_revision=7,
                item_key=11,
                scalar_offset=6,
            ),
        )
    ]
    # Line 10 is the view's eighth row (y 200-219); offset 6 is x 100-109.
    assert evidence.semantic_target == {
        "kind": "TEXT_AREA",
        "owner_id": 1,
        "owner_generation": 1,
        "control_id": 20_000,
        "content_revision": 7,
        "pixel": [102, 205],
        "position": [11, 6],
        "event_kind": "PLACE",
    }
    requests, evidence = send("text_extend", "1,1,20000,11,13")
    assert requests[0][1]["event_kind"] == 3
    assert evidence.semantic_target["pixel"] == [172, 205]
    requests, evidence = send("text_scroll", "1,1,20000,1")
    assert requests == [
        (
            "send_text_event",
            dict(common, event_kind=4, wheel_x=0, wheel_y=1),
        )
    ]
    assert evidence.semantic_target["event_kind"] == "SCROLL"

    with pytest.raises(PhysicalDesktopAcceptanceError, match="no enabled TEXT_AREA"):
        send("text_place", "1,1,20001,11,6")
    # A TEXT_GRID beside the editor supports SCROLL and selectable-cell PLACE.
    grid = TextHitTarget(
        ControlIdentity(1, 1, 20_001),
        ControlKind.TEXT_GRID,
        PixelRect(700, 60, 1000, 400),
        700,
        60,
        300,
        340,
        5,
        0,
        0,
        8,
        7,
        cells=((2, 0, 1, 1, 10, True), (2, 1, 1, 1, 20, False)),
    )
    grid_state, grid_ack = _acknowledged_hit_state(offer, target, grid)
    requests, evidence = send("text_scroll", "1,1,20001,1", grid_state, grid_ack)
    assert requests == [
        (
            "send_text_event",
            dict(common, control_id=20_001, event_kind=4, wheel_x=0, wheel_y=1),
        )
    ]
    assert evidence.semantic_target["kind"] == "TEXT_GRID"
    requests, evidence = send("text_place", "1,1,20001,10,0", grid_state, grid_ack)
    assert requests == [
        ("send_text_event", dict(common, control_id=20_001, event_kind=2,
                                 content_revision=5, item_key=10, scalar_offset=0))
    ]
    assert evidence.semantic_target["kind"] == "TEXT_GRID"
    assert evidence.semantic_target["position"] == [10, 0]
    # Headers, absent items, and positions inside a scalar are not Grid targets.
    for position in ("20,0", "2,0", "10,1"):
        with pytest.raises(PhysicalDesktopAcceptanceError, match="not painted"):
            send("text_place", f"1,1,20001,{position}", grid_state, grid_ack)
    for method in ("text_extend", "text_follow"):
        with pytest.raises(PhysicalDesktopAcceptanceError, match="no enabled TEXT_AREA"):
            send(method, "1,1,20001,10,0", grid_state, grid_ack)
    # A popup painted above the row hides the position from the pointer.
    covered_state, covered_ack = _acknowledged_hit_state(
        offer,
        target,
        ControlSurface(1, 1, 9, PixelRect(0, 200, 2800, 220)),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="not painted"):
        send("text_place", "1,1,20000,11,6", covered_state, covered_ack)


def test_soundlab_product_gate_requires_exact_ordinary_instrument_family() -> None:
    launcher = _desk_launcher_projection("Sound Lab")
    acceptance_runner._require_desk_launcher_selection(launcher, "Sound Lab")
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="expected visible selection 'Streams'",
    ):
        acceptance_runner._require_desk_launcher_selection(launcher, "Streams")
    # The launcher lists the canonical catalog exactly, in order.
    reordered = replace(
        launcher,
        semantic_item_view_claims=(
            _desk_launcher_claim(
                "Sound Lab",
                tuple(reversed(acceptance_runner.DESKTOP_LAUNCHER_TITLES)),
            ),
        ),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="launcher lists"):
        acceptance_runner._require_desk_launcher_selection(reordered, "Sound Lab")

    projection = _soundlab_desktop_projection()
    acceptance_runner._require_soundlab_desktop_semantics(projection)

    without_readout = replace(
        projection,
        instrument_claims=projection.instrument_claims[1:],
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="8 READOUT, 2 METER, and 3 STATUS",
    ):
        acceptance_runner._require_soundlab_desktop_semantics(without_readout)

    without_soundlab_menu = replace(
        projection,
        menu_bar_count=projection.menu_bar_count - 1,
        menu_signatures=projection.menu_signatures[:-1],
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="Sound Lab.*missing-or-duplicated",
    ):
        acceptance_runner._require_soundlab_desktop_semantics(
            without_soundlab_menu
        )

    first_claim = projection.instrument_claims[0]
    outside_soundlab = replace(
        projection,
        instrument_claims=(
            replace(first_claim, left=10, right=11),
            *projection.instrument_claims[1:],
        ),
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="outside-tile-5",
    ):
        acceptance_runner._require_soundlab_desktop_semantics(outside_soundlab)


@pytest.mark.parametrize("change,message", (
    ("base", "not one dialog around its list"),
    ("no-shell", "without the shell"),
    ("active", "controls beneath it active"),
))
def test_canonical_launcher_needs_the_shells_modal_scope(change, message) -> None:
    """Desk's launcher crosses the divider between two tiles; the journey
    still requires it in the shell's frame, a modal scope over everything
    beneath it."""

    def sender(*_args):
        raise AssertionError("no input may be sent")

    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    journey.stage = acceptance_runner.DESKTOP_ACCEPTANCE_LAUNCHER_OPEN_STAGE
    projection = _desk_launcher_projection("Akashic Pad", modal=change != "base")
    if change == "no-shell":
        projection = replace(projection, semantic_pane_claims=(), semantic_taskbar_claims=())
    elif change == "active":
        projection = replace(projection, inactive_controls=frozenset())
    with pytest.raises(PhysicalDesktopAcceptanceError, match=message):
        journey.after_present(_offer("X", offer_id=20, pad_menu=True), 9, projection, sender)


def test_pad_edit_marker_and_revision_must_share_one_matched_text_area_root() -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    actions = []

    def sender(method, value, offer, generation):
        actions.append((method, value, offer.offer_id, generation))
        return "progress"

    journey.after_present(
        _offer("X", offer_id=1, pad_menu=True),
        9,
        _projection("READY"),
        sender,
    )
    journey.after_present(
        _offer("X", offer_id=2, pad_menu=True),
        9,
        _projection(PAD_FOCUS_MARKER),
        sender,
    )
    journey.after_present(
        _offer("X", offer_id=3, pad_menu=True, file_open=True),
        9,
        _projection(PAD_FOCUS_MARKER),
        sender,
    )
    journey.after_present(
        _offer("X", offer_id=4, pad_menu=True),
        9,
        _projection(PAD_FOCUS_MARKER),
        sender,
    )
    assert journey.stage == 4
    assert len(journey._pad_area_before_edit or ()) == 2

    split_evidence = _projection(PAD_FOCUS_MARKER + PAD_ACCEPTANCE_TEXT)
    split_evidence = replace(
        split_evidence,
        semantic_collection_claims=tuple(
            replace(claim, content_revision=1)
            if claim.identity.control_id == 20_000
            else replace(claim, content_revision=2)
            if claim.identity.control_id == 20_002
            else claim
            for claim in split_evidence.semantic_collection_claims
        ),
    )
    progress = journey.after_present(
        _offer("X", offer_id=5, pad_menu=True),
        9,
        split_evidence,
        sender,
    )

    assert progress.milestone is None
    assert not progress.complete
    assert journey.stage == 4
    assert actions[-1] == ("send_text", PAD_ACCEPTANCE_TEXT, 4, 9)


def test_journey_rejects_multiple_initial_pad_tabs() -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    projection = _projection("READY")
    projection = replace(
        projection,
        semantic_tabset_claims=(
            _pad_tabset_claim(
                projection,
                labels=("Untitled", "Already open"),
                selected=0,
            ),
        ),
    )

    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="exactly one ordinary buffer tab",
    ):
        journey.after_present(
            _offer("X", offer_id=1, pad_menu=True),
            9,
            projection,
            lambda *_args: "progress",
        )


def test_journey_activates_pad_menu_when_initial_frame_is_already_focused(
) -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    actions = []

    def sender(method, value, offer, generation):
        actions.append((method, value, offer.offer_id, generation))
        return "progress"

    initial = _offer("X", offer_id=1, pad_menu=True)
    progress = journey.after_present(
        initial,
        9,
        _projection("READY" + PAD_FOCUS_MARKER),
        sender,
    )

    assert progress.milestone == "desk-complete"
    assert journey.stage == 2
    assert actions == [
        (
            "activate_pad_file_menu",
            acceptance_runner.PAD_FILE_MENU_EVIDENCE,
            1,
            9,
        )
    ]

    menu_open = _offer("X", offer_id=2, pad_menu=True, file_open=True)
    progress = journey.after_present(
        menu_open,
        9,
        _projection(PAD_FOCUS_MARKER),
        sender,
    )
    assert progress.milestone == "pad-file-menu-open"
    assert journey.stage == 3
    assert actions[-1] == ("send_key", "escape", 2, 9)


def test_journey_mutation_markers_are_distinct_single_scalars() -> None:
    assert len(PAD_ACCEPTANCE_TEXT) == 1
    assert len(DAYBOOK_ACCEPTANCE_TASK) == 1
    assert PAD_ACCEPTANCE_TEXT != DAYBOOK_ACCEPTANCE_TASK
    assert PAD_ACCEPTANCE_TEXT.isprintable()
    assert DAYBOOK_ACCEPTANCE_TASK.isprintable()


def test_journey_never_routes_input_from_background_popup_or_prompt() -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    calls = []

    def sender(method, value, offer, generation):
        calls.append((method, value, offer.offer_id, generation))
        return "progress"

    journey.after_present(
        _offer("X", offer_id=1, pad_menu=True),
        4,
        _projection("READY"),
        sender,
    )
    journey.after_present(
        _offer("X", offer_id=2, pad_menu=True),
        4,
        _projection(PAD_FOCUS_MARKER),
        sender,
    )
    background_popup = _offer(
        "X",
        offer_id=3,
        pad_menu=True,
        file_open=True,
    )
    journey.after_present(
        background_popup,
        4,
        _projection("Pad popup without Desk focus"),
        sender,
    )
    assert journey.stage == 2
    assert len(calls) == 2

    journey.after_present(
        _offer("X", offer_id=4, pad_menu=True, file_open=True),
        4,
        _projection(PAD_FOCUS_MARKER),
        sender,
    )
    journey.after_present(
        _offer("X", offer_id=5, pad_menu=True),
        4,
        _projection(PAD_FOCUS_MARKER),
        sender,
    )
    journey.after_present(
        _offer("X", offer_id=6, pad_menu=True),
        4,
        _projection(PAD_FOCUS_MARKER + PAD_ACCEPTANCE_TEXT),
        sender,
    )
    journey.after_present(
        _offer("X", offer_id=7, pad_menu=True),
        4,
        _projection(DAYBOOK_FOCUS_MARKER),
        sender,
    )
    assert journey.stage == 6

    journey.after_present(
        _offer("X", offer_id=8, pad_menu=True),
        4,
        _daybook_prompt_projection(focused=False),
        sender,
    )
    assert journey.stage == 6
    assert len(calls) == 6
    journey.after_present(
        _offer("X", offer_id=9, pad_menu=True),
        4,
        _daybook_prompt_projection(),
        sender,
    )
    assert journey.stage == 7
    assert calls[-1][:3] == ("send_text", DAYBOOK_ACCEPTANCE_TASK, 9)


def test_journey_cannot_cross_session_lineage() -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    calls = []

    def sender(method, value, offer, generation):
        calls.append((method, value, offer.offer_id, generation))
        return "progress"

    initial = _offer("X", offer_id=1, pad_menu=True)
    journey.after_present(initial, 4, _projection("READY"), sender)
    next_offer = _offer("X", offer_id=2, pad_menu=True)
    drifted = replace(
        next_offer,
        scope=replace(next_offer.scope, session_id=2),
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="session lineage"):
        journey.after_present(
            drifted,
            4,
            _projection(PAD_FOCUS_MARKER),
            sender,
        )
    assert calls == [("send_key", "alt+1", 1, 4)]


def test_journey_rejects_preexisting_mutation_markers() -> None:
    def sender(_method, _value, _offer, _generation):
        return "progress"

    pad = DesktopAcceptanceJourney(("READY",), soundlab=True)
    pad.after_present(
        _offer("X", offer_id=1, pad_menu=True),
        1,
        _projection("READY"),
        sender,
    )
    pad.after_present(
        _offer("X", offer_id=2, pad_menu=True),
        1,
        _projection(PAD_FOCUS_MARKER),
        sender,
    )
    pad.after_present(
        _offer("X", offer_id=3, pad_menu=True, file_open=True),
        1,
        _projection(PAD_FOCUS_MARKER),
        sender,
    )
    with pytest.raises(PhysicalDesktopAcceptanceError, match="Pad acceptance"):
        pad.after_present(
            _offer("X", offer_id=4, pad_menu=True),
            1,
            _projection(PAD_FOCUS_MARKER + PAD_ACCEPTANCE_TEXT),
            sender,
        )

    daybook = DesktopAcceptanceJourney(("READY",), soundlab=True)
    daybook.after_present(
        _offer("X", offer_id=1, pad_menu=True),
        1,
        _projection("READY"),
        sender,
    )
    daybook.after_present(
        _offer("X", offer_id=2, pad_menu=True),
        1,
        _projection(PAD_FOCUS_MARKER),
        sender,
    )
    daybook.after_present(
        _offer("X", offer_id=3, pad_menu=True, file_open=True),
        1,
        _projection(PAD_FOCUS_MARKER),
        sender,
    )
    daybook.after_present(
        _offer("X", offer_id=4, pad_menu=True),
        1,
        _projection(PAD_FOCUS_MARKER),
        sender,
    )
    daybook.after_present(
        _offer("X", offer_id=5, pad_menu=True),
        1,
        _projection(PAD_FOCUS_MARKER + PAD_ACCEPTANCE_TEXT),
        sender,
    )
    daybook.after_present(
        _offer("X", offer_id=6, pad_menu=True),
        1,
        _projection(DAYBOOK_FOCUS_MARKER),
        sender,
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError, match="Daybook acceptance"
    ):
        daybook.after_present(
            _offer("X", offer_id=7, pad_menu=True),
            1,
            _daybook_prompt_projection(task_visible=True),
            sender,
        )


def test_backpressured_action_retries_against_same_acknowledged_frame() -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    statuses = iter(("backpressured", "progress", "progress"))
    calls = []

    def sender(method, value, offer, generation):
        calls.append((method, value, offer.offer_id))
        return next(statuses)

    first = _offer("X", offer_id=1, pad_menu=True)
    journey.after_present(first, 4, _projection("READY"), sender)
    assert journey.stage == 0
    journey.after_present(first, 4, _projection("READY"), sender)
    assert calls == [("send_key", "alt+1", 1)]

    assert journey.has_pending_input
    newer = _offer("X", offer_id=2, pad_menu=True)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="cannot leave"):
        journey.retry_pending_current(newer, 4, sender)
    assert calls == [("send_key", "alt+1", 1)]
    assert journey.retry_pending_current(first, 4, sender)
    assert journey.stage == 1
    assert not journey.has_pending_input
    assert calls[-1] == ("send_key", "alt+1", 1)

    second = _offer("X", offer_id=2, pad_menu=True)
    journey.after_present(second, 4, _projection(PAD_FOCUS_MARKER), sender)
    assert journey.stage == 2
    assert calls[-1] == (
        "activate_pad_file_menu",
        acceptance_runner.PAD_FILE_MENU_EVIDENCE,
        2,
    )


def test_backpressured_file_activation_reauthorizes_from_qualifying_new_frame(
) -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    activation_statuses = iter(("backpressured", "progress"))
    calls = []
    requests = []
    accepted = []

    def sender(method, value, offer, generation):
        calls.append((method, value, offer.offer_id, generation))
        if method == "activate_pad_file_menu":
            response_status = next(activation_statuses)
            target = _pad_file_target(offer)
            display_state, display_ack = _acknowledged_hit_state(
                offer,
                target,
                generation=generation,
            )

            class Client:
                def request(self, rpc_method, **params):
                    requests.append((offer.offer_id, rpc_method, params))
                    return {
                        "status": response_status,
                        "accepted_events": (
                            1 if response_status == "progress" else 0
                        ),
                    }

            status, evidence = acceptance_runner._request_acceptance_input(
                Client(),
                method,
                value,
                offer,
                generation,
                display_state=display_state,
                display_ack=display_ack,
            )
            if evidence is not None:
                accepted.append(evidence)
            return status
        return "progress"

    initial = _offer("X", offer_id=1, pad_menu=True)
    journey.after_present(initial, 4, _projection("READY"), sender)
    source = _offer("X", offer_id=2, pad_menu=True)
    progress = journey.after_present(
        source,
        4,
        _projection(PAD_FOCUS_MARKER),
        sender,
    )
    assert progress.milestone == "pad-file-menu-activation-source"
    assert journey.has_pending_input

    drifted = _offer("X", offer_id=3, pad_menu=True)
    progress = journey.after_present(
        drifted,
        4,
        _projection("Pad no longer focused"),
        sender,
    )
    assert progress.milestone is None
    assert journey.stage == 1
    assert not journey.has_pending_input
    assert not journey.retry_pending_current(source, 4, sender)

    replacement_source = _offer("X", offer_id=4, pad_menu=True)
    progress = journey.after_present(
        replacement_source,
        4,
        _projection(PAD_FOCUS_MARKER),
        sender,
    )
    assert progress.milestone == "pad-file-menu-activation-source"
    assert journey.stage == 2
    assert [call[2] for call in calls if call[0].startswith("activate")] == [
        source.offer_id,
        replacement_source.offer_id,
    ]
    assert [request[0] for request in requests] == [
        source.offer_id,
        replacement_source.offer_id,
    ]
    assert [request[1] for request in requests] == [
        "send_control_event",
        "send_control_event",
    ]
    assert len(accepted) == 1
    assert accepted[0].offer_id == replacement_source.offer_id
    assert accepted[0].generation == 4
    assert accepted[0].scope == acceptance_runner.display_scope_to_wire(
        replacement_source.scope
    )
    assert accepted[0].semantic_target is not None
    assert accepted[0].semantic_target["control_id"] == (
        _pad_file_target(replacement_source).identity.control_id
    )


def test_connect_rejects_a_socket_owned_by_another_server_process(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    clients = []

    class Client:
        def __init__(self, socket_path, timeout):
            self.socket_path = socket_path
            self.timeout = timeout
            self.closed = False
            clients.append(self)

        def connect(self):
            return None

        def close(self):
            self.closed = True

    monkeypatch.setattr(acceptance_runner, "SessionClient", Client)
    monkeypatch.setattr(
        acceptance_runner,
        "_connected_peer",
        lambda _client: (111, os.getuid()),
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="process 111, not the launched server process 222",
    ):
        acceptance_runner._connect(
            "/tmp/stale-session.sock",
            time.monotonic() + 1.0,
            222,
        )
    assert len(clients) == 1
    assert clients[0].timeout == acceptance_runner.SESSION_REQUEST_TIMEOUT_SECONDS
    assert clients[0].closed


def test_connect_takes_an_outside_session_of_this_account_only(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    clients = []

    class Client:
        def __init__(self, socket_path, timeout):
            self.closed = False
            clients.append(self)

        def connect(self):
            return None

        def close(self):
            self.closed = True

    monkeypatch.setattr(acceptance_runner, "SessionClient", Client)
    monkeypatch.setattr(
        acceptance_runner, "_connected_peer", lambda _client: (333, os.getuid())
    )
    client = acceptance_runner._connect(
        "/tmp/outside-session.sock", time.monotonic() + 1.0, None
    )
    assert client is clients[-1] and not client.closed

    monkeypatch.setattr(
        acceptance_runner, "_connected_peer", lambda _client: (333, os.getuid() + 1)
    )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match=f"process 333 of user {os.getuid() + 1}, not to this account",
    ):
        acceptance_runner._connect(
            "/tmp/outside-session.sock", time.monotonic() + 1.0, None
        )
    assert clients[-1].closed


def _cell_observation(
    text: str,
    *,
    cursor_visible: bool = True,
) -> acceptance_runner._TerminalCellObservation:
    terminal = acceptance_runner.VirtualTerminal(cols=96, rows=8)
    terminal.write(text.encode("utf-8"))
    terminal.cursor_visible = cursor_visible
    return acceptance_runner._terminal_cell_observation(terminal)


def test_guest_explicit_failures_remain_active_after_cell_ready() -> None:
    normal = "KDOS loaded\r\nRunning autoexec.f...\r\n"
    failures = (
        "COLD SOURCE LOAD FAIL status=12 eval=1 line=488 token=_UTUI-RGN",
        "[akashic] desktop exception status=-3203",
        "EVALUATE depth limit exceeded",
        "  line 66: _UTUI-RGN ? (not found)",
    )
    assert acceptance_runner._guest_boot_failure(
        _cell_observation(normal),
        pre_ready=True,
    ) is None

    for failure in failures:
        excerpt = acceptance_runner._guest_boot_failure(
            _cell_observation(normal + failure),
            pre_ready=False,
        )
        assert excerpt is not None
        assert failure.strip() in excerpt


def test_pre_ready_kdos_quit_prompt_reports_external_memory_overflow() -> None:
    observation = _cell_observation(
        "[akashic boot] framework source 22/30\r\n"
        "[akashic boot] framework source 23/30\r\n"
        "Ext mem overflow> "
    )

    assert observation.kdos_quit_prompt_row == 2
    excerpt = acceptance_runner._guest_boot_failure(
        observation,
        pre_ready=True,
    )

    assert excerpt is not None
    assert "framework source 23/30" in excerpt
    assert excerpt.endswith("Ext mem overflow>")


def test_kdos_quit_prompt_bridge_rejects_nonterminal_prompt_shapes() -> None:
    no_prompt_space = _cell_observation("Ext mem overflow>")
    hidden_prompt = _cell_observation(
        "Ext mem overflow> ",
        cursor_visible=False,
    )
    stale_prompt = _cell_observation("Ext mem overflow> \r\nstill loading")
    prose = _cell_observation("capacity > requested")

    for observation in (
        no_prompt_space,
        hidden_prompt,
        stale_prompt,
        prose,
    ):
        assert observation.kdos_quit_prompt_row is None
        assert acceptance_runner._guest_boot_failure(
            observation,
            pre_ready=True,
        ) is None


def test_kdos_quit_prompt_is_not_a_generic_failure_after_cell_ready() -> None:
    observation = _cell_observation("ordinary shell return> ")
    assert observation.kdos_quit_prompt_row == 0
    assert acceptance_runner._guest_boot_failure(
        observation,
        pre_ready=False,
    ) is None


def _peek_record_fixture(
    records: dict[int, list[int]],
    *,
    address: int,
    count: int,
) -> dict[str, object]:
    for base, cells in records.items():
        byte_offset = address - base
        if byte_offset < 0 or byte_offset % 8:
            continue
        start = byte_offset // 8
        end = start + count
        if end <= len(cells):
            return {
                "address": address,
                "cell_size": 8,
                "values": cells[start:end],
            }
    raise AssertionError((address, count))


@pytest.mark.parametrize("state,error", [
    ("error", "MMIOAccessError: rejected read at 0xffffff0000000c01"),
    ("paused", "RuntimeError: failed boundary"),
    ("error", None),
])
def test_backend_failure_stops_acceptance_and_saves_observed_status(
    tmp_path: Path, state, error,
) -> None:
    status = {"state": state, "error": error, "paused": True, "steps": 123}
    with pytest.raises(PhysicalDesktopAcceptanceError, match="Desktop backend failed"):
        acceptance_runner._require_healthy_backend(status, tmp_path)
    assert json.loads((tmp_path / "backend-failure.json").read_text()) == status


def test_backend_failure_survives_diagnostic_write_failure(tmp_path: Path) -> None:
    root = tmp_path / "file"
    root.write_text("occupied")
    with pytest.raises(PhysicalDesktopAcceptanceError, match="original failure.*capture failed"):
        acceptance_runner._require_healthy_backend(
            {"state": "error", "error": "original failure"}, root,
        )


def test_backend_failure_saves_the_guest_state_when_it_can(
    tmp_path: Path, monkeypatch,
) -> None:
    status = {"state": "terminal_failed", "error": "CLOSE crossed an open upload"}
    saved = []

    def capture(client, artifact_root, failure):
        saved.append((client, failure))
        return Path(artifact_root) / "guest-failure.json"

    monkeypatch.setattr(acceptance_runner, "_write_guest_failure_diagnostics", capture)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="guest state saved to"):
        acceptance_runner._require_healthy_backend(status, tmp_path, "client")
    assert saved == [("client", "CLOSE crossed an open upload")]

    def broken(client, artifact_root, failure):
        raise ConnectionError("session gone")

    monkeypatch.setattr(acceptance_runner, "_write_guest_failure_diagnostics", broken)
    with pytest.raises(PhysicalDesktopAcceptanceError,
                       match="open upload; status saved.*guest state capture failed"):
        acceptance_runner._require_healthy_backend(status, tmp_path, "client")
    assert json.loads((tmp_path / "backend-failure.json").read_text()) == status


@pytest.mark.parametrize("state", ["running", "paused", "idle", "halted"])
def test_nonerror_backend_status_does_not_fail_acceptance(tmp_path: Path, state) -> None:
    acceptance_runner._require_healthy_backend({"state": state, "error": None}, tmp_path)
    assert not (tmp_path / "backend-failure.json").exists()


def test_guest_failure_diagnostics_capture_existing_service_records(
    tmp_path: Path,
) -> None:
    peek_calls = []
    values = {
        "_A1D-FAILURE-VALID": (0x0FD0, UINT64_MAX),
        "_A1D-FAILURE-IOR": (0x0FD8, (-3203) & UINT64_MAX),
        "_A1D-FAILURE-PHASE": (0x0FE0, 6),
        "_A1D-FAILURE-PUBLISHER-A": (0x0FE8, 0x2000),
        "_A1D-FAILURE-SCREEN-A": (0x0FF0, 0x3000),
        "_A1D-FAILURE-ENGINE-A": (0x0FF8, 0x6000),
        "_A1D-FAILURE-SESSION-A": (0x1010, 0x8000),
        "_A1D-FAILURE-MS": (0x1018, (1 << 63) + 1234),
        "_ASHELL-TERM-STATUS": (0x1000, 3),
        "_APTSCB-STATUS": (0x1008, 0),
    }
    record_cells = {
        0x2000: list(range(28)),
        0x3000: list(range(661)),
        0x6000: list(range(62)),
        0x8000: list(range(139)),
    }

    record_cells[0x8000][16] = (1 << 63) + 1230  # deadline
    record_cells[0x8000][51] = 6  # close reason
    record_cells[0x8000][109] = UINT64_MAX  # pending close
    requested = set()

    class Client:
        def request(self, method, **params):
            if method == "status":
                assert params == {"detailed": True}
                return {"state": "running", "forth": {"word": None}}
            if method == "forth":
                # Each request resolves at most 64 names; together they ask
                # for every word.
                assert len(params["names"]) <= 64
                requested.update(params["names"])
                return {
                    "here": 0x9000,
                    "words": {
                        name: {
                            "data_address": address,
                            "value": value,
                        }
                        for name, (address, value) in values.items()
                        if name in params["names"]
                    },
                }
            if method == "peek":
                peek_calls.append((params["address"], params["count"]))
                return _peek_record_fixture(record_cells, **params)
            raise AssertionError(method)

    path = acceptance_runner._write_guest_failure_diagnostics(
        Client(),
        tmp_path,
        "[akashic] desktop exception -3203",
    )
    assert set(values) <= requested
    payload = json.loads(path.read_text(encoding="utf-8"))
    assert payload["failure"].endswith("-3203")
    assert payload["record_source"] == "failure_snapshot"
    assert payload["variables"]["_A1D-FAILURE-VALID"]["value"] == UINT64_MAX
    assert payload["variables"]["_ASHELL-TERM-STATUS"]["value"] == 3
    assert peek_calls == [
        (0x8000, 139),
        (0x2000, 28),
        (0x3000, 256),
        (0x3800, 256),
        (0x4000, 149),
        (0x6000, 62),
    ]
    assert payload["records"]["publisher"]["fields"] == {
        "adapter": 19,
        "base_magic": 11,
        "context": 1,
        "engine": 12,
        "fault_status": 25,
        "more_work": 23,
        "neutral_empty": 27,
        "output_needed": 24,
        "phase": 26,
        "producer_budget": 16,
        "producer_bytes": 15,
        "producer_context": 14,
        "rich_magic": 13,
        "session": 0,
        "surface_cols": 20,
        "surface_generation": 22,
        "surface_rows": 21,
    }
    producer = payload["records"]["hybrid_producer"]["fields"]
    assert producer["phase"] == 15
    assert producer["candidate_attempt"] == 20
    assert producer["source_draw"] == 22
    assert producer["source_record_bytes"] == 25
    assert producer["source_text_bytes"] == 28
    assert producer["claim_bytes"] == 41
    assert producer["glyph_text_bytes"] == 54
    assert producer["control_count"] == 55
    assert producer["glyph_count"] == 56
    assert producer["target_active_address"] == 308
    assert producer["target_pending_address"] == 309
    assert producer["next_region"] == 310
    assert producer["next_object"] == 311
    assert producer["active_draw"] == 312
    assert producer["source_directory_bytes"] == 316
    assert producer["document_count"] == 317
    assert producer["row_damage_address"] == 318
    assert producer["row_damage_bytes"] == 319
    assert producer["glyph_id_map_address"] == 320
    assert producer["glyph_id_map_bytes"] == 321
    assert producer["source_content_epoch"] == 333
    assert producer["collection_count"] == 346
    assert producer["collection_items"] == 347
    assert producer["collection_utf8"] == 348
    assert producer["instrument_region_count"] == 425
    assert producer["instrument_count"] == 426
    assert producer["instrument_claim_count"] == 429
    assert producer["base_claim_bytes"] == 430
    assert payload["records"]["engine"]["fields"]["last_status"] == 28

    assert max(count for _address, count in peek_calls) <= 256
    assert len(payload["records"]["hybrid_producer"]["cells"]) == 661
    assert producer["collection_items"] != producer["collection_utf8"]
    assert producer["field_count"] == 492
    assert producer["series_count"] == 507
    assert producer["series_slots"] == 509
    assert producer["waveform_count"] == 514
    assert producer["omitted_graphs_used"] == 519
    assert producer["extension_address"] == 526
    session = payload["records"]["pt_session"]
    assert len(session["cells"]) * 8 == 1112
    assert session["fields"]["deadline"] == (1 << 63) + 1230
    assert session["fields"]["close_reason"] == 6
    assert session["fields"]["close_pending"] == UINT64_MAX
    assert session["fields"]["await"] == 48
    assert session["fields"]["await_txid"] == 49
    assert session["fields"]["completion_txid"] == 100
    assert payload["variables"]["_A1D-FAILURE-MS"]["value"] == (1 << 63) + 1234


@pytest.mark.parametrize("malformed", ["short", "address", "cell_size", "non_integer"])
def test_pt_session_diagnostic_rejects_malformed_bounded_snapshot(malformed) -> None:
    requests = []

    class Client:
        def request(self, method, **params):
            if method == "forth":
                return {"words": {
                    name: {"data_address": 0x1000 + index * 8, "value": value}
                    for index, (name, value) in enumerate((
                        ("_A1D-FAILURE-VALID", UINT64_MAX),
                        ("_A1D-FAILURE-IOR", (-3203) & UINT64_MAX),
                        ("_A1D-FAILURE-SESSION-A", 0x8000),
                        ("_A1D-FAILURE-MS", UINT64_MAX - 4),
                    ))
                }}
            assert method == "peek"
            requests.append(params)
            assert params == {"address": 0x8000, "count": 139}
            response = {"address": 0x8000, "cell_size": 8, "values": list(range(139))}
            if malformed == "short":
                response["values"].pop()
            elif malformed == "address":
                response["address"] += 8
            elif malformed == "cell_size":
                response["cell_size"] = 4
            else:
                response["values"][16] = None
            return response

    payload = acceptance_runner._guest_state_payload(
        Client(), {"paused": True}, reason_name="failure", reason="original exception",
    )
    assert requests == [{"address": 0x8000, "count": 139}]
    assert payload["failure"] == "original exception"
    assert payload["record_source"] == "failure_snapshot"
    assert payload["variables"]["_A1D-FAILURE-MS"]["value"] == UINT64_MAX - 4
    session = payload["records"]["pt_session"]
    assert session["address"] == 0x8000
    assert session["unavailable"] is True
    assert session["error"].startswith("RuntimeError:")
    assert "cells" not in session and "fields" not in session


def test_guest_failure_message_preserves_failure_when_capture_breaks(
    tmp_path: Path,
) -> None:
    class Client:
        def request(self, method, **params):
            raise KeyError("missing diagnostic field")

    message = acceptance_runner._guest_failure_message(
        Client(),
        tmp_path,
        "[akashic] desktop exception -3203",
    )
    assert "desktop exception -3203" in message
    assert "diagnostic capture failed" in message


def test_timeout_state_pauses_reads_live_records_and_resumes(
    tmp_path: Path,
) -> None:
    calls = []
    words = {
        "_A1D-FAILURE-VALID": {
            "data_address": 0x1000,
            "value": 0,
        },
        "_A1D-FAILURE-IOR": {
            "data_address": 0x1008,
            "value": 0,
        },
        "_RTAPTSCBOP-PUBLISHER": {
            "data_address": 0x1020,
            "value": 0x2000,
        },
        "_RTAPTSCBOP-CONTEXT": {
            "data_address": 0x1028,
            "value": 0x3000,
        },
        "_RTAPTSCBI-ENGINE": {
            "data_address": 0x1030,
            "value": 0x6000,
        },
    }
    record_cells = {
        0x2000: list(range(28)),
        0x3000: list(range(661)),
        0x6000: list(range(62)),
    }
    requested = set()

    class Client:
        def request(self, method, **params):
            calls.append((method, params))
            if method == "status":
                assert params == {"detailed": False}
                return {"paused": False}
            if method == "pause":
                assert params == {}
                return {
                    "state": "paused",
                    "paused": True,
                    "error": None,
                    "rich_terminal": {"failure": None, "lost": False},
                    "forth": {
                        "word": {"name": "_RTHP-BUILD-CANDIDATE"}
                    },
                }
            if method == "forth":
                assert len(params["names"]) <= 64
                requested.update(params["names"])
                return {"here": 0x9000, "words": {
                    name: word for name, word in words.items()
                    if name in params["names"]}}
            if method == "peek":
                return _peek_record_fixture(record_cells, **params)
            if method == "resume":
                assert params == {}
                return {"paused": False}
            raise AssertionError(method)

    path = acceptance_runner._write_timeout_state_diagnostics(
        Client(),
        tmp_path,
        "stage=0 offers-seen=0",
    )
    payload = json.loads(path.read_text(encoding="utf-8"))
    assert set(words) <= requested
    # The diagnostic words take two lookups of at most 64 names.
    assert [method for method, _params in calls] == [
        "status",
        "pause",
        "forth",
        "forth",
        "peek",
        "peek",
        "peek",
        "peek",
        "peek",
        "resume",
    ]
    assert [
        (params["address"], params["count"])
        for method, params in calls
        if method == "peek"
    ] == [
        (0x2000, 28),
        (0x3000, 256),
        (0x3800, 256),
        (0x4000, 149),
        (0x6000, 62),
    ]
    assert payload["timeout"] == "stage=0 offers-seen=0"
    assert payload["record_source"] == "live_composition"
    assert payload["machine"]["forth"]["word"]["name"] == (
        "_RTHP-BUILD-CANDIDATE"
    )
    assert payload["records"]["publisher"]["fields"]["phase"] == 26
    producer = payload["records"]["hybrid_producer"]["fields"]
    assert producer["phase"] == 15
    assert producer["candidate_attempt"] == 20
    assert producer["source_draw"] == 22
    assert producer["source_record_bytes"] == 25
    assert producer["source_text_bytes"] == 28
    assert producer["claim_bytes"] == 41
    assert producer["glyph_text_bytes"] == 54
    assert producer["control_count"] == 55
    assert producer["glyph_count"] == 56
    assert producer["target_active_address"] == 308
    assert producer["target_pending_address"] == 309
    assert producer["source_directory_bytes"] == 316
    assert producer["active_draw"] == 312
    assert producer["row_damage_address"] == 318
    assert producer["row_damage_bytes"] == 319
    assert producer["glyph_id_map_address"] == 320
    assert producer["glyph_id_map_bytes"] == 321
    assert producer["source_content_epoch"] == 333
    assert producer["collection_count"] == 346
    assert producer["instrument_region_count"] == 425
    assert producer["instrument_count"] == 426
    assert producer["base_claim_bytes"] == 430
    assert payload["records"]["engine"]["fields"]["operation_count"] == 24
    assert payload["records"]["engine"]["fields"]["send_index"] == 27
    assert payload["resume_attempted"] is True
    assert "resume_error" not in payload

    assert payload["records"]["pt_session"] == {"address": 0, "unavailable": True}
    assert len(payload["records"]["hybrid_producer"]["cells"]) == 661
    assert producer["series_samples_used"] == 504
    assert producer["series_chunks"] == 510


def test_timeout_state_message_preserves_timeout_and_resumes_after_failure(
    tmp_path: Path,
) -> None:
    calls = []

    class Client:
        def request(self, method, **params):
            calls.append(method)
            if method == "status":
                return {"paused": False}
            if method == "pause":
                return {
                    "paused": True,
                    "error": None,
                    "rich_terminal": {"failure": None, "lost": False},
                }
            if method == "forth":
                raise KeyError("capture broke")
            if method == "resume":
                return {"paused": False}
            raise AssertionError(method)

    message = acceptance_runner._timeout_state_message(
        Client(),
        tmp_path,
        "stage=0",
    )
    assert message == "diagnostic capture failed: 'capture broke'"
    assert calls == ["status", "pause", "forth", "resume"]


def test_timeout_state_keeps_capture_when_best_effort_resume_fails(
    monkeypatch: pytest.MonkeyPatch,
    tmp_path: Path,
) -> None:
    calls = []

    class Client:
        def request(self, method, **params):
            calls.append(method)
            if method == "status":
                return {"paused": False}
            if method == "pause":
                return {
                    "paused": True,
                    "error": None,
                    "rich_terminal": {"failure": None, "lost": False},
                }
            if method == "resume":
                raise RuntimeError("resume broke")
            raise AssertionError(method)

    monkeypatch.setattr(
        acceptance_runner,
        "_guest_state_payload",
        lambda *_args, **_kwargs: {"timeout": "stage=0"},
    )
    path = acceptance_runner._write_timeout_state_diagnostics(
        Client(),
        tmp_path,
        "stage=0",
    )
    payload = json.loads(path.read_text(encoding="utf-8"))
    assert calls == ["status", "pause", "resume"]
    assert payload["resume_attempted"] is True
    assert payload["resume_error"] == "RuntimeError: resume broke"


def test_acceptance_diagnostic_state_reports_exact_display_boundary() -> None:
    ready, missing = acceptance_runner._marker_status(
        "Desk Selection and Tools",
        ("Selection", "Tools", "Daybook"),
    )
    assert not ready
    assert missing == ("Daybook",)

    state = acceptance_runner.AcceptanceDiagnosticState(
        acceptance_runner.RETAINED_PENDING_MODE,
        True,
        offer_id=9,
        scope={"model_revision": 12},
        draw_count=3_200,
        retained_text_sha256="a" * 64,
        missing_ready_markers=missing,
    )
    summary = state.summary()
    assert acceptance_runner.RETAINED_PENDING_MODE in summary
    assert "CELL-ready=True" in summary
    assert "offer=9" in summary
    assert "draws=3200" in summary
    assert 'scope={"model_revision": 12}' in summary
    assert f"retained-text={'a' * 64}" in summary
    assert "missing=Daybook" in summary


def test_timeout_diagnostics_persist_cell_and_latest_retained_text(
    tmp_path: Path,
) -> None:
    detail = acceptance_runner._write_timeout_diagnostics(
        tmp_path,
        cell_text="CELL Desk",
        retained_text="retained Desk",
        stage=0,
        cell_ready=True,
        offers_seen=2,
        since_offer=7,
        cell_missing_markers=(),
        retained_missing_markers=("Daybook",),
        frame_barrier=0,
        pending_input=False,
    )
    assert (tmp_path / "timeout-cell.txt").read_text() == "CELL Desk"
    assert (tmp_path / "timeout-retained.txt").read_text() == "retained Desk"
    assert detail == (
        "stage=0 CELL-ready=True offers-seen=2 since-offer=7 "
        "cell-missing=none retained-missing=Daybook "
        "frame-barrier=0 pending-input=False"
    )

    acceptance_runner._write_timeout_diagnostics(
        tmp_path,
        cell_text="new CELL",
        retained_text=None,
        stage=0,
        cell_ready=False,
        offers_seen=0,
        since_offer=0,
        cell_missing_markers=("Selection",),
        retained_missing_markers=None,
        frame_barrier=0,
        pending_input=False,
    )
    assert (tmp_path / "timeout-cell.txt").read_text() == "new CELL"
    assert not (tmp_path / "timeout-retained.txt").exists()


def test_cell_fallback_evidence_is_exact_and_fails_on_missing_markers() -> None:
    markers = ("Selection", "Untitled")
    offer = replace(
        _offer("retained", offer_id=7, pad_menu=True),
        cell=_offer("CELL Selection / Untitled").cell,
    )
    cell_text = offer.cell.text(trim_right=True)
    evidence = acceptance_runner._require_cell_fallback_evidence(
        "initial",
        offer,
        3,
        markers,
    )

    assert evidence.boundary == "initial"
    assert evidence.offer_id == 7
    assert evidence.generation == 3
    assert evidence.ready_markers == markers
    assert evidence.cell_text_sha256 == hashlib.sha256(
        cell_text.encode("utf-8")
    ).hexdigest()
    assert evidence.cell_utf8_bytes == len(cell_text.encode("utf-8"))
    assert evidence.to_dict()["ready"] is True

    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match=r"not final-ready.*missing=\('Untitled',\)",
    ):
        acceptance_runner._require_cell_fallback_evidence(
            "final",
            replace(offer, cell=_offer("CELL Selection only").cell),
            3,
            markers,
        )


def test_manifest_records_physical_pixels_scopes_and_bound_inputs(
    tmp_path: Path,
) -> None:
    pad_area_identity = ControlIdentity(1, 1, 20_000)
    daybook_grid_identity = ControlIdentity(1, 1, 20_001)
    tabset_identity = ControlIdentity(1, 1, 30_000)
    tab_identities = (
        ControlIdentity(1, 1, 30_001),
        ControlIdentity(1, 1, 30_002),
    )
    scope = {
        "attachment_epoch": 1,
        "session_id": 2,
        "presentation_epoch": 0,
        "model_revision": 7,
        "geometry_generation": 0,
        "cell_revision": 7,
        "retained_revision": 7,
    }
    frame = PresentedFrameEvidence(
        milestone="pad-file-menu-open",
        offer_id=7,
        generation=0,
        scope=scope,
        logical_cols=acceptance_runner.CANONICAL_DESKTOP_COLS,
        logical_rows=acceptance_runner.CANONICAL_DESKTOP_ROWS,
        draw_count=3200,
        pixel_sha256="a" * 64,
        retained_text_sha256="b" * 64,
        retained_only_sha256="c" * 64,
        retained_only_nonblack_pixels=900,
        png_path=tmp_path / "desk.png",
        retained_png_path=tmp_path / "desk-retained.png",
        retained_text_path=tmp_path / "desk-retained.txt",
        menu_signatures=(acceptance_runner.PAD_MENU_SIGNATURE,),
        renderer_owned_gap_cells=12,
        text_area_count=1,
        text_grid_count=1,
        tabset_count=1,
        collection_claim_identities=(
            (ControlKind.TEXT_AREA, pad_area_identity),
            (ControlKind.TEXT_GRID, daybook_grid_identity),
        ),
        tab_identity_graphs=((tabset_identity, tab_identities),),
        selected_tab_identities=((tab_identities[1],),),
        tab_signatures=(("Untitled*", "/daybook.md"),),
        selected_tab_labels=(("/daybook.md",),),
        region_count=3,
        instrument_region_count=2,
        clipped_region_count=1,
        instrument_cell_count=10,
        readout_count=2,
        meter_count=1,
        status_count=1,
    )
    replacement = replace(frame, offer_id=8, pixel_sha256="d" * 64)
    stored_frames = [frame]
    acceptance_runner._store_milestone_frame(stored_frames, replacement)
    assert stored_frames == [replacement]
    with pytest.raises(PhysicalDesktopAcceptanceError, match="duplicated milestone"):
        acceptance_runner._store_milestone_frame(
            [frame, replacement],
            replace(frame, offer_id=9),
        )

    event = AcceptedInputEvidence("send_key", "alt+1", 7, 0, scope)
    semantic_target = {
        "owner_id": 1,
        "owner_generation": 1,
        "control_id": 10_001,
        "kind": "MENU",
        "label": acceptance_runner.PAD_FILE_MENU_EVIDENCE,
        "pixel_rect": {
            "left": 2,
            "top": 2,
            "right": 42,
            "bottom": 20,
        },
    }
    control = AcceptedInputEvidence(
        "send_control_event",
        acceptance_runner.PAD_FILE_MENU_EVIDENCE,
        7,
        0,
        scope,
        semantic_target,
    )
    cell_markers = ("Selection", "Untitled")
    cell_offer = replace(
        _offer("retained", offer_id=7, pad_menu=True),
        cell=_offer("CELL Selection Untitled initial").cell,
    )
    initial_cell = acceptance_runner._require_cell_fallback_evidence(
        "initial",
        cell_offer,
        0,
        cell_markers,
    )
    final_cell = acceptance_runner._require_cell_fallback_evidence(
        "final",
        replace(
            cell_offer,
            offer_id=8,
            cell=_offer("CELL Selection Untitled final").cell,
        ),
        0,
        cell_markers,
    )
    manifest = write_acceptance_manifest(
        tmp_path,
        "x11",
        (frame,),
        (event, control),
        (initial_cell, final_cell),
        manual_input_rpc_count=0,
    )
    payload = json.loads(manifest.read_text(encoding="utf-8"))
    assert payload["video_driver"] == "x11"
    assert payload["reference_sink_boundary"] == "pygame.display.flip"
    assert payload["acknowledged_evidence_viewport"] == {
        "origin": [0, 0],
        "extent": "recorded frame PNG dimensions",
        "host_mode_bar": "excluded",
    }
    assert payload["frames"] == [frame.to_dict()]
    assert payload["inputs"] == [event.to_dict(), control.to_dict()]
    assert payload["cell_fallback"] == {
        "required": True,
        "proof_source": "CELL snapshot carried by exact acknowledged offer",
        "snapshots": [initial_cell.to_dict(), final_cell.to_dict()],
    }
    assert payload["scripted_input_integrity"] == {
        "manual_pointer_input": "blocked_and_cleared_at_pygame_queue",
        "manual_input_rpc_count": 0,
    }
    assert payload["frames"][0]["renderer_owned_gap_cells"] == 12
    assert payload["frames"][0]["region_count"] == 3
    assert payload["frames"][0]["instrument_region_count"] == 2
    assert payload["frames"][0]["clipped_region_count"] == 1
    assert payload["frames"][0]["instrument_cell_count"] == 10
    assert payload["frames"][0]["readout_count"] == 2
    assert payload["frames"][0]["meter_count"] == 1
    assert payload["frames"][0]["status_count"] == 1
    assert payload["frames"][0]["text_area_count"] == 1
    assert payload["frames"][0]["text_grid_count"] == 1
    assert payload["frames"][0]["tabset_count"] == 1
    assert payload["frames"][0]["tab_signatures"] == [
        ["Untitled*", "/daybook.md"]
    ]
    assert payload["frames"][0]["selected_tab_labels"] == [["/daybook.md"]]
    assert payload["frames"][0]["collection_claim_identities"] == [
        {
            "kind": "TEXT_AREA",
            "owner_id": 1,
            "owner_generation": 1,
            "control_id": 20_000,
        },
        {
            "kind": "TEXT_GRID",
            "owner_id": 1,
            "owner_generation": 1,
            "control_id": 20_001,
        },
    ]
    assert payload["frames"][0]["tab_identity_graphs"] == [
        {
            "tabset": {
                "owner_id": 1,
                "owner_generation": 1,
                "control_id": 30_000,
            },
            "tabs": [
                {
                    "owner_id": 1,
                    "owner_generation": 1,
                    "control_id": 30_001,
                },
                {
                    "owner_id": 1,
                    "owner_generation": 1,
                    "control_id": 30_002,
                },
            ],
        }
    ]
    assert payload["frames"][0]["selected_tab_identities"] == [
        [
            {
                "owner_id": 1,
                "owner_generation": 1,
                "control_id": 30_002,
            }
        ]
    ]
    assert payload["frames"][0]["logical_cols"] == 280
    assert payload["frames"][0]["logical_rows"] == 84
    assert payload["inputs"][1]["semantic_target"] == semantic_target

    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="initial and final CELL evidence",
    ):
        write_acceptance_manifest(
            tmp_path,
            "x11",
            (frame,),
            (event,),
            (initial_cell,),
            manual_input_rpc_count=0,
        )
    with pytest.raises(
        PhysicalDesktopAcceptanceError,
        match="zero manual input RPCs",
    ):
        write_acceptance_manifest(
            tmp_path,
            "x11",
            (frame,),
            (event,),
            (initial_cell, final_cell),
            manual_input_rpc_count=1,
        )


def _offer_with_dialog_contents(view_bounds: ObjectBounds):
    """A dialog element over rows 1 to 6, titled Applets with one message
    line, and a list drawn after it, above it, at VIEW_BOUNDS."""

    offer = _offer("\n".join("." * 12 for _ in range(8)), offer_id=3)
    region = offer.retained.regions[0]
    dialog = DialogDraw(31_000, ControlState.VISIBLE, 0, 254, ObjectBounds(0, 1, 12, 6),
                        "Applets",
                        DialogContent(1, DialogFlag(0), 0, FieldRect(2, 0, 7, 1),
                                      FieldRect(1, 1, 10, 1), message="ready"))
    view = ItemViewDraw(
        31_001, ControlState.VISIBLE | ControlState.ENABLED, 0, 255, view_bounds,
        ItemViewContent(1, ItemViewRole.LIST, ItemViewFlag(0),
                        (ItemColumn(ItemColumnKind.TEXT, ""),), 1, 0, 1,
                        (ViewItem(1, 0, 0, 0, ItemState.SELECTED, ItemRole.ITEM,
                                  (ItemField("Pad"),)),)),
    )
    # The dialog claims its rows, so no residual glyph run covers them.
    residual = tuple(
        draw for draw in region.draws
        if not isinstance(draw, GlyphRunDraw) or not 1 <= draw.bounds.cell_y <= 6
    )
    return replace(offer, retained=replace(offer.retained, regions=(
        replace(region, draws=residual + (dialog, view)),)))


def test_a_root_drawn_over_a_dialog_inside_it_is_its_content() -> None:
    projection = reconstruct_retained_screen(_offer_with_dialog_contents(
        ObjectBounds(1, 3, 10, 3)))
    (dialog,) = projection.semantic_dialog_claims
    (view,) = projection.semantic_item_view_claims
    assert (dialog.title, dialog.content.lines) == ("Applets", ("ready",))
    assert (dialog.left, dialog.top, dialog.right, dialog.bottom) == (0, 1, 12, 7)
    assert (view.left, view.top, view.right, view.bottom) == (1, 3, 11, 6)


def test_a_root_reaching_past_its_dialog_still_overlaps_it() -> None:
    with pytest.raises(PhysicalDesktopAcceptanceError, match="claims overlap"):
        reconstruct_retained_screen(_offer_with_dialog_contents(ObjectBounds(1, 5, 10, 3)))


def test_dialog_scroll_sends_the_wheel_a_dialog_takes_where_the_viewer_would() -> None:
    """A wheel over a dialog that is not a notice scrolls its message: the
    sender proves a point of the acknowledged hit map lands on the dialog
    and sends SCROLL there, as the physical viewer does."""

    offer = _offer("READY", offer_id=7, pad_menu=True)
    dialog = DialogHitTarget(ControlIdentity(1, 1, 500), PixelRect(100, 40, 600, 300))
    display_state, display_ack = _acknowledged_hit_state(offer, dialog)

    def send(client, value):
        return acceptance_runner._request_acceptance_input(
            client, "dialog_scroll", value, offer, 9, display_state=display_state,
            display_ack=display_ack, cell_width=10, cell_height=20,
        )

    client = _PointerClient("progress")
    status, evidence = send(client, "1,1,500,5")
    assert status == "progress"
    (method, request), = client.requests
    assert method == "send_text_event"
    assert (request["owner_id"], request["owner_generation"], request["control_id"]) == (1, 1, 500)
    assert request["event_kind"] == int(acceptance_runner.ControlEventKind.SCROLL)
    assert (request["wheel_x"], request["wheel_y"]) == (0, 5)
    assert evidence.semantic_target["kind"] == "DIALOG"
    assert evidence.semantic_target["wheel_y"] == 5

    assert send(_PointerClient("backpressured"), "1,1,500,5") == ("backpressured", None)
    with pytest.raises(PhysicalDesktopAcceptanceError, match="no detent"):
        send(_PointerClient(), "1,1,500,0")
    with pytest.raises(PhysicalDesktopAcceptanceError, match="no DIALOG target"):
        send(_PointerClient(), "1,1,501,5")


SOUNDLAB_TILE = (186, 42, 280, 83)


def test_soundlab_landmarks_are_found_by_shape_and_color() -> None:
    landmarks = acceptance_runner._soundlab_landmarks(
        _soundlab_desktop_projection(), SOUNDLAB_TILE)
    pitch = SOUNDLAB_LANDMARK_LEFT + 440 * 87 // 4000
    assert landmarks == acceptance_runner.SoundLabLandmarks(
        SOUNDLAB_LANDMARK_ROW, SOUNDLAB_LANDMARK_LEFT, SOUNDLAB_LANDMARK_RIGHT,
        pitch, pitch + 2)
    # Before a render there are no landmarks to find.
    bare = replace(_soundlab_desktop_projection(), instrument_claims=())
    assert acceptance_runner._soundlab_landmarks(bare, SOUNDLAB_TILE) is None


@pytest.mark.parametrize("change,message", (
    (lambda claims: claims[:-1], "shows only its landmarks"),
    (lambda claims: claims + (claims[-1],), "no landmark"),
    (lambda claims: claims[:-3] + (replace(claims[-3], bottom=claims[-3].bottom + 1),)
     + claims[-2:], "not one row across"),
    (lambda claims: claims[:-2] + (replace(claims[-2], points=((0, 0), (1, 1))),)
     + claims[-1:], "pitch mark is not a cell"),
    (lambda claims: claims[:-1] + (replace(claims[-1], top=claims[-1].top - 1,
                                           bottom=claims[-1].bottom - 1),),
     "centroid mark is not a cell"),
))
def test_soundlab_landmarks_refuse_other_lines(change, message) -> None:
    projection = _soundlab_desktop_projection()
    projection = replace(projection, instrument_claims=change(projection.instrument_claims))
    with pytest.raises(PhysicalDesktopAcceptanceError, match=message):
        acceptance_runner._soundlab_landmarks(projection, SOUNDLAB_TILE)


def _landmark_cells(landmarks, *, letters=("P", "C"), line="─", mark="│"):
    row, left, right = landmarks.row, landmarks.left, landmarks.right
    drawn = [line] * (right - left)
    for column in (landmarks.pitch, landmarks.centroid):
        drawn[column - left] = mark
    placements = [
        (row - 2, left, acceptance_runner.SOUNDLAB_LANDMARK_CAPTION),
        (row - 1, landmarks.pitch, letters[0]),
        (row - 1, landmarks.centroid, letters[1]),
        (row, left, "".join(drawn)),
    ]
    return _cell_offer(7, tuple(placements))


def test_soundlab_landmark_cells_match_the_terminal_lines() -> None:
    landmarks = acceptance_runner._soundlab_landmarks(
        _soundlab_desktop_projection(), SOUNDLAB_TILE)
    acceptance_runner._require_soundlab_landmark_cells(_landmark_cells(landmarks), landmarks)
    for offer, message in (
        (_landmark_cells(landmarks, letters=("C", "P")), "name Sound Lab's mark 'P'"),
        (_landmark_cells(landmarks, mark="─"), "draw Sound Lab's mark"),
        (_landmark_cells(landmarks, line=" "), "landmark line"),
    ):
        with pytest.raises(PhysicalDesktopAcceptanceError, match=message):
            acceptance_runner._require_soundlab_landmark_cells(offer, landmarks)
    # Marks in one column are named * there.
    shared = replace(landmarks, centroid=landmarks.pitch)
    acceptance_runner._require_soundlab_landmark_cells(
        _landmark_cells(shared, letters=("*", "*")), shared)


def test_soundlab_rerender_refuses_a_pitch_mark_that_did_not_move() -> None:
    journey = DesktopAcceptanceJourney(("READY",), soundlab=True)
    journey.stage = acceptance_runner.DESKTOP_ACCEPTANCE_SOUNDLAB_RENDERED_STAGE
    journey._soundlab_frequency = 880
    journey._require_exercised_state_survives = lambda _projection: None
    journey._soundlab_landmarks_before = acceptance_runner._soundlab_landmarks(
        _soundlab_desktop_projection(frequency=880), SOUNDLAB_TILE)

    def sender(*_args):
        raise AssertionError("a refused frame sent input")

    with pytest.raises(PhysicalDesktopAcceptanceError, match="pitch mark did not move"):
        journey.after_present(_offer("X", offer_id=1, pad_menu=True), 9,
                              _soundlab_desktop_projection(frequency=880), sender)


def test_the_adapter_storage_record_reads_the_cells_of_the_adapters_abi() -> None:
    """The run's record of the snapshot adapter's storage reads cells by
    index; each index is the offset of the field it names in
    uidl-hybrid-adapter.f."""
    from test_rich_terminal_uidl_hybrid_adapter import (
        _constant, _offset_for_snapshot_field, _source)

    source = _source()
    assert acceptance_runner._ADAPTER_RECORD_CELLS * 8 == _constant(source, "RUHA-SIZE")
    fields = {
        "capture_work": "_RUHA-A.WORK-U", "capture_text": "_RUHA-A.WORK-TEXT-U",
        "directory": "_RUHA-A.SNAP-DIRECTORY-U", "menu_records": "_RUHA-A.SNAP-RECORDS-U",
        "menu_text": "_RUHA-A.SNAP-TEXT-U",
        "collection_validation": "_RUHA-A.COLLECTION-VALIDATION-U",
        "collection_work": "_RUHA-A.COLLECTION-WORK-U",
        "collection_descriptors": "_RUHA-A.SNAP-DESCRIPTORS-U",
        "collection_native": "_RUHA-A.SNAP-NATIVE-U",
        "collection_builder": "_RUHA-A.COLLECTION-BUILDER-U",
        "data_graphics_descriptors": "_RUHA-A.SNAP-DGRAPH-DESCRIPTORS-U",
        "data_graphics_native": "_RUHA-A.SNAP-DGRAPH-NATIVE-U",
        "data_graphics_builder": "_RUHA-A.DATA-GRAPHICS-BUILDER-U",
        "status_field_descriptors": "_RUHA-A.SNAP-SFIELD-DESCRIPTORS-U",
        "status_field_native": "_RUHA-A.SNAP-SFIELD-NATIVE-U",
        "field_descriptors": "_RUHA-A.SNAP-FIELD-DESCRIPTORS-U",
        "field_native": "_RUHA-A.SNAP-FIELD-NATIVE-U",
        "dialog_descriptors": "_RUHA-A.SNAP-DIALOG-DESCRIPTORS-U",
        "dialog_native": "_RUHA-A.SNAP-DIALOG-NATIVE-U",
    }
    assert set(fields) == set(acceptance_runner._ADAPTER_SPAN_CELLS)
    for name, field in fields.items():
        assert acceptance_runner._ADAPTER_SPAN_CELLS[name] * 8 == (
            _offset_for_snapshot_field(source, field)), name
    for cell, field in ((acceptance_runner._ADAPTER_ATTACHMENT_RECORDS, "_RUHA-A.RECORDS-U"),
                        (acceptance_runner._ADAPTER_ACTIVE_BANK, "_RUHA-A.ACTIVE-BANK"),
                        (acceptance_runner._ADAPTER_BLOCK_BYTES, "_RUHA-A.BLOCK-U"),
                        (acceptance_runner._ADAPTER_SNAPSHOT_CELLS[0], "_RUHA-A.SNAPSHOT-A"),
                        (acceptance_runner._ADAPTER_SNAPSHOT_CELLS[1], "_RUHA-A.SNAPSHOT-B")):
        assert cell * 8 == _offset_for_snapshot_field(source, field), field
    snapshot = {
        "directory": "_RUHA-S.DIRECTORY-U", "menu_records": "_RUHA-S.RECORDS-U",
        "menu_text": "_RUHA-S.TEXT-U",
        "collection_descriptors": "_RUHA-S.COLLECTION-DESCRIPTORS-U",
        "collection_native": "_RUHA-S.COLLECTION-NATIVE-U",
        "data_graphics_descriptors": "_RUHA-S.DGRAPH-DESCRIPTORS-U",
        "data_graphics_native": "_RUHA-S.DGRAPH-NATIVE-U",
        "status_field_descriptors": "_RUHA-S.SFIELD-DESCRIPTORS-U",
        "status_field_native": "_RUHA-S.SFIELD-NATIVE-U",
        "field_descriptors": "_RUHA-S.FIELD-DESCRIPTORS-U",
        "field_native": "_RUHA-S.FIELD-NATIVE-U",
        "dialog_descriptors": "_RUHA-S.DIALOG-DESCRIPTORS-U",
        "dialog_native": "_RUHA-S.DIALOG-NATIVE-U",
    }
    assert set(snapshot) == set(acceptance_runner._SNAPSHOT_USED_CELLS)
    for name, field in snapshot.items():
        assert acceptance_runner._SNAPSHOT_USED_CELLS[name] * 8 == (
            _offset_for_snapshot_field(source, field)), name
    assert acceptance_runner._SNAPSHOT_DOCUMENT_COUNT * 8 == (
        _offset_for_snapshot_field(source, "_RUHA-S.DOCUMENT-COUNT"))
    magic = acceptance_runner._ADAPTER_MAGIC
    assert f"0x{magic:016X} CONSTANT _RUHA-MAGIC" in source
    assert "_RUHA-DIAG-GROWTHS" in acceptance_runner._GUEST_DIAGNOSTIC_WORDS


# The app shell's stack checks (tui/app-shell.f, section 11b) keep a record
# of the first difference they found; every journey on the shared runner
# reads it at each new frame and before it passes, and fails on any.
class _ShellStackClient:
    """A guest whose shell record holds FAULTS, the phase "the paint" and
    the changes DATA and RETURN, in cells."""

    PHASE = b"the paint"

    def __init__(self, faults=0, data=0, ret=0, *, missing=False):
        self.cells = {
            0x1000: faults & UINT64_MAX,
            0x1008: 0x2000 if faults else 0,
            0x1010: len(self.PHASE) if faults else 0,
            0x1018: data & UINT64_MAX,
            0x1020: ret & UINT64_MAX,
            0x2000: int.from_bytes(self.PHASE[:8], "little"),
            0x2008: int.from_bytes(self.PHASE[8:].ljust(8, b"\0"), "little"),
        }
        self.addresses = dict(zip(acceptance_runner.SHELL_STACK_VARIABLES,
                                  (0x1000, 0x1008, 0x1010, 0x1018, 0x1020)))
        self.missing = missing
        self.calls = []

    def request(self, method, **params):
        self.calls.append(method)
        if method == "forth":
            if self.missing:
                return {"words": {}}
            return {"words": {
                name: {"data_address": self.addresses[name],
                       "value": self.cells[self.addresses[name]]}
                for name in params["names"] if name in self.addresses
            }}
        if method == "peek":
            return {"address": params["address"], "cell_size": 8, "values": [
                self.cells.get(params["address"] + 8 * index, 0)
                for index in range(params["count"])
            ]}
        raise AssertionError(method)


def test_shell_stack_record_reads_the_count_phase_and_signed_changes() -> None:
    record = acceptance_runner.shell_stack_record(_ShellStackClient(3, -1, 2))
    assert record == {"faults": 3, "phase": "the paint", "data_cells": -1,
                      "return_cells": 2}
    clean = acceptance_runner.shell_stack_record(_ShellStackClient())
    assert clean == {"faults": 0, "phase": None, "data_cells": 0, "return_cells": 0}
    missing = acceptance_runner.shell_stack_record(_ShellStackClient(missing=True))
    assert missing["unavailable"] is True


def test_shell_stack_failure_names_the_phase_and_each_change() -> None:
    failure = acceptance_runner.shell_stack_failure
    assert failure({"faults": 0, "phase": None, "data_cells": 0, "return_cells": 0}) is None
    assert failure({"faults": 37, "phase": "the paint", "data_cells": 411,
                    "return_cells": 0}) == (
        "the app shell's stack checks found 37 differences; the first: the paint "
        "left 411 cells on the data stack"
    )
    assert failure({"faults": 1, "phase": "the tick", "data_cells": -1,
                    "return_cells": 0}) == (
        "the app shell's stack checks found 1 difference; the first: the tick "
        "took 1 cell from the data stack"
    )
    assert failure({"faults": 1, "phase": "input", "data_cells": 0,
                    "return_cells": -2}).endswith(
        "input took 2 cells from the return stack"
    )
    # A record that cannot be read fails: the checks cannot be shown to pass.
    assert failure({"unavailable": True, "error": "gone"}) == (
        "the app shell's stack record could not be read: gone"
    )


def test_the_journey_watch_fails_at_the_first_frame_after_a_difference() -> None:
    watch = acceptance_runner._ShellStackWatch()
    clean = _ShellStackClient()
    watch.check(clean)
    watch.check(clean)
    # The count's cell is found once, then read alone at each frame.
    assert clean.calls == ["forth", "peek", "peek"]
    with pytest.raises(acceptance_runner.PhysicalDesktopAcceptanceError,
                       match="the paint left 411 cells on the data stack"):
        acceptance_runner._ShellStackWatch().check(_ShellStackClient(1, 411))
    with pytest.raises(acceptance_runner.PhysicalDesktopAcceptanceError,
                       match="has no ASHELL-STACK-FAULTS"):
        acceptance_runner._ShellStackWatch().check(_ShellStackClient(missing=True))


def test_a_guest_failure_names_a_stack_fault_the_shell_closed_on(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(acceptance_runner, "_write_guest_failure_diagnostics",
                        lambda client, root, failure: root / "guest-failure.json")
    message = acceptance_runner._guest_failure_message(
        _ShellStackClient(1, -1), tmp_path, "[akashic] desktop exception -3212"
    )
    assert "desktop exception -3212" in message
    assert message.endswith("the paint took 1 cell from the data stack")
    quiet = acceptance_runner._guest_failure_message(
        _ShellStackClient(), tmp_path, "[akashic] desktop exception -3203"
    )
    assert "stack" not in quiet


def test_every_journey_on_the_shared_runner_reads_the_stack_record() -> None:
    """The runner every accept profile drives, the canonical, applet and
    Everyday journeys and those through the command alike, checks the record
    at each new frame and before it passes, and the final diagnostics keep
    it."""

    runner = inspect.getsource(acceptance_runner.run_physical_desktop_acceptance)
    assert "stack_watch = _ShellStackWatch()" in runner
    assert "stack_watch.check(client)" in runner
    assert "shell_stack_failure(" in runner
    assert 'diagnostics.get("shell_stacks")' in runner
    final = inspect.getsource(acceptance_runner._write_final_guest_diagnostics)
    assert '"shell_stacks": shell_stack_record(client)' in final
    assert set(acceptance_runner.SHELL_STACK_VARIABLES) <= set(
        acceptance_runner._GUEST_DIAGNOSTIC_WORDS
    )
    assert "bios_stack_watch = _BiosStackWatch()" in runner
    assert "bios_stack_watch.check(client)" in runner
    assert "bios_stack_fault_failure(" in runner
    assert 'diagnostics.get("bios_stack_faults")' in runner
    assert '"bios_stack_faults": bios_stack_fault_record(client)' in final
    assert acceptance_runner.BIOS_STACK_FAULT_RECORD in (
        acceptance_runner._GUEST_DIAGNOSTIC_WORDS
    )


class _BiosStackClient:
    def __init__(self, entries=None, *, missing=False) -> None:
        self.missing = missing
        self.base = 0x12000
        self.entries = entries if entries is not None else [(0, 0, 0, 0)]
        self.calls: list[str] = []

    def request(self, method: str, **params):
        self.calls.append(method)
        if method == "forth":
            if self.missing:
                return {"words": {}}
            return {
                "words": {
                    "STACK-FAULT-RECORD": {
                        "data_address": self.base,
                        "value": len(self.entries),
                    }
                }
            }
        assert method == "peek"
        address = params["address"]
        count = params["count"]
        cells = [len(self.entries)]
        for row in self.entries:
            cells.extend(value & ((1 << 64) - 1) for value in row)
        start = (address - self.base) // 8
        return {"values": cells[start : start + count]}


def test_bios_stack_fault_record_and_watch_fail_on_any_core_fault() -> None:
    clean = _BiosStackClient([(0, 0, 0, 0), (0, 0, 0, 0)])
    record = acceptance_runner.bios_stack_fault_record(clean)
    assert record == {
        "num_full": 2,
        "total_faults": 0,
        "cores": [
            {"core": 0, "count": 0, "first_code": 0, "first_addr": 0, "first_pc": 0},
            {"core": 1, "count": 0, "first_code": 0, "first_addr": 0, "first_pc": 0},
        ],
    }
    assert acceptance_runner.bios_stack_fault_failure(record) is None

    faulted = _BiosStackClient([(0, 0, 0, 0), (2, -3, 0xEFF78, 0x1234)])
    bad_record = acceptance_runner.bios_stack_fault_record(faulted)
    msg = acceptance_runner.bios_stack_fault_failure(bad_record)
    assert msg is not None
    assert "core 1: 2 faults" in msg
    assert "data stack overflow (-3)" in msg
    assert "0x00000000000eff78" in msg
    assert "PC=0x0000000000001234" in msg

    watch = acceptance_runner._BiosStackWatch()
    watch_clean = _BiosStackClient([(0, 0, 0, 0)])
    watch.check(watch_clean)
    watch.check(watch_clean)
    assert watch_clean.calls == ["forth", "peek", "peek", "peek"]

    with pytest.raises(
        acceptance_runner.PhysicalDesktopAcceptanceError,
        match="data stack overflow",
    ):
        acceptance_runner._BiosStackWatch().check(faulted)

    with pytest.raises(
        acceptance_runner.PhysicalDesktopAcceptanceError,
        match="has no STACK-FAULT-RECORD",
    ):
        acceptance_runner._BiosStackWatch().check(_BiosStackClient(missing=True))
