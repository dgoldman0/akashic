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
1. Checks all four tiles, the opening terminal field, Control's own grants,
   browser previews with a draft, a first calculation and all three menus.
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
   starter file through a granted place. Opens Pad in the browser and
   gets the file again using the shortcut beside the terminal.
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

from rich_terminal.semantic_fields import FieldKind
from rich_terminal.retained_scene import ControlKind, ControlState
from rich_terminal.retained_view import DividerDraw, ScrollbarDraw
from rich_terminal.semantic_items import ItemViewRole

from rich_terminal_applet_journeys import (
    PAD_SAVE_AS_PROMPT_MARKER,
    PAD_SAVED_NOTICE,
    _status_shows,
)
from rich_terminal_desktop_acceptance import (
    FrameBoundJourney,
    JourneyProgress,
    ORDINARY_MENU_CAPTURES,
    PhysicalDesktopAcceptanceError,
    _OrdinaryMenuCapture,
    _collection_claims_in,
    _item_shown,
    _notice_claim,
    _ordinary_menu_in_tile,
    _prompt_claim,
    _require_ordinary_menu_state,
    _status_field_claims_in,
    _taskbar_has_focus,
)

PAD_TILE, CONTROL_TILE, FEXP_TILE, AGENT_TILE = range(4)
WORKSHOP_TASKS = (
    "[1:Akashic Pad", "[2:Control", "[3:File Explorer", "[4:Agent",
)
FOCUS = {
    PAD_TILE: "[1:Akashic Pad*]",
    CONTROL_TILE: "[2:Control*]",
    FEXP_TILE: "[3:File Explorer*]",
    AGENT_TILE: "[4:Agent*]",
}
FOCUS_KEY = {tile: f"alt+{tile + 1}" for tile in range(4)}

CONTROL_MENUS = {
    "Terminal": (
        ("Command Line", "Ctrl+E"), ("Browse System", "Ctrl+G"),
        ("Select Result", "F6"), ("Refresh Browser", "F5"),
        ("List System", "Ctrl+Y"), ("List Services", "Ctrl+S"),
        ("List Tasks", "Ctrl+T"), None, ("Clear History", "Ctrl+L"), ("Quit", "Ctrl+Q"),
    ),
    "Result": (
        ("Use Selection", ""), ("Inspect", "Ctrl+R"), ("Watch or Stop Watching", "Ctrl+W"),
        ("Cancel Work", "Ctrl+K"), None, ("Open File", "Ctrl+D"), ("Reveal File", "Ctrl+F"),
        ("Build Module", "Ctrl+B"), ("Load Module", "Ctrl+O"),
    ),
    "Help": (("Commands", ""),),
}
CONTROL_CAPTURES = tuple(
    _OrdinaryMenuCapture(
        f"control-{name.lower()}", tuple(CONTROL_MENUS), name, CONTROL_TILE,
        FOCUS[CONTROL_TILE], entries, grid=(2, 2),
    )
    for name, entries in CONTROL_MENUS.items()
)
for _capture in CONTROL_CAPTURES:
    ORDINARY_MENU_CAPTURES.setdefault(_capture.key, _capture)
del _capture

PAD_TASK_FILE = "pad-task.f"
PAD_TASK_LINE1 = "PROVIDED pad-task"
PAD_TASK_LINE2 = "U: CUBE ( n: n -- r: n ) DUP DUP * * ;"

