# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Workshop's journey, through the physical viewer.

Workshop is the System Practice (Part 7, fantasy-engine
configurations/workshop/configuration.toml).  The fantasy-engine command
builds it with every Part 1d shipped library (as both .f source and .ft
token form) plus Akashic's reference docs under /docs on the read-only
system volume, and seeds the learner's writable /workshop folder (bound with
both the documents and modules roles) on the user volume.

Desk opens Workshop's four entry lenses in tiles: Pad, Control, File
Explorer, and the Agent.  The journey:
1. Checks that all four tiles open cleanly and Control lists their components.
2. Focuses File Explorer and verifies the three bound places (Workspace,
   Libraries, Reference), selects Libraries to confirm shipped libraries
   such as `search` and `cbor` are visible read-only, and selects Reference
   to confirm `/docs` is readable inside the system.
3. Focuses Pad (starting on an untitled buffer in Workspace), authors a new
   Uroko module `/pad-task.f` defining `U: CUBE ( n: n -- r: n ) DUP DUP * * ;`,
   and saves it to Workspace via `Ctrl+S` -> `Save as:`.
4. Sends the saved locator through Desk's resource.inspect intent. Builds
   and loads the selected module without entering its path again. Checks
   the generated file, the task result, dispatch engine and task details.
5. Requests Pad's active file from Control, reveals the returned locator
   in File Explorer and requests its text by result number. Checks a
   starter file through a granted place.