PAD_ACTIVE = ":call pad.document.active"
PAD_URI = "vfs://workspace/" + PAD_TASK_FILE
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

    # The shipped Workshop viewer fits four tiles at this size.
    expected_geometry = (160, 48)
    (
        READY,
        TRY_COMMAND,
        TRY_TYPED,
        PREVIEW_PAD,
        PREVIEW_WORKSPACE,
        RESUME_COMMAND,
        TRY_RESULT,
        TERMINAL_OPEN,
        TERMINAL_CLOSED,
        RESULT_OPEN,
        RESULT_CLOSED,
        HELP_OPEN,
        HELP_CLOSED,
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
        CON_EVAL_TYPED,
        CON_EVAL_DONE,
        TASKS,
        INSPECT,
        CALL_OPEN,
        CALL_PARTIAL,
        CALL_TYPED,
        CALL_RESULT,
        REVEALED,
        CON_RETURN,
        RECALL,
        TEXT_OPEN,
        TEXT_TYPED,
        TEXT_RESULT,
        BROWSE_PAD,
        SHOW_OPERATIONS,
        PAD_OPERATIONS,
        SERVICES,
        CHECK_OPEN,
        CHECK_TYPED,
        CHECK_DONE,
        CON_RO_TYPED,
        CON_RO_DONE,
        CON_PZ_LOAD_OPEN,
        CON_PZ_LOAD_TYPED,
        CON_PZ_LOAD_DONE,
        CON_PZ_EVAL_TYPED,
        CON_PZ_EVAL_DONE,
    ) = range(55)

    _TILE_STAGES = (
        (TRY_COMMAND, HELP_CLOSED, CONTROL_TILE),
        (FEXP_FOCUS, FEXP_DOCS_SEL, FEXP_TILE),
        (PAD_FOCUS, PAD_SAVED, PAD_TILE),
        (CON_FOCUS, CALL_RESULT, CONTROL_TILE),
        (REVEALED, REVEALED, FEXP_TILE),
        (CON_RETURN, CON_PZ_EVAL_DONE, CONTROL_TILE),
    )

    def __init__(self, ready_markers: tuple[str, ...]):
        super().__init__(ready_markers)
        self.evidence: dict = {}
        self._menu_chrome = None
        self.libraries_seen: set[str] = set()

    @property
    def final_stage(self) -> int:
        return self.CON_PZ_EVAL_DONE

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        return (FOCUS[CONTROL_TILE], "Last task on LM-1", PAD_TASK_FILE)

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
    def _entry(projection, bounds, prompt="Type a command"):
        left, top, right, bottom = bounds
        return next((
            claim for claim in projection.semantic_field_claims
            if left <= claim.left < claim.right <= right
            and top <= claim.top < claim.bottom <= bottom
            and claim.content.kind is FieldKind.TEXT and not claim.modal
            and claim.content.placeholder.startswith(prompt)
        ), None)

    @staticmethod
    def _action(projection, bounds, *labels):
        """Require an exposed row of enabled buttons and return its first identity."""
        left, top, right, bottom = bounds
        required = ControlState.VISIBLE | ControlState.ENABLED
        found = sorted((
            button for button in projection.semantic_button_claims
            if left <= button.left < button.right <= right
            and top <= button.top < button.bottom <= bottom
            and button.label in labels and button.state & required == required
            and button.identity not in projection.inactive_controls
        ), key=lambda button: button.left)
        if tuple(button.label for button in found) != labels:
            return None
        first = found[0]
        if any((button.top, button.bottom) != (first.top, first.bottom)
               or button.right - button.left < len(button.label) for button in found):
            return None
        if first.label == "Run" and not first.content.default:
            return None
        identity = first.identity
        return f"{identity.owner_id},{identity.owner_generation},{identity.control_id}"

    @staticmethod
    def _completed(cards, operation):
        return any(
            item.fields[0].text.startswith("Request")
            and "Complete" in item.fields[0].text
            and item.fields[1].text == operation
            for item in cards.content.items
        )

    @staticmethod
    def _preview(projection, bounds, name, detail, action):
        """Require the preview beside the action, directly above the transcript."""
        left, top, right, bottom = bounds
        for button in projection.semantic_button_claims:
            if not (button.label == action and left < button.left < button.right <= right
                    and top <= button.top < button.bottom <= bottom):
                continue
            band = (left, button.top, button.left, button.bottom)
            if any(
                field.right == button.left and field.top == button.top
                and name in field.value and detail in field.value
                for field in _status_field_claims_in(projection, band)
            ):
                return WorkshopJourney._action(projection, (left, button.top, right, button.bottom), action)
        return None

    def _menus(self, offer, generation, projection, sender):
        """Exercise the acknowledged title and all popup hits over the answer."""
        if (len(_task_labels(projection)) != len(WORKSHOP_TASKS)
                or not _collection_claims_in(projection, ControlKind.TEXT_AREA,
                                             _workshop_tile_bounds(projection, PAD_TILE))
                or not self._items(projection, FEXP_TILE, ItemViewRole.TABLE)
                or len(projection.menu_signatures) != len(WORKSHOP_TASKS)):
            raise PhysicalDesktopAcceptanceError(
                "Control menu lost a Desk tile, menu bar, Pad editor or File Explorer table"
            )
        phase = self.stage - self.TRY_RESULT
        capture = CONTROL_CAPTURES[max(0, phase - 1) // 2]
        region, _, menu = _ordinary_menu_in_tile(offer, capture)
        chrome = frozenset(
            (type(draw), draw.bounds) for draw in region.draws
            if isinstance(draw, (ScrollbarDraw, DividerDraw))
        )
        if not phase:
            if sum(kind is ScrollbarDraw for kind, _ in chrome) != 2 or not any(
                    kind is DividerDraw for kind, _ in chrome):
                raise PhysicalDesktopAcceptanceError("Control requires both tracks and its divider")
            self._menu_chrome = chrome
        if chrome != self._menu_chrome:
            raise PhysicalDesktopAcceptanceError(f"{capture.label} changed Control's tracks or dividers")
        bounds = _workshop_tile_bounds(projection, CONTROL_TILE)
        if (not self._action(projection, bounds, "Browse", "Refresh")
                or not self._action(projection, bounds, "Commands", "List tasks", "Load module")
                or not self._action(projection, bounds, "Run")):
            raise PhysicalDesktopAcceptanceError("Control lost a toolbar while checking the menus")
        if phase:
            opened = bool(phase % 2)
            if bool(menu.state & ControlState.OPEN) != opened:
                return self._wait(f"{capture.label} menu {'open' if opened else 'closed'}")
            _require_ordinary_menu_state(offer, capture, opened)
            if opened:
                return self._step(
                    f"{capture.key}-open", "close_ordinary_menu", capture.key,
                    self.stage + 1, offer, generation, sender,
                )
        cards = self._items(projection, CONTROL_TILE, ItemViewRole.CARDS)
        entry = self._entry(projection, bounds)
        if (not cards or not cards.selected or not entry or entry.content.text
                or tuple(f.text.strip() for f in cards.selected.fields) != ("Output", "42")):
            return self._wait("the answer 42 and an empty command field with the menus closed")
        self.evidence["first_calculation"] = "42"
        if self.stage == self.HELP_CLOSED:
            self.evidence["menus_opened_and_closed"] = list(CONTROL_MENUS)
            return self._focus(
                FEXP_TILE, "control-help-closed", self.FEXP_FOCUS, offer, generation, sender,
            )
        next_menu = CONTROL_CAPTURES[phase // 2]
        return self._step(
            "control-first-result" if not phase else f"{capture.key}-closed",
            "activate_ordinary_menu", next_menu.key, self.stage + 1, offer, generation, sender,
        )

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
            bounds = _workshop_tile_bounds(projection, CONTROL_TILE)
            if not _status_shows(projection, "Control", bounds):
                return self._wait("Control title in its status bar")
            browser = self._items(projection, CONTROL_TILE, ItemViewRole.SECTIONS)
            names = {item.fields[0].text for item in browser.content.items} if browser else set()
            if not {"Get file from Pad", "Pad", "Control", "File Explorer", "Agent",
                    "Workspace", "Libraries"} <= names:
                return self._wait(f"Control's running apps and places, saw {sorted(names)}")
            if "Reference" in names:
                raise PhysicalDesktopAcceptanceError("Control listed the docs binding reserved for Pad and File Explorer")
            toolbar = (browser.left, bounds[1], browser.right + 1, browser.top)
            if not self._action(projection, toolbar, "Browse", "Refresh"):
                raise PhysicalDesktopAcceptanceError("missing or clipped rich browser buttons")
            cards = self._items(projection, CONTROL_TILE, ItemViewRole.CARDS)
            if (not cards or [i.fields[0].text for i in cards.content.items]
                    != ["Getting started", "Try a command"]):
                return self._wait("both complete introductory headings")
            if self._entry(projection, bounds) is None:
                visible = [(field.left, field.top, field.content.placeholder)
                           for field in projection.semantic_field_claims]
                return self._wait(f"a visible command field on first paint, saw {visible}")
            self.evidence["terminal_visible_at_open"] = True
            return self._focus(
                CONTROL_TILE, "workshop-tiles-open", self.TRY_COMMAND, offer, generation, sender
            )

        if self.stage <= self.RESUME_COMMAND:
            bounds = _workshop_tile_bounds(projection, CONTROL_TILE)
            entry = self._entry(projection, bounds)
            if entry is None:
                return self._wait("the command field after focus")
            if self.stage == self.TRY_COMMAND:
                return self._step(
                    "control-first-line", "send_text", "6 7 * .",
                    self.TRY_TYPED, offer, generation, sender,
                )
            if entry.content.text != "6 7 * .":
                return self._wait(f"the original command draft, saw {entry.content.text!r}")
            browser = self._items(projection, CONTROL_TILE, ItemViewRole.SECTIONS)
            cards = self._items(projection, CONTROL_TILE, ItemViewRole.CARDS)
            if not browser or not cards or not cards.selected:
                return self._wait("the two lists and the selected terminal result")
            history = (cards.content.item_total, cards.selected.item_key)
            if self.stage == self.TRY_TYPED:
                self.initial_history = history
            if history != self.initial_history:
                raise PhysicalDesktopAcceptanceError("preview changed the history or result selection")
            if self.stage in (self.TRY_TYPED, self.PREVIEW_PAD):
                if self.stage == self.PREVIEW_PAD:
                    if (browser.selected != browser.named("Pad")
                            or not self._preview(projection, bounds, "Pad", "5 operations", "Show operations")):
                        return self._wait("Pad operation count and Show operations on a single click")
                name = "Pad" if self.stage == self.TRY_TYPED else "Workspace"
                item = browser.named(name)
                if item is None or not _item_shown(browser, item):
                    return self._wait(f"{name} visible in the browser")
                return self._step(
                    f"control-select-{name.lower()}", "item_select", browser.value(item.item_key),
                    self.stage + 1, offer, generation, sender,
                )
            if self.stage == self.PREVIEW_WORKSPACE:
                if (browser.selected != browser.named("Workspace")
                        or not self._preview(projection, bounds, "Workspace", "Writable", "Check path")):
                    return self._wait("Workspace access and Check path on a single click")
                return self._step(
                    "control-restore-draft", "send_key", "ctrl+e",
                    self.RESUME_COMMAND, offer, generation, sender,
                )
            if not self._action(projection, bounds, "Commands", "List tasks", "Load module"):
                return self._wait("the terminal toolbar after returning to the command")
            run = self._action(projection, bounds, "Run")
            if not run:
                return self._wait("the Run action beside the command field")
            self.evidence["draft_preserved"] = entry.content.text
            return self._step(
                "control-run", "activate_button", run, self.TRY_RESULT, offer, generation, sender,
            )

        if self.stage <= self.HELP_CLOSED:
            return self._menus(offer, generation, projection, sender)
        if self.stage <= self.FEXP_DOCS_SEL:
            return self._fexp(offer, generation, projection, sender)
        if self.stage <= self.PAD_SAVED:
            return self._pad(offer, generation, projection, sender)
        progress = self._terminal(offer, generation, projection, sender)
        if progress.milestone is None and self.waiting:
            bounds = _workshop_tile_bounds(projection, CONTROL_TILE)
            left, top, right, bottom = bounds
            cards = self._items(projection, CONTROL_TILE, ItemViewRole.CARDS)
            recent = [tuple(field.text for field in item.fields)
                      for item in cards.content.items[-4:]] if cards else []
            controls = [projection.row_text(row, left, right).strip()
                        for row in range(max(top, bottom - 5), bottom)]
            entry = self._entry(projection, bounds)
            self.waiting += (f" | recent {recent} | controls {controls}"
                             f" | input {entry.content.text if entry else None!r}")
        return progress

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
            if table is None:
                return self._wait("the list of shipped libraries")
            # At the shipped window size the two directories can be on
            # different pages. Require a visible row for each.
            for name in ("cbor", "search"):
                item = table.named(name)
                if item and _item_shown(table, item):
                    self.libraries_seen.add(name)
            if len(self.libraries_seen) < 2:
                content = table.content
                if self.libraries_seen and content.viewport_first + content.viewport_count < content.item_total:
                    return self._step(
                        f"fexp-libraries-scroll-{content.viewport_first}", "item_scroll",
                        table.value(1), self.stage, offer, generation, sender,
                    )
                return self._wait(f"shipped Libraries directories, saw {self.libraries_seen}")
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
    def _items(projection, tile, role):
        left, top, right, bottom = _workshop_tile_bounds(projection, tile)
        return next((
            claim for claim in projection.semantic_item_view_claims
            if left <= claim.left < claim.right <= right
            and top <= claim.top < claim.bottom <= bottom
            and claim.content.role is role
        ), None)

    def _terminal(self, offer, generation, projection, sender) -> JourneyProgress:
        bounds = _workshop_tile_bounds(projection, CONTROL_TILE)

        role = ItemViewRole.TABLE if self.stage == self.REVEALED else ItemViewRole.CARDS
        table = self._items(projection, self._tile(), role)
        if not table:
            return self._wait(f"the {role.name} view")
        fields = tuple(field.text for field in table.selected.fields) if table.selected else ()
        rows = "\n".join(
            " ".join(field.text for field in item.fields) for item in table.content.items
        )
        eval_prompt = self._entry(projection, bounds)
        load_prompt = self._entry(projection, bounds, "Load module")
        if self.stage == self.CON_FOCUS:
            if not _status_shows(projection, "LM-1 ready", bounds):
                return self._wait("Control status showing LM-1 ready")
            if (len(fields) != 2 or not fields[0].startswith("File")
                    or "57 bytes" not in fields[0] or fields[1] != PAD_URI):
                return self._wait("the file Pad sent selected in Control")
            self.evidence["received_file"] = fields[-1]
            self.source_key = table.selected.item_key
            build = self._action(projection, bounds, "Build", "Load", "Open", "Reveal")
            if not build:
                return self._wait("the file actions beside the selected source")
            return self._step(
                "control-received-file", "activate_button", build,
                self.CON_BUILD_DONE, offer, generation, sender,
            )
        if self.stage == self.CON_BUILD_DONE:
            if (not fields or table.selected.item_key != self.source_key or fields[1] != PAD_URI
                    or sum(row.fields[1].text == PAD_URI for row in table.content.items) != 1
                    or not any(
                        row.fields[0].text.startswith("Built") and "138 bytes" in row.fields[0].text
                        and row.fields[1].text == PAD_URI + "t" for row in table.content.items
                    )):
                return self._wait("the built token file and its selected source")
            self.evidence["built_token_file"] = "/pad-task.ft"
            return self._step(
                "control-built-selection", "send_key", "ctrl+o",
                self.CON_LOAD_DONE, offer, generation, sender,
            )

        if self.stage == self.CON_LOAD_DONE:
            if "Loaded /pad-task.ft (token form)" not in rows:
                return self._wait("Terminal transcript Loaded /pad-task.ft (token form)")
            self.evidence["loaded_from_token_form"] = True
            if eval_prompt is None:
                return self._wait("the visible terminal after loading the module")
            return self._step(
                "terminal-token-loaded",
                "send_text",
                UROKO_EVAL_CMD,
                self.CON_EVAL_TYPED,
                offer,
                generation,
                sender,
            )
        if self.stage == self.CON_EVAL_TYPED:
            if eval_prompt is None:
                raise PhysicalDesktopAcceptanceError("Terminal Eval prompt closed early")
            if eval_prompt.content.text != UROKO_EVAL_CMD:
                return self._wait("Uroko TASK command typed in Eval prompt")
            return self._step(
                "terminal-eval-submitted",
                "send_key",
                "enter",
                self.CON_EVAL_DONE,
                offer,
                generation,
                sender,
            )
        if self.stage == self.CON_EVAL_DONE:
            if "0 125" not in rows:
                return self._wait("Terminal Uroko TASK result 0 125")
            if "CUBE on LM-1" not in rows or not _status_shows(projection, "Last task on LM-1", bounds):
                return self._wait("Uroko task and engine attribution")
            self.evidence["lm1_uroko_task_result"] = "0 125"
            self.evidence["lm1_uroko_engine"] = "LM-1"
            return self._step(
                "terminal-lm1-uroko-task-ran", "send_key", "ctrl+t",
                self.TASKS, offer, generation, sender,
            )
        if self.stage == self.TASKS:
            if (not fields or not fields[0].startswith("Task") or "Complete" not in fields[0]
                    or fields[1] != "CUBE on LM-1"):
                return self._wait("selected completed CUBE task")
            if not self._action(projection, bounds, "Inspect task"):
                return self._wait("the Inspect task action")
            self.task_key = table.selected.item_key
            return self._step(
                "control-tasks", "send_key", "enter",
                self.INSPECT, offer, generation, sender,
            )
        if self.stage == self.INSPECT:
            if (not fields or table.selected.item_key != self.task_key or rows.count("CUBE on LM-1") != 1
                    or not all(item in fields[1] for item in ("Task 1", "Issue 1", "Status 0"))
                    or "0 125" not in rows):
                return self._wait("task details beside the earlier result")
            if not self._action(projection, bounds, "Collapse"):
                return self._wait("the Collapse action after inspecting a task")
            self.evidence["inspected_task"] = "CUBE on LM-1"
            return self._step(
                "control-inspected", "send_key", "ctrl+e",
                self.CALL_OPEN, offer, generation, sender,
            )
        if self.stage == self.CALL_OPEN:
            if eval_prompt is None:
                return self._wait("command prompt for the Pad request")
            return self._step(
                "control-ask-pad", "send_text", PAD_ACTIVE[:-3],
                self.CALL_PARTIAL, offer, generation, sender,
            )
        if self.stage == self.CALL_PARTIAL:
            if eval_prompt is None or eval_prompt.content.text != PAD_ACTIVE[:-3]:
                return self._wait("a partial operation name")
            return self._step(
                "control-complete-operation", "send_key", "tab",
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
            if (not fields or not fields[0].startswith("File") or fields[1] != PAD_URI
                    or not self._completed(table, "pad.document.active")):
                return self._wait("the resource returned by Pad")
            if not self._action(projection, bounds, "Build", "Load", "Open", "Reveal"):
                return self._wait("file actions replacing task actions when Pad replies")
            self.evidence["called_pad"] = fields[-1]
            self.read_command = f":call fexplorer.file.text {fields[0].split()[-1]}"
            return self._step(
                "control-reveal-result", "send_key", "ctrl+f",
                self.REVEALED, offer, generation, sender,
            )
        if self.stage == self.REVEALED:
            if not fields or fields[0] != PAD_TASK_FILE:
                return self._wait("File Explorer showing Pad's file selected")
            self.evidence["revealed_file"] = fields[0]
            return self._focus(
                CONTROL_TILE, "explorer-revealed", self.CON_RETURN, offer, generation, sender
            )
        if self.stage == self.CON_RETURN:
            if not self._completed(table, "resource.reveal"):
                return self._wait("File Explorer's reply in Control")
            return self._step(
                "control-received-reply", "send_key", "up",
                self.RECALL, offer, generation, sender,
            )
        if self.stage == self.RECALL:
            if eval_prompt is None or eval_prompt.content.text != PAD_ACTIVE:
                return self._wait("the last typed command recalled with Up")
            return self._step(
                "control-recalled", "send_key", "down",
                self.TEXT_OPEN, offer, generation, sender,
            )
        if self.stage == self.TEXT_OPEN:
            if eval_prompt is None or eval_prompt.content.text:
                return self._wait("the empty input restored with Down")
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
            if (not self._completed(table, "fexplorer.file.text")
                    or not all(f"Text {line}" in rows for line in (PAD_TASK_LINE1, PAD_TASK_LINE2))):
                return self._wait("both lines of the file returned by File Explorer")
            self.evidence["read_by_reference"] = self.read_command
            return self._step(
                "control-received-text", "send_key", "ctrl+g",
                self.BROWSE_PAD, offer, generation, sender,
            )
        if self.stage == self.SHOW_OPERATIONS:
            show = self._preview(projection, bounds, "Pad", "5 operations", "Show operations")
            if not show:
                return self._wait("Show operations for Pad")
            return self._step(
                "control-show-operations", "activate_button", show,
                self.PAD_OPERATIONS, offer, generation, sender,
            )
        if self.stage in (self.BROWSE_PAD, self.PAD_OPERATIONS, self.SERVICES):
            browser = self._items(projection, CONTROL_TILE, ItemViewRole.SECTIONS)
            items = {item.fields[0].text: item.item_key for item in browser.content.items} if browser else {}
            if self.stage == self.BROWSE_PAD:
                name, milestone, target = "Pad", "control-browser", self.SHOW_OPERATIONS
            elif self.stage == self.PAD_OPERATIONS:
                if ("Component org.akashic.pad" not in rows
                        or not self._action(projection, bounds, "Inspect", "Call")):
                    return self._wait("Pad's operations and the Inspect and Call buttons")
                self.last_operation = table.selected.item_key
                name, milestone, target = "Get file from Pad", "control-pad-operations", self.SERVICES
            else:
                if "browser_received_file" not in self.evidence:
                    if (not fields or fields[1] != PAD_URI or table.selected.item_key <= self.last_operation
                            or not self._action(projection, bounds, "Build", "Load", "Open", "Reveal")):
                        return self._wait("the file from the browser shortcut")
                    self.evidence["browser_received_file"] = fields[1]
                name, milestone, target = "Workspace", "control-services", self.CHECK_OPEN
            if browser and name == "Workspace" and name not in items:
                content = browser.content
                if content.viewport_first + content.viewport_count < content.item_total:
                    return self._step(
                        "control-scroll-to-places", "item_scroll", browser.value(1),
                        self.SERVICES, offer, generation, sender,
                    )
            if name not in items:
                return self._wait(f"{name} in the system browser")
            return self._step(
                milestone, "item_select" if self.stage == self.BROWSE_PAD else "item_open",
                browser.value(items[name]), target, offer, generation, sender,
            )
        if self.stage in (self.CHECK_OPEN, self.CHECK_TYPED):
            check = self._entry(projection, bounds, "Check path")
            if check is None:
                return self._wait("Control path prompt")
            if self.stage == self.CHECK_OPEN:
                if (not self._action(projection, bounds, "Cancel input")
                        or not self._action(projection, bounds, "Check path")):
                    return self._wait("Check path and Cancel input buttons")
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
            if (not fields or not fields[0].startswith("File")
                    or fields[1] != "vfs://workspace/hello-uroko.f"):
                return self._wait("workspace lookup result")
            self.evidence["checked_path"] = fields[-1]
            if eval_prompt is None:
                return self._wait("command prompt for the read-only library test")
            return self._step(
                "terminal-ro-build-prompt", "send_text", RO_BUILD,
                self.CON_RO_TYPED, offer, generation, sender,
            )
        if self.stage == self.CON_RO_TYPED:
            if eval_prompt is None or eval_prompt.content.text != RO_BUILD:
                return self._wait("read-only build command")
            return self._step(
                "terminal-ro-build-submitted", "send_key", "enter",
                self.CON_RO_DONE, offer, generation, sender,
            )
        if self.stage == self.CON_RO_DONE:
            if "Workspace is read-only" not in rows:
                return self._wait("Terminal refusal Workspace is read-only")
            self.evidence["readonly_libraries_protected"] = True
            return self._step(
                "terminal-readonly-verified",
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
                return self._wait("Terminal Load prompt for sliding-puzzle-demo.f")
            return self._step(
                "terminal-puzzle-load-prompt",
                "send_text",
                "/sliding-puzzle-demo.f",
                self.CON_PZ_LOAD_TYPED,
                offer,
                generation,
                sender,
            )
        if self.stage == self.CON_PZ_LOAD_TYPED:
            if load_prompt is None:
                raise PhysicalDesktopAcceptanceError("Terminal Load prompt closed early")
            if load_prompt.content.text != "/sliding-puzzle-demo.f":
                return self._wait("/sliding-puzzle-demo.f typed in Load prompt")
            return self._step(
                "terminal-puzzle-load-submitted",
                "send_key",
                "enter",
                self.CON_PZ_LOAD_DONE,
                offer,
                generation,
                sender,
            )
        if self.stage == self.CON_PZ_LOAD_DONE:
            if "Loaded /sliding-puzzle-demo.f" not in rows:
                return self._wait("Terminal Loaded /sliding-puzzle-demo.f")
            if eval_prompt is None:
                return self._wait("Terminal Eval prompt for SOLVE-8PUZZLE")
            return self._step(
                "terminal-puzzle-eval-prompt",
                "send_text",
                PUZZLE_EVAL_CMD,
                self.CON_PZ_EVAL_TYPED,
                offer,
                generation,
                sender,
            )
        if self.stage == self.CON_PZ_EVAL_TYPED:
            if eval_prompt is None:
                raise PhysicalDesktopAcceptanceError("Terminal Eval prompt closed early")
            if eval_prompt.content.text != PUZZLE_EVAL_CMD:
                return self._wait("SOLVE-8PUZZLE typed in Eval prompt")
            return self._step(
                "terminal-puzzle-eval-submitted",
                "send_key",
                "enter",
                self.CON_PZ_EVAL_DONE,
                offer,
                generation,
                sender,
            )
        if "-1 4" not in rows:
            return self._wait("Terminal SOLVE-8PUZZLE output -1 4")
        self.evidence["sliding_puzzle_result"] = "-1 4"
        self.stage = self.final_stage
        self.frame_barrier = offer.offer_id
        return JourneyProgress("workshop-complete", True)


WORKSHOP_USER_VOLUME_FILES: dict[str, tuple[str, ...]] = {}