6. Exercises the provider's path lookup as well.
   - Attempts to build a token file for read-only shipped
     `search/sliding-puzzle.f` with `:build` and verifies Control refuses
     with `Workspace is read-only`.
   - Loads `/sliding-puzzle-demo.f` (which `REQUIRE search/sliding-puzzle.f`
     from the read-only system volume) via `Ctrl+O`, evaluates
     `SOLVE-8PUZZLE . .`, and verifies `-1 4` (goal reached at optimal
     depth 4 via MegaPad's tile-engine linear scorer).
"""

from __future__ import annotations

import math

from rich_terminal.retained_scene import ControlKind
from rich_terminal.semantic_items import ItemViewRole

from rich_terminal_applet_journeys import (
    PAD_SAVE_AS_PROMPT_MARKER,
    PAD_SAVED_NOTICE,
    _status_shows,
)
from rich_terminal_desktop_acceptance import (
    FrameBoundJourney,
    JourneyProgress,
    PhysicalDesktopAcceptanceError,
    _collection_claims_in,
    _notice_claim,
    _prompt_claim,
    _residual_contains,
    _taskbar_has_focus,
)

PAD_TILE, CONSOLE_TILE, FEXP_TILE, AGENT_TILE = range(4)
WORKSHOP_TASKS = (
    "[1:Akashic Pa", "[2:Control", "[3:File Explo", "[4:Agent",
)
FOCUS = {
    PAD_TILE: "[1:Akashic Pa*]",
    CONSOLE_TILE: "[2:Control*]",
    FEXP_TILE: "[3:File Explo*]",
    AGENT_TILE: "[4:Agent*]",
}
FOCUS_KEY = {tile: f"alt+{tile + 1}" for tile in range(4)}

PAD_TASK_FILE = "pad-task.f"
PAD_TASK_LINE1 = "PROVIDED pad-task"
PAD_TASK_LINE2 = "U: CUBE ( n: n -- r: n ) DUP DUP * * ;"

CON_EVAL_PROMPT = "Control>"
PAD_ACTIVE = ":call pad.document.active"
PAD_URI = "vfs://workspace/" + PAD_TASK_FILE
CON_LOAD_PROMPT = "Load module:"
RO_BUILD = ":build search/sliding-puzzle.f"

UROKO_EVAL_CMD = "5 W' CUBE TASK AWAIT . ."
PUZZLE_EVAL_CMD = "SOLVE-8PUZZLE . ."


def _task_labels(projection) -> tuple[str, ...]:
    return tuple(
        task.label
        for bar in projection.semantic_taskbar_claims
        for task in bar.tasks
        if task.kind is ControlKind.TASK
    )


def _workshop_tile_bounds(projection, tile: int) -> tuple[int, int, int, int]:
    """Return TILE's logical half-open bounds under Desk's 2x2 grid."""
    n = max(1, len(_task_labels(projection)))
    cols = math.isqrt(n)
    if cols * cols < n:
        cols += 1
    rows = (n + cols - 1) // cols
    col = tile % cols
    row = tile // cols
    w = projection.cols
    h = max(1, projection.rows - 1)
    tw = max(0, (w - (cols - 1)) // cols)
    th = max(0, (h - (rows - 1)) // rows)
    lw = max(0, (w - (cols - 1)) - tw * (cols - 1))
    lh = max(0, (h - (rows - 1)) - th * (rows - 1))
    left = col * (tw + 1)
    top = row * (th + 1)
    width = lw if col == cols - 1 else tw
    height = lh if row == rows - 1 else th
    return (
        left,
        top,
        min(projection.cols, left + max(1, width)),
        min(projection.rows, top + max(1, height)),
    )


class WorkshopJourney(FrameBoundJourney):
    """End-to-end physical journey for the shipped Workshop configuration."""

    requires_menu_bar = False
    (
        READY,
        FEXP_FOCUS,
        FEXP_LIBS_SEL,
        FEXP_DOCS_SEL,
        PAD_FOCUS,
        PAD_LINE1,
        PAD_LINE1_NL,
        PAD_LINE2,
        PAD_LINE2_NL,
        PAD_SAVE_PROMPT,
        PAD_SAVE_TYPED,
        PAD_SAVED,
        CON_FOCUS,
        CON_BUILD_DONE,
        CON_LOAD_DONE,
        CON_EVAL_PROMPT_OPEN,
        CON_EVAL_TYPED,
        CON_EVAL_DONE,
        TASKS,
        INSPECT,
        CALL_OPEN,
        CALL_TYPED,
        CALL_RESULT,
        REVEALED,
        CON_RETURN,
        TEXT_OPEN,
        TEXT_TYPED,
        TEXT_RESULT,
        SERVICES,
        CHECK_OPEN,
        CHECK_TYPED,
        CHECK_DONE,
        CON_RO_PROMPT_OPEN,
        CON_RO_TYPED,
        CON_RO_DONE,
        CON_PZ_LOAD_OPEN,
        CON_PZ_LOAD_TYPED,
        CON_PZ_LOAD_DONE,
        CON_PZ_EVAL_OPEN,
        CON_PZ_EVAL_TYPED,
        CON_PZ_EVAL_DONE,
    ) = range(41)

    _TILE_STAGES = (
        (FEXP_FOCUS, FEXP_DOCS_SEL, FEXP_TILE),
        (PAD_FOCUS, PAD_SAVED, PAD_TILE),
        (CON_FOCUS, CALL_RESULT, CONSOLE_TILE),
        (REVEALED, REVEALED, FEXP_TILE),
        (CON_RETURN, CON_PZ_EVAL_DONE, CONSOLE_TILE),
    )

    def __init__(self, ready_markers: tuple[str, ...]):
        super().__init__(ready_markers)
        self.evidence: dict = {}

    @property
    def final_stage(self) -> int:
        return self.CON_PZ_EVAL_DONE

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        return (FOCUS[CONSOLE_TILE], "[Engine: LM-1]", PAD_TASK_FILE)

    def _tile(self) -> int | None:
        for first, last, tile in self._TILE_STAGES:
            if first <= self.stage <= last:
                return tile
        return None

    def _admit(self, offer, generation, projection, sender) -> bool:
        lineage = self._offer_lineage(offer, generation)
        if self._lineage is not None and lineage != self._lineage:
            raise PhysicalDesktopAcceptanceError(
                "physical acceptance frame left its original session lineage"
            )
        if offer.offer_id <= self.frame_barrier:
            return False
        self._pending = None
        if not self._deliver_owed_pointer(offer, generation, sender):
            self.waiting = "the rest of a pointer gesture"
            return False
        if self.stage == self.READY:
            if not all(marker in projection.text for marker in self.ready_markers):
                self.waiting = f"the ready markers {self.ready_markers!r}"
                return False
            self._lineage = lineage
        return True

    def _focused(self, projection, tile: int) -> bool:
        return _taskbar_has_focus(projection, FOCUS[tile])

    def _step(self, milestone, method, value, target, offer, generation, sender):
        self._send(method, value, target, offer, generation, sender)
        return JourneyProgress(milestone)

    def _focus(self, tile, milestone, target, offer, generation, sender):
        return self._step(
            milestone, "send_key", FOCUS_KEY[tile], target, offer, generation, sender
        )

    @staticmethod
    def _console_transcript_text(projection) -> str:
        bounds = _workshop_tile_bounds(projection, CONSOLE_TILE)
        left, top, right, bottom = bounds
        lines: list[str] = []
        for claim in projection.semantic_item_view_claims:
            if (
                left <= claim.left < claim.right <= right
                and top <= claim.top < claim.bottom <= bottom
            ):
                for item in claim.content.items:
                    lines.append(" ".join(field.text for field in item.fields))
        return "\n".join(lines)

    def _console_has(self, projection, needle: str) -> bool:
        bounds = _workshop_tile_bounds(projection, CONSOLE_TILE)
        if needle in self._console_transcript_text(projection):
            return True
        return _residual_contains(projection, needle, bounds)

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        tile = self._tile()
        if tile is not None and not self._focused(projection, tile):
            return self._wait(f"{FOCUS[tile]} focused")

        if self.stage == self.READY:
            labels = _task_labels(projection)
            missing = [
                task
                for task in WORKSHOP_TASKS
                if not any(label.startswith(task) for label in labels)
            ]
            if missing:
                return self._wait(f"Workshop Desk tasks {missing!r}")
            bounds = _workshop_tile_bounds(projection, CONSOLE_TILE)
            if not _status_shows(projection, "Control", bounds):
                return self._wait("Control title in its status bar")
            history = self._console_transcript_text(projection)
            if not all(name in history for name in (
                "Forth and Uroko ready", "org.akashic.pad", "org.akashic.control",
                "org.akashic.fexplorer", "org.akashic.agent",
            )):
                return self._wait("Control listing all four Workshop components")
            return self._focus(
                FEXP_TILE, "workshop-tiles-open", self.FEXP_FOCUS, offer, generation, sender
            )

        if self.stage <= self.FEXP_DOCS_SEL:
            return self._fexp(offer, generation, projection, sender)
        if self.stage <= self.PAD_SAVED:
            return self._pad(offer, generation, projection, sender)
        return self._console(offer, generation, projection, sender)

    def _fexp(self, offer, generation, projection, sender) -> JourneyProgress:
        bounds = _workshop_tile_bounds(projection, FEXP_TILE)
        left, top, right, bottom = bounds
        trees = [
            claim
            for claim in projection.semantic_item_view_claims
            if left <= claim.left < claim.right <= right
            and top <= claim.top < claim.bottom <= bottom
            and claim.content.role is ItemViewRole.TREE
        ]
        tree = trees[0] if len(trees) == 1 else None
        tables = [
            claim
            for claim in projection.semantic_item_view_claims
            if left <= claim.left < claim.right <= right
            and top <= claim.top < claim.bottom <= bottom
            and claim.content.role is ItemViewRole.TABLE
        ]
        table = tables[0] if len(tables) == 1 else None

        if self.stage == self.FEXP_FOCUS:
            if tree is None:
                return self._wait("File Explorer folder tree")
            for place_label in ("Workspace", "Libraries", "Reference"):
                if tree.named(place_label) is None:
                    return self._wait(f"File Explorer place {place_label!r}")
            libs_row = tree.named("Libraries")
            self.evidence["fexp_places"] = ["Workspace", "Libraries", "Reference"]
            return self._step(
                "fexp-places-verified",
                "item_select",
                tree.value(libs_row.item_key),
                self.FEXP_LIBS_SEL,
                offer,
                generation,
                sender,
            )

        if self.stage == self.FEXP_LIBS_SEL:
            if table is None or table.named("search") is None or table.named("cbor") is None:
                return self._wait("shipped Libraries directories (search, cbor) listed")
            self.evidence["shipped_libraries_visible"] = True
            docs_row = tree.named("Reference") if tree is not None else None
            if docs_row is None:
                return self._wait("Reference place in File Explorer tree")
            return self._step(
                "fexp-libraries-visible",
                "item_select",
                tree.value(docs_row.item_key),
                self.FEXP_DOCS_SEL,
                offer,
                generation,
                sender,
            )

        if table is None or not table.content.items:
            return self._wait("Reference (/docs) entries listed in File Explorer")
        self.evidence["reference_docs_visible"] = True
        return self._focus(
            PAD_TILE, "fexp-reference-visible", self.PAD_FOCUS, offer, generation, sender
        )

    def _pad(self, offer, generation, projection, sender) -> JourneyProgress:
        bounds = _workshop_tile_bounds(projection, PAD_TILE)
        areas = _collection_claims_in(projection, ControlKind.TEXT_AREA, bounds)
        lines = tuple(areas[0].visible_text) if areas else ()

        if self.stage == self.PAD_FOCUS:
            if not areas:
                return self._wait("Pad editor text area")
            return self._step(
                "pad-focused",
                "send_text",
                PAD_TASK_LINE1,
                self.PAD_LINE1,
                offer,
                generation,
                sender,
            )
        if self.stage == self.PAD_LINE1:
            if not any(PAD_TASK_LINE1 in line for line in lines):
                return self._wait("Pad line 1 (PROVIDED pad-task)")
            return self._step(
                "pad-line1-typed",
                "send_key",
                "enter",
                self.PAD_LINE1_NL,
                offer,
                generation,
                sender,
            )
        if self.stage == self.PAD_LINE1_NL:
            return self._step(
                "pad-line1-entered",
                "send_text",
                PAD_TASK_LINE2,
                self.PAD_LINE2,
                offer,
                generation,
                sender,
            )
        if self.stage == self.PAD_LINE2:
            if not any(PAD_TASK_LINE2 in line for line in lines):
                return self._wait("Pad line 2 (U: CUBE ...)")
            return self._step(
                "pad-line2-typed",
                "send_key",
                "enter",
                self.PAD_LINE2_NL,
                offer,
                generation,
                sender,
            )
        if self.stage == self.PAD_LINE2_NL:
            return self._step(
                "pad-save-as",
                "send_key",
                "ctrl+s",
                self.PAD_SAVE_PROMPT,
                offer,
                generation,
                sender,
            )
        prompt = _prompt_claim(projection, PAD_SAVE_AS_PROMPT_MARKER, bounds)
        if self.stage == self.PAD_SAVE_PROMPT:
            if prompt is None:
                return self._wait("Pad Save as prompt")
            return self._step(
                "pad-save-prompt-open",
                "send_text",
                PAD_TASK_FILE,
                self.PAD_SAVE_TYPED,
                offer,
                generation,
                sender,
            )
        if self.stage == self.PAD_SAVE_TYPED:
            if prompt is None:
                raise PhysicalDesktopAcceptanceError("Pad Save as prompt closed early")
            if prompt.content.text != PAD_TASK_FILE:
                return self._wait("pad-task.f typed in Save as prompt")
            return self._step(
                "pad-save-named",
                "send_key",
                "enter",
                self.PAD_SAVED,
                offer,
                generation,
                sender,
            )
        if prompt is not None:
            return self._wait("Pad Save as prompt closed")
        # A new frame can supersede the save notice before Desk accepts
        # the focus key. Check the selected, clean Pad tab on that frame.
        left, top, right, bottom = bounds
        saved_tab = any(
            tab.label in (PAD_TASK_FILE, "/" + PAD_TASK_FILE)
            for tabs in projection.semantic_tabset_claims
            if left <= tabs.left < tabs.right <= right
            and top <= tabs.top < tabs.bottom <= bottom
            for tab in tabs.selected_tabs
        )
        if _notice_claim(projection, PAD_SAVED_NOTICE) is None and not saved_tab:
            return self._wait("Pad Saved notice or selected, saved pad-task.f tab")
        self.evidence["pad_authored_module"] = PAD_TASK_FILE
        return self._step(
            "pad-send-saved-file", "send_key", "ctrl+e", self.CON_FOCUS,
            offer, generation, sender,
        )

    @staticmethod
    def _table(projection, tile):
        left, top, right, bottom = _workshop_tile_bounds(projection, tile)
        return next((
            claim for claim in projection.semantic_item_view_claims
            if left <= claim.left < claim.right <= right
            and top <= claim.top < claim.bottom <= bottom
            and claim.content.role is ItemViewRole.TABLE
        ), None)

    def _console(self, offer, generation, projection, sender) -> JourneyProgress:
        bounds = _workshop_tile_bounds(projection, CONSOLE_TILE)

        table = self._table(projection, self._tile())
        selected = table.selected if table else None
        fields = tuple(field.text for field in selected.fields) if selected else ()
        rows = self._console_transcript_text(projection)
        load_prompt = _prompt_claim(projection, CON_LOAD_PROMPT, bounds)
        if self.stage == self.CON_FOCUS:
            if not _status_shows(projection, "LM-1 ready", bounds):
                return self._wait("Control status showing LM-1 ready")
            if fields[1:] != ("File", PAD_URI):
                return self._wait("the file Pad sent selected in Control")
            self.evidence["received_file"] = fields[-1]
            return self._step(
                "control-received-file", "send_key", "ctrl+b",
                self.CON_BUILD_DONE, offer, generation, sender,
            )
        if self.stage == self.CON_BUILD_DONE:
            if fields[1:] != ("Source", PAD_URI) or not all(text in rows for text in (
                "Built /pad-task.ft", "File found, 138 bytes", "File " + PAD_URI + "t"
            )):
                return self._wait("the built token file and its selected source")
            self.evidence["built_token_file"] = "/pad-task.ft"
            return self._step(
                "control-built-selection", "send_key", "ctrl+o",
                self.CON_LOAD_DONE, offer, generation, sender,
            )

        if self.stage == self.CON_LOAD_DONE:
            if not self._console_has(projection, "Loaded /pad-task.ft (token form)"):
                return self._wait("Console transcript Loaded /pad-task.ft (token form)")
            self.evidence["loaded_from_token_form"] = True
            return self._step(
                "console-token-loaded",
                "send_key",
                "ctrl+e",
                self.CON_EVAL_PROMPT_OPEN,
                offer,
                generation,
                sender,
            )

        # 3. Evaluate Uroko TASK live on LM-1
        eval_prompt = _prompt_claim(projection, CON_EVAL_PROMPT, bounds)
        if self.stage == self.CON_EVAL_PROMPT_OPEN:
            if eval_prompt is None:
                return self._wait("Console Forth/Uroko eval prompt")
            return self._step(
                "console-eval-prompt",
                "send_text",
                UROKO_EVAL_CMD,
                self.CON_EVAL_TYPED,
                offer,
                generation,
                sender,
            )
        if self.stage == self.CON_EVAL_TYPED:
            if eval_prompt is None:
                raise PhysicalDesktopAcceptanceError("Console Eval prompt closed early")
            if eval_prompt.content.text != UROKO_EVAL_CMD:
                return self._wait("Uroko TASK command typed in Eval prompt")
            return self._step(
                "console-eval-submitted",
                "send_key",
                "enter",
                self.CON_EVAL_DONE,
                offer,
                generation,
                sender,
            )
        if self.stage == self.CON_EVAL_DONE:
            if not self._console_has(projection, "0 125"):
                return self._wait("Console Uroko TASK result 0 125")
            if not self._console_has(
                projection, "[Engine: LM-1] Uroko task ran on LM-1 chiplet"
            ):
                return self._wait("Console LM-1 engine attribution row")
            if not _status_shows(projection, "[Engine: LM-1]", bounds):
                return self._wait("Console status bar [Engine: LM-1]")
            self.evidence["lm1_uroko_task_result"] = "0 125"
            self.evidence["lm1_uroko_engine"] = "LM-1"
            return self._step(
                "console-lm1-uroko-task-ran", "send_key", "ctrl+t",
                self.TASKS, offer, generation, sender,
            )
        if self.stage == self.TASKS:
            if "Complete CUBE on LM-1" not in " ".join(fields):
                return self._wait("selected completed CUBE task")
            return self._step(
                "control-tasks", "send_key", "enter",
                self.INSPECT, offer, generation, sender,
            )
        if self.stage == self.INSPECT:
            if not all(item in rows for item in ("Word CUBE", "Engine LM-1", "State Complete", "0 125")):
                return self._wait("task details beside the earlier result")
            self.evidence["inspected_task"] = "CUBE on LM-1"
            return self._step(
                "control-inspected", "send_key", "ctrl+e",
                self.CALL_OPEN, offer, generation, sender,
            )
        if self.stage == self.CALL_OPEN:
            if eval_prompt is None:
                return self._wait("command prompt for the Pad request")
            return self._step(
                "control-ask-pad", "send_text", PAD_ACTIVE,
                self.CALL_TYPED, offer, generation, sender,
            )
        if self.stage == self.CALL_TYPED:
            if eval_prompt is None or eval_prompt.content.text != PAD_ACTIVE:
                return self._wait("Pad operation in the command prompt")
            return self._step(
                "control-post", "send_key", "enter",
                self.CALL_RESULT, offer, generation, sender,
            )
        if self.stage == self.CALL_RESULT:
            if fields[1:] != ("File", PAD_URI) or "Complete pad.document.active" not in rows:
                return self._wait("the resource returned by Pad")
            self.evidence["called_pad"] = fields[-1]
            self.read_command = f":call fexplorer.file.text {fields[0]}"
            return self._step(
                "control-reveal-result", "send_key", "ctrl+f",
                self.REVEALED, offer, generation, sender,
            )
        if self.stage == self.REVEALED:
            if not fields or fields[0] != PAD_TASK_FILE:
                return self._wait("File Explorer showing Pad's file selected")
            self.evidence["revealed_file"] = fields[0]
            return self._focus(
                CONSOLE_TILE, "explorer-revealed", self.CON_RETURN, offer, generation, sender
            )
        if self.stage == self.CON_RETURN:
            if "Complete resource.reveal" not in rows:
                return self._wait("File Explorer's reply in Control")
            return self._step(
                "control-received-reply", "send_key", "ctrl+e",
                self.TEXT_OPEN, offer, generation, sender,
            )
        if self.stage == self.TEXT_OPEN:
            if eval_prompt is None:
                return self._wait("command prompt for the File Explorer request")
            return self._step(
                "control-read-file", "send_text", self.read_command,
                self.TEXT_TYPED, offer, generation, sender,
            )
        if self.stage == self.TEXT_TYPED:
            if eval_prompt is None or eval_prompt.content.text != self.read_command:
                return self._wait("the file reference in the command prompt")
            return self._step(
                "control-request-text", "send_key", "enter",
                self.TEXT_RESULT, offer, generation, sender,
            )
        if self.stage == self.TEXT_RESULT:
            if not all(item in rows for item in (
                "Complete fexplorer.file.text", f"Text {PAD_TASK_LINE1}", f"Text {PAD_TASK_LINE2}"
            )):
                return self._wait("both lines of the file returned by File Explorer")
            self.evidence["read_by_reference"] = self.read_command
            return self._step(
                "control-received-text", "send_key", "ctrl+s",
                self.SERVICES, offer, generation, sender,
            )
        if self.stage == self.SERVICES:
            places = [
                row for row in table.content.items
                if row.fields[-1].text.startswith("workspace - Check path")
            ] if table else []
            if not places or ":services" not in rows:
                return self._wait("workspace file service")
            return self._step(
                "control-services", "item_open", table.value(places[-1].item_key),
                self.CHECK_OPEN, offer, generation, sender,
            )
        if self.stage in (self.CHECK_OPEN, self.CHECK_TYPED):
            check = _prompt_claim(projection, "Check path:", bounds)
            if check is None:
                return self._wait("Control path prompt")
            if self.stage == self.CHECK_OPEN:
                return self._step(
                    "control-path-prompt", "send_text", "/hello-uroko.f",
                    self.CHECK_TYPED, offer, generation, sender,
                )
            if check.content.text != "/hello-uroko.f":
                return self._wait("starter file path typed")
            return self._step(
                "control-path-submitted", "send_key", "enter",
                self.CHECK_DONE, offer, generation, sender,
            )
        if self.stage == self.CHECK_DONE:
            if fields[1:] != ("File", "vfs://workspace/hello-uroko.f"):
                return self._wait("workspace lookup result")
            self.evidence["checked_path"] = fields[-1]
            return self._step(
                "control-path-found", "send_key", "ctrl+e",
                self.CON_RO_PROMPT_OPEN, offer, generation, sender,
            )
        if self.stage == self.CON_RO_PROMPT_OPEN:
            if eval_prompt is None:
                return self._wait("command prompt for the read-only library test")
            return self._step(
                "console-ro-build-prompt", "send_text", RO_BUILD,
                self.CON_RO_TYPED, offer, generation, sender,
            )
        if self.stage == self.CON_RO_TYPED:
            if eval_prompt is None or eval_prompt.content.text != RO_BUILD:
                return self._wait("read-only build command")
            return self._step(
                "console-ro-build-submitted", "send_key", "enter",
                self.CON_RO_DONE, offer, generation, sender,
            )
        if self.stage == self.CON_RO_DONE:
            if not self._console_has(projection, "Workspace is read-only"):
                return self._wait("Console refusal Workspace is read-only")
            self.evidence["readonly_libraries_protected"] = True
            return self._step(
                "console-readonly-verified",
                "send_key",
                "ctrl+o",
                self.CON_PZ_LOAD_OPEN,
                offer,
                generation,
                sender,
            )

        # 5. Load /sliding-puzzle-demo.f (requiring shipped search/sliding-puzzle.f)
        if self.stage == self.CON_PZ_LOAD_OPEN:
            if load_prompt is None:
                return self._wait("Console Load prompt for sliding-puzzle-demo.f")
            return self._step(
                "console-puzzle-load-prompt",
                "send_text",
                "/sliding-puzzle-demo.f",
                self.CON_PZ_LOAD_TYPED,
                offer,
                generation,
                sender,
            )
        if self.stage == self.CON_PZ_LOAD_TYPED:
            if load_prompt is None:
                raise PhysicalDesktopAcceptanceError("Console Load prompt closed early")
            if load_prompt.content.text != "/sliding-puzzle-demo.f":
                return self._wait("/sliding-puzzle-demo.f typed in Load prompt")
            return self._step(
                "console-puzzle-load-submitted",
                "send_key",
                "enter",
                self.CON_PZ_LOAD_DONE,
                offer,
                generation,
                sender,
            )
        if self.stage == self.CON_PZ_LOAD_DONE:
            if not self._console_has(projection, "Loaded /sliding-puzzle-demo.f"):
                return self._wait("Console Loaded /sliding-puzzle-demo.f")
            return self._step(
                "console-puzzle-loaded",
                "send_key",
                "ctrl+e",
                self.CON_PZ_EVAL_OPEN,
                offer,
                generation,
                sender,
            )

        # 6. Run SOLVE-8PUZZLE on MegaPad's tile-engine linear scorer
        if self.stage == self.CON_PZ_EVAL_OPEN:
            if eval_prompt is None:
                return self._wait("Console Eval prompt for SOLVE-8PUZZLE")
            return self._step(
                "console-puzzle-eval-prompt",
                "send_text",
                PUZZLE_EVAL_CMD,
                self.CON_PZ_EVAL_TYPED,
                offer,
                generation,
                sender,
            )
        if self.stage == self.CON_PZ_EVAL_TYPED:
            if eval_prompt is None:
                raise PhysicalDesktopAcceptanceError("Console Eval prompt closed early")
            if eval_prompt.content.text != PUZZLE_EVAL_CMD:
                return self._wait("SOLVE-8PUZZLE typed in Eval prompt")
            return self._step(
                "console-puzzle-eval-submitted",
                "send_key",
                "enter",
                self.CON_PZ_EVAL_DONE,
                offer,
                generation,
                sender,
            )
        if not self._console_has(projection, "-1 4"):
            return self._wait("Console SOLVE-8PUZZLE output -1 4")
        self.evidence["sliding_puzzle_result"] = "-1 4"
        self.stage = self.final_stage
        self.frame_barrier = offer.offer_id
        return JourneyProgress("workshop-complete", True)


WORKSHOP_USER_VOLUME_FILES: dict[str, tuple[str, ...]] = {}
