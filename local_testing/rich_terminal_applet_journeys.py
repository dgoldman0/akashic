# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Journeys for Desk with a single applet, through the physical viewer.

While an applet's work is under way, Desk runs with just that applet (the
desktop-apt1-<name> profiles) and one of these journeys checks the work
through the same reference-sink runner as the canonical Desktop journey.
The canonical journey then runs once, across every applet, as regression.

With one applet, Desk gives it the whole content area above the taskbar,
and its taskbar button is slot 1.
"""

from __future__ import annotations

from pathlib import Path
import re

from rich_terminal.pygame_view import ATTR_REVERSE
from rich_terminal.retained_scene import ControlKind, ControlState, StatusSeverity
from rich_terminal.retained_wire import RetainedMessageType
from rich_terminal.semantic_documents import BlockKind
from rich_terminal.semantic_fields import FieldKind
from rich_terminal.semantic_items import (
    ItemColumnKind,
    ItemField,
    ItemRole,
    ItemState,
    ItemViewRole,
    ViewItem,
    card_row_count,
)

import agent_transcript
import mixed_text
import styled_text
from rich_terminal_desktop_acceptance import (
    AGENT_ALONE_FOCUS_MARKER,
    AGENT_MENU_SIGNATURE,
    ORDINARY_MENU_CAPTURES,
    SOUNDLAB_FREQUENCY_FIELD,
    SOUNDLAB_FREQUENCY_PROMPT,
    SOUNDLAB_LANDMARK_CAPTION,
    DAYBOOK_MENU_SIGNATURE,
    DAYBOOK_PROMPT_MARKER,
    FEXPLORER_DELETE,
    FEXPLORER_DELETE_QUESTION,
    FEXPLORER_MENU_SIGNATURE,
    FEXPLORER_PICTURE,
    FEXPLORER_PICTURE_FACTS,
    PAD_MENU_SIGNATURE,
    USER_VOLUME_PLACE_LABELS,
    FrameBoundJourney,
    JourneyProgress,
    PhysicalDesktopAcceptanceError,
    RichScreenProjection,
    _SemanticItemViewClaim,
    _claim_item_runs,
    _cancel_of_confirm,
    _claim_item_text,
    _collection_claims_in,
    _desk_content_bounds,
    _desk_prompt_claim,
    _field_claims_in,
    _dialog_claim,
    _image_claims_in,
    _notice_claim,
    _ordinary_menu_in_tile,
    _prompt_claim,
    _require_cell_text_in,
    _require_desk_launcher_dialog,
    _require_held_beneath_overlay,
    _require_notice,
    _require_ordinary_menu_state,
    _require_pad_readout,
    _require_picture_facts_in,
    _require_soundlab_landmark_cells,
    _soundlab_landmarks,
    _visible_draw_rectangle,
    _residual_contains,
    _status_field_claims_in,
    _tab_in,
    _tab_value,
    _taskbar_has_focus,
    _text_area_pointer_state,
)
from rich_terminal.retained_view import PlotDraw, PolylineDraw, TextGridDraw

PAD_ALONE_FOCUS_MARKER = "[1:Akashic Pad*]"
# A confirm question offers its verb, destructive, beside Cancel, the
# default; the journeys answer Cancel.  Ctrl+W on Pad's edited buffer asks
# before discarding it, and Delete in File Explorer before deleting the
# selected item, as in the full Desktop journey.
PAD_CLOSE_QUESTION = "Discard unsaved changes?"
PAD_CLOSE_DISCARD = "Discard"
DAYBOOK_DELETE_QUESTION = "Delete the selected automation?"
DAYBOOK_DELETE = "Delete"
FEXP_ALONE_FOCUS_MARKER = "[1:File Explorer*]"
# The canonical Desktop image's large sample sits in the root directory,
# beside its sample picture.
FEXP_FILE = "large.txt"
# F2 renames the selected file through a prompt labelled so; the journey
# selects the name's stem, types over it, and enters the new name, which
# File Explorer then keeps selected while its notice says it was renamed.
FEXP_RENAME_LABEL = "Rename:"
# File Explorer's Go to prompt opens holding the folder shown, the root; the
# path typed after it names nothing, so File Explorer warns.
FEXP_GOTO_LABEL = "Go to:"
FEXP_GOTO_MISSING = "no-such-folder"
FEXP_GOTO_NOTICE = "Path not found"
FEXP_RENAME_STEM = "large"
FEXP_RENAME_TYPED = "notes"
FEXP_RENAMED = FEXP_RENAME_TYPED + FEXP_FILE[len(FEXP_RENAME_STEM):]
FEXP_RENAMED_NOTICE = "Renamed"
# The photo check's picture, a real photograph wider than File Explorer's
# preview at its largest on the physical viewer (assets/pictures/README.md),
# and what its CELL view says it is while the rich side shows it.
FEXP_PHOTO = "spice-market.qoi"
FEXP_PHOTO_SIZE = (2160, 1620)
FEXP_PHOTO_FACTS = "QOI, 2160 \u00d7 1620"
# The label of the place the linked build declares
# (akashic_tui.PLACES_BOOT_LABEL): the one row of File Explorer's and Pad's
# folder trees, which opens onto the boot volume's root.
FEXP_PLACE_LABEL = "Files"
# With the user volume File Explorer's and Pad's sets hold the shipping
# form's places, by the labels USER_VOLUME_PLACE_LABELS gives in their
# order (rich_terminal_desktop_acceptance.py).  A full locator names a file
# of the origin by the origin's name.
USER_VOLUME_ORIGIN_NAME = "system"
# On the user volume, File Explorer makes a folder in the documents place
# through its New folder prompt, and moves a sample document into it.
FEXP_FOLDER_LABEL = "New folder:"
FEXP_FOLDER = "drafts"
FEXP_FOLDER_NOTICE = "Folder created"
FEXP_MOVED = "welcome.txt"
# It then copies its own shipped configuration from the origin into the
# documents place, and tries a paste into the origin and a cut from the
# records place, both read-only to it.  These are the notices it shows.
FEXP_SHIPPED_FOLDER = "tui/applets/fexplorer"
FEXP_SHIPPED = "fexplorer.toml"
FEXP_COPIED_NOTICE = "Copied to clipboard"
FEXP_CUT_NOTICE = "Cut to clipboard"
FEXP_PASTED_NOTICE = "Pasted!"
FEXP_READ_ONLY_NOTICE = "Paste refused: this place is read-only"
FEXP_READ_ONLY_SOURCE_NOTICE = "Paste refused: the source's place is read-only"
# A picture file the terminal cannot decode (akashic_tui.py's damaged
# check), and what CELL says of it once the terminal has refused it.
FEXP_DAMAGED = "damaged.png"
FEXP_DAMAGED_REASON = "The picture is damaged"
# Every line of large.txt starts so; its preview opens at the end of the
# text, where loading leaves the caret.
FEXP_TEXT_LINE = "Large fixture line"
# The canonical image's sample Markdown document (akashic_tui.py), which
# File Explorer previews as a document: its first block, the text of its
# last, holding a link back to the first heading, and its link to notes.md,
# whose paragraph shows once File Explorer previews that file.
FEXP_DOCUMENT = "guide.md"
FEXP_DOCUMENT_HEADING = "A guide to Akashic"
FEXP_DOCUMENT_END = "Back to the top"
FEXP_DOCUMENT_TOP_LINK = "the top"
FEXP_DOCUMENT_FILE_LINK = "Notes"
FEXP_LINKED_NAME = "notes.md"
FEXP_LINKED_TEXT = "Read the example and try it."
# The canonical image's sample PDF (sample_pdf.py), which File Explorer
# previews as a document read a page at a time: its first page's title, its
# link to its last page and that page's code, its outline as the contents'
# tree shows it (each entry's depth and title, the title's entry open, as
# the file says), the entry that shows its second page, the facts CELL
# shows beneath that page's JPEG photograph while the rich side shows it,
# and the copy encrypted with the empty password.
FEXP_PDF = "sample.pdf"
FEXP_PDF_ENCRYPTED = "encrypted.pdf"
FEXP_PDF_TITLE = "A sample PDF"
FEXP_PDF_LAST_LINK = "the last page"
FEXP_PDF_CODE = "Some code, in a fixed-pitch font:"
FEXP_PDF_OUTLINE = ((0, "A sample PDF"), (1, "Lists"), (0, "Pictures"), (0, "The end"))
FEXP_PDF_PICTURES = "Pictures"
FEXP_PDF_PHOTO_FACTS = "JPEG, 160 \u00d7 100"
# Wheel detents a scroll step sends; the document view scrolls three rows
# a detent.
FEXP_DOCUMENT_DETENTS = 3
FEXP_TABLE_COLUMNS = (
    (ItemColumnKind.TEXT, "Name"),
    (ItemColumnKind.NUMBER, "Size"),
    (ItemColumnKind.TEXT, "Type"),
)
PAD_OPEN_PROMPT_MARKER = "Open:"
# On the user volume Pad opens its own shipped configuration from the
# origin by its full locator, where a save is refused, and saves it as a
# name typed into Save As, which puts it in the documents place.
PAD_SHIPPED = "tui/applets/pad/pad.toml"
PAD_SHIPPED_LOCATOR = f"vfs://{USER_VOLUME_ORIGIN_NAME}/{PAD_SHIPPED}"
PAD_SHIPPED_LINE = "# SPDX-FileCopyrightText: 2026 Daniel Goldman"
PAD_READ_ONLY_NOTICE = "This place is read-only"
PAD_SAVE_AS_PROMPT_MARKER = "Save as:"
PAD_SAVED_NOTICE = "Saved"
PAD_SAVED_AS = "pad-theme.toml"
# What the journeys on the user volume leave there, which
# physical_desktop_acceptance.py checks on the host once a run has passed:
# each file by its path in the documents place, with the file whose bytes
# it holds, a file the image ships, by its path under akashic/, or a sample
# document the user volume is built with; or None where nothing may be.
USER_VOLUME_FILES = {
    "fexp": {
        FEXP_SHIPPED: ("shipped", f"{FEXP_SHIPPED_FOLDER}/{FEXP_SHIPPED}"),
        f"{FEXP_FOLDER}/{FEXP_MOVED}": ("document", FEXP_MOVED),
        FEXP_MOVED: None,
    },
    "pad": {PAD_SAVED_AS: ("shipped", PAD_SHIPPED)},
}
DAYBOOK_ALONE_FOCUS_MARKER = "[1:Daybook*]"
# The notice Desk shows when the reminder the Daybook-alone boot makes
# fires (akashic_tui.DAYBOOK_REMINDER_TITLE).
DAYBOOK_REMINDER_NOTICE = "Reminder: Water the plants"
# The daily reminder that boot makes too (akashic_tui.DAYBOOK_DAILY_TITLE),
# first due tomorrow, and the section of Daybook's automations it is in.
DAYBOOK_DAILY_SCHEDULE = "Stretch"
DAYBOOK_ACTIVE_SECTION = "ACTIVE"
STREAMS_ALONE_FOCUS_MARKER = "[1:Streams*]"
# Streams' feed alone on Desk (fixtures/streams/desk-timeline.json), in
# feed order: a post with a web link, a reply to it, and another post.
STREAMS_LINK = "https://example.test/streams/fixtures"
STREAMS_ROOT_TEXT = (
    f"Injected fixtures make network behavior reviewable. Notes at {STREAMS_LINK}."
)
STREAMS_REPLY_TEXT = "Does the thread retain identity across a cached restart?"
STREAMS_OTHER_TEXT = "Cards share one list widget with the rest of the Desk."
STREAMS_CARDS = (
    ("mira.test  2026-07-14T10:42:00-04:00", STREAMS_ROOT_TEXT, ""),
    ("rowan.test  2026-07-14T10:38:00-04:00", STREAMS_REPLY_TEXT, "reply"),
    ("kai.test  2026-07-14T10:31:00-04:00", STREAMS_OTHER_TEXT, ""),
)
STREAMS_CONTEXT_MARKER = "Retained timeline context (partial)"
# Streams opens on its Timeline, empty before any source.
STREAMS_EMPTY_TIMELINE = "No sources yet"
# A feed source the journey adds in Streams' Sources view: its card's
# fields, labelled with its host and enabled at revision 1, then after a
# refresh of the recorded feed Desk composes, and switched off at
# revision 2.  The fourth field says how its last refresh went.
STREAMS_NO_SOURCES = "No sources configured"
STREAMS_FEED_PROMPT = "HTTPS feed URL:"
STREAMS_FEED_URL = "https://example.test/streams/feed.xml"
STREAMS_SOURCE_LABEL = "example.test"
STREAMS_SOURCE_CARD = (
    STREAMS_SOURCE_LABEL,
    "feed  revision 1",
    STREAMS_FEED_URL,
    "never refreshed",
    "no items yet",
)
STREAMS_REFRESHED_CARD = (
    STREAMS_SOURCE_LABEL,
    "feed  revision 1",
    STREAMS_FEED_URL,
    "refreshed  2 items  2 new  0 changed",
    "latest Café 東京 status",
)
# The recorded feed's items as the Timeline's events open: marked New,
# from the source.
STREAMS_EVENT_HEAD = "New  " + STREAMS_SOURCE_LABEL


def _source_card_reads(fields: tuple[str, ...], card: tuple[str, ...]) -> bool:
    return (
        len(fields) == len(card)
        and all(f == c for i, (f, c) in enumerate(zip(fields, card)) if i != 3)
        and fields[3].startswith(card[3])
    )
AGENT_PROMPT_MARKER = "Ask:"
# The demo provider asks for approval when a request names one.
AGENT_REQUEST = "approval check"
AGENT_REVIEW_MARKER = "Provider approval request (no local tool envelope)"
AGENT_REVIEW_REASON = "Persist the simulated change?"
# The Agent's review: a dialog titled Review required whose Approve once,
# which F6 chooses, waits for the review's last line, beside Deny, which F7
# chooses, the default and cancel button.  While more of the review lies
# below, the last line in view says so.
AGENT_REVIEW_TITLE = "Review required"
AGENT_REVIEW_BUTTONS = (("Approve once", "F6"), ("Deny", "F7"))
DIALOG_MORE = "PgDn: more below"
# The Agent alone runs on the device-flow fixture, whose provider records
# the approval under its own ID.
AGENT_AUDIT = (
    "Approved agent action: provider org.akashic.agent.testing.device-flow: "
    + AGENT_REVIEW_REASON
)
# The cards an approved request adds: the request, the reply, the review,
# and the record of the approval.
AGENT_EXCHANGE = (
    ("YOU", AGENT_REQUEST),
    (
        "AGENT",
        "Connected through Akashic's provider-neutral runtime. "
        f"You asked: {AGENT_REQUEST} Approved.",
    ),
    ("SYSTEM", AGENT_REVIEW_REASON),
    ("SYSTEM", AGENT_AUDIT),
)
# A long request asks for a review whose reason has a line for each of a
# hundred simulated changes, taller than the review's dialog: the wheel
# scrolls it, and Approve once waits until its last line has been shown.
AGENT_LONG_REQUEST = "long approval check"
AGENT_LONG_CHANGES = 100
AGENT_LONG_REASON = AGENT_REVIEW_REASON + "".join(
    f"\nSimulated change {change} of {AGENT_LONG_CHANGES}."
    for change in range(1, AGENT_LONG_CHANGES + 1)
)
AGENT_LONG_LAST = f"Simulated change {AGENT_LONG_CHANGES} of {AGENT_LONG_CHANGES}."
AGENT_LONG_EXCHANGE = (
    ("YOU", AGENT_LONG_REQUEST),
    (
        "AGENT",
        "Connected through Akashic's provider-neutral runtime. "
        f"You asked: {AGENT_LONG_REQUEST} Approved.",
    ),
    ("SYSTEM", AGENT_LONG_REASON),
    ("SYSTEM", "Approved agent action: provider org.akashic.agent.testing.device-flow: "
     + AGENT_LONG_REASON),
)
# Wheel detents a step over the long review sends; a dialog scrolls three
# rows a detent.
AGENT_REVIEW_DETENTS = 5
# One wheel detent scrolls a list three screen rows.
AGENT_WHEEL_ROWS = 3
# The Agent alone runs on the device-flow fixture's catalog: Swift, with Low
# or Medium reasoning and no speed tiers, then Deliberate, with Low or High
# reasoning and a Fast tier.  Its run settings are four CHOICE fields.
AGENT_SETTINGS_LABELS = ("Model", "Reasoning", "Speed", "Verbosity")
AGENT_SETTINGS_SHOWN = {
    "Model": "Swift", "Reasoning": "Low", "Speed": "Standard", "Verbosity": "Auto",
}
AGENT_SETTINGS_CHOSEN = {
    "Model": "Deliberate", "Reasoning": "High", "Speed": "Standard", "Verbosity": "Auto",
}
# Typed into Desk's own Ask prompt, whose second to fourth characters are
# then selected and typed over before Escape cancels it.
DESK_PROMPT_TEXT = "hello"
DESK_PROMPT_OVER = "EL"
# The canonical image's large sample: 48 lines, too much text for the small
# terminal once Pad shows it.
SMALL_TERMINAL_LARGE_PATH = "/large.txt"
SMALL_TERMINAL_LARGE_LINE = "Large fixture line 001"
_WHERE = "Desk's single tile"
# Sound Lab alone sets a new frequency through its prompt, as the Desktop
# journey does: 880, or 660 if it already shows 880.
SOUNDLAB_ALONE_FOCUS_MARKER = "[1:Sound Lab*]"
SOUNDLAB_ALONE_FREQUENCIES = (880, 660)
# Desk holds Observatory, then Worlds, each in half the screen.  Observatory
# starts with its own eight-sample series, ticks 0 to 7 falling from 8000 by
# 500; Worlds steps its run three times and hands the run's telemetry to
# Observatory through Analyze, which Observatory then profiles again on R.
# Desk cuts a task's label to ten characters.
OBSERVATORY_FOCUS_MARKER = "[1:Observator*]"
WORLDS_FOCUS_MARKER = "[2:Worlds*]"
OBSERVATORY_DEMO_SERIES = tuple((tick, 8000 - 500 * tick) for tick in range(8))
OBSERVATORY_PLOT_CAPTION = "Upper amount projection"
OBSERVATORY_PLOT_LINE = (0x5F, 0xD7, 0xFF, 0xFF)
OBSERVATORY_BASELINE = (0x4E, 0x4E, 0x4E, 0xFF)
WORLDS_STEPS = 3
OBSERVATORY_PROFILED = "Profiled "
# The frames the terminal counts that show a picture's upload beside the
# screen's own frames (APT-1-RETAINED-1 section 8).
_UPLOAD_FRAMES = {
    "resource_begin": RetainedMessageType.RESOURCE_BEGIN,
    "resource_chunk": RetainedMessageType.RESOURCE_CHUNK,
    "resource_commit": RetainedMessageType.RESOURCE_COMMIT,
    "resource_abort": RetainedMessageType.RESOURCE_ABORT,
    "present_commit": RetainedMessageType.PRESENT_COMMIT,
}


def _status_shows(projection: RichScreenProjection, marker: str, bounds) -> bool:
    """MARKER in a status bar within BOUNDS: in residual glyphs, or in the
    authored label or value of a status field the rich frame carries."""

    return _residual_contains(projection, marker, bounds) or any(
        marker in claim.label or marker in claim.value
        for claim in _status_field_claims_in(projection, bounds)
    )


def _place_rows(tree, labels: tuple[str, ...], owner: str):
    """The top rows of TREE, an explorer's folder tree, which must be the
    places of OWNER's set, by their LABELS in order, each able to open."""

    rows = tuple(item for item in tree.content.items if item.depth == 0)
    shown = tuple(item.fields[0].text for item in rows)
    if shown != labels or not all(item.state & ItemState.EXPANDABLE for item in rows):
        raise PhysicalDesktopAcceptanceError(
            f"{owner}'s tree lists the places {shown!r}, not {labels!r}"
        )
    return rows


class _AppletJourney(FrameBoundJourney):
    """A journey through Desk holding the one applet FOCUS_MARKER names."""

    focus_marker = ""
    # A painted overlay, such as the Agent's review, withholds the applet's
    # only menu bar; each journey checks the menu itself.
    requires_menu_bar = False

    def _desk_prompt_expected(self) -> bool:
        """Whether Desk's own prompt may hold the taskbar row now."""

        return False

    def _desk_prompt_held(self, projection) -> bool:
        """Whether Desk's own prompt holds the taskbar row in this frame."""

        return _desk_prompt_claim(projection) is not None

    def _admit(self, offer, generation, projection, sender) -> bool:
        """Whether the journey may act on this frame: one newer than its last
        input's frame, in the session's lineage, once any pointer gesture the
        guest owes is complete, with the applet up and focused.  While Desk's
        own prompt is expected it may hold the taskbar row instead."""

        lineage = self._frame_lineage(offer, generation)
        if self._lineage is not None and lineage != self._lineage:
            raise PhysicalDesktopAcceptanceError(
                "physical acceptance frame left its original session lineage"
            )
        if offer.offer_id <= self.frame_barrier:
            return False
        # A newer acknowledged frame discards an old backpressured
        # authorization; the current stage must hold again before input.
        self._pending = None
        if not self._deliver_owed_pointer(offer, generation, sender):
            self.waiting = "the rest of a pointer gesture"
            return False
        if self.stage == 0:
            if not all(marker in projection.text for marker in self.ready_markers):
                self.waiting = f"the ready markers {self.ready_markers!r}"
                return False
            self._lineage = lineage
            if not _taskbar_has_focus(projection, self.focus_marker):
                # Desk starts its applet without focus; Alt+1 gives it.
                self.waiting = f"{self.focus_marker} after Alt+1"
                self._send("send_key", "alt+1", 0, offer, generation, sender)
                return False
        elif not _taskbar_has_focus(projection, self.focus_marker) and not (
            self._desk_prompt_expected() and self._desk_prompt_held(projection)
        ):
            raise PhysicalDesktopAcceptanceError(
                f"the applet lost focus: {self._taskbar_line(projection).strip()!r}"
            )
        return True

    def _frame_lineage(self, offer, generation):
        """The offer's session lineage.  An empty retained scene names no
        owner, so it keeps the owner of the lineage already established and
        must match everything else about it."""

        plane = offer.retained
        if (
            self.allows_empty_retained_frames
            and plane is not None
            and not plane.regions
        ):
            if self._lineage is None:
                raise PhysicalDesktopAcceptanceError(
                    "an empty retained scene came before any rich frame"
                )
            scope = offer.scope
            return (
                generation,
                scope.attachment_epoch,
                scope.session_id,
                scope.presentation_epoch,
                scope.geometry_generation,
                *self._lineage[5:],
            )
        return self._offer_lineage(offer, generation)

    def _step(self, milestone, method, value, target, offer, generation, sender):
        milestone = self._milestone(milestone)
        self._send(method, value, target, offer, generation, sender)
        return JourneyProgress(milestone)

    def _done(self, milestone: str, offer) -> JourneyProgress:
        self.stage = self.final_stage
        self.frame_barrier = offer.offer_id
        return JourneyProgress(self._milestone(milestone), True)


class PadAloneJourney(_AppletJourney):
    """Desk with Pad: type text that mixes scripts into its empty buffer,
    then follow a Markdown link to a Forth file.

    Pad's TEXT_AREA must carry the line logically and its CELL cells show it
    in visual order.  A click on the combined accent places the caret at its
    start; Right moves over both its scalars; Backspace after the emoji
    sequence deletes all of it, and Ctrl+Z restores it; and a click inside
    the Hebrew word lands on that letter.  The terminal sends the typed line,
    longer than one TEXT event allows, as several events.  Pad's Ln/Col
    readout counts characters in every frame that moves the caret.

    Ctrl+W on the edited buffer asks first: Pad's dialog, in a modal region
    over its tile with Pad's menu bar and every root, those it covers too,
    rich and inactive beneath it, offers Discard, destructive, and Cancel, the
    default.  Pressing Cancel closes the dialog and keeps the buffer.

    Pad then opens notes.md through its Open prompt, a TEXT field in a
    modal region over Pad's tile while Pad's menu bar and editor stay rich
    and inactive beneath it.  Its TEXT_AREA carries the heading's, link's,
    and strong text's style runs, and a FOLLOW on the link, sent where the
    viewer finds the link as a Ctrl press would, opens example.f, whose
    keywords its runs mark.

    Pad's sidebar is a TREE whose top rows are the places of Pad's set, by
    label: in the linked build the one place, and with the user volume
    (USER_VOLUME) the documents place, the records place and the origin,
    in that order.  On the user volume Pad then opens pad.toml, its own
    configuration, from the origin by its full locator; Ctrl+S on it is
    refused with a warning that the place is read-only.  Ctrl+Shift+S opens
    Save As holding the file's path; a PLACE at its start and an EXTEND to
    its end select it, the name typed over it has no place of its own, and
    Enter saves the file under that name in the documents place, with Pad's
    notice that it saved and the name in its status bar.  An EXPAND then
    opens the documents place in Pad's sidebar, which lists the saved file
    under it; a frame that still shows the place closed sends the EXPAND
    again, up to three in all.  The driver then finds the file in the
    documents place's folder on the host.
    """

    focus_marker = PAD_ALONE_FOCUS_MARKER
    (
        READY,
        TYPED,
        ON_CLUSTER,
        PAST_CLUSTER,
        AFTER_FAMILY,
        FAMILY_DELETED,
        RESTORED,
        IN_HEBREW,
        CLOSE_ASKED,
        CLOSE_CANCELLED,
        OPEN_PROMPT,
        PATH_TYPED,
        NOTES_OPENED,
        LINK_FOLLOWED,
        # On the user volume only.
        SHIPPED_PROMPT,
        SHIPPED_TYPED,
        SHIPPED_OPENED,
        SAVE_REFUSED,
        SAVE_AS_PROMPT,
        SAVE_AS_PLACED,
        SAVE_AS_SELECTED,
        SAVE_AS_TYPED,
        SAVED_AS,
        SIDEBAR_EXPANDED,
    ) = range(24)

    def __init__(self, ready_markers: tuple[str, ...], *, user_volume: bool = False):
        super().__init__(ready_markers)
        # What Pad's Open prompt is given for notes.md: a bare path, which
        # Pad takes in the set's documents place in every build.
        self._notes_path = styled_text.NOTES_PATH
        self._user_volume = user_volume
        self._place_labels = (
            USER_VOLUME_PLACE_LABELS if user_volume else (FEXP_PLACE_LABEL,)
        )
        self._editor_bounds: tuple[int, int, int, int] | None = None
        # The caret each input was sent from, by the stage the input leads
        # to.  A stage a caret move leads to waits for the caret to leave
        # it.  An input the terminal held back, which a newer frame then
        # discarded, is decided again from that frame and sent again; its
        # caret must not stand for the stage it was sent from.
        self._before: dict[int, tuple[int, int]] = {}
        # Whether a frame has shown Pad's notice for the stage it is in:
        # each lasts a second or two, so the input after it may be retried
        # once it is gone.
        self._noticed: set[int] = set()

    @property
    def final_stage(self) -> int:
        return self.SIDEBAR_EXPANDED if self._user_volume else self.LINK_FOLLOWED

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        if self._user_volume:
            return (self.focus_marker, PAD_SAVED_AS)
        return (self.focus_marker, styled_text.EXAMPLE_LINE)

    @staticmethod
    def _sidebar(projection: RichScreenProjection):
        """Pad's sidebar: the one TREE in Desk's tile, or None."""

        trees = FexpAloneJourney._content_views(projection, ItemViewRole.TREE)
        return trees[0] if len(trees) == 1 else None

    def _require_sidebar(self, projection: RichScreenProjection):
        """Pad's sidebar, listing the places of its set; its rows."""

        sidebar = self._sidebar(projection)
        if sidebar is None:
            raise PhysicalDesktopAcceptanceError("Desk with Pad shows no sidebar tree")
        return sidebar, _place_rows(sidebar, self._place_labels, "Pad")

    def _notice_seen(self, offer, projection, message: str, severity) -> bool:
        """Whether a frame in this stage has shown Pad's notice MESSAGE,
        which must carry SEVERITY and show in CELL on its row."""

        if self.stage in self._noticed:
            return True
        notice = _notice_claim(projection, message)
        if notice is None:
            return False
        _require_notice(offer, notice, severity)
        self._noticed.add(self.stage)
        return True

    def _editor(self, projection: RichScreenProjection):
        """Pad's editor: of its text areas (it also has panels for build
        output and search results), the one with keyboard focus, where typed
        text goes; found again later by the bounds it first had."""

        claims = _collection_claims_in(
            projection, ControlKind.TEXT_AREA, _desk_content_bounds(projection)
        )
        if self._editor_bounds is None:
            focused = [claim for claim in claims if claim.state & ControlState.SELECTED]
            return focused[0] if len(focused) == 1 else None
        found = [
            claim
            for claim in claims
            if (claim.left, claim.top, claim.right, claim.bottom) == self._editor_bounds
        ]
        return found[0] if len(found) == 1 else None

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        if self.stage >= self.SHIPPED_PROMPT:
            return self._shipped(offer, generation, projection, sender)
        if self.stage >= self.OPEN_PROMPT:
            return self._styled(offer, generation, projection, sender)
        if self.stage >= self.CLOSE_ASKED:
            return self._close_question(offer, generation, projection, sender)
        if projection.menu_signatures != (PAD_MENU_SIGNATURE,):
            raise PhysicalDesktopAcceptanceError(
                f"Desk with Pad shows menus {projection.menu_signatures!r}"
            )
        claim = self._editor(projection)
        if claim is None:
            areas = [
                (area.left, area.top, area.right, area.bottom)
                for area in projection.semantic_collection_claims
                if area.kind is ControlKind.TEXT_AREA
            ]
            return self._wait(
                f"Pad's editor at {self._editor_bounds!r}; text areas {areas!r}"
            )
        bounds = _desk_content_bounds(projection)
        state = _text_area_pointer_state(claim)
        if state.anchor != (0, 0):
            raise PhysicalDesktopAcceptanceError("Pad gained a selection")
        text = _claim_item_text(claim, 1)
        full = mixed_text.PAD_TEXT
        cluster = full.index(mixed_text.PAD_CLUSTER)
        family = full.index(mixed_text.PAD_FAMILY)
        family_end = family + len(mixed_text.PAD_FAMILY)
        shortened = full[:family] + full[family_end:]
        # The second letter of the Hebrew word, away from its edges.
        lamed = full.index(mixed_text.PAD_HEBREW) + 1

        if self.stage == self.READY:
            if text != "" or state.primary != (1, 0):
                raise PhysicalDesktopAcceptanceError(
                    f"Pad did not start with an empty buffer: {text!r}"
                )
            self._require_sidebar(projection)
            self._editor_bounds = (claim.left, claim.top, claim.right, claim.bottom)
            return self._send_from(state, "pad-ready", "send_text", full, self.TYPED,
                                   offer, generation, sender)
        if self.stage == self.TYPED:
            text = text or ""
            if not full.startswith(text):
                raise PhysicalDesktopAcceptanceError(
                    f"Pad's typed line diverged from the text sent: {text!r}"
                )
            # The guest may paint between typed characters.
            if text != full or state.primary != (1, len(full)):
                return self._wait(
                    f"the typed line with the caret at its end: {text!r} "
                    f"at {state.primary!r}"
                )
            _require_pad_readout(projection, claim, bounds)
            _require_cell_text_in(offer, mixed_text.visual(full), bounds, _WHERE)
            return self._send_from(state, "pad-mixed-text-typed", "text_place",
                                   self._text_value(claim, 1, cluster), self.ON_CLUSTER,
                                   offer, generation, sender)
        if self.stage == self.FAMILY_DELETED:
            if text == full:
                return self._wait("Backspace to delete the emoji sequence")
            if text != shortened or state.primary != (1, family):
                raise PhysicalDesktopAcceptanceError(
                    "Backspace after the emoji sequence did not delete all of it: "
                    f"{text!r} at {state.primary!r}"
                )
            _require_pad_readout(projection, claim, bounds)
            _require_cell_text_in(offer, mixed_text.visual(shortened), bounds, _WHERE)
            return self._send_from(state, "pad-emoji-sequence-deleted", "send_key",
                                   "ctrl+z", self.RESTORED, offer, generation, sender)
        if self.stage == self.RESTORED:
            if text == shortened:
                return self._wait("Ctrl+Z to restore the emoji sequence")
            if text != full:
                raise PhysicalDesktopAcceptanceError(
                    f"Ctrl+Z did not restore the emoji sequence: {text!r}"
                )
            _require_cell_text_in(offer, mixed_text.visual(full), bounds, _WHERE)
            return self._send_from(state, "pad-emoji-sequence-restored", "text_place",
                                   self._text_value(claim, 1, lamed), self.IN_HEBREW,
                                   offer, generation, sender)
        if text != full:
            raise PhysicalDesktopAcceptanceError(f"Pad's line changed: {text!r}")
        expected = {
            self.ON_CLUSTER: (1, cluster),
            self.PAST_CLUSTER: (1, cluster + len(mixed_text.PAD_CLUSTER)),
            self.AFTER_FAMILY: (1, family_end),
            self.IN_HEBREW: (1, lamed),
        }[self.stage]
        before = self._before.get(self.stage)
        if state.primary == before:
            return self._wait(f"the caret to move from {before!r}")
        if state.primary != expected:
            raise PhysicalDesktopAcceptanceError(
                f"Pad's caret is at {state.primary!r}, not {expected!r}, after "
                f"stage {self.stage}"
            )
        _require_pad_readout(projection, claim, bounds)
        if self.stage == self.ON_CLUSTER:
            return self._send_from(state, "pad-caret-placed-on-cluster", "send_key",
                                   "right", self.PAST_CLUSTER, offer, generation, sender)
        if self.stage == self.PAST_CLUSTER:
            return self._send_from(state, "pad-caret-moved-over-cluster", "text_place",
                                   self._text_value(claim, 1, family_end),
                                   self.AFTER_FAMILY, offer, generation, sender)
        if self.stage == self.AFTER_FAMILY:
            return self._send_from(state, "pad-caret-after-emoji-sequence", "send_key",
                                   "backspace", self.FAMILY_DELETED, offer, generation,
                                   sender)
        return self._send_from(state, "pad-caret-placed-in-hebrew", "send_key",
                               "ctrl+w", self.CLOSE_ASKED, offer, generation, sender)

    def _close_question(self, offer, generation, projection, sender) -> JourneyProgress:
        """Ctrl+W asks before it discards the edited buffer; Cancel keeps it."""

        bounds = _desk_content_bounds(projection)
        dialog = _dialog_claim(projection, PAD_CLOSE_QUESTION, bounds)
        if self.stage == self.CLOSE_ASKED:
            if dialog is None:
                return self._wait("Pad's question after Ctrl+W")
            value = _cancel_of_confirm(offer, projection, dialog, bounds, PAD_CLOSE_DISCARD,
                                       PAD_MENU_SIGNATURE, "Pad", _WHERE)
            return self._step("pad-close-question-shown", "activate_button", value,
                              self.CLOSE_CANCELLED, offer, generation, sender)
        if dialog is not None:
            return self._wait("Pad's question to close after Cancel")
        if projection.menu_signatures != (PAD_MENU_SIGNATURE,):
            return self._wait("Pad's menu bar after its question")
        claim = self._editor(projection)
        if claim is None:
            return self._wait("Pad's editor after its question")
        if _claim_item_text(claim, 1) != mixed_text.PAD_TEXT:
            raise PhysicalDesktopAcceptanceError(
                f"Cancel did not keep Pad's buffer: {_claim_item_text(claim, 1)!r}"
            )
        return self._step("pad-close-cancelled", "send_key", "ctrl+o",
                          self.OPEN_PROMPT, offer, generation, sender)

    def _styled(self, offer, generation, projection, sender) -> JourneyProgress:
        """Open notes.md, check its style runs, and follow its link."""

        bounds = _desk_content_bounds(projection)
        prompt = _prompt_claim(projection, PAD_OPEN_PROMPT_MARKER, bounds)
        if prompt is not None:
            _require_held_beneath_overlay(projection, prompt, bounds, PAD_MENU_SIGNATURE, "Pad")
            if not _collection_claims_in(projection, ControlKind.TEXT_AREA, bounds):
                raise PhysicalDesktopAcceptanceError(
                    "Pad's prompt withheld its editor"
                )
        if self.stage == self.OPEN_PROMPT:
            if prompt is None:
                return self._wait("Pad's Open prompt after Ctrl+O")
            if prompt.content.text:
                raise PhysicalDesktopAcceptanceError(
                    f"Pad's Open prompt opened holding {prompt.content.text!r}"
                )
            _require_cell_text_in(offer, PAD_OPEN_PROMPT_MARKER, bounds, _WHERE)
            return self._step("pad-open-prompt-shown", "send_text",
                              self._notes_path, self.PATH_TYPED, offer,
                              generation, sender)
        if self.stage == self.PATH_TYPED:
            if prompt is None:
                raise PhysicalDesktopAcceptanceError(
                    "Pad's Open prompt closed before its path was entered"
                )
            if prompt.content.text != self._notes_path:
                return self._wait("the typed path in Pad's Open prompt")
            if prompt.content.caret != len(self._notes_path):
                raise PhysicalDesktopAcceptanceError(
                    f"Pad's Open prompt has its caret at {prompt.content.caret}"
                )
            return self._step("pad-notes-path-typed", "send_key", "enter",
                              self.NOTES_OPENED, offer, generation, sender)
        if prompt is not None:
            return self._wait("Pad's Open prompt to close")
        if projection.menu_signatures != (PAD_MENU_SIGNATURE,):
            return self._wait("Pad's menu bar after its prompt")
        claim = self._editor(projection)
        if claim is None:
            return self._wait("Pad's editor after its prompt")
        if self.stage == self.NOTES_OPENED:
            if _claim_item_text(claim, 2) != styled_text.NOTES_LINE:
                return self._wait("notes.md in Pad's editor")
            heading = _claim_item_runs(claim, 1)
            line = _claim_item_runs(claim, 2)
            if heading != styled_text.NOTES_HEADING_RUNS or line != styled_text.NOTES_LINE_RUNS:
                raise PhysicalDesktopAcceptanceError(
                    f"notes.md's style runs are {heading!r} and {line!r}"
                )
            # Follow the link from inside its text.
            offset = styled_text.NOTES_LINE.index(styled_text.NOTES_LINK_WORD) + 2
            return self._step("pad-markdown-styled", "text_follow",
                              self._text_value(claim, 2, offset), self.LINK_FOLLOWED,
                              offer, generation, sender)
        if _claim_item_text(claim, 1) != styled_text.EXAMPLE_LINE:
            return self._wait("example.f in Pad's editor after the FOLLOW")
        runs = _claim_item_runs(claim, 1)
        if runs != styled_text.EXAMPLE_LINE_RUNS:
            raise PhysicalDesktopAcceptanceError(f"example.f's style runs are {runs!r}")
        _require_cell_text_in(offer, styled_text.EXAMPLE_LINE, bounds, _WHERE)
        if self._user_volume:
            return self._step("pad-link-followed-to-forth", "send_key", "ctrl+o",
                              self.SHIPPED_PROMPT, offer, generation, sender)
        return self._done("pad-link-followed-to-forth", offer)

    def _shipped(self, offer, generation, projection, sender) -> JourneyProgress:
        """On the user volume: open pad.toml from the origin by its full
        locator, see its save refused, and save it as a typed name, which
        Save As puts in the documents place."""

        bounds = _desk_content_bounds(projection)
        prompts = {
            label: _prompt_claim(projection, label, bounds)
            for label in (PAD_OPEN_PROMPT_MARKER, PAD_SAVE_AS_PROMPT_MARKER)
        }
        for open_prompt in prompts.values():
            if open_prompt is not None:
                _require_held_beneath_overlay(projection, open_prompt, bounds,
                                              PAD_MENU_SIGNATURE, "Pad")
                if not _collection_claims_in(projection, ControlKind.TEXT_AREA, bounds):
                    raise PhysicalDesktopAcceptanceError("Pad's prompt withheld its editor")
        prompt = prompts[
            PAD_OPEN_PROMPT_MARKER
            if self.stage in (self.SHIPPED_PROMPT, self.SHIPPED_TYPED)
            else PAD_SAVE_AS_PROMPT_MARKER
        ]
        if self.stage == self.SHIPPED_PROMPT:
            if prompt is None:
                return self._wait("Pad's Open prompt after Ctrl+O")
            if prompt.content.text:
                raise PhysicalDesktopAcceptanceError(
                    f"Pad's Open prompt opened holding {prompt.content.text!r}"
                )
            return self._step("pad-shipped-prompt-shown", "send_text", PAD_SHIPPED_LOCATOR,
                              self.SHIPPED_TYPED, offer, generation, sender)
        if self.stage == self.SHIPPED_TYPED:
            if prompt is None:
                raise PhysicalDesktopAcceptanceError(
                    "Pad's Open prompt closed before its locator was entered"
                )
            if prompt.content.text != PAD_SHIPPED_LOCATOR:
                return self._wait("the typed locator in Pad's Open prompt")
            return self._step("pad-shipped-locator-typed", "send_key", "enter",
                              self.SHIPPED_OPENED, offer, generation, sender)
        path = "/" + PAD_SHIPPED
        if self.SAVE_AS_PROMPT <= self.stage <= self.SAVE_AS_TYPED:
            return self._save_as(offer, generation, projection, sender, prompt, path)
        if any(open_prompt is not None for open_prompt in prompts.values()):
            return self._wait("Pad's prompt to close")
        if projection.menu_signatures != (PAD_MENU_SIGNATURE,):
            return self._wait("Pad's menu bar after its prompt")
        claim = self._editor(projection)
        if claim is None:
            return self._wait("Pad's editor after its prompt")
        if _claim_item_text(claim, 1) != PAD_SHIPPED_LINE:
            if self.stage == self.SHIPPED_OPENED:
                return self._wait(f"{PAD_SHIPPED} in Pad's editor")
            raise PhysicalDesktopAcceptanceError(
                f"Pad's editor lost {PAD_SHIPPED}: {_claim_item_text(claim, 1)!r}"
            )
        if self.stage == self.SHIPPED_OPENED:
            if not _status_shows(projection, path, bounds):
                return self._wait(f"{path} in Pad's status bar")
            _require_cell_text_in(offer, PAD_SHIPPED_LINE, bounds, _WHERE)
            return self._step("pad-shipped-opened", "send_key", "ctrl+s",
                              self.SAVE_REFUSED, offer, generation, sender)
        if self.stage == self.SAVE_REFUSED:
            if not self._notice_seen(offer, projection, PAD_READ_ONLY_NOTICE,
                                     StatusSeverity.WARNING):
                return self._wait(f"Pad's warning {PAD_READ_ONLY_NOTICE!r}")
            return self._step("pad-shipped-save-refused", "send_key", "ctrl+shift+s",
                              self.SAVE_AS_PROMPT, offer, generation, sender)
        saved = "/" + PAD_SAVED_AS
        if not _status_shows(projection, saved, bounds):
            return self._wait(f"{saved} in Pad's status bar")
        if _status_shows(projection, saved + " *", bounds):
            raise PhysicalDesktopAcceptanceError(
                f"Pad still marks {saved} changed after Save As"
            )
        if self.stage == self.SIDEBAR_EXPANDED:
            return self._sidebar_lists_saved(offer, generation, projection, sender)
        if not self._notice_seen(offer, projection, PAD_SAVED_NOTICE,
                                 StatusSeverity.NEUTRAL):
            return self._wait(f"Pad's notice {PAD_SAVED_NOTICE!r}")
        _require_cell_text_in(offer, PAD_SAVED_AS, bounds, _WHERE)
        # The EXPAND goes out while the notice still shows, from a frame
        # with a part of Desk's shell, which a later paint may supersede
        # before the guest reads it; the one EXPAND must still open the place.
        sidebar, (documents, _records, _origin) = self._require_sidebar(projection)
        return self._step("pad-saved-as", "item_expand", sidebar.value(documents.item_key),
                          self.SIDEBAR_EXPANDED, offer, generation, sender)

    def _sidebar_lists_saved(self, offer, generation, projection,
                             sender) -> JourneyProgress:
        """The documents place opened in Pad's sidebar lists the saved file.
        A frame the guest painted before it read the EXPAND still shows the
        place closed."""

        sidebar, (documents, _records, _origin) = self._require_sidebar(projection)
        if not documents.state & ItemState.EXPANDED:
            return self._wait("Documents opened in Pad's sidebar")
        if not any(
            item.parent_key == documents.item_key
            and item.fields[0].text == PAD_SAVED_AS
            for item in sidebar.content.items
        ):
            return self._wait(f"{PAD_SAVED_AS} under Documents in Pad's sidebar")
        return self._done("pad-sidebar-lists-saved", offer)

    def _save_as(self, offer, generation, projection, sender, prompt, path) -> JourneyProgress:
        """Save As: it opens holding PATH; select all of it, type the new
        name over it, and enter it."""

        if prompt is None:
            if self.stage == self.SAVE_AS_PROMPT:
                return self._wait("Pad's Save As prompt after Ctrl+Shift+S")
            raise PhysicalDesktopAcceptanceError("Pad's Save As prompt closed early")
        content = prompt.content
        identity = prompt.identity
        value = f"{identity.owner_id},{identity.owner_generation},{identity.control_id},0,{{}}"
        if self.stage == self.SAVE_AS_PROMPT:
            if content.text != path:
                raise PhysicalDesktopAcceptanceError(
                    f"Pad's Save As prompt holds {content.text!r}, not {path!r}"
                )
            _require_cell_text_in(offer, PAD_SAVE_AS_PROMPT_MARKER,
                                  _desk_content_bounds(projection), _WHERE)
            return self._step("pad-save-as-prompt-shown", "text_place", value.format(0),
                              self.SAVE_AS_PLACED, offer, generation, sender)
        if self.stage == self.SAVE_AS_PLACED:
            if content.text != path:
                raise PhysicalDesktopAcceptanceError(
                    f"placing the caret changed Pad's Save As prompt to {content.text!r}"
                )
            if content.caret != 0:
                return self._wait("the Save As prompt's caret at its start")
            return self._step("pad-save-as-caret-placed", "text_extend",
                              value.format(len(path)), self.SAVE_AS_SELECTED,
                              offer, generation, sender)
        if self.stage == self.SAVE_AS_SELECTED:
            if content.text != path:
                raise PhysicalDesktopAcceptanceError(
                    f"selecting in Pad's Save As prompt changed it to {content.text!r}"
                )
            if (content.anchor, content.caret) != (0, len(path)):
                return self._wait("the whole path selected in the Save As prompt")
            return self._step("pad-save-as-path-selected", "send_text", PAD_SAVED_AS,
                              self.SAVE_AS_TYPED, offer, generation, sender)
        # The guest may paint after each typed scalar.
        if content.text == path or content.text in {
            PAD_SAVED_AS[:length] for length in range(1, len(PAD_SAVED_AS))
        }:
            return self._wait("the typed name in the Save As prompt")
        if content.text != PAD_SAVED_AS:
            raise PhysicalDesktopAcceptanceError(
                f"typing over the selected path gave {content.text!r}, not {PAD_SAVED_AS!r}"
            )
        return self._step("pad-save-as-name-typed", "send_key", "enter",
                          self.SAVED_AS, offer, generation, sender)

    def _send_from(self, state, milestone, method, value, target, offer, generation,
                   sender) -> JourneyProgress:
        """Send one input, remembering the caret it starts from for the stage
        it leads to."""

        self._before[target] = state.primary
        return self._step(milestone, method, value, target, offer, generation, sender)


class DaybookAloneJourney(_AppletJourney):
    """Desk with Daybook: add a task that mixes scripts through its prompt,
    check it off in the agenda, ask to delete the daily reminder and keep it,
    then see the notice of the reminder the boot made when Desk fires it.

    The prompt is a TEXT field in a modal region over Daybook's tile: it
    carries the typed text logically while its CELL cells show it in visual
    order.  Backspace after an emoji sequence deletes all of it; a PLACE at
    a Han character, sent where the viewer lays that character out, puts the
    caret before it, where one typed character lands; and Enter adds the
    task.  The agenda is a SECTIONS item view, and the task is an unchecked
    checkable item under the TASKS heading; a CHECK on it marks it done.
    While the prompt is open, Daybook's menu, calendar grid and agenda stay
    rich beneath it and inactive, and its cells stay complete.  F4 then
    shows Daybook's automations, a SECTIONS item view too; a SELECT on the
    daily reminder and Delete ask first, in a DIALOG whose Delete is
    destructive and whose Cancel is the default, and an ACTIVATE on Cancel
    keeps the reminder.  F4 returns to the calendar, and the reminder's
    notice must then reach the physical frame: the app shell's notice, a
    neutral DIALOG with the NOTICE flag on the bottom row, in a region of its
    own over Desk's taskbar, as CELL shows it there too.
    """

    focus_marker = DAYBOOK_ALONE_FOCUS_MARKER
    (
        READY,
        PROMPT,
        HEAD_TYPED,
        EMOJI_DELETED,
        TASK_TYPED,
        CLICKED,
        INSERTED,
        ADDED,
        CHECKED,
        AUTOMATIONS,
        SCHEDULE_SELECTED,
        DELETE_ASKED,
        DELETE_CANCELLED,
        CALENDAR,
        NOTICE_WAIT,
        NOTICE,
    ) = range(16)

    def __init__(self, ready_markers: tuple[str, ...]):
        super().__init__(ready_markers)
        self._han_cell: tuple[int, int] | None = None  # (row, column) in CELL

    @property
    def final_stage(self) -> int:
        return self.NOTICE

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        return (self.focus_marker, mixed_text.visual(mixed_text.DAYBOOK_ENTRY))

    @staticmethod
    def _agenda(projection, bounds):
        """Daybook's agenda, when the tile carries exactly one."""

        left, top, right, bottom = bounds
        agendas = [
            claim
            for claim in projection.semantic_item_view_claims
            if left <= claim.left < claim.right <= right
            and top <= claim.top < claim.bottom <= bottom
            and claim.content.role is ItemViewRole.SECTIONS
        ]
        return agendas[0] if len(agendas) == 1 else None

    @staticmethod
    def _task(agenda, entry: str):
        """The agenda's item for ENTRY, required to be a task."""

        task = agenda.named(entry)
        if task is None:
            return None
        sections = {
            item.item_key: item.fields[0].text
            for item in agenda.content.items
            if item.role is ItemRole.SECTION
        }
        if (
            not task.state & ItemState.CHECKABLE
            or sections.get(task.parent_key, "TASKS") != "TASKS"
        ):
            raise PhysicalDesktopAcceptanceError(
                "Daybook's new task is not a checkable item of its TASKS section"
            )
        return task

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        bounds = _desk_content_bounds(projection)
        if self.AUTOMATIONS <= self.stage <= self.CALENDAR:
            return self._automations(offer, generation, projection, bounds, sender)
        prompt = _prompt_claim(projection, DAYBOOK_PROMPT_MARKER, bounds)
        collections = tuple(
            claim
            for kind in (ControlKind.TEXT_AREA, ControlKind.TEXT_GRID)
            for claim in _collection_claims_in(projection, kind, bounds)
        )
        if prompt is not None:
            _require_held_beneath_overlay(
                projection, prompt, bounds, DAYBOOK_MENU_SIGNATURE, "Daybook"
            )
            if (
                not any(claim.kind is ControlKind.TEXT_GRID for claim in collections)
                or self._agenda(projection, bounds) is None
            ):
                raise PhysicalDesktopAcceptanceError(
                    "Daybook's prompt withheld its calendar or agenda"
                )
        elif projection.menu_signatures != (DAYBOOK_MENU_SIGNATURE,) or not any(
            claim.kind is ControlKind.TEXT_GRID for claim in collections
        ):
            # A frame between the prompt and its document may lack them.
            return JourneyProgress()

        task = mixed_text.DAYBOOK_TASK
        emoji_end = task.index(mixed_text.DAYBOOK_EMOJI) + len(mixed_text.DAYBOOK_EMOJI)
        head = task[:emoji_end]
        shortened = task[: emoji_end - len(mixed_text.DAYBOOK_EMOJI)]
        entry = mixed_text.DAYBOOK_ENTRY

        if self.stage == self.READY:
            if prompt is not None:
                raise PhysicalDesktopAcceptanceError("Daybook's prompt was already open")
            return self._step("daybook-ready", "send_key", "ctrl+n", self.PROMPT,
                              offer, generation, sender)
        if self.stage == self.ADDED:
            # Enter closes the prompt; the agenda then shows the task.
            if prompt is not None:
                return JourneyProgress()
            return self._added(offer, generation, projection, bounds, entry, sender)
        if self.stage == self.CHECKED:
            agenda = self._agenda(projection, bounds)
            task = None if agenda is None else self._task(agenda, entry)
            if task is None or not task.state & ItemState.CHECKED:
                return JourneyProgress()
            _require_cell_text_in(offer, "[x]", bounds, _WHERE)
            return self._step("daybook-task-checked", "send_key", "f4",
                              self.AUTOMATIONS, offer, generation, sender)
        if self.stage == self.NOTICE_WAIT:
            notice = _notice_claim(projection, DAYBOOK_REMINDER_NOTICE)
            if notice is None:
                return self._wait(f"Desk's notice {DAYBOOK_REMINDER_NOTICE!r}")
            _require_notice(offer, notice, StatusSeverity.NEUTRAL)
            return self._done("daybook-reminder-notice", offer)
        if prompt is None:
            if self.stage == self.PROMPT:
                return JourneyProgress()
            raise PhysicalDesktopAcceptanceError("Daybook's prompt closed early")
        text = prompt.content.text
        if self.stage == self.PROMPT:
            if text:
                raise PhysicalDesktopAcceptanceError(
                    f"Daybook's prompt opened holding {text!r}"
                )
            return self._step("daybook-prompt-opened", "send_text", head,
                              self.HEAD_TYPED, offer, generation, sender)
        if self.stage == self.HEAD_TYPED:
            if text != head:
                return JourneyProgress()
            return self._step("daybook-prompt-head-typed", "send_key", "backspace",
                              self.EMOJI_DELETED, offer, generation, sender)
        if self.stage == self.EMOJI_DELETED:
            if text == head:
                return JourneyProgress()
            if text != shortened:
                raise PhysicalDesktopAcceptanceError(
                    "Backspace in Daybook's prompt did not delete the whole emoji "
                    f"sequence: {text!r}"
                )
            return self._step("daybook-emoji-sequence-deleted", "send_text",
                              task[len(shortened):], self.TASK_TYPED, offer,
                              generation, sender)
        if self.stage == self.TASK_TYPED:
            # The guest may paint between typed characters.
            if text != task:
                return JourneyProgress()
            _require_cell_text_in(offer, mixed_text.visual(task), bounds, _WHERE)
            cells = [
                (row, column)
                for row, column in offer.cell.find(mixed_text.DAYBOOK_HAN)
                if row == prompt.top
            ]
            if len(cells) != 1:
                raise PhysicalDesktopAcceptanceError(
                    "Daybook's prompt does not show its Han character once"
                )
            self._han_cell = cells[0]
            identity = prompt.identity
            value = (f"{identity.owner_id},{identity.owner_generation},"
                     f"{identity.control_id},0,{task.index(mixed_text.DAYBOOK_HAN)}")
            return self._step("daybook-mixed-task-typed", "text_place", value,
                              self.CLICKED, offer, generation, sender)
        if self.stage == self.CLICKED:
            # The caret is now before the Han character, and CELL's focused
            # caret marks its cells.
            row, column = self._han_cell
            if prompt.content.caret != task.index(mixed_text.DAYBOOK_HAN):
                return JourneyProgress()
            if not offer.cell.cells[row][column].attrs & ATTR_REVERSE:
                return JourneyProgress()
            return self._step("daybook-prompt-caret-on-han", "send_text",
                              mixed_text.DAYBOOK_INSERT, self.INSERTED, offer,
                              generation, sender)
        if text != entry:
            return JourneyProgress()
        return self._step("daybook-prompt-text-inserted-at-click", "send_key", "enter",
                          self.ADDED, offer, generation, sender)

    def _automations(self, offer, generation, projection, bounds, sender):
        """Ask to delete the daily reminder from Daybook's automations, keep
        it through Cancel, and return to the calendar."""

        dialog = _dialog_claim(projection, DAYBOOK_DELETE_QUESTION, bounds)
        if self.stage == self.DELETE_ASKED:
            if dialog is None:
                return self._wait("Daybook's question after Delete")
            value = _cancel_of_confirm(offer, projection, dialog, bounds, DAYBOOK_DELETE,
                                       DAYBOOK_MENU_SIGNATURE, "Daybook", _WHERE)
            return self._step("daybook-delete-question-shown", "activate_button", value,
                              self.DELETE_CANCELLED, offer, generation, sender)
        if dialog is not None:
            return self._wait("Daybook's question to close after Cancel")
        if self.stage == self.CALENDAR:
            agenda = self._agenda(projection, bounds)
            task = None if agenda is None else self._task(agenda, mixed_text.DAYBOOK_ENTRY)
            if task is None or not _collection_claims_in(
                projection, ControlKind.TEXT_GRID, bounds
            ):
                return self._wait("Daybook's calendar after F4")
            if not task.state & ItemState.CHECKED:
                raise PhysicalDesktopAcceptanceError(
                    "Daybook's task lost its check in the automations"
                )
            self.stage = self.NOTICE_WAIT
            self.frame_barrier = offer.offer_id
            return JourneyProgress(self._milestone("daybook-calendar-shown-again"))
        automations = self._agenda(projection, bounds)
        schedule = None if automations is None else automations.named(DAYBOOK_DAILY_SCHEDULE)
        if schedule is None:
            if (
                self.stage == self.DELETE_CANCELLED
                and automations is not None
                and automations.named(DAYBOOK_ACTIVE_SECTION) is not None
            ):
                raise PhysicalDesktopAcceptanceError(
                    "Cancel did not keep Daybook's daily reminder"
                )
            return self._wait(f"Daybook's automations listing {DAYBOOK_DAILY_SCHEDULE!r}")
        if self.stage == self.AUTOMATIONS:
            return self._step("daybook-automations-shown", "item_select",
                              automations.value(schedule.item_key),
                              self.SCHEDULE_SELECTED, offer, generation, sender)
        if self.stage == self.SCHEDULE_SELECTED:
            selected = automations.selected
            if selected is None or selected.item_key != schedule.item_key:
                return self._wait(f"{DAYBOOK_DAILY_SCHEDULE!r} selected")
            return self._step("daybook-daily-reminder-selected", "send_key", "delete",
                              self.DELETE_ASKED, offer, generation, sender)
        _require_cell_text_in(offer, DAYBOOK_DAILY_SCHEDULE, bounds, _WHERE)
        return self._step("daybook-delete-cancelled", "send_key", "f4",
                          self.CALENDAR, offer, generation, sender)

    def _added(self, offer, generation, projection, bounds, entry, sender):
        agenda = self._agenda(projection, bounds)
        task = None if agenda is None else self._task(agenda, entry)
        if task is None:
            return JourneyProgress()
        if task.state & ItemState.CHECKED:
            raise PhysicalDesktopAcceptanceError("Daybook's new task started checked")
        _require_cell_text_in(offer, mixed_text.visual(entry), bounds, _WHERE)
        return self._step("daybook-mixed-task-added", "item_check",
                          agenda.value(task.item_key), self.CHECKED, offer,
                          generation, sender)


class FexpAloneJourney(_AppletJourney):
    """Desk with File Explorer: select a file, then preview a picture, and
    open a directory in its detail table, then expand, select, and collapse
    in its folder tree, all through item and tab events.

    The detail table is a TABLE item view with Name, Size (a number column),
    and Type columns, and the sidebar a TREE whose top rows are the places
    of File Explorer's set, by label: in the linked build the one place over
    the boot volume's root, and with the user volume (USER_VOLUME) the
    documents place, the records place and the origin, in that order, the
    first listed in the table.  A SELECT on large.txt's row selects it and
    the status bar shows its path, after its place's label when the set
    holds several places.  F2
    opens the rename prompt holding the name, a TEXT field in a modal region
    over the tile with the table and tree rich and inactive beneath it; a
    PLACE at the name's start and an EXTEND to the end of its stem, as the
    viewer sends a drag, select the stem, typing replaces it, and Enter
    renames large.txt to notes.txt, which stays selected while File
    Explorer says it was renamed in a neutral notice.  Delete then asks
    before it deletes the file: File Explorer's dialog, in a modal region
    over the tile with its menu bar and every root, those it covers too,
    rich and inactive beneath it, offers Delete, destructive, and Cancel, the
    default, and pressing Cancel closes it and leaves the file listed and
    selected.  Ctrl+G opens the Go to prompt holding the folder shown, the
    root, and a path typed after it names nothing: Enter closes the prompt,
    and File Explorer warns that the path was not found, in the app shell's
    notice, a DIALOG with the NOTICE flag and the warning's meaning on the
    bottom row, as CELL shows it there too.  A
    SELECT on sunset.qoi's row loads its preview, and activating the
    Preview tab shows it: the rich frame shows it as an IMAGE once the
    terminal holds it, while CELL beneath shows what the picture is and
    draws none of it.  Activating the Details tab brings the table back
    and the picture goes.  The Preview tab shows it again; notes.txt's
    preview is text, with no picture; and guide.md's is a DOCUMENT from its
    first heading, with its figure, the same picture, in view and shown
    rich as an IMAGE in the picture rows the document leaves it.  SCROLL
    moves it down until its last block shows, on the way showing the figure
    partly scrolled out: the IMAGE keeps the figure's whole rectangle and
    paints only the part the document shows.  A FOLLOW on the last block's
    link to the first heading puts the heading back at the top, and a
    FOLLOW on its link to notes.md selects that file and previews it as a
    document too.  sample.pdf's preview is a DOCUMENT from its first
    page's start; a FOLLOW on its link to the last page shows that page;
    the key c shows its outline as a LIST in the document's place, and an
    OPEN on its Pictures entry shows the second page from its start, its
    JPEG photograph and its picture of samples each shown rich as an IMAGE,
    with CELL beneath saying what the photograph is.  encrypted.pdf, read
    with the empty password, shows the same title.  sunset.qoi, selected
    once more, shows rich again.

    On the user volume File Explorer then works across its places, each
    through the place's row in the tree and each change with File
    Explorer's notice.  Ctrl+Shift+N opens the New folder prompt, a TEXT
    field in a modal region over the tile, and the name typed into it makes
    a folder in the documents place, listed and selected.  welcome.txt, cut
    and pasted onto the folder, leaves the listing, and the folder, opened,
    lists it.  A SELECT on the origin's row lists its folder, Go to takes
    the folder of File Explorer's own shipped configuration there, and
    fexplorer.toml, copied there and pasted with the documents place's row
    selected, appears in the documents place with the size it showed in the
    origin.  The same paste with the origin's row selected is refused with
    a warning that the place is read-only.  A file of the records place,
    cut and pasted into the documents place, is refused with a warning that
    the source's place is read-only; the records place lists it still, and
    the documents place lists neither it nor welcome.txt.

    An OPEN on a directory's row lists that directory: on the user volume
    the folder the journey made.  An EXPAND on the
    tree's root shows its entries, a SELECT on one of its directories lists
    that directory, and a COLLAPSE on the root hides them, which moves the
    selection back to the root and lists it again.  CELL shows the rows
    throughout.

    Last, Alt+H opens Desk's launcher, an overlay document that is a
    dialog titled Applets, modal over the whole screen, whose status and
    hint lines are its message and whose catalog, a two-column item view,
    lies active inside it; while it is open File Explorer's lists stay rich
    beneath it, inactive.  An OPEN on its File Explorer row focuses the
    running applet and closes the launcher.

    On a paced link the first preview's upload takes long enough to check
    that the screen keeps answering input while a picture uploads.  Once
    the terminal has taken some of the picture's chunks, an EXPAND on the
    tree's root must be answered by a frame the terminal commits while the
    upload is still open, before the picture arrives; more chunks follow
    it, and the picture then shows.  A COLLAPSE on the root puts the tree
    back before the journey goes on.
    """

    focus_marker = FEXP_ALONE_FOCUS_MARKER
    (
        READY,
        FILE_SELECTED,
        RENAME_PROMPT,
        RENAME_PLACED,
        RENAME_SELECTED,
        RENAME_TYPED,
        RENAMED,
        DELETE_ASKED,
        DELETE_CANCELLED,
        GOTO_PROMPT,
        GOTO_TYPED,
        GOTO_WARNED,
        PICTURE_SELECTED,
        PICTURE_PREVIEWED,
        PICTURE_DETAILS,
        PICTURE_PREVIEWED_AGAIN,
        PICTURE_DETAILS_AGAIN,
        TEXT_SELECTED,
        TEXT_PREVIEWED,
        TEXT_DETAILS,
        DOCUMENT_SELECTED,
        DOCUMENT_PREVIEWED,
        DOCUMENT_SCROLLED,
        DOCUMENT_TOP,
        LINKED_DOCUMENT,
        DOCUMENT_DETAILS,
        PDF_SELECTED,
        PDF_PREVIEWED,
        PDF_LAST_PAGE,
        PDF_CONTENTS,
        PDF_OUTLINE_CLOSED,
        PDF_PICTURES,
        PDF_DETAILS,
        ENCRYPTED_SELECTED,
        ENCRYPTED_PREVIEWED,
        ENCRYPTED_DETAILS,
        PICTURE_RESELECTED,
        PICTURE_PREVIEWED_LAST,
        DETAILS_SHOWN,
        # On the user volume only, from here to DOCUMENTS_RELISTED.
        FOLDER_PROMPT,
        FOLDER_TYPED,
        FOLDER_MADE,
        MOVE_SELECTED,
        MOVE_CUT,
        FOLDER_TARGETED,
        MOVED,
        FOLDER_OPENED,
        ORIGIN_LISTED,
        ORIGIN_GOTO,
        ORIGIN_GOTO_TYPED,
        SHIPPED_LISTED,
        SHIPPED_SELECTED,
        SHIPPED_COPIED,
        DOCUMENTS_TARGETED,
        COPY_PASTED,
        ORIGIN_TARGETED,
        ORIGIN_REFUSED,
        RECORDS_LISTED,
        RECORD_SELECTED,
        RECORD_CUT,
        RECORD_TARGETED,
        RECORD_REFUSED,
        RECORDS_KEPT,
        DOCUMENTS_RELISTED,
        DIRECTORY_OPENED,
        TREE_EXPANDED,
        TREE_CHILD_SELECTED,
        TREE_COLLAPSED,
        LAUNCHER_OPENED,
        LAUNCHER_CLOSED,
    ) = range(70)
    _DOCUMENT_STAGES = (DOCUMENT_PREVIEWED, DOCUMENT_SCROLLED, DOCUMENT_TOP,
                        LINKED_DOCUMENT)
    _PDF_STAGES = (PDF_PREVIEWED, PDF_LAST_PAGE, PDF_CONTENTS, PDF_OUTLINE_CLOSED,
                   PDF_PICTURES, ENCRYPTED_PREVIEWED)
    # Each Preview tab stage: what it shows, and the Details stage after it.
    _PREVIEWS = {
        PICTURE_PREVIEWED: (True, PICTURE_DETAILS),
        PICTURE_PREVIEWED_AGAIN: (True, PICTURE_DETAILS_AGAIN),
        TEXT_PREVIEWED: (False, TEXT_DETAILS),
        PICTURE_PREVIEWED_LAST: (True, DETAILS_SHOWN),
    }

    def __init__(self, ready_markers: tuple[str, ...], *, paced_link: bool = False,
                 user_volume: bool = False):
        super().__init__(ready_markers)
        self._user_volume = user_volume
        self._place_labels = (
            USER_VOLUME_PLACE_LABELS if user_volume else (FEXP_PLACE_LABEL,)
        )
        # The stages in which a frame has shown the notice the stage waits
        # for; each lasts a second or two, so the input after it may be
        # retried once it is gone.
        self._noticed: set[int] = set()
        # What the origin's listing showed of the shipped file in its Size
        # column, and the records place's file a cut takes.
        self._shipped_size: str | None = None
        self._cut_file: str | None = None
        self._directory: str | None = None
        # The document's top, as (block key, rows above), before the last
        # scroll step.
        self._scrolled_from: tuple[int, int] | None = None
        # Whether a scroll step has shown the document's figure partly
        # scrolled out.
        self._figure_clipped = False
        # Whether a frame has shown File Explorer's notices, that the file
        # was renamed and the warning.  Each lasts a second or two, so the
        # input after it may be retried once it is gone.
        self._renamed = False
        self._warned = False
        # The upload check's step: pending, sent, answered, shown, or None
        # when there is none or it is over.
        self._probe = "pending" if paced_link else None
        self._frames: dict[str, int] | None = None
        self.evidence = {"paced_upload": {}} if paced_link else None

    @property
    def final_stage(self) -> int:
        return self.LAUNCHER_CLOSED

    @property
    def acts_between_frames(self) -> bool:
        # The screen may not change while the picture uploads, so the check
        # sends its input on the status that shows the upload under way.
        return self._probe == "pending" and self.stage == self.PICTURE_PREVIEWED

    def observe_status(self, status) -> None:
        rich = status.get("rich_terminal") if isinstance(status, dict) else None
        counts = rich.get("frames_by_type") if isinstance(rich, dict) else None
        if isinstance(counts, dict):
            self._frames = {
                name: int(counts.get(f"0x{int(kind):04X}", 0))
                for name, kind in _UPLOAD_FRAMES.items()
            }

    def _uploading(self) -> bool:
        """The terminal holds one upload open and has taken some chunks."""

        frames = self._frames
        return frames is not None and (
            frames["resource_begin"]
            == frames["resource_commit"] + frames["resource_abort"] + 1
        ) and frames["resource_chunk"] > 0

    def _record(self, step: str) -> dict[str, int]:
        frames = dict(self._frames)
        self.evidence["paced_upload"][step] = frames
        return frames

    def _probe_upload(self, offer, generation, projection, sender, pictures):
        """The upload check, while the first preview's picture uploads; None
        once it is over."""

        tree = self._tree(projection)
        if tree is None:
            return self._wait("File Explorer's folder tree")
        root = tree.content.items[0]
        expanded = bool(root.state & ItemState.EXPANDED) and any(
            item.parent_key == root.item_key for item in tree.content.items
        )
        if self._probe == "pending":
            if pictures:
                raise PhysicalDesktopAcceptanceError(
                    f"{FEXPLORER_PICTURE} arrived before input could be sent during "
                    "its upload; the paced link is too fast for this check"
                )
            if expanded:
                raise PhysicalDesktopAcceptanceError("the tree's root began expanded")
            if not self._uploading():
                return self._wait(f"{FEXPLORER_PICTURE}'s upload under way")
            self._record("sent")
            self._probe = "sent"
            return self._step("fexp-input-sent-during-upload", "item_expand",
                              tree.value(root.item_key), self.stage, offer,
                              generation, sender)
        sent = self.evidence["paced_upload"]["sent"]
        if self._probe == "sent":
            if not expanded:
                return self._wait("the tree's root expanded during the upload")
            answered = self._record("answered")
            if pictures or answered["resource_commit"] != sent["resource_commit"]:
                raise PhysicalDesktopAcceptanceError(
                    f"{FEXPLORER_PICTURE} arrived before the frame answering "
                    "input sent during its upload"
                )
            if answered["resource_abort"] != sent["resource_abort"]:
                raise PhysicalDesktopAcceptanceError(
                    f"{FEXPLORER_PICTURE}'s upload stopped while it still showed"
                )
            if answered["present_commit"] <= sent["present_commit"]:
                raise PhysicalDesktopAcceptanceError(
                    "the terminal committed no frame while the picture uploaded"
                )
            self._probe = "answered"
            self.frame_barrier = offer.offer_id
            return JourneyProgress(self._milestone("fexp-input-answered-during-upload"))
        if self._probe == "answered":
            if not pictures:
                return self._wait(f"{FEXPLORER_PICTURE} shown rich after its upload")
            shown = self._record("shown")
            answered = self.evidence["paced_upload"]["answered"]
            if shown["resource_commit"] <= sent["resource_commit"]:
                raise PhysicalDesktopAcceptanceError(
                    f"{FEXPLORER_PICTURE} shows with no committed upload"
                )
            if shown["resource_chunk"] <= answered["resource_chunk"]:
                raise PhysicalDesktopAcceptanceError(
                    "no chunk of the picture followed the frame answering input"
                )
            self._probe = "shown"
            return self._step("fexp-picture-shown-after-input", "item_collapse",
                              tree.value(root.item_key), self.stage, offer,
                              generation, sender)
        if expanded:
            return self._wait("the tree's root collapsed again")
        self._probe = None
        return None

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        return (self.focus_marker, FEXP_RENAMED)

    def _goto(self, offer, generation, sender, goto) -> JourneyProgress:
        """The Go to prompt: it opens holding the listed folder, a place's
        root; type a path after it, and Enter.  In the documents place the
        path names nothing; in the origin it is the folder of File
        Explorer's shipped configuration."""

        if self.stage in (self.GOTO_PROMPT, self.GOTO_TYPED):
            opened, typing, entered = self.GOTO_PROMPT, self.GOTO_TYPED, self.GOTO_WARNED
            path, name = FEXP_GOTO_MISSING, "goto"
        else:
            opened, typing, entered = self.ORIGIN_GOTO, self.ORIGIN_GOTO_TYPED, self.SHIPPED_LISTED
            path, name = FEXP_SHIPPED_FOLDER, "origin-goto"
        if goto is None:
            if self.stage == opened:
                return self._wait("File Explorer's Go to prompt after Ctrl+G")
            raise PhysicalDesktopAcceptanceError("File Explorer's Go to prompt closed early")
        text = goto.content.text
        if self.stage == opened:
            if text != "/":
                raise PhysicalDesktopAcceptanceError(
                    f"File Explorer's Go to prompt opened holding {text!r}"
                )
            return self._step(f"fexp-{name}-opened", "send_text", path,
                              typing, offer, generation, sender)
        typed = "/" + path
        if text != typed:
            if typed.startswith(text):
                return self._wait("the path typed into the Go to prompt")
            raise PhysicalDesktopAcceptanceError(
                f"typing into File Explorer's Go to prompt gave {text!r}"
            )
        return self._step(f"fexp-{name}-typed", "send_key", "enter", entered,
                          offer, generation, sender)

    def _status_path(self, path: str, label: str | None = None) -> str:
        """PATH, a path in the place labelled LABEL, by default the documents
        place, as File Explorer's status bar shows it: after the place's
        label when its set holds several places."""

        if len(self._place_labels) == 1:
            return path
        return (self._place_labels[0] if label is None else label) + path

    def _notice_seen(self, offer, projection, message: str, severity) -> bool:
        """Whether a frame in this stage has shown File Explorer's notice
        MESSAGE, which must carry SEVERITY and show in CELL on its row."""

        if self.stage in self._noticed:
            return True
        notice = _notice_claim(projection, message)
        if notice is None:
            return False
        _require_notice(offer, notice, severity)
        self._noticed.add(self.stage)
        return True

    @staticmethod
    def _selected(table, name: str) -> bool:
        selected = table.selected
        return selected is not None and selected.fields[0].text == name

    def _select_row(self, table, name, milestone, target, offer, generation, sender,
                    *, selection_shown: bool):
        """Select NAME's row in the table, scrolling it into view first.
        SELECTION_SHOWN says whether the status bar already shows that row's
        path as the selection.

        The table shows a row selected only when that row is File Explorer's
        selection, and no row when its selection is the listed folder itself
        or lies elsewhere (LST-DESELECT), so a SELECT on any row chooses it.
        A highlighted row the status bar does not show as the selection fails
        the journey."""

        row = table.named(name)
        if row is None:
            raise PhysicalDesktopAcceptanceError(f"File Explorer's listing has no {name}")
        if not self._shown(table, row):
            toward = -1 if row.ordinal < table.content.viewport_first else 1
            return self._step("fexp-table-scrolled", "item_scroll", table.value(toward),
                              self.stage, offer, generation, sender)
        highlighted = table.selected
        if (
            highlighted is not None
            and highlighted.item_key == row.item_key
            and not selection_shown
        ):
            raise PhysicalDesktopAcceptanceError(
                f"File Explorer's table highlights {name}, which File Explorer has "
                "not selected"
            )
        return self._step(milestone, "item_select", table.value(row.item_key), target,
                          offer, generation, sender)

    def _place_listed(self, tree, place, projection, bounds) -> bool:
        """Whether PLACE's row in the tree is selected, which lists its
        folder: the status bar then shows that folder in the place."""

        chosen = tree.selected
        return (
            chosen is not None
            and chosen.item_key == place.item_key
            and _status_shows(projection, self._status_path("/", place.fields[0].text), bounds)
        )

    def _open_directory(self, table, milestone, offer, generation, sender):
        """Open the first directory the listing shows."""

        directories = [
            item
            for item in table.content.shown_items()
            if item.fields[-1].text == "dir"
        ]
        if not directories:
            raise PhysicalDesktopAcceptanceError(
                "File Explorer's root shows no directory to open"
            )
        self._directory = directories[0].fields[0].text
        return self._step(milestone, "item_open", table.value(directories[0].item_key),
                          self.DIRECTORY_OPENED, offer, generation, sender)

    def _across(self, offer, generation, projection, sender, table, tree, places, goto):
        """On the user volume: make a folder in the documents place and move
        a document into it, copy a shipped file from the origin into the
        documents place, and see a paste into the origin and a cut from the
        records place refused, each through the place's row in the tree."""

        bounds = _desk_content_bounds(projection)
        documents, records, origin = places
        documents_label = documents.fields[0].text
        folder = _prompt_claim(projection, FEXP_FOLDER_LABEL, bounds)
        if folder is not None:
            _require_held_beneath_overlay(
                projection, folder, bounds, FEXPLORER_MENU_SIGNATURE, "File Explorer"
            )
        stage = self.stage
        if stage == self.FOLDER_PROMPT:
            if folder is None:
                return self._wait("File Explorer's New folder prompt after Ctrl+Shift+N")
            if folder.content.text:
                raise PhysicalDesktopAcceptanceError(
                    f"File Explorer's New folder prompt opened holding {folder.content.text!r}"
                )
            _require_cell_text_in(offer, FEXP_FOLDER_LABEL, bounds, _WHERE)
            return self._step("fexp-folder-prompt-opened", "send_text", FEXP_FOLDER,
                              self.FOLDER_TYPED, offer, generation, sender)
        if stage == self.FOLDER_TYPED:
            if folder is None:
                raise PhysicalDesktopAcceptanceError(
                    "File Explorer's New folder prompt closed early"
                )
            text = folder.content.text
            if text != FEXP_FOLDER:
                if FEXP_FOLDER.startswith(text):
                    return self._wait("the folder's name typed into the New folder prompt")
                raise PhysicalDesktopAcceptanceError(
                    f"typing into File Explorer's New folder prompt gave {text!r}"
                )
            return self._step("fexp-folder-named", "send_key", "enter", self.FOLDER_MADE,
                              offer, generation, sender)
        if folder is not None:
            return self._wait("File Explorer's New folder prompt closed")
        if stage in (self.ORIGIN_GOTO, self.ORIGIN_GOTO_TYPED):
            return self._goto(offer, generation, sender, goto)
        if goto is not None:
            return self._wait("the Go to prompt closed")

        def shows(path: str, place=documents) -> bool:
            return _status_shows(projection, self._status_path(path, place.fields[0].text),
                                 bounds)

        def notice(message: str, severity=StatusSeverity.NEUTRAL) -> bool:
            return self._notice_seen(offer, projection, message, severity)

        def step(milestone: str, method: str, value: str, target: int) -> JourneyProgress:
            return self._step(milestone, method, value, target, offer, generation, sender)

        def to_place(milestone: str, place, target: int) -> JourneyProgress:
            return step(milestone, "item_select", tree.value(place.item_key), target)

        folder_path = "/" + FEXP_FOLDER
        if stage == self.FOLDER_MADE:
            row = table.named(FEXP_FOLDER)
            if row is None or not self._selected(table, FEXP_FOLDER) or not shows(folder_path):
                return self._wait(f"{FEXP_FOLDER} listed and selected in {documents_label}")
            if row.fields[-1].text != "dir":
                raise PhysicalDesktopAcceptanceError(
                    f"File Explorer made {FEXP_FOLDER} a {row.fields[-1].text}, not a folder"
                )
            if not notice(FEXP_FOLDER_NOTICE):
                return self._wait(f"File Explorer's notice {FEXP_FOLDER_NOTICE!r}")
            return self._select_row(table, FEXP_MOVED, "fexp-folder-made", self.MOVE_SELECTED,
                                    offer, generation, sender,
                                    selection_shown=shows("/" + FEXP_MOVED))
        if stage == self.MOVE_SELECTED:
            if not self._selected(table, FEXP_MOVED) or not shows("/" + FEXP_MOVED):
                return self._wait(f"{FEXP_MOVED} selected")
            return step("fexp-move-selected", "send_key", "ctrl+x", self.MOVE_CUT)
        if stage == self.MOVE_CUT:
            if not notice(FEXP_CUT_NOTICE):
                return self._wait(f"File Explorer's notice {FEXP_CUT_NOTICE!r}")
            return self._select_row(table, FEXP_FOLDER, "fexp-move-cut", self.FOLDER_TARGETED,
                                    offer, generation, sender,
                                    selection_shown=shows(folder_path))
        if stage == self.FOLDER_TARGETED:
            if not self._selected(table, FEXP_FOLDER) or not shows(folder_path):
                return self._wait(f"{FEXP_FOLDER} selected")
            return step("fexp-folder-targeted", "send_key", "ctrl+v", self.MOVED)
        if stage == self.MOVED:
            if not notice(FEXP_PASTED_NOTICE):
                return self._wait(f"File Explorer's notice {FEXP_PASTED_NOTICE!r}")
            if table.named(FEXP_MOVED) is not None:
                return self._wait(f"{FEXP_MOVED} gone from {documents_label}'s listing")
            row = table.named(FEXP_FOLDER)
            if row is None:
                raise PhysicalDesktopAcceptanceError(
                    f"{documents_label} lost {FEXP_FOLDER} in the move"
                )
            return step("fexp-moved", "item_open", table.value(row.item_key),
                        self.FOLDER_OPENED)
        if stage == self.FOLDER_OPENED:
            if (
                table.named(FEXP_MOVED) is None
                or table.named(FEXP_RENAMED) is not None
                or not shows(folder_path)
            ):
                return self._wait(f"{FEXP_FOLDER} listing {FEXP_MOVED}")
            return to_place("fexp-moved-into-folder", origin, self.ORIGIN_LISTED)
        if stage == self.ORIGIN_LISTED:
            if not self._place_listed(tree, origin, projection, bounds):
                return self._wait(f"{origin.fields[0].text} selected and listed")
            return step("fexp-origin-listed", "send_key", "ctrl+g", self.ORIGIN_GOTO)
        shipped_folder = "/" + FEXP_SHIPPED_FOLDER
        if stage == self.SHIPPED_LISTED:
            if not shows(shipped_folder, origin) or table.named(FEXP_SHIPPED) is None:
                return self._wait(f"{shipped_folder} listed in {origin.fields[0].text}")
            return self._select_row(
                table, FEXP_SHIPPED, "fexp-shipped-listed", self.SHIPPED_SELECTED, offer,
                generation, sender,
                selection_shown=shows(f"{shipped_folder}/{FEXP_SHIPPED}", origin))
        if stage == self.SHIPPED_SELECTED:
            if (
                not self._selected(table, FEXP_SHIPPED)
                or not shows(f"{shipped_folder}/{FEXP_SHIPPED}", origin)
            ):
                return self._wait(f"{FEXP_SHIPPED} selected in {origin.fields[0].text}")
            row = table.selected
            if row.fields[-1].text != "file":
                raise PhysicalDesktopAcceptanceError(f"{FEXP_SHIPPED} is not listed as a file")
            self._shipped_size = row.fields[1].text
            return step("fexp-shipped-selected", "send_key", "ctrl+c", self.SHIPPED_COPIED)
        if stage == self.SHIPPED_COPIED:
            if not notice(FEXP_COPIED_NOTICE):
                return self._wait(f"File Explorer's notice {FEXP_COPIED_NOTICE!r}")
            return to_place("fexp-shipped-copied", documents, self.DOCUMENTS_TARGETED)
        if stage == self.DOCUMENTS_TARGETED:
            if (
                not self._place_listed(tree, documents, projection, bounds)
                or table.named(FEXP_FOLDER) is None
            ):
                return self._wait(f"{documents_label} selected and listed")
            if table.named(FEXP_SHIPPED) is not None:
                raise PhysicalDesktopAcceptanceError(
                    f"{documents_label} lists {FEXP_SHIPPED} before the paste"
                )
            return step("fexp-documents-targeted", "send_key", "ctrl+v", self.COPY_PASTED)
        if stage == self.COPY_PASTED:
            if not notice(FEXP_PASTED_NOTICE):
                return self._wait(f"File Explorer's notice {FEXP_PASTED_NOTICE!r}")
            row = table.named(FEXP_SHIPPED)
            if row is None:
                return self._wait(f"the copy of {FEXP_SHIPPED} in {documents_label}")
            shown = (row.fields[1].text, row.fields[-1].text)
            if shown != (self._shipped_size, "file"):
                raise PhysicalDesktopAcceptanceError(
                    f"the copy of {FEXP_SHIPPED} shows {shown!r}, not "
                    f"{(self._shipped_size, 'file')!r}"
                )
            _require_cell_text_in(offer, FEXP_SHIPPED, bounds, _WHERE)
            return to_place("fexp-shipped-pasted", origin, self.ORIGIN_TARGETED)
        if stage == self.ORIGIN_TARGETED:
            if not self._place_listed(tree, origin, projection, bounds):
                return self._wait(f"{origin.fields[0].text} selected and listed")
            return step("fexp-origin-targeted", "send_key", "ctrl+v", self.ORIGIN_REFUSED)
        if stage == self.ORIGIN_REFUSED:
            if not notice(FEXP_READ_ONLY_NOTICE, StatusSeverity.WARNING):
                return self._wait(f"File Explorer's warning {FEXP_READ_ONLY_NOTICE!r}")
            return to_place("fexp-origin-paste-refused", records, self.RECORDS_LISTED)
        if stage == self.RECORDS_LISTED:
            if not self._place_listed(tree, records, projection, bounds):
                return self._wait(f"{records.fields[0].text} selected and listed")
            files = [
                item for item in table.content.shown_items() if item.fields[-1].text == "file"
            ]
            if not files:
                raise PhysicalDesktopAcceptanceError(
                    f"File Explorer's {records.fields[0].text} lists no file"
                )
            self._cut_file = files[0].fields[0].text
            return self._select_row(
                table, self._cut_file, "fexp-records-listed", self.RECORD_SELECTED, offer,
                generation, sender, selection_shown=shows("/" + self._cut_file, records))
        record = "/" + self._cut_file if self._cut_file is not None else None
        if stage == self.RECORD_SELECTED:
            if not self._selected(table, self._cut_file) or not shows(record, records):
                return self._wait(f"{self._cut_file} selected in {records.fields[0].text}")
            return step("fexp-record-selected", "send_key", "ctrl+x", self.RECORD_CUT)
        if stage == self.RECORD_CUT:
            if not notice(FEXP_CUT_NOTICE):
                return self._wait(f"File Explorer's notice {FEXP_CUT_NOTICE!r}")
            return to_place("fexp-record-cut", documents, self.RECORD_TARGETED)
        if stage == self.RECORD_TARGETED:
            if not self._place_listed(tree, documents, projection, bounds):
                return self._wait(f"{documents_label} selected and listed")
            return step("fexp-record-targeted", "send_key", "ctrl+v", self.RECORD_REFUSED)
        if stage == self.RECORD_REFUSED:
            if not notice(FEXP_READ_ONLY_SOURCE_NOTICE, StatusSeverity.WARNING):
                return self._wait(f"File Explorer's warning {FEXP_READ_ONLY_SOURCE_NOTICE!r}")
            return to_place("fexp-record-paste-refused", records, self.RECORDS_KEPT)
        if stage == self.RECORDS_KEPT:
            if not self._place_listed(tree, records, projection, bounds):
                return self._wait(f"{records.fields[0].text} selected and listed")
            if table.named(self._cut_file) is None:
                raise PhysicalDesktopAcceptanceError(
                    f"the refused cut took {self._cut_file} from {records.fields[0].text}"
                )
            return to_place("fexp-record-kept", documents, self.DOCUMENTS_RELISTED)
        if (
            not self._place_listed(tree, documents, projection, bounds)
            or table.named(FEXP_FOLDER) is None
        ):
            return self._wait(f"{documents_label} selected and listed")
        for name in (self._cut_file, FEXP_MOVED):
            if table.named(name) is not None:
                raise PhysicalDesktopAcceptanceError(f"{documents_label} lists {name}")
        if table.named(FEXP_SHIPPED) is None:
            raise PhysicalDesktopAcceptanceError(
                f"{documents_label} no longer lists the copy of {FEXP_SHIPPED}"
            )
        return self._open_directory(table, "fexp-documents-relisted", offer, generation,
                                    sender)

    def _rename(self, offer, generation, projection, sender, rename) -> JourneyProgress:
        """The rename prompt: select the name's stem, type over it, enter it."""

        if rename is None:
            if self.stage == self.RENAME_PROMPT:
                return self._wait("File Explorer's rename prompt after F2")
            raise PhysicalDesktopAcceptanceError("the rename prompt closed early")
        content = rename.content
        identity = rename.identity
        value = f"{identity.owner_id},{identity.owner_generation},{identity.control_id},0,{{}}"
        if self.stage == self.RENAME_PROMPT:
            if content.text != FEXP_FILE:
                raise PhysicalDesktopAcceptanceError(
                    f"the rename prompt holds {content.text!r}, not {FEXP_FILE!r}"
                )
            _require_cell_text_in(offer, FEXP_RENAME_LABEL, _desk_content_bounds(projection),
                                  _WHERE)
            return self._step("fexp-rename-prompt-opened", "text_place", value.format(0),
                              self.RENAME_PLACED, offer, generation, sender)
        if content.text != FEXP_FILE and self.stage != self.RENAME_TYPED:
            raise PhysicalDesktopAcceptanceError(
                f"selecting in the rename prompt changed its text to {content.text!r}"
            )
        if self.stage == self.RENAME_PLACED:
            if content.caret != 0:
                return self._wait("the rename prompt's caret at its start")
            return self._step("fexp-rename-caret-placed", "text_extend",
                              value.format(len(FEXP_RENAME_STEM)), self.RENAME_SELECTED,
                              offer, generation, sender)
        if self.stage == self.RENAME_SELECTED:
            if (content.anchor, content.caret) != (0, len(FEXP_RENAME_STEM)):
                return self._wait("the name's stem selected")
            return self._step("fexp-rename-stem-selected", "send_text", FEXP_RENAME_TYPED,
                              self.RENAME_TYPED, offer, generation, sender)
        suffix = FEXP_FILE[len(FEXP_RENAME_STEM):]
        typed = FEXP_RENAME_TYPED + suffix
        # The guest may paint after each typed scalar.
        if content.text == FEXP_FILE or content.text in {
            FEXP_RENAME_TYPED[:length] + suffix for length in range(1, len(FEXP_RENAME_TYPED))
        }:
            return self._wait("the typed name")
        if content.text != typed:
            raise PhysicalDesktopAcceptanceError(
                f"typing over the selected stem gave {content.text!r}, not {typed!r}"
            )
        return self._step("fexp-rename-stem-replaced", "send_key", "enter",
                          self.RENAMED, offer, generation, sender)

    @staticmethod
    def _launcher(projection: RichScreenProjection):
        """Desk's launcher: the one item view of two columns listing File
        Explorer."""

        views = [
            claim
            for claim in projection.semantic_item_view_claims
            if len(claim.content.columns) == 2
            and claim.named("File Explorer") is not None
        ]
        return views[0] if len(views) == 1 else None

    @staticmethod
    def _content_views(projection: RichScreenProjection, role, *, covered: bool = False):
        # With COVERED, the views a later region covers count too, such as
        # the table beneath File Explorer's question.
        left, top, right, bottom = _desk_content_bounds(projection)
        claims = projection.semantic_item_view_claims
        if covered:
            claims += tuple(claim for claim in projection.covered_root_claims
                            if isinstance(claim, _SemanticItemViewClaim))
        return [
            claim
            for claim in claims
            if left <= claim.left < claim.right <= right
            and top <= claim.top < claim.bottom <= bottom
            and claim.content.role is role
        ]

    @classmethod
    def _tree(cls, projection: RichScreenProjection):
        trees = cls._content_views(projection, ItemViewRole.TREE)
        return trees[0] if len(trees) == 1 else None

    @classmethod
    def _outline(cls, projection: RichScreenProjection, bounds):
        """The contents' tree shown in the document's place: the one TREE
        within the columns of the tabset holding the Preview tab, apart
        from the folder tree beside it; or None."""

        left, top, right, bottom = bounds
        tabsets = [
            tabset
            for tabset in projection.semantic_tabset_claims
            if left <= tabset.left < tabset.right <= right
            and top <= tabset.top < tabset.bottom <= bottom
            and any(tab.label == "Preview" for tab in tabset.tabs)
        ]
        if len(tabsets) != 1:
            return None
        trees = [
            view
            for view in cls._content_views(projection, ItemViewRole.TREE)
            if tabsets[0].left <= view.left < view.right <= tabsets[0].right
        ]
        return trees[0] if len(trees) == 1 else None

    @classmethod
    def _views(cls, projection: RichScreenProjection):
        tables = cls._content_views(projection, ItemViewRole.TABLE)
        trees = cls._content_views(projection, ItemViewRole.TREE)
        if len(tables) != 1 or len(trees) != 1:
            return None, None
        return tables[0], trees[0]

    @staticmethod
    def _shown(view, item) -> bool:
        content = view.content
        return (
            content.viewport_first
            <= item.ordinal
            < content.viewport_first + content.viewport_count
        )

    def _preview(self, offer, generation, projection, sender) -> JourneyProgress:
        """The Preview tab shows the picture rich, over what CELL says it is,
        or notes.txt's text with no picture; then the Details tab brings the
        table back."""

        picture, details_stage = self._PREVIEWS[self.stage]
        bounds = _desk_content_bounds(projection)
        _tab, selected = _tab_in(projection, bounds, "Preview", _WHERE)
        if not selected:
            return self._wait("the Preview tab selected")
        pictures = _image_claims_in(projection, bounds)
        if self._probe is not None and self.stage == self.PICTURE_PREVIEWED:
            progress = self._probe_upload(offer, generation, projection, sender, pictures)
            if progress is not None:
                return progress
        if picture:
            if not pictures:
                return self._wait(f"{FEXPLORER_PICTURE} shown rich")
            if len(pictures) != 1:
                raise PhysicalDesktopAcceptanceError(
                    f"File Explorer shows {len(pictures)} pictures for {FEXPLORER_PICTURE}"
                )
            shown, = pictures
            _require_picture_facts_in(
                offer, FEXPLORER_PICTURE_FACTS,
                (shown.left, shown.top, shown.right, shown.bottom), _WHERE,
            )
            milestone = f"fexp-picture-shown-{self.stage}"
        else:
            if pictures:
                return self._wait(f"{FEXPLORER_PICTURE} gone from the preview")
            if not any(
                FEXP_TEXT_LINE in line
                for claim in _collection_claims_in(projection, ControlKind.TEXT_AREA, bounds)
                for line in claim.visible_text
            ):
                return self._wait(f"{FEXP_RENAMED}'s text in the preview")
            milestone = "fexp-text-shown"
        details, _selected = _tab_in(projection, bounds, "Details", _WHERE)
        return self._step(milestone, "activate_tab", _tab_value(details),
                          details_stage, offer, generation, sender)

    @staticmethod
    def _document_claim(projection: RichScreenProjection, bounds):
        left, top, right, bottom = bounds
        documents = [
            claim
            for claim in projection.semantic_document_claims
            if left <= claim.left < claim.right <= right
            and top <= claim.top < claim.bottom <= bottom
        ]
        return documents[0] if len(documents) == 1 else None

    @staticmethod
    def _figure(projection: RichScreenProjection, document):
        """The document's figure with a row in view, as (block key, the
        rectangle its picture rows fill, the part shown), or None; and the
        IMAGE painting that part, or None while CELL shows it."""

        figures = [figure for figure in document.figures if figure[2] is not None]
        if not figures:
            return None, None
        if len(figures) != 1:
            raise PhysicalDesktopAcceptanceError(
                f"{FEXP_DOCUMENT} shows {len(figures)} figures"
            )
        figure = figures[0]
        images = [
            claim
            for claim in projection.semantic_image_claims
            if claim.figure == (document.identity, figure[0])
        ]
        return figure, images[0] if len(images) == 1 else None

    def _document(self, offer, generation, projection, sender) -> JourneyProgress:
        """guide.md's preview: a DOCUMENT from its first heading, with its
        figure shown rich, which the wheel scrolls to its end, showing the
        figure partly scrolled out on the way, whose link to that heading
        scrolls back, and whose link to notes.md selects and previews that
        file."""

        bounds = _desk_content_bounds(projection)
        _tab, selected = _tab_in(projection, bounds, "Preview", _WHERE)
        if not selected:
            return self._wait("the Preview tab selected")
        document = self._document_claim(projection, bounds)
        if self.stage == self.LINKED_DOCUMENT:
            if (
                document is None
                or document.block_with(FEXP_LINKED_TEXT) is None
                or not _status_shows(projection, self._status_path("/" + FEXP_LINKED_NAME),
                                     bounds)
            ):
                return self._wait(f"{FEXP_LINKED_NAME} selected and previewed as a document")
            details, _selected = _tab_in(projection, bounds, "Details", _WHERE)
            return self._step("fexp-document-file-link-followed", "activate_tab",
                              _tab_value(details), self.DOCUMENT_DETAILS, offer,
                              generation, sender)
        if document is None:
            return self._wait(f"{FEXP_DOCUMENT} previewed as a document")
        top = document.top_block
        at_top = (
            top is not None
            and top.kind is BlockKind.HEADING
            and top.text == FEXP_DOCUMENT_HEADING
            and document.content.viewport_row == 0
        )
        if self.stage == self.DOCUMENT_PREVIEWED:
            if not at_top:
                return self._wait(f"{FEXP_DOCUMENT} shown from its first heading")
            _require_cell_text_in(offer, FEXP_DOCUMENT_HEADING, bounds, _WHERE)
            figure, image = self._figure(projection, document)
            if figure is None or figure[1] != figure[2]:
                raise PhysicalDesktopAcceptanceError(
                    f"{FEXP_DOCUMENT}'s figure is not wholly in view at its top"
                )
            if image is None:
                return self._wait(f"{FEXP_DOCUMENT}'s figure shown rich")
            # CELL beneath shows what the picture is and draws none of it.
            shown = figure[2]
            _require_picture_facts_in(
                offer, FEXPLORER_PICTURE_FACTS,
                (shown.left, shown.top, shown.right, shown.bottom), _WHERE,
            )
            self._figure_clipped = False
            self._scrolled_from = (top.block_key, 0)
            return self._step("fexp-document-shown", "document_scroll",
                              document.value(FEXP_DOCUMENT_DETENTS),
                              self.DOCUMENT_SCROLLED, offer, generation, sender)
        if self.stage == self.DOCUMENT_SCROLLED:
            now = None if top is None else (top.block_key, document.content.viewport_row)
            if now is None or now == self._scrolled_from:
                return self._wait(f"{FEXP_DOCUMENT} scrolled")
            figure, image = self._figure(projection, document)
            if figure is not None and image is None:
                return self._wait(f"{FEXP_DOCUMENT}'s figure shown rich after the scroll")
            milestone = None
            if figure is not None and figure[1] != figure[2] and not self._figure_clipped:
                # The projection holds the IMAGE to the figure's whole
                # rectangle and to the part the document shows.
                self._figure_clipped = True
                milestone = "fexp-document-figure-clipped"
            end = document.block_with(FEXP_DOCUMENT_END)
            link = None if end is None else document.link(end, FEXP_DOCUMENT_TOP_LINK)
            if link is None:
                self._scrolled_from = now
                return self._step(milestone or "fexp-document-scrolled", "document_scroll",
                                  document.value(FEXP_DOCUMENT_DETENTS),
                                  self.DOCUMENT_SCROLLED, offer, generation, sender)
            if not self._figure_clipped:
                raise PhysicalDesktopAcceptanceError(
                    f"{FEXP_DOCUMENT}'s figure never showed partly scrolled out"
                )
            self._scrolled_from = None
            return self._step(milestone or "fexp-document-end-shown", "document_follow",
                              document.value(link.item_key, link.scalar_offset),
                              self.DOCUMENT_TOP, offer, generation, sender)
        if not at_top:
            return self._wait(f"{FEXP_DOCUMENT}'s first heading back at the top")
        item = document.block_with(f"{FEXP_DOCUMENT_FILE_LINK}, another document")
        link = None if item is None else document.link(item, FEXP_DOCUMENT_FILE_LINK)
        if link is None:
            raise PhysicalDesktopAcceptanceError(
                f"{FEXP_DOCUMENT} shows no link to {FEXP_LINKED_NAME}"
            )
        return self._step("fexp-document-heading-link-followed", "document_follow",
                          document.value(link.item_key, link.scalar_offset),
                          self.LINKED_DOCUMENT, offer, generation, sender)

    @staticmethod
    def _page_shown(document, label: str) -> bool:
        """Whether the root shows a row of the start of the page LABEL."""

        height = document.bottom - document.top
        return any(
            placed.block.kind is BlockKind.PAGE
            and placed.block.text == label
            and placed.top < height
            and placed.top + placed.rows > 0
            for placed in document.placed
        )

    def _pdf(self, offer, generation, projection, sender) -> JourneyProgress:
        """sample.pdf's preview: a DOCUMENT from its first page's start, whose
        link to the last page shows that page; the key c shows its outline
        as a TREE in the document's place, the title's entry open as the
        file says, and a COLLAPSE closes it; its Pictures entry then shows
        the second page from its start with its two pictures shown rich;
        and encrypted.pdf, read with the empty password, shows the same
        title."""

        bounds = _desk_content_bounds(projection)
        _tab, selected = _tab_in(projection, bounds, "Preview", _WHERE)
        if not selected:
            return self._wait("the Preview tab selected")
        document = self._document_claim(projection, bounds)
        if self.stage in (self.PDF_CONTENTS, self.PDF_OUTLINE_CLOSED):
            outline = self._outline(projection, bounds)
            shown = () if outline is None else tuple(
                (item.depth, item.fields[0].text) for item in outline.content.items
            )
            if self.stage == self.PDF_CONTENTS:
                expected, waiting = FEXP_PDF_OUTLINE, "shown as a tree"
            else:
                expected = tuple(entry for entry in FEXP_PDF_OUTLINE if entry[0] == 0)
                waiting = "shown with its title's entry closed"
            if shown != expected:
                return self._wait(f"{FEXP_PDF}'s outline {waiting}")
            if document is not None:
                raise PhysicalDesktopAcceptanceError(
                    f"{FEXP_PDF}'s outline did not take the document's place"
                )
            _require_cell_text_in(offer, FEXP_PDF_PICTURES, bounds, _WHERE)
            title = outline.named(FEXP_PDF_TITLE)
            if not title.state & ItemState.EXPANDABLE:
                raise PhysicalDesktopAcceptanceError(
                    f"{FEXP_PDF}'s outline cannot open or close its title's entry"
                )
            if self.stage == self.PDF_CONTENTS:
                lists = outline.content.items[1]
                if not title.state & ItemState.EXPANDED or lists.parent_key != title.item_key:
                    raise PhysicalDesktopAcceptanceError(
                        f"{FEXP_PDF}'s outline does not show its title's entry open"
                    )
                return self._step("fexp-pdf-outline-shown", "item_collapse",
                                  outline.value(title.item_key), self.PDF_OUTLINE_CLOSED,
                                  offer, generation, sender)
            if title.state & ItemState.EXPANDED:
                raise PhysicalDesktopAcceptanceError(
                    f"{FEXP_PDF}'s closed title entry still says it is open"
                )
            entry = outline.named(FEXP_PDF_PICTURES)
            return self._step("fexp-pdf-outline-closed", "item_open",
                              outline.value(entry.item_key), self.PDF_PICTURES,
                              offer, generation, sender)
        name = FEXP_PDF_ENCRYPTED if self.stage == self.ENCRYPTED_PREVIEWED else FEXP_PDF
        if document is None:
            return self._wait(f"{name} previewed as a document")
        top = document.top_block

        def at_start(label: str) -> bool:
            return (
                top is not None
                and top.kind is BlockKind.PAGE
                and top.text == label
                and document.content.viewport_row == 0
            )

        if self.stage in (self.PDF_PREVIEWED, self.ENCRYPTED_PREVIEWED):
            title = document.block_with(FEXP_PDF_TITLE)
            if not at_start("1") or title is None:
                return self._wait(f"{name} shown from its first page's start")
            if title.kind is not BlockKind.HEADING or title.level != 1:
                raise PhysicalDesktopAcceptanceError(
                    f"{name}'s title is not a heading of level 1"
                )
            _require_cell_text_in(offer, FEXP_PDF_TITLE, bounds, _WHERE)
            if self.stage == self.ENCRYPTED_PREVIEWED:
                details, _selected = _tab_in(projection, bounds, "Details", _WHERE)
                return self._step("fexp-pdf-encrypted-shown", "activate_tab",
                                  _tab_value(details), self.ENCRYPTED_DETAILS,
                                  offer, generation, sender)
            block = document.block_with(FEXP_PDF_LAST_LINK)
            link = None if block is None else document.link(block, FEXP_PDF_LAST_LINK)
            if link is None:
                raise PhysicalDesktopAcceptanceError(
                    f"{FEXP_PDF} shows no link to its last page"
                )
            return self._step("fexp-pdf-shown", "document_follow",
                              document.value(link.item_key, link.scalar_offset),
                              self.PDF_LAST_PAGE, offer, generation, sender)
        if self.stage == self.PDF_LAST_PAGE:
            if (
                at_start("1")
                or document.block_with(FEXP_PDF_CODE) is None
                or not self._page_shown(document, "3")
            ):
                return self._wait(f"{FEXP_PDF}'s last page shown")
            _require_cell_text_in(offer, FEXP_PDF_CODE, bounds, _WHERE)
            # The follow focused the preview, so the key reaches it.
            return self._step("fexp-pdf-link-followed", "send_text", "c",
                              self.PDF_CONTENTS, offer, generation, sender)
        if not at_start("2"):
            return self._wait(f"{FEXP_PDF}'s second page shown from its start")
        figures = [figure for figure in document.figures if figure[2] is not None]
        if len(figures) != 2:
            raise PhysicalDesktopAcceptanceError(
                f"{FEXP_PDF}'s second page shows {len(figures)} pictures from its start"
            )
        for key, _whole, _shown in figures:
            if not any(
                claim.figure == (document.identity, key)
                for claim in projection.semantic_image_claims
            ):
                return self._wait(f"{FEXP_PDF}'s pictures shown rich")
        # The photograph is the first, wholly in view.
        _key, whole, shown = figures[0]
        if whole != shown:
            raise PhysicalDesktopAcceptanceError(
                f"{FEXP_PDF}'s photograph is not wholly in view at its page's start"
            )
        _require_picture_facts_in(
            offer, FEXP_PDF_PHOTO_FACTS,
            (shown.left, shown.top, shown.right, shown.bottom), _WHERE,
        )
        details, _selected = _tab_in(projection, bounds, "Details", _WHERE)
        return self._step("fexp-pdf-pictures-shown", "activate_tab", _tab_value(details),
                          self.PDF_DETAILS, offer, generation, sender)

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        launcher = self._launcher(projection)
        if self.stage == self.LAUNCHER_OPENED:
            if launcher is None:
                return self._wait("Desk's launcher listing File Explorer")
            # File Explorer's table and tree stay rich in the layer beneath
            # the launcher, which the launcher's check holds inactive.  The
            # launcher's own list, of two columns, is a table too.
            tables = [view for view in
                      self._content_views(projection, ItemViewRole.TABLE, covered=True)
                      if view.identity != launcher.identity]
            trees = self._content_views(projection, ItemViewRole.TREE, covered=True)
            if len(tables) != 1 or len(trees) != 1:
                raise PhysicalDesktopAcceptanceError(
                    "File Explorer's lists fell back beneath the launcher"
                )
            _require_desk_launcher_dialog(projection, launcher)
            row = launcher.named("File Explorer")
            if not row.state & ItemState.SELECTED:
                raise PhysicalDesktopAcceptanceError(
                    "the launcher did not open on its first entry"
                )
            return self._step("desk-launcher-opened", "item_open",
                              launcher.value(row.item_key), self.LAUNCHER_CLOSED,
                              offer, generation, sender)
        if self.stage == self.LAUNCHER_CLOSED and launcher is not None:
            return self._wait("the launcher closed")
        if self.stage in self._PREVIEWS:
            return self._preview(offer, generation, projection, sender)
        if self.stage in self._DOCUMENT_STAGES:
            return self._document(offer, generation, projection, sender)
        if self.stage in self._PDF_STAGES:
            return self._pdf(offer, generation, projection, sender)
        if self.stage in (self.DELETE_ASKED, self.DELETE_CANCELLED):
            # The question covers part of the detail table, which stays rich
            # in the layer beneath it, and inactive while it is open.
            bounds = _desk_content_bounds(projection)
            delete = _dialog_claim(projection, FEXPLORER_DELETE_QUESTION, bounds)
            if self.stage == self.DELETE_ASKED:
                if delete is None:
                    return self._wait("File Explorer's question after Delete")
                if len(self._content_views(projection, ItemViewRole.TABLE, covered=True)) != 1:
                    raise PhysicalDesktopAcceptanceError(
                        "File Explorer's detail table fell back beneath its question"
                    )
                value = _cancel_of_confirm(offer, projection, delete, bounds, FEXPLORER_DELETE,
                                           FEXPLORER_MENU_SIGNATURE, "File Explorer", _WHERE)
                return self._step("fexp-delete-question-shown", "activate_button", value,
                                  self.DELETE_CANCELLED, offer, generation, sender)
            if delete is not None:
                return self._wait("File Explorer's question to close after Cancel")
        table, tree = self._views(projection)
        if table is None:
            return self._wait("File Explorer's detail table and folder tree")
        if self.stage == self.LAUNCHER_CLOSED:
            return self._done("desk-launcher-closed", offer)
        columns = tuple((column.kind, column.label) for column in table.content.columns)
        if columns != FEXP_TABLE_COLUMNS:
            raise PhysicalDesktopAcceptanceError(
                f"File Explorer's detail table has columns {columns!r}"
            )
        bounds = _desk_content_bounds(projection)
        places = _place_rows(tree, self._place_labels, "File Explorer")
        root = places[0]

        if self.stage == self.READY:
            row = table.named(FEXP_FILE)
            if row is None or not self._shown(table, row):
                content = table.content
                if content.viewport_first + content.viewport_count >= content.item_total:
                    raise PhysicalDesktopAcceptanceError(
                        f"File Explorer's root lists no {FEXP_FILE}"
                    )
                return self._step("fexp-table-scrolled", "item_scroll", table.value(1),
                                  self.READY, offer, generation, sender)
            _require_cell_text_in(offer, FEXP_FILE, bounds, _WHERE)
            return self._step("fexp-table-shown", "item_select",
                              table.value(row.item_key), self.FILE_SELECTED, offer,
                              generation, sender)
        rename = _prompt_claim(projection, FEXP_RENAME_LABEL, bounds)
        if rename is not None:
            _require_held_beneath_overlay(
                projection, rename, bounds, FEXPLORER_MENU_SIGNATURE, "File Explorer"
            )
        if self.RENAME_PROMPT <= self.stage <= self.RENAME_TYPED:
            return self._rename(offer, generation, projection, sender, rename)
        goto = _prompt_claim(projection, FEXP_GOTO_LABEL, bounds)
        if goto is not None:
            _require_held_beneath_overlay(
                projection, goto, bounds, FEXPLORER_MENU_SIGNATURE, "File Explorer"
            )
        if self.stage in (self.GOTO_PROMPT, self.GOTO_TYPED):
            return self._goto(offer, generation, sender, goto)
        if self.stage in (self.FILE_SELECTED, self.RENAMED, self.DELETE_CANCELLED,
                          self.GOTO_WARNED):
            if rename is not None:
                return self._wait("the rename prompt closed")
            if goto is not None:
                return self._wait("the Go to prompt closed")
            name = FEXP_FILE if self.stage == self.FILE_SELECTED else FEXP_RENAMED
            selected = table.selected
            if selected is None or selected.fields[0].text != name:
                return self._wait(f"{name}'s row selected")
            if not _status_shows(projection, self._status_path("/" + name), bounds):
                return self._wait("the selected file's path in the status bar")
            if _image_claims_in(projection, bounds):
                raise PhysicalDesktopAcceptanceError(
                    f"File Explorer shows a picture for {name}"
                )
            if self.stage == self.FILE_SELECTED:
                return self._step("fexp-file-selected", "send_key", "f2",
                                  self.RENAME_PROMPT, offer, generation, sender)
            if table.named(FEXP_FILE) is not None:
                raise PhysicalDesktopAcceptanceError(
                    f"File Explorer still lists {FEXP_FILE} after renaming it"
                )
            if self.stage == self.RENAMED:
                if not self._renamed:
                    notice = _notice_claim(projection, FEXP_RENAMED_NOTICE)
                    if notice is None:
                        return self._wait(f"File Explorer's notice {FEXP_RENAMED_NOTICE!r}")
                    _require_notice(offer, notice, StatusSeverity.NEUTRAL)
                    self._renamed = True
                return self._step("fexp-renamed", "send_key", "delete",
                                  self.DELETE_ASKED, offer, generation, sender)
            if self.stage == self.DELETE_CANCELLED:
                return self._step("fexp-delete-cancelled", "send_key", "ctrl+g",
                                  self.GOTO_PROMPT, offer, generation, sender)
            if not self._warned:
                notice = _notice_claim(projection, FEXP_GOTO_NOTICE)
                if notice is None:
                    return self._wait(f"File Explorer's warning {FEXP_GOTO_NOTICE!r}")
                _require_notice(offer, notice, StatusSeverity.WARNING)
                self._warned = True
            row = table.named(FEXPLORER_PICTURE)
            if row is None:
                raise PhysicalDesktopAcceptanceError(
                    f"File Explorer's root lists no {FEXPLORER_PICTURE}"
                )
            if not self._shown(table, row):
                return self._step("fexp-table-scrolled", "item_scroll", table.value(1),
                                  self.GOTO_WARNED, offer, generation, sender)
            return self._step("fexp-goto-warned", "item_select",
                              table.value(row.item_key), self.PICTURE_SELECTED,
                              offer, generation, sender)
        if self.stage in (self.PICTURE_SELECTED, self.TEXT_SELECTED,
                          self.DOCUMENT_SELECTED, self.PDF_SELECTED,
                          self.ENCRYPTED_SELECTED, self.PICTURE_RESELECTED):
            name = {self.TEXT_SELECTED: FEXP_RENAMED,
                    self.DOCUMENT_SELECTED: FEXP_DOCUMENT,
                    self.PDF_SELECTED: FEXP_PDF,
                    self.ENCRYPTED_SELECTED: FEXP_PDF_ENCRYPTED}.get(
                        self.stage, FEXPLORER_PICTURE)
            selected = table.selected
            if selected is None or selected.fields[0].text != name:
                return self._wait(f"{name}'s row selected")
            if not _status_shows(projection, self._status_path("/" + name), bounds):
                return self._wait(f"{name}'s path in the status bar")
            tab, selected_tab = _tab_in(projection, bounds, "Preview", _WHERE)
            if selected_tab:
                raise PhysicalDesktopAcceptanceError("the Preview tab is already selected")
            preview = {self.PICTURE_SELECTED: self.PICTURE_PREVIEWED,
                       self.TEXT_SELECTED: self.TEXT_PREVIEWED,
                       self.DOCUMENT_SELECTED: self.DOCUMENT_PREVIEWED,
                       self.PDF_SELECTED: self.PDF_PREVIEWED,
                       self.ENCRYPTED_SELECTED: self.ENCRYPTED_PREVIEWED,
                       self.PICTURE_RESELECTED: self.PICTURE_PREVIEWED_LAST}[self.stage]
            return self._step(f"fexp-selected-{self.stage}", "activate_tab",
                              _tab_value(tab), preview, offer, generation, sender)
        if self.stage in (self.PICTURE_DETAILS, self.PICTURE_DETAILS_AGAIN,
                          self.TEXT_DETAILS, self.DOCUMENT_DETAILS, self.PDF_DETAILS,
                          self.ENCRYPTED_DETAILS, self.DETAILS_SHOWN):
            if _image_claims_in(projection, bounds):
                return self._wait("the picture gone with the Preview tab")
            if self._document_claim(projection, bounds) is not None:
                return self._wait("the document gone with the Preview tab")
            if self.stage == self.PICTURE_DETAILS:
                # The same picture, shown again.
                tab, _selected = _tab_in(projection, bounds, "Preview", _WHERE)
                return self._step("fexp-details-shown", "activate_tab",
                                  _tab_value(tab), self.PICTURE_PREVIEWED_AGAIN,
                                  offer, generation, sender)
            # The file each Details stage selects next, and the stage after.
            follows = {
                self.PICTURE_DETAILS_AGAIN: (FEXP_RENAMED, self.TEXT_SELECTED),
                self.TEXT_DETAILS: (FEXP_DOCUMENT, self.DOCUMENT_SELECTED),
                self.DOCUMENT_DETAILS: (FEXP_PDF, self.PDF_SELECTED),
                self.PDF_DETAILS: (FEXP_PDF_ENCRYPTED, self.ENCRYPTED_SELECTED),
                self.ENCRYPTED_DETAILS: (FEXPLORER_PICTURE, self.PICTURE_RESELECTED),
            }
            if self.stage in follows:
                name, target = follows[self.stage]
                row = table.named(name)
                if row is None:
                    raise PhysicalDesktopAcceptanceError(
                        f"File Explorer's root does not list {name}"
                    )
                if not self._shown(table, row):
                    toward = -1 if row.ordinal < table.content.viewport_first else 1
                    return self._step("fexp-table-scrolled", "item_scroll",
                                      table.value(toward), self.stage, offer,
                                      generation, sender)
                return self._step(f"fexp-details-{self.stage}", "item_select",
                                  table.value(row.item_key), target, offer,
                                  generation, sender)
            if self._user_volume:
                # The documents place holds no folder until File Explorer
                # makes one there.
                return self._step("fexp-details-last", "send_key", "ctrl+shift+n",
                                  self.FOLDER_PROMPT, offer, generation, sender)
            return self._open_directory(table, "fexp-details-last", offer, generation,
                                        sender)
        if self.FOLDER_PROMPT <= self.stage <= self.DOCUMENTS_RELISTED:
            return self._across(offer, generation, projection, sender, table, tree, places,
                                goto)
        if self.stage == self.DIRECTORY_OPENED:
            if table.named(FEXP_RENAMED) is not None or not _status_shows(
                projection, self._status_path("/" + self._directory), bounds
            ):
                return self._wait(f"the table listing /{self._directory}")
            if root.state & ItemState.EXPANDED:
                raise PhysicalDesktopAcceptanceError("the tree's root began expanded")
            return self._step("fexp-directory-opened", "item_expand",
                              tree.value(root.item_key), self.TREE_EXPANDED, offer,
                              generation, sender)
        children = [
            item for item in tree.content.items if item.parent_key == root.item_key
        ]
        if self.stage == self.TREE_EXPANDED:
            if not root.state & ItemState.EXPANDED or not children:
                return self._wait("the tree's root expanded")
            folders = [
                item
                for item in children
                if item.state & ItemState.EXPANDABLE and self._shown(tree, item)
            ]
            if not folders:
                raise PhysicalDesktopAcceptanceError(
                    "the expanded tree shows no directory"
                )
            self._directory = folders[0].fields[0].text
            _require_cell_text_in(offer, self._directory, bounds, _WHERE)
            return self._step("fexp-tree-expanded", "item_select",
                              tree.value(folders[0].item_key),
                              self.TREE_CHILD_SELECTED, offer, generation, sender)
        if self.stage == self.TREE_CHILD_SELECTED:
            selected = tree.selected
            if (
                selected is None
                or selected.fields[0].text != self._directory
                or not _status_shows(projection, self._status_path("/" + self._directory),
                                     bounds)
            ):
                return self._wait(f"/{self._directory} selected in the tree")
            return self._step("fexp-tree-directory-selected", "item_collapse",
                              tree.value(root.item_key), self.TREE_COLLAPSED, offer,
                              generation, sender)
        if root.state & ItemState.EXPANDED or children:
            return self._wait("the tree's root collapsed")
        selected = tree.selected
        if selected is None or selected.item_key != root.item_key:
            raise PhysicalDesktopAcceptanceError(
                "collapsing the root did not move the selection to it"
            )
        if table.named(FEXP_RENAMED) is None:
            return self._wait("the table listing the root again")
        return self._step("fexp-tree-collapsed", "send_key", "alt+h",
                          self.LAUNCHER_OPENED, offer, generation, sender)


class PhotoJourney(_AppletJourney):
    """Desk with File Explorer holding a real photograph: select it, show its
    Preview, and see the terminal show the photograph itself.

    The terminal decodes QOI, so the producer sends the photo's file as it
    is and the terminal holds the whole 2160 by 1620 picture, which the
    renderer fits into the preview.  The guest decodes nothing for it: CELL
    beneath shows only what the picture is.  The picture's size and the
    area's are kept as journey evidence.
    """

    focus_marker = FEXP_ALONE_FOCUS_MARKER
    READY, SELECTED, PREVIEWED = range(3)

    def __init__(self, ready_markers: tuple[str, ...]):
        super().__init__(ready_markers)
        self.evidence = {"photo": None}

    @property
    def final_stage(self) -> int:
        return self.PREVIEWED

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        return (self.focus_marker, FEXP_PHOTO)

    def _require_photo_itself(self, offer, shown) -> None:
        """The terminal holds the photo at its own size, decoded from the
        file, not a copy the guest made for the area."""

        if self.cell_pixels is None:
            raise PhysicalDesktopAcceptanceError("the viewer's cell size is unknown")
        cell_w, cell_h = self.cell_pixels
        area = ((shown.right - shown.left) * cell_w, (shown.bottom - shown.top) * cell_h)
        named = (shown.owner_id, shown.owner_generation, shown.resource_id)
        manifests = [
            resource for resource in offer.retained.resources
            if (resource.owner_id, resource.owner_generation, resource.resource_id) == named
        ]
        if len(manifests) != 1:
            raise PhysicalDesktopAcceptanceError(
                f"{FEXP_PHOTO} names a resource the frame does not carry"
            )
        held = (manifests[0].width, manifests[0].height)
        self.evidence["photo"] = {
            "photo_pixels": list(FEXP_PHOTO_SIZE),
            "area_cells": [shown.right - shown.left, shown.bottom - shown.top],
            "cell_pixels": [cell_w, cell_h],
            "area_pixels": list(area),
            "held_pixels": list(held),
            "held_bytes": manifests[0].byte_length,
        }
        if held != FEXP_PHOTO_SIZE:
            raise PhysicalDesktopAcceptanceError(
                f"{FEXP_PHOTO} shows a {held[0]}x{held[1]} copy, not the photo itself"
            )

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        bounds = _desk_content_bounds(projection)
        if self.stage == self.PREVIEWED:
            _tab, selected = _tab_in(projection, bounds, "Preview", _WHERE)
            if not selected:
                return self._wait("the Preview tab selected")
            pictures = _image_claims_in(projection, bounds)
            if not pictures:
                return self._wait(f"{FEXP_PHOTO} shown rich")
            if len(pictures) != 1:
                raise PhysicalDesktopAcceptanceError(
                    f"File Explorer shows {len(pictures)} pictures for {FEXP_PHOTO}"
                )
            shown, = pictures
            _require_picture_facts_in(
                offer, FEXP_PHOTO_FACTS,
                (shown.left, shown.top, shown.right, shown.bottom), _WHERE,
            )
            self._require_photo_itself(offer, shown)
            return self._done("photo-shown-itself", offer)
        table, _tree = FexpAloneJourney._views(projection)
        if table is None:
            return self._wait("File Explorer's detail table and folder tree")
        row = table.named(FEXP_PHOTO)
        if self.stage == self.READY:
            if row is None:
                raise PhysicalDesktopAcceptanceError(
                    f"File Explorer's root lists no {FEXP_PHOTO}"
                )
            if not FexpAloneJourney._shown(table, row):
                return self._step("photo-table-scrolled", "item_scroll", table.value(1),
                                  self.READY, offer, generation, sender)
            return self._step("photo-table-shown", "item_select",
                              table.value(row.item_key), self.SELECTED, offer,
                              generation, sender)
        selected = table.selected
        if selected is None or selected.fields[0].text != FEXP_PHOTO:
            return self._wait(f"{FEXP_PHOTO}'s row selected")
        if not _status_shows(projection, "/" + FEXP_PHOTO, bounds):
            return self._wait(f"{FEXP_PHOTO}'s path in the status bar")
        tab, selected_tab = _tab_in(projection, bounds, "Preview", _WHERE)
        if selected_tab:
            raise PhysicalDesktopAcceptanceError("the Preview tab is already selected")
        return self._step("photo-selected", "activate_tab", _tab_value(tab),
                          self.PREVIEWED, offer, generation, sender)


class DamagedPictureJourney(_AppletJourney):
    """Desk with File Explorer holding a picture file the terminal cannot
    decode: a PNG whose header names a 64 by 48 picture and whose data is
    none.  Its Preview sends the file once, the terminal refuses it, and CELL
    says the picture is damaged.  The Details tab and the Preview again draw
    the same picture, which is not sent again, and every input is answered.
    The terminal's frame counts at each step are kept as journey evidence.
    """

    focus_marker = FEXP_ALONE_FOCUS_MARKER
    READY, SELECTED, PREVIEWED, DETAILS, PREVIEWED_AGAIN = range(5)

    def __init__(self, ready_markers: tuple[str, ...]):
        super().__init__(ready_markers)
        self._frames: dict[str, int] | None = None
        # The terminal's upload frames before the Preview first showed.
        self._before: dict[str, int] | None = None
        self.evidence = {"damaged": {}}

    @property
    def final_stage(self) -> int:
        return self.PREVIEWED_AGAIN

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        return (self.focus_marker, FEXP_DAMAGED_REASON)

    def observe_status(self, status) -> None:
        rich = status.get("rich_terminal") if isinstance(status, dict) else None
        counts = rich.get("frames_by_type") if isinstance(rich, dict) else None
        if isinstance(counts, dict):
            self._frames = {
                name: int(counts.get(f"0x{int(kind):04X}", 0))
                for name, kind in _UPLOAD_FRAMES.items()
            }

    def _sent_once(self) -> dict[str, int] | None:
        """The upload frames the terminal took since the Preview first
        showed, once it has answered the damaged file's one upload: begun,
        sent and committed once, never aborted.  None while that answer is
        still to come."""

        uploads = {name: self._frames[name] - self._before[name]
                   for name in ("resource_begin", "resource_chunk", "resource_commit",
                                "resource_abort")}
        if uploads["resource_commit"] == 0 and uploads["resource_abort"] == 0:
            return None
        if (uploads["resource_begin"], uploads["resource_commit"],
                uploads["resource_abort"]) != (1, 1, 0) or not uploads["resource_chunk"]:
            raise PhysicalDesktopAcceptanceError(
                f"{FEXP_DAMAGED} was sent as {uploads!r}, not as one upload"
            )
        return uploads

    def _preview(self, offer, generation, projection, sender) -> JourneyProgress:
        bounds = _desk_content_bounds(projection)
        _tab, selected = _tab_in(projection, bounds, "Preview", _WHERE)
        if not selected:
            return self._wait("the Preview tab selected")
        if _image_claims_in(projection, bounds):
            raise PhysicalDesktopAcceptanceError(f"{FEXP_DAMAGED} shows rich")
        left, top, right, bottom = bounds
        if not any(
            top <= row < bottom and left <= column < right
            for row, column in offer.cell.find(FEXP_DAMAGED_REASON)
        ):
            return self._wait(f"CELL saying {FEXP_DAMAGED} is damaged")
        if self._frames is None:
            return self._wait("the terminal's frame counts")
        uploads = self._sent_once()
        if uploads is None:
            return self._wait(f"the terminal's answer to {FEXP_DAMAGED}'s upload")
        if self.stage == self.PREVIEWED_AGAIN:
            self.evidence["damaged"]["previewed-again"] = uploads
            return self._done("damaged-not-sent-again", offer)
        self.evidence["damaged"]["previewed"] = uploads
        details, _selected = _tab_in(projection, bounds, "Details", _WHERE)
        return self._step("damaged-refused", "activate_tab", _tab_value(details),
                          self.DETAILS, offer, generation, sender)

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        if self.stage in (self.PREVIEWED, self.PREVIEWED_AGAIN):
            return self._preview(offer, generation, projection, sender)
        bounds = _desk_content_bounds(projection)
        if self.stage == self.DETAILS:
            _tab, selected = _tab_in(projection, bounds, "Details", _WHERE)
            if not selected:
                return self._wait("the Details tab selected")
            preview, _selected = _tab_in(projection, bounds, "Preview", _WHERE)
            return self._step("damaged-details-shown", "activate_tab", _tab_value(preview),
                              self.PREVIEWED_AGAIN, offer, generation, sender)
        table, _tree = FexpAloneJourney._views(projection)
        if table is None:
            return self._wait("File Explorer's detail table and folder tree")
        row = table.named(FEXP_DAMAGED)
        if self.stage == self.READY:
            if row is None:
                raise PhysicalDesktopAcceptanceError(
                    f"File Explorer's root lists no {FEXP_DAMAGED}"
                )
            if not FexpAloneJourney._shown(table, row):
                return self._step("damaged-table-scrolled", "item_scroll", table.value(1),
                                  self.READY, offer, generation, sender)
            return self._step("damaged-table-shown", "item_select",
                              table.value(row.item_key), self.SELECTED, offer,
                              generation, sender)
        selected = table.selected
        if selected is None or selected.fields[0].text != FEXP_DAMAGED:
            return self._wait(f"{FEXP_DAMAGED}'s row selected")
        if not _status_shows(projection, "/" + FEXP_DAMAGED, bounds):
            return self._wait(f"{FEXP_DAMAGED}'s path in the status bar")
        if self._frames is None:
            return self._wait("the terminal's frame counts")
        tab, selected_tab = _tab_in(projection, bounds, "Preview", _WHERE)
        if selected_tab:
            raise PhysicalDesktopAcceptanceError("the Preview tab is already selected")
        self._before = dict(self._frames)
        self.evidence["damaged"]["before"] = dict(self._frames)
        return self._step("damaged-selected", "activate_tab", _tab_value(tab),
                          self.PREVIEWED, offer, generation, sender)


class StreamsAloneJourney(_AppletJourney):
    """Desk with Streams, a fixed Bluesky page and a recorded feed: open
    the Bluesky page, select a reply and open its context through item
    events on Streams' cards, then add a feed source, refresh it, switch it
    off through its card's check box, and find its items on the Timeline.

    Streams opens on its Timeline, empty before any source; B opens the
    Bluesky page.  The page is a CARDS item view of three text fields per
    post: its author and time, its text, and "reply" when it replies.  The
    web link in the first post's text is a LINK style run.  A SELECT on the
    reply's card selects it; an OPEN on it opens its context, a second
    CARDS view holding only the thread's two posts with the reply
    selected.  CELL shows the cards throughout.

    S opens the Sources view, empty at first; F asks for a feed's address
    in a prompt.  The new source is a checkable card, checked because it
    is enabled; R refreshes it through the recorded feed, and its card says
    how; a CHECK on it disables it, at its next revision.  Escape returns
    to the Timeline, whose cards are the feed's items, marked New.
    """

    focus_marker = STREAMS_ALONE_FOCUS_MARKER
    (READY, BLUESKY, SELECTED, OPENED, SOURCES, PROMPT, TYPED, SOURCE,
     REFRESHED, UNCHECKED, BACK) = range(11)

    @property
    def final_stage(self) -> int:
        return self.BACK

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        return (self.focus_marker, STREAMS_EVENT_HEAD)

    @staticmethod
    def _sources(projection, bounds):
        """The Sources view's cards: one checkable card per source."""

        left, top, right, bottom = bounds
        views = [
            claim
            for claim in projection.semantic_item_view_claims
            if left <= claim.left < claim.right <= right
            and top <= claim.top < claim.bottom <= bottom
            and claim.content.role is ItemViewRole.CARDS
            and any(item.state & ItemState.CHECKABLE for item in claim.content.items)
        ]
        return views[0] if len(views) == 1 else None

    def _source_steps(self, offer, generation, projection, sender, bounds) -> JourneyProgress:
        if self.stage == self.BACK:
            cards = self._cards(projection)
            if cards is None or any(
                item.state & ItemState.CHECKABLE for item in cards.content.items
            ):
                return self._wait("the Timeline after Escape")
            heads = [item.fields[0].text for item in cards.content.items]
            if len(heads) != 2 or not all(
                head.startswith(STREAMS_EVENT_HEAD) for head in heads
            ):
                raise PhysicalDesktopAcceptanceError(
                    f"Streams' Timeline cards open with {heads!r}"
                )
            _require_cell_text_in(offer, STREAMS_EVENT_HEAD, bounds, _WHERE)
            return self._done("streams-timeline-events", offer)
        prompt = _prompt_claim(projection, STREAMS_FEED_PROMPT, bounds)
        if self.stage == self.SOURCES:
            if not _residual_contains(projection, STREAMS_NO_SOURCES, bounds):
                return self._wait("Streams' empty Sources view")
            return self._step("streams-sources-empty", "send_key", "f",
                              self.PROMPT, offer, generation, sender)
        if self.stage == self.PROMPT:
            if prompt is None:
                return self._wait("Streams' feed address prompt")
            return self._step("streams-feed-prompt", "send_text", STREAMS_FEED_URL,
                              self.TYPED, offer, generation, sender)
        if self.stage == self.TYPED:
            if prompt is None:
                raise PhysicalDesktopAcceptanceError("Streams' feed prompt closed early")
            if prompt.content.text != STREAMS_FEED_URL:
                return self._wait("the typed feed address")
            return self._step("streams-feed-typed", "send_key", "enter",
                              self.SOURCE, offer, generation, sender)
        if prompt is not None:
            return self._wait("Streams' feed prompt closed")
        sources = self._sources(projection, bounds)
        if sources is None:
            return self._wait("Streams' source cards")
        (item,) = sources.content.items
        fields = tuple(field.text for field in item.fields)
        if self.stage == self.SOURCE:
            # The status bar repaints the row the closed prompt covered.
            if offer.cell.find(STREAMS_FEED_PROMPT):
                raise PhysicalDesktopAcceptanceError(
                    "CELL kept Streams' closed feed prompt"
                )
            if not _source_card_reads(fields, STREAMS_SOURCE_CARD):
                raise PhysicalDesktopAcceptanceError(
                    f"Streams' new source card reads {fields!r}"
                )
            if not item.state & ItemState.CHECKED:
                raise PhysicalDesktopAcceptanceError(
                    "Streams' new source did not begin enabled"
                )
            _require_cell_text_in(offer, "[x] " + STREAMS_SOURCE_LABEL, bounds, _WHERE)
            return self._step("streams-source-added", "send_key", "r",
                              self.REFRESHED, offer, generation, sender)
        if self.stage == self.REFRESHED:
            if not fields[3].startswith("refreshed"):
                return self._wait("the source's refresh of the recorded feed")
            if not _source_card_reads(fields, STREAMS_REFRESHED_CARD):
                raise PhysicalDesktopAcceptanceError(
                    f"Streams' refreshed source card reads {fields!r}"
                )
            return self._step("streams-source-refreshed", "item_check",
                              sources.value(item.item_key), self.UNCHECKED, offer,
                              generation, sender)
        if item.state & ItemState.CHECKED:
            return self._wait("the source switched off by its check box")
        switched = (STREAMS_REFRESHED_CARD[0],
                    STREAMS_REFRESHED_CARD[1].replace("revision 1", "revision 2"),
                    *STREAMS_REFRESHED_CARD[2:])
        if not _source_card_reads(fields, switched):
            raise PhysicalDesktopAcceptanceError(
                f"Streams' switched-off source card reads {fields!r}"
            )
        _require_cell_text_in(offer, "[ ] " + STREAMS_SOURCE_LABEL, bounds, _WHERE)
        return self._step("streams-source-switched-off", "send_key", "escape",
                          self.BACK, offer, generation, sender)

    @staticmethod
    def _cards(projection):
        """Streams' cards, when the tile carries exactly one CARDS view."""

        left, top, right, bottom = _desk_content_bounds(projection)
        views = [
            claim
            for claim in projection.semantic_item_view_claims
            if left <= claim.left < claim.right <= right
            and top <= claim.top < claim.bottom <= bottom
            and claim.content.role is ItemViewRole.CARDS
        ]
        return views[0] if len(views) == 1 else None

    @staticmethod
    def _posts(cards) -> list[tuple[str, ...]]:
        return [
            tuple(field.text for field in item.fields) for item in cards.content.items
        ]

    @staticmethod
    def _check_timeline(cards) -> None:
        columns = tuple(
            (column.kind, column.label) for column in cards.content.columns
        )
        if columns != ((ItemColumnKind.TEXT, ""),) * 3:
            raise PhysicalDesktopAcceptanceError(
                f"Streams' cards have columns {columns!r}"
            )
        posts = StreamsAloneJourney._posts(cards)
        if posts != list(STREAMS_CARDS):
            raise PhysicalDesktopAcceptanceError(
                f"Streams' timeline cards read {posts!r}"
            )
        root = cards.content.items[0]
        runs = [
            (run.start, run.length, int(run.meaning)) for run in root.fields[1].runs
        ]
        link = (STREAMS_ROOT_TEXT.index(STREAMS_LINK), len(STREAMS_LINK),
                styled_text.LINK)
        if runs != [link]:
            raise PhysicalDesktopAcceptanceError(
                f"the web link in Streams' first post has runs {runs!r}"
            )
        if any(run for item in cards.content.items[1:] for f in item.fields
               for run in f.runs) or any(root.fields[i].runs for i in (0, 2)):
            raise PhysicalDesktopAcceptanceError(
                "Streams' cards style text that is not a link"
            )
        if not root.state & ItemState.SELECTED:
            raise PhysicalDesktopAcceptanceError(
                "Streams did not start with its first post selected"
            )

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        bounds = _desk_content_bounds(projection)
        if self.stage >= self.SOURCES:
            return self._source_steps(offer, generation, projection, sender, bounds)
        if self.stage == self.READY:
            if not _residual_contains(projection, STREAMS_EMPTY_TIMELINE, bounds):
                return self._wait("Streams' empty Timeline")
            return self._step("streams-timeline-empty", "send_key", "b",
                              self.BLUESKY, offer, generation, sender)
        cards = self._cards(projection)
        if cards is None:
            return self._wait("Streams' cards")
        context = _residual_contains(projection, STREAMS_CONTEXT_MARKER, bounds)
        reply = next(
            (
                item
                for item in cards.content.items
                if item.fields[1].text == STREAMS_REPLY_TEXT
            ),
            None,
        )
        if self.stage == self.BLUESKY:
            if context:
                raise PhysicalDesktopAcceptanceError("Streams opened a context")
            self._check_timeline(cards)
            _require_cell_text_in(offer, STREAMS_REPLY_TEXT, bounds, _WHERE)
            _require_cell_text_in(offer, STREAMS_LINK, bounds, _WHERE)
            return self._step("streams-cards-shown", "item_select",
                              cards.value(reply.item_key), self.SELECTED, offer,
                              generation, sender)
        if self.stage == self.SELECTED:
            selected = cards.selected
            if selected is None or selected.item_key != reply.item_key:
                return self._wait("the reply's card selected")
            if context:
                raise PhysicalDesktopAcceptanceError(
                    "a SELECT on the reply opened its context"
                )
            return self._step("streams-reply-selected", "item_open",
                              cards.value(reply.item_key), self.OPENED, offer,
                              generation, sender)
        if not context:
            return self._wait("the reply's context")
        posts = self._posts(cards)
        if posts != list(STREAMS_CARDS[:2]):
            raise PhysicalDesktopAcceptanceError(
                f"the reply's context cards read {posts!r}"
            )
        selected = cards.selected
        if selected is None or selected.fields[1].text != STREAMS_REPLY_TEXT:
            raise PhysicalDesktopAcceptanceError(
                "the reply is not selected in its context"
            )
        _require_cell_text_in(offer, STREAMS_REPLY_TEXT, bounds, _WHERE)
        return self._step("streams-context-opened", "send_key", "s",
                          self.SOURCES, offer, generation, sender)


class AgentAloneJourney(_AppletJourney):
    """Desk with the Agent and a long stored conversation: scroll the
    transcript, return to its end, then ask for a reviewed change and
    approve it.

    The transcript is a CARDS item view of two text fields per message: a
    header, the message's role styled as a heading, and the message's text,
    whose column wraps.  It is a log, so no card is selected and the view
    follows the end.  The stored answer is taller than the view, so the
    transcript starts cut inside it; one wheel detent scrolls three screen
    rows up, and End returns to the end.  Alt+A opens Desk's own Ask
    prompt, a TEXT field across the taskbar row in a modal region over the
    whole screen, with the taskbar gone and the Agent's menu and transcript
    rich and inactive beneath it.  Text typed into it, a PLACE and an EXTEND
    that select three of its characters, and text typed over them show in
    the field; Escape cancels it and the taskbar returns.  Ctrl+L opens the
    Agent's Ask prompt, a TEXT field in a modal region over the Agent's
    tile, with the Agent's menu and transcript rich and inactive beneath
    it.  The request makes the
    demo provider ask for approval in a dialog over the Agent: a DIALOG
    titled Review required in a modal region over its tile, with the
    Agent's menu rich and inactive beneath it.  Its message shows the
    request; Approve once, which F6 chooses, cannot be chosen until the
    message's last line has been shown, and PgDn moves the message while
    it says more lies below.  Deny, which F7 chooses, is the default and
    cancel button.  Its Approve once BUTTON approves, and the transcript
    then ends with the approved exchange.  CELL shows each end of the
    transcript on its last row.  F8 then shows the run settings in the
    transcript's place: Model, Reasoning, Speed and Verbosity are CHOICE
    fields holding Swift, Low, Standard and Auto.  An ADJUST moves Reasoning
    to Medium, an ACTIVATE takes Model to Deliberate, whose own reasoning,
    High, it then holds, and whose speeds are Standard and Fast; Escape
    returns to the transcript.  Last, Ctrl+L asks a long request, whose
    review is taller than its dialog: the wheel over the dialog scrolls the
    message while it says more lies below, Approve once waits until its
    last line has been shown and then approves, and the transcript ends
    with the long exchange.  Last, the Access menu opens on the presets the
    Practice's policy holds, the sample configurations' three, Chat
    checked, and Escape closes it.
    """

    focus_marker = AGENT_ALONE_FOCUS_MARKER
    (READY, SCROLLED, ENDED, DESK_PROMPT, DESK_TYPED, DESK_PLACED, DESK_SELECTED,
     DESK_REPLACED, DESK_CLOSED, PROMPT, TYPED, REVIEW, APPROVED, SETTINGS,
     REASONED, CHOSEN, SETTINGS_CLOSED, LONG_PROMPT, LONG_TYPED, LONG_REVIEW,
     LONG_APPROVED, ACCESS_OPENED, ACCESS_CLOSED) = range(23)
    DESK_STAGES = range(DESK_PROMPT, DESK_CLOSED + 1)
    ACCESS = ORDINARY_MENU_CAPTURES["agent-access"]

    def __init__(self, ready_markers: tuple[str, ...]):
        super().__init__(ready_markers)
        self._end_row = 0  # screen rows above the view at the stored end
        # The long review's first line in view when the wheel last turned,
        # or None before it has.
        self._review_top: str | None = None

    @property
    def final_stage(self) -> int:
        return self.ACCESS_CLOSED

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        return (self.focus_marker, AGENT_LONG_LAST)

    def _desk_prompt_expected(self) -> bool:
        return self.stage in self.DESK_STAGES

    @staticmethod
    def _transcript(projection, bounds):
        """The Agent's transcript, when the tile carries it."""

        left, top, right, bottom = bounds
        views = [
            claim
            for claim in projection.semantic_item_view_claims
            if left <= claim.left < claim.right <= right
            and top <= claim.top < claim.bottom <= bottom
        ]
        if not views:
            return None
        if len(views) != 1 or views[0].content.role is not ItemViewRole.CARDS:
            raise PhysicalDesktopAcceptanceError(
                "the Agent's tile carries an item view other than its transcript"
            )
        return views[0]

    @staticmethod
    def _review(projection: RichScreenProjection, bounds):
        """The Agent's review in its tile, or None."""

        left, top, right, bottom = bounds
        found = [
            claim
            for claim in projection.semantic_dialog_claims
            if claim.title == AGENT_REVIEW_TITLE
            and left <= claim.left and claim.right <= right
            and top <= claim.top and claim.bottom <= bottom
        ]
        if not found:
            return None
        if len(found) != 1:
            raise PhysicalDesktopAcceptanceError(f"{len(found)} reviews in the Agent's tile")
        return found[0]

    @staticmethod
    def _approve_of_review(projection: RichScreenProjection, review, bounds,
                           markers=(AGENT_REVIEW_MARKER, AGENT_REVIEW_REASON)):
        """Approve once on REVIEW: the review is modal and active over the
        Agent, which stays rich and inactive beneath it; the lines in view
        say MARKERS, the request and why it asks; and it offers Approve
        once, which F6 chooses, and Deny, which F7 chooses, the default and
        cancel button."""

        if not review.modal:
            raise PhysicalDesktopAcceptanceError("the Agent's review is not modal")
        if any(part.identity in projection.inactive_controls
               for part in (review, *review.buttons)):
            raise PhysicalDesktopAcceptanceError("the Agent's review is inactive")
        _require_held_beneath_overlay(projection, review, bounds, AGENT_MENU_SIGNATURE,
                                      "the Agent")
        message = " ".join(review.content.lines)
        for marker in markers:
            if marker not in message:
                raise PhysicalDesktopAcceptanceError(
                    f"the Agent's review does not say {marker!r}"
                )
        offered = tuple((button.label, button.shortcut) for button in review.buttons)
        if offered != AGENT_REVIEW_BUTTONS:
            raise PhysicalDesktopAcceptanceError(f"the Agent's review offers {offered!r}")
        approve, deny = review.buttons
        if approve.content.default or approve.content.cancel or approve.content.destructive:
            raise PhysicalDesktopAcceptanceError("the Agent's Approve once has a role")
        if not (deny.content.default and deny.content.cancel):
            raise PhysicalDesktopAcceptanceError(
                "the Agent's Deny is not the default cancel button"
            )
        return approve

    @staticmethod
    def _shows(transcript, cards) -> bool:
        """Whether the carried cards read as the (header, text) CARDS do."""

        content = transcript.content
        return content.item_total == len(cards) and all(
            (item.fields[0].text, item.fields[1].text) == cards[item.ordinal]
            for item in content.items
        )

    @staticmethod
    def _check(transcript, cards) -> None:
        """The transcript is a log of CARDS, each styled as the Agent styles
        it, and shows them."""

        content = transcript.content
        columns = tuple(
            (column.kind, column.label, column.wrap) for column in content.columns
        )
        if columns != (
            (ItemColumnKind.TEXT, "", False),
            (ItemColumnKind.TEXT, "", True),
        ):
            raise PhysicalDesktopAcceptanceError(
                f"the Agent's transcript has columns {columns!r}"
            )
        if not AgentAloneJourney._shows(transcript, cards):
            shown = [
                (item.fields[0].text, item.fields[1].text[:40])
                for item in content.items
            ]
            raise PhysicalDesktopAcceptanceError(
                f"the Agent's transcript of {content.item_total} cards shows {shown!r}"
            )
        for item in content.items:
            if item.state & ItemState.SELECTED:
                raise PhysicalDesktopAcceptanceError(
                    "the Agent's transcript selected a card"
                )
            header = item.fields[0]
            runs = [(run.start, run.length, int(run.meaning)) for run in header.runs]
            if runs != [(0, len(header.text), styled_text.HEADING)] or item.fields[1].runs:
                raise PhysicalDesktopAcceptanceError(
                    f"the Agent's card {header.text!r} is styled {runs!r}"
                )

    @staticmethod
    def _rows(transcript, cards) -> tuple[int, int]:
        """The screen rows above the view and in all, as MegaPad counts
        each card's rows at the transcript's width."""

        content = transcript.content
        width = transcript.right - transcript.left
        rows = [
            card_row_count(
                content,
                ViewItem(ordinal + 1, 0, ordinal, 0, ItemState(0), ItemRole.ITEM,
                         (ItemField(header), ItemField(text))),
                width,
            )
            for ordinal, (header, text) in enumerate(cards)
        ]
        above = sum(rows[: content.viewport_first]) + content.viewport_row
        return above, sum(rows)

    @staticmethod
    def _at_end(transcript, cards) -> int:
        """The rows above the view, which must end with the transcript."""

        above, total = AgentAloneJourney._rows(transcript, cards)
        body = transcript.bottom - transcript.top
        if total <= body or above != total - body:
            raise PhysicalDesktopAcceptanceError(
                f"the Agent's transcript of {total} rows in {body} is not at "
                f"its end: {above} rows above the view"
            )
        return above

    @staticmethod
    def _require_last_row(offer, transcript, line: str) -> None:
        """CELL shows LINE as the transcript's last row, where a card's
        text starts."""

        place = (transcript.bottom - 1, transcript.left + 3)
        if place not in offer.cell.find(line):
            raise PhysicalDesktopAcceptanceError(
                f"CELL does not end the Agent's transcript with {line!r}"
            )

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        bounds = _desk_content_bounds(projection)
        transcript = self._transcript(projection, bounds)
        prompt = _prompt_claim(projection, AGENT_PROMPT_MARKER, bounds)
        review = self._review(projection, bounds)
        if prompt is not None:
            _require_held_beneath_overlay(
                projection, prompt, bounds, AGENT_MENU_SIGNATURE, "the Agent"
            )
            if transcript is None:
                raise PhysicalDesktopAcceptanceError(
                    "the Agent's prompt withheld its transcript"
                )
        # Admission refuses Desk's prompt outside its stages, since it hides
        # the taskbar; beneath it the Agent stays rich, and inactive.
        desk_prompt = _desk_prompt_claim(projection)
        if desk_prompt is not None:
            if transcript is None or projection.menu_signatures.count(AGENT_MENU_SIGNATURE) != 1:
                raise PhysicalDesktopAcceptanceError(
                    "Desk's Ask prompt withheld the Agent's menu or transcript"
                )
        stored = agent_transcript.CARDS
        if self.stage in (self.READY, self.SCROLLED, self.ENDED, *self.DESK_STAGES):
            if prompt is not None or review is not None:
                raise PhysicalDesktopAcceptanceError(
                    "the Agent opened its prompt or a review unasked"
                )
            if transcript is None:
                return self._wait("the Agent's transcript")
            self._check(transcript, stored)
        if self.stage == self.READY:
            self._end_row = self._at_end(transcript, stored)
            self._require_last_row(offer, transcript, agent_transcript.LAST)
            return self._step("agent-transcript-at-end", "item_scroll",
                              transcript.value(-1), self.SCROLLED, offer,
                              generation, sender)
        if self.stage == self.SCROLLED:
            above, _total = self._rows(transcript, stored)
            if above == self._end_row:
                return self._wait("the transcript scrolled by the wheel")
            if above != self._end_row - AGENT_WHEEL_ROWS:
                raise PhysicalDesktopAcceptanceError(
                    "one wheel detent did not scroll the Agent's transcript "
                    f"{AGENT_WHEEL_ROWS} rows: {self._end_row} rows above became {above}"
                )
            self._require_last_row(offer, transcript, agent_transcript.STEPS[-3])
            return self._step("agent-transcript-scrolled", "send_key", "end",
                              self.ENDED, offer, generation, sender)
        if self.stage == self.ENDED:
            above, _total = self._rows(transcript, stored)
            if above != self._end_row:
                return self._wait("the transcript back at its end")
            self._require_last_row(offer, transcript, agent_transcript.LAST)
            return self._step("agent-transcript-end-again", "send_key", "alt+a",
                              self.DESK_PROMPT, offer, generation, sender)
        if self.stage == self.DESK_CLOSED:
            if desk_prompt is not None:
                return self._wait("Desk's Ask prompt closed by Escape")
            if self._rows(transcript, stored)[0] != self._end_row:
                raise PhysicalDesktopAcceptanceError(
                    "Desk's Ask prompt moved the Agent's transcript"
                )
            return self._step("desk-prompt-cancelled", "send_key", "ctrl+l",
                              self.PROMPT, offer, generation, sender)
        if self.stage in self.DESK_STAGES:
            return self._desk_prompt(offer, generation, sender, desk_prompt)
        if self.stage == self.PROMPT:
            if prompt is None:
                return self._wait("the Agent's Ask prompt")
            return self._step("agent-prompt-opened", "send_text", AGENT_REQUEST,
                              self.TYPED, offer, generation, sender)
        if self.stage == self.TYPED:
            if prompt is None:
                raise PhysicalDesktopAcceptanceError("the Agent's Ask prompt closed early")
            if prompt.content.text != AGENT_REQUEST:
                return self._wait("the typed request")
            return self._step("agent-request-typed", "send_key", "enter",
                              self.REVIEW, offer, generation, sender)
        if self.stage == self.REVIEW:
            if review is None:
                return self._wait("the Agent's review")
            approve = self._approve_of_review(projection, review, bounds)
            _require_cell_text_in(offer, AGENT_REVIEW_MARKER, bounds, _WHERE)
            chosen = bool(approve.state & ControlState.ENABLED)
            if review.content.lines[-1:] == (DIALOG_MORE,):
                if chosen:
                    raise PhysicalDesktopAcceptanceError(
                        "Approve once could be chosen before the review was read"
                    )
                return self._step("agent-review-paged", "send_key", "pagedown",
                                  self.REVIEW, offer, generation, sender)
            if not chosen:
                return self._wait("Approve once after the review's last line")
            identity = approve.identity
            value = f"{identity.owner_id},{identity.owner_generation},{identity.control_id}"
            return self._step("agent-review-unlocked", "activate_button", value,
                              self.APPROVED, offer, generation, sender)
        if self.SETTINGS <= self.stage <= self.SETTINGS_CLOSED:
            return self._settings(offer, generation, projection, sender, bounds, transcript)
        if self.stage >= self.ACCESS_OPENED:
            return self._access(offer, generation, sender, transcript, prompt, review)
        if self.stage >= self.LONG_PROMPT:
            return self._long(offer, generation, projection, sender, bounds, transcript,
                              prompt, review)
        cards = stored + AGENT_EXCHANGE
        if review is not None or transcript is None or not self._shows(transcript, cards):
            return self._wait("the approved exchange")
        self._check(transcript, cards)
        self._at_end(transcript, cards)
        self._require_last_row(offer, transcript, AGENT_AUDIT)
        return self._step("agent-review-approved", "send_key", "f8", self.SETTINGS,
                          offer, generation, sender)

    @staticmethod
    def _settings_fields(projection: RichScreenProjection, bounds):
        """The run settings' fields in the Agent's tile, by label, or none."""

        left, top, right, bottom = bounds
        found = [
            claim
            for claim in projection.semantic_field_claims
            if left <= claim.left and claim.right <= right
            and top <= claim.top and claim.bottom <= bottom
        ]
        if not found:
            return {}
        labels = tuple(claim.label for claim in found)
        if sorted(labels) != sorted(AGENT_SETTINGS_LABELS):
            raise PhysicalDesktopAcceptanceError(
                f"the Agent's tile carries the fields {labels!r}"
            )
        for claim in found:
            if claim.content.kind is not FieldKind.CHOICE or claim.modal:
                raise PhysicalDesktopAcceptanceError(
                    f"the Agent's {claim.label} setting is not a plain CHOICE field"
                )
        return {claim.label: claim for claim in found}

    @staticmethod
    def _field_value(claim, count: int | None = None) -> str:
        identity = claim.identity
        value = f"{identity.owner_id},{identity.owner_generation},{identity.control_id}"
        return value if count is None else f"{value},{count}"

    def _settings(self, offer, generation, projection, sender, bounds,
                  transcript) -> JourneyProgress:
        """The run settings in the transcript's place: an ADJUST moves
        Reasoning, an ACTIVATE takes Model to its next choice, and Escape
        returns to the transcript."""

        fields = self._settings_fields(projection, bounds)
        if self.stage == self.SETTINGS_CLOSED:
            if fields:
                return self._wait("the run settings closed by Escape")
            cards = agent_transcript.CARDS + AGENT_EXCHANGE
            if transcript is None or not self._shows(transcript, cards):
                return self._wait("the transcript after the run settings")
            self._require_last_row(offer, transcript, AGENT_AUDIT)
            return self._step("agent-settings-closed", "send_key", "ctrl+l",
                              self.LONG_PROMPT, offer, generation, sender)
        if not fields:
            return self._wait("the Agent's run settings after F8")
        if transcript is not None:
            raise PhysicalDesktopAcceptanceError(
                "the Agent's run settings left its transcript shown"
            )
        shown = {label: claim.content.display_text for label, claim in fields.items()}
        if self.stage == self.SETTINGS:
            choices = tuple(choice.label for choice in fields["Reasoning"].content.choices)
            if shown != AGENT_SETTINGS_SHOWN or choices != ("Low", "Medium"):
                raise PhysicalDesktopAcceptanceError(
                    f"the Agent's run settings show {shown!r}, reasoning {choices!r}"
                )
            return self._step("agent-settings-shown", "field_adjust",
                              self._field_value(fields["Reasoning"], 1), self.REASONED,
                              offer, generation, sender)
        if self.stage == self.REASONED:
            if shown["Reasoning"] == "Low":
                return self._wait("Reasoning after the adjustment")
            if shown != {**AGENT_SETTINGS_SHOWN, "Reasoning": "Medium"}:
                raise PhysicalDesktopAcceptanceError(
                    f"adjusting Reasoning showed {shown!r}"
                )
            return self._step("agent-reasoning-adjusted", "field_activate",
                              self._field_value(fields["Model"]), self.CHOSEN,
                              offer, generation, sender)
        if shown["Model"] == "Swift":
            return self._wait("the next model after the activation")
        speeds = tuple(choice.label for choice in fields["Speed"].content.choices)
        if shown != AGENT_SETTINGS_CHOSEN or speeds != ("Standard", "Fast"):
            raise PhysicalDesktopAcceptanceError(
                f"activating Model showed {shown!r}, speeds {speeds!r}"
            )
        return self._step("agent-model-chosen", "send_key", "escape",
                          self.SETTINGS_CLOSED, offer, generation, sender)

    def _long(self, offer, generation, projection, sender, bounds, transcript, prompt,
              review) -> JourneyProgress:
        """The long request: its review is taller than its dialog, so the
        wheel over the dialog scrolls it while it says more lies below, and
        Approve once waits until its last line has been shown."""

        if self.stage == self.LONG_PROMPT:
            if prompt is None:
                return self._wait("the Agent's Ask prompt for the long request")
            return self._step("agent-long-prompt-opened", "send_text", AGENT_LONG_REQUEST,
                              self.LONG_TYPED, offer, generation, sender)
        if self.stage == self.LONG_TYPED:
            if prompt is None:
                raise PhysicalDesktopAcceptanceError("the Agent's Ask prompt closed early")
            if prompt.content.text != AGENT_LONG_REQUEST:
                return self._wait("the typed long request")
            return self._step("agent-long-request-typed", "send_key", "enter",
                              self.LONG_REVIEW, offer, generation, sender)
        if self.stage == self.LONG_REVIEW:
            if review is None:
                return self._wait("the long request's review")
            approve = self._approve_of_review(projection, review, bounds, markers=())
            chosen = bool(approve.state & ControlState.ENABLED)
            lines = review.content.lines
            if lines[-1:] == (DIALOG_MORE,):
                if chosen:
                    raise PhysicalDesktopAcceptanceError(
                        "Approve once could be chosen before the long review was read"
                    )
                if self._review_top is None:
                    if AGENT_REVIEW_REASON not in lines:
                        raise PhysicalDesktopAcceptanceError(
                            "the long review does not open at its reason"
                        )
                elif lines[0] == self._review_top:
                    return self._wait("the long review scrolled by the wheel")
                self._review_top = lines[0]
                identity = review.identity
                value = (f"{identity.owner_id},{identity.owner_generation},"
                         f"{identity.control_id},{AGENT_REVIEW_DETENTS}")
                return self._step("agent-long-review-scrolled", "dialog_scroll", value,
                                  self.LONG_REVIEW, offer, generation, sender)
            if self._review_top is None:
                raise PhysicalDesktopAcceptanceError(
                    "the long review fit its dialog, so the wheel had nothing to scroll"
                )
            if lines[-1:] != (AGENT_REVIEW_MARKER,) or AGENT_LONG_LAST not in lines:
                raise PhysicalDesktopAcceptanceError(
                    f"the long review's end in view is {lines[-3:]!r}"
                )
            if not chosen:
                return self._wait("Approve once after the long review's last line")
            _require_cell_text_in(offer, AGENT_REVIEW_MARKER, bounds, _WHERE)
            identity = approve.identity
            value = f"{identity.owner_id},{identity.owner_generation},{identity.control_id}"
            return self._step("agent-long-review-unlocked", "activate_button", value,
                              self.LONG_APPROVED, offer, generation, sender)
        cards = agent_transcript.CARDS + AGENT_EXCHANGE + AGENT_LONG_EXCHANGE
        if review is not None or transcript is None or not self._shows(transcript, cards):
            return self._wait("the approved long exchange")
        self._check(transcript, cards)
        self._at_end(transcript, cards)
        self._require_last_row(offer, transcript, AGENT_LONG_LAST)
        _require_ordinary_menu_state(offer, self.ACCESS, False)
        return self._step("agent-long-review-approved", "activate_ordinary_menu",
                          self.ACCESS.key, self.ACCESS_OPENED, offer, generation, sender)

    def _access(self, offer, generation, sender, transcript, prompt,
                review) -> JourneyProgress:
        """The Access menu: it opens on the presets the Practice's policy
        holds, in the order the Agent authors them, with the preset in use
        checked, over the transcript, and Escape closes it."""

        if prompt is not None or review is not None:
            raise PhysicalDesktopAcceptanceError(
                "the Agent opened its prompt or a review beside its Access menu"
            )
        cards = agent_transcript.CARDS + AGENT_EXCHANGE + AGENT_LONG_EXCHANGE
        _region, _bar, menu = _ordinary_menu_in_tile(offer, self.ACCESS)
        opened = bool(menu.state & ControlState.OPEN)
        if self.stage == self.ACCESS_OPENED:
            if not opened:
                return self._wait("the Agent's Access menu opened")
            _require_ordinary_menu_state(offer, self.ACCESS, True)
            return self._step("agent-access-menu-opened", "close_ordinary_menu",
                              self.ACCESS.key, self.ACCESS_CLOSED, offer, generation,
                              sender)
        if opened:
            return self._wait("the Agent's Access menu closed by Escape")
        _require_ordinary_menu_state(offer, self.ACCESS, False)
        if transcript is None or not self._shows(transcript, cards):
            raise PhysicalDesktopAcceptanceError(
                "the Access menu changed the Agent's transcript"
            )
        self._require_last_row(offer, transcript, AGENT_LONG_LAST)
        return self._done("agent-access-menu-closed", offer)

    def _desk_prompt(self, offer, generation, sender, prompt) -> JourneyProgress:
        """Desk's Ask prompt: type, select three characters, type over
        them, cancel."""

        if prompt is None:
            if self.stage == self.DESK_PROMPT:
                return self._wait("Desk's Ask prompt after Alt+A")
            raise PhysicalDesktopAcceptanceError("Desk's Ask prompt closed early")
        content = prompt.content
        identity = prompt.identity
        value = f"{identity.owner_id},{identity.owner_generation},{identity.control_id},0,{{}}"
        if self.stage == self.DESK_PROMPT:
            if content.text:
                raise PhysicalDesktopAcceptanceError(
                    f"Desk's Ask prompt opened holding {content.text!r}"
                )
            return self._step("desk-prompt-opened", "send_text", DESK_PROMPT_TEXT,
                              self.DESK_TYPED, offer, generation, sender)
        if self.stage == self.DESK_TYPED:
            # The guest may paint after each typed scalar.
            if content.text != DESK_PROMPT_TEXT:
                if DESK_PROMPT_TEXT.startswith(content.text):
                    return self._wait("the text typed into Desk's Ask prompt")
                raise PhysicalDesktopAcceptanceError(
                    f"typing into Desk's Ask prompt gave {content.text!r}"
                )
            return self._step("desk-prompt-typed", "text_place", value.format(1),
                              self.DESK_PLACED, offer, generation, sender)
        if content.text != DESK_PROMPT_TEXT and self.stage != self.DESK_REPLACED:
            raise PhysicalDesktopAcceptanceError(
                f"selecting in Desk's Ask prompt changed its text to {content.text!r}"
            )
        if self.stage == self.DESK_PLACED:
            if content.caret != 1:
                return self._wait("the caret after the first character of Desk's prompt")
            return self._step("desk-prompt-caret-placed", "text_extend", value.format(4),
                              self.DESK_SELECTED, offer, generation, sender)
        if self.stage == self.DESK_SELECTED:
            if (content.anchor, content.caret) != (1, 4):
                return self._wait("three characters of Desk's prompt selected")
            return self._step("desk-prompt-selected", "send_text", DESK_PROMPT_OVER,
                              self.DESK_REPLACED, offer, generation, sender)
        head, tail = DESK_PROMPT_TEXT[:1], DESK_PROMPT_TEXT[4:]
        typed = head + DESK_PROMPT_OVER + tail
        if content.text == DESK_PROMPT_TEXT or content.text in {
            head + DESK_PROMPT_OVER[:length] + tail for length in range(1, len(DESK_PROMPT_OVER))
        }:
            return self._wait("the text typed over the selection in Desk's prompt")
        if content.text != typed:
            raise PhysicalDesktopAcceptanceError(
                f"typing over the selection in Desk's Ask prompt gave {content.text!r}, "
                f"not {typed!r}"
            )
        return self._step("desk-prompt-replaced", "send_key", "escape",
                          self.DESK_CLOSED, offer, generation, sender)


class SmallTerminalJourney(_AppletJourney):
    """Desk with Pad on a terminal with little room for retained text: a
    screen that cannot fit is shown as CELL, Desk and Pad carry on, and the
    rich frame returns once a screen fits again.

    Pad's empty editor fits, so the journey starts rich: Pad's menu bar and
    its editor as a text area.  Ctrl+O opens Pad's Open prompt, a TEXT field
    over the editor, which still fits, and the large sample's path is typed
    into it.  The 48-line large sample is more text than the terminal holds:
    the producer replaces the rich frame with an empty one and the viewer
    shows CELL.  Every frame is either complete rich output or an empty
    retained scene over complete CELL, never older rich output over a newer
    CELL frame.  The prompt over the large sample is too much as well, and
    stays CELL.  Opening the two-line example.f through it brings the rich
    frame back, with example.f in Pad's text area.
    """

    focus_marker = PAD_ALONE_FOCUS_MARKER
    allows_empty_retained_frames = True
    READY, PROMPT, TYPED, LARGE, PROMPT_AGAIN, TYPED_AGAIN, RICH = range(7)

    @property
    def final_stage(self) -> int:
        return self.RICH

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        return (self.focus_marker, styled_text.EXAMPLE_LINE)

    @staticmethod
    def _empty(projection) -> bool:
        """Whether the retained scene is empty, so the viewer shows CELL."""

        return projection.draw_count == 0 and not (
            projection.menu_signatures
            or projection.semantic_collection_claims
            or projection.semantic_item_view_claims
        )

    @staticmethod
    def _editor(projection, bounds):
        """Pad's editor, when the frame is rich and shows it."""

        areas = _collection_claims_in(projection, ControlKind.TEXT_AREA, bounds)
        editors = [claim for claim in areas if claim.state & ControlState.SELECTED]
        return editors[0] if len(editors) == 1 else None

    @staticmethod
    def _cell_shows(offer, text: str, bounds) -> bool:
        left, top, right, bottom = bounds
        return any(
            top <= row < bottom and left <= column < right
            for row, column in offer.cell.find(text)
        )

    def _empty_showing(self, offer, projection, text: str, bounds, what: str) -> bool:
        """Whether this frame is the empty scene with CELL showing TEXT; a
        rich frame showing it means the screen fit, which it must not."""

        if not self._empty(projection):
            if _residual_contains(projection, text, bounds) or self._editor(
                projection, bounds
            ) is not None and text in "\n".join(
                self._editor(projection, bounds).visible_text
            ):
                raise PhysicalDesktopAcceptanceError(
                    f"{what} fit the small terminal and was shown rich"
                )
            return False
        return self._cell_shows(offer, text, bounds)

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        bounds = _desk_content_bounds(projection)
        empty = self._empty(projection)
        if not empty and (projection.draw_count == 0 or not projection.menu_signatures):
            # A rich frame is complete: Pad's menu is in every one.
            raise PhysicalDesktopAcceptanceError(
                "a rich frame on the small terminal was incomplete"
            )
        if self.stage == self.READY:
            editor = self._editor(projection, bounds)
            if empty or editor is None or projection.menu_signatures != (
                PAD_MENU_SIGNATURE,
            ):
                raise PhysicalDesktopAcceptanceError(
                    "Pad's empty editor was not shown rich on the small terminal"
                )
            _require_cell_text_in(offer, "Untitled", bounds, _WHERE)
            return self._step("small-terminal-pad-rich", "send_key", "ctrl+o",
                              self.PROMPT, offer, generation, sender)
        if self.stage in (self.PROMPT, self.TYPED):
            if empty:
                if self._cell_shows(offer, PAD_OPEN_PROMPT_MARKER, bounds):
                    raise PhysicalDesktopAcceptanceError(
                        "Pad's Open prompt over its empty editor did not fit"
                    )
                return self._wait("Pad's Open prompt")
            prompt = _prompt_claim(projection, PAD_OPEN_PROMPT_MARKER, bounds)
            if prompt is None:
                return self._wait("Pad's Open prompt")
            _require_held_beneath_overlay(projection, prompt, bounds, PAD_MENU_SIGNATURE, "Pad")
            if self.stage == self.PROMPT:
                return self._step("small-terminal-prompt-shown-rich", "send_text",
                                  SMALL_TERMINAL_LARGE_PATH, self.TYPED, offer,
                                  generation, sender)
            if prompt.content.text != SMALL_TERMINAL_LARGE_PATH:
                return self._wait("the typed path in the Open prompt")
            return self._step("small-terminal-large-path-typed", "send_key", "enter",
                              self.LARGE, offer, generation, sender)
        if self.stage == self.LARGE:
            if not self._empty_showing(offer, projection, SMALL_TERMINAL_LARGE_LINE,
                                       bounds, "the large sample"):
                return self._wait("the large sample shown as CELL")
            return self._step("small-terminal-large-file-shown-as-cell", "send_key",
                              "ctrl+o", self.PROMPT_AGAIN, offer, generation, sender)
        if self.stage == self.PROMPT_AGAIN:
            if not (empty and self._cell_shows(offer, PAD_OPEN_PROMPT_MARKER, bounds)):
                return self._wait("the Open prompt again")
            return self._step("small-terminal-prompt-shown-again", "send_text",
                              styled_text.EXAMPLE_PATH, self.TYPED_AGAIN, offer,
                              generation, sender)
        if self.stage == self.TYPED_AGAIN:
            if not (empty and self._cell_shows(offer, styled_text.EXAMPLE_PATH, bounds)):
                return self._wait("the example path shown as CELL")
            return self._step("small-terminal-example-path-typed", "send_key", "enter",
                              self.RICH, offer, generation, sender)
        editor = None if empty else self._editor(projection, bounds)
        if editor is None or styled_text.EXAMPLE_LINE not in editor.visible_text:
            return self._wait("example.f shown rich again")
        _require_cell_text_in(offer, styled_text.EXAMPLE_LINE, bounds, _WHERE)
        return self._done("small-terminal-rich-again", offer)


class SoundLabAloneJourney(_AppletJourney):
    """Desk with Sound Lab alone: its frequency landmarks go out as three
    lines that move when it renders new settings.

    Sound Lab renders its starting settings as it opens.  With room below
    its analysis, its graph carries a line from 0 Hz to 4 kHz and on it a
    mark at the pitch and one at the spectral centroid, which CELL draws
    the same way and names P and C in the row above.  Activating the
    Frequency field opens its exact-value prompt; a new frequency is typed
    over the value and Enter sets it, which leaves the analysis stale until
    F5 renders again.  The new render moves the pitch mark along the same
    line, in the terminal and in CELL alike.
    """

    focus_marker = SOUNDLAB_ALONE_FOCUS_MARKER
    (READY, PROMPT, SELECTED, TYPED, SET, RENDERED) = range(6)

    def __init__(self, ready_markers):
        super().__init__(ready_markers)
        self._landmarks_before = None
        self._frequency_before = None
        self._frequency = None

    @property
    def final_stage(self) -> int:
        return self.RENDERED

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        return (self.focus_marker, SOUNDLAB_LANDMARK_CAPTION)

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        bounds = _desk_content_bounds(projection)
        prompt = _prompt_claim(projection, SOUNDLAB_FREQUENCY_PROMPT, bounds)
        fields = {claim.label: claim for claim in _field_claims_in(projection, bounds)
                  if prompt is None or claim.identity != prompt.identity}
        frequency = fields.get(SOUNDLAB_FREQUENCY_FIELD)
        if self.stage == self.READY:
            landmarks = _soundlab_landmarks(projection, bounds)
            if landmarks is None or frequency is None:
                return self._wait("Sound Lab's landmarks from its first render")
            _require_soundlab_landmark_cells(offer, landmarks)
            self._landmarks_before = landmarks
            self._frequency_before = frequency.content.value
            self._frequency = next(value for value in SOUNDLAB_ALONE_FREQUENCIES
                                   if value != self._frequency_before)
            identity = frequency.identity
            return self._step(
                "soundlab-landmarks-shown", "field_activate",
                f"{identity.owner_id},{identity.owner_generation},{identity.control_id}",
                self.PROMPT, offer, generation, sender)
        if self.stage == self.PROMPT:
            if prompt is None:
                return self._wait("Sound Lab's frequency prompt")
            if prompt.content.text != str(self._frequency_before):
                raise PhysicalDesktopAcceptanceError(
                    f"Sound Lab's prompt opened holding {prompt.content.text!r}")
            return self._step("soundlab-frequency-prompt", "send_key", "ctrl+a",
                              self.SELECTED, offer, generation, sender)
        if self.stage in (self.SELECTED, self.TYPED) and prompt is None:
            raise PhysicalDesktopAcceptanceError("Sound Lab's prompt closed early")
        if self.stage == self.SELECTED:
            content = prompt.content
            if content.anchor == content.caret or {content.anchor, content.caret} != {
                    0, len(content.text)}:
                return self._wait("the prompt's whole value selected")
            return self._step("soundlab-frequency-selected", "send_text",
                              str(self._frequency), self.TYPED, offer, generation, sender)
        if self.stage == self.TYPED:
            if prompt.content.text != str(self._frequency):
                return self._wait("the typed frequency")
            return self._step("soundlab-frequency-typed", "send_key", "enter",
                              self.SET, offer, generation, sender)
        if prompt is not None:
            return self._wait("Sound Lab's prompt closed")
        if self.stage == self.SET:
            if frequency is None or frequency.content.value != self._frequency:
                return self._wait("Sound Lab's new frequency")
            return self._step("soundlab-frequency-set", "send_key", "f5",
                              self.RENDERED, offer, generation, sender)
        if frequency is None or frequency.content.value != self._frequency:
            raise PhysicalDesktopAcceptanceError("Sound Lab's frequency changed while it rendered")
        landmarks = _soundlab_landmarks(projection, bounds)
        before = self._landmarks_before
        if landmarks is None or landmarks.pitch == before.pitch:
            return self._wait("the pitch mark moved by the new render")
        if (landmarks.row, landmarks.left, landmarks.right) != (
                before.row, before.left, before.right):
            raise PhysicalDesktopAcceptanceError("Sound Lab's landmark line moved")
        _require_soundlab_landmark_cells(offer, landmarks)
        return self._done("soundlab-landmarks-moved", offer)


# Folio Watch alone on Desk: its taskbar button, the room's width in tiles,
# and the question that loading over unsaved turns asks.
FOLIO_ALONE_FOCUS_MARKER = "[1:Folio Watc*]"
FOLIO_ROOM_WIDTH = 24
FOLIO_LOAD_QUESTION = "Load the saved night and lose this one's unsaved turns?"
FOLIO_LOAD = "Load"


class FolioAloneJourney(_AppletJourney):
    """Desk with Folio Watch: its board goes out as a text grid whose
    current item is the archivist, a key and a rich PLACE each take a turn,
    and a saved night loads back over unsaved turns.

    The board is one TEXT_GRID, each tile an item keyed by its map position,
    y * width + x + 1.  Right steps the archivist a tile east.  A PLACE on
    the tile two rows below makes it the grid's primary item, and the
    archivist takes the path's first step toward it, one row down.  Ctrl+S
    saves the night; a step east leaves it unsaved, and Ctrl+O asks before
    it loads the saved night over that turn.  Loading puts the archivist
    back where the save found it, and CELL draws the archivist throughout.
    """

    focus_marker = FOLIO_ALONE_FOCUS_MARKER
    (READY, STEPPED, PLACED, SAVED, MOVED, ASKED, LOADED) = range(7)

    def __init__(self, ready_markers):
        super().__init__(ready_markers)
        self._start = None
        self._target = None

    @property
    def final_stage(self) -> int:
        return self.LOADED

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        return (self.focus_marker, "@")

    @staticmethod
    def _key(x: int, y: int) -> int:
        return y * FOLIO_ROOM_WIDTH + x + 1

    @staticmethod
    def _tile(key: int) -> tuple[int, int]:
        return (key - 1) % FOLIO_ROOM_WIDTH, (key - 1) // FOLIO_ROOM_WIDTH

    def _archivist(self, projection, bounds):
        """The board and the archivist's tile on it, or None."""

        boards = _collection_claims_in(projection, ControlKind.TEXT_GRID, bounds)
        if len(boards) != 1:
            return None
        board = boards[0]
        if len(board.current_item_keys) != 1:
            raise PhysicalDesktopAcceptanceError(
                f"Folio Watch's board marks {len(board.current_item_keys)} tiles current"
            )
        return board, self._tile(board.current_item_keys[0])

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        bounds = _desk_content_bounds(projection)
        found = self._archivist(projection, bounds)
        dialog = _dialog_claim(projection, FOLIO_LOAD_QUESTION, bounds)
        if self.stage == self.ASKED:
            if dialog is None:
                return self._wait("Folio Watch's question before it loads")
            button = dialog.button(FOLIO_LOAD)
            if button is None or not button.content.destructive:
                raise PhysicalDesktopAcceptanceError(
                    "Folio Watch's question does not offer a destructive Load"
                )
            identity = button.identity
            return self._step(
                "folio-load-asked", "activate_button",
                f"{identity.owner_id},{identity.owner_generation},{identity.control_id}",
                self.LOADED, offer, generation, sender)
        if dialog is not None:
            return self._wait("Folio Watch's question to close")
        if found is None:
            return self._wait("Folio Watch's board as one text grid")
        board, (x, y) = found
        if self.stage == self.READY:
            _require_cell_text_in(offer, "@", bounds, _WHERE)
            self._start = (x, y)
            return self._step("folio-board-shown", "send_key", "right",
                              self.STEPPED, offer, generation, sender)
        sx, sy = self._start
        if self.stage == self.STEPPED:
            if (x, y) != (sx + 1, sy):
                return self._wait("the archivist a tile east")
            if not _status_shows(projection, "Turn 1", bounds):
                return self._wait("the status at turn 1")
            self._target = self._key(x, y + 2)
            return self._step("folio-stepped-east", "text_place",
                              self._text_value(board, self._target, 0),
                              self.PLACED, offer, generation, sender)
        if self.stage == self.PLACED:
            if (x, y) != (sx + 1, sy + 1):
                return self._wait("the archivist a step toward the placed tile")
            if board.primary_key != self._target:
                raise PhysicalDesktopAcceptanceError(
                    f"the placed tile {self._target} is not the board's primary item"
                )
            return self._step("folio-walked-toward-place", "send_key", "ctrl+s",
                              self.SAVED, offer, generation, sender)
        if self.stage == self.SAVED:
            if not _status_shows(projection, "Turn 2  |  Saved", bounds):
                return self._wait("the status saved at turn 2")
            return self._step("folio-night-saved", "send_key", "right",
                              self.MOVED, offer, generation, sender)
        if self.stage == self.MOVED:
            if (x, y) != (sx + 2, sy + 1):
                return self._wait("the archivist a tile east of the save")
            if not _status_shows(projection, "Turn 3  |  Unsaved", bounds):
                return self._wait("the status unsaved at turn 3")
            return self._step("folio-moved-after-save", "send_key", "ctrl+o",
                              self.ASKED, offer, generation, sender)
        if (x, y) != (sx + 1, sy + 1):
            return self._wait("the archivist back where the night was saved")
        if not _status_shows(projection, "Turn 2  |  Saved", bounds):
            return self._wait("the status of the loaded night")
        _require_cell_text_in(offer, "@", bounds, _WHERE)
        return self._done("folio-night-loaded", offer)


# Library alone on Desk: its taskbar button, and the collection its
# Practice binds (akashic_tui.LIBRARY_COLLECTION_LABEL), which Library's
# realize word makes as the build enrolls the Practice from the files of
# the documents place, where the user volume holds the image's text
# samples (akashic_tui.SAMPLE_FILES): a capture of each, titled with its
# file's name, in the order of the names.  The header Library shows over a
# corpus filtered by a collection, and what its preview calls a capture.
LIBRARY_ALONE_FOCUS_MARKER = "[1:Library*]"
LIBRARY_COLLECTION_LABEL = "Sample subject"
LIBRARY_SAMPLES = Path(__file__).resolve().parent.parent / "assets" / "samples" / "desktop"
LIBRARY_CAPTURES = (
    "daybook.md", "example.f", "grid.csv", "large.txt", "notes.md", "welcome.txt",
)
LIBRARY_FILTERED = "Filtered by selected collection"
LIBRARY_CAPTURE_KIND = "Immutable capture"


class LibraryAloneJourney(_AppletJourney):
    """Desk with Library: the collection the Practice binds, which Library's
    realize word made as the build enrolled the Practice, with a capture of
    each file of the documents place, shows through the lens Desk opens,
    which works through the runtime Library's resident lends it.

    Library draws its lists and its preview through the ordinary draw
    boundary, so they reach the rich frame as residual glyphs, and its
    status bar names the view.  The lens opens on the collection: Desk
    sends it the binding as a resource.open request, which Library's
    resource.open on a collection shows as choosing the collection does,
    so the header says the corpus is filtered by it, the view is All, and
    the list holds the captures by their titles, the samples' file names.
    C shows the collections, where the bound collection's row carries the
    binding's label and its preview says it has a member for each sample.
    Enter filters the corpus by the collection again, the list in the order
    of the captures' names, the first selected.  Down selects the second,
    whose preview follows: an immutable capture as long as the file it was
    made from, starting with that file's first line, as CELL shows too.
    """

    focus_marker = LIBRARY_ALONE_FOCUS_MARKER
    (READY, COLLECTIONS, FILTERED, PREVIEWED) = range(4)

    @property
    def final_stage(self) -> int:
        return self.PREVIEWED

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        return (self.focus_marker, LIBRARY_CAPTURE_KIND)

    @staticmethod
    def _rows(projection, bounds) -> tuple[str, ...]:
        """The residual text of each row inside BOUNDS."""

        left, top, right, bottom = bounds
        return tuple(projection.row_text(row, left, right) for row in range(top, bottom))

    @staticmethod
    def _lists_captures(projection, bounds) -> bool:
        return all(_residual_contains(projection, name, bounds) for name in LIBRARY_CAPTURES)

    def _previewed(self, projection, bounds):
        """The sample whose capture the preview shows: its name and bytes, or
        None while the preview shows none."""

        if not _residual_contains(projection, LIBRARY_CAPTURE_KIND, bounds):
            return None
        shown = []
        for name in LIBRARY_CAPTURES:
            content = (LIBRARY_SAMPLES / name).read_bytes()
            first = content.decode("utf-8").splitlines()[0]
            if _residual_contains(projection, first, bounds):
                shown.append((name, content))
        if len(shown) > 1:
            raise PhysicalDesktopAcceptanceError(
                f"Library's preview shows the first lines of {[n for n, _ in shown]!r}"
            )
        return shown[0] if shown else None

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        bounds = _desk_content_bounds(projection)
        if self.stage == self.READY:
            if not _residual_contains(projection, LIBRARY_FILTERED, bounds):
                return self._wait("the lens opened on the bound collection")
            if not _status_shows(projection, "All", bounds):
                return self._wait("Library's All view over the bound collection")
            if not self._lists_captures(projection, bounds):
                return self._wait("the bound collection's captures")
            return self._step("library-opened-on-binding", "send_key", "c",
                              self.COLLECTIONS, offer, generation, sender)
        if self.stage == self.COLLECTIONS:
            if not _status_shows(projection, "Collections", bounds):
                return self._wait("Library's Collections view")
            if not _residual_contains(projection, LIBRARY_COLLECTION_LABEL, bounds):
                return self._wait("the bound collection in the Collections view")
            members = re.compile(rf"\bmembers\s+{len(LIBRARY_CAPTURES)}\b")
            if not any(members.search(row) for row in self._rows(projection, bounds)):
                return self._wait("the bound collection's preview with its members")
            return self._step("library-collection-shown", "send_key", "enter",
                              self.FILTERED, offer, generation, sender)
        if self.stage == self.FILTERED:
            if not _residual_contains(projection, LIBRARY_FILTERED, bounds):
                return self._wait("the corpus filtered by the bound collection")
            if not _status_shows(projection, "All", bounds):
                return self._wait("Library's All view over the collection")
            if not self._lists_captures(projection, bounds):
                return self._wait("the collection's captures in the filtered corpus")
            return self._step("library-corpus-filtered", "send_key", "down",
                              self.PREVIEWED, offer, generation, sender)
        previewed = self._previewed(projection, bounds)
        if previewed is None or previewed[0] != LIBRARY_CAPTURES[1]:
            return self._wait(f"the preview of {LIBRARY_CAPTURES[1]}, the second capture")
        name, content = previewed
        if not _residual_contains(projection, f"Preview {len(content)} bytes", bounds):
            raise PhysicalDesktopAcceptanceError(
                f"Library's preview of {name} does not say it holds {len(content)} bytes"
            )
        _require_cell_text_in(offer, LIBRARY_CAPTURE_KIND, bounds, "Library's preview")
        _require_cell_text_in(offer, content.decode("utf-8").splitlines()[0], bounds,
                              "Library's preview")
        return self._done("library-capture-previewed", offer)


def _desk_halves(projection) -> tuple[tuple[int, int, int, int], tuple[int, int, int, int]]:
    """Desk's two tiles when it holds two applets: the screen above the
    taskbar split in two columns, one divider cell between them."""

    width = (projection.cols - 1) // 2
    bottom = max(1, projection.rows - 1)
    return (0, 0, width, bottom), (width + 1, 0, projection.cols, bottom)


def _observatory_plot(offer, bounds):
    """Observatory's plot inside BOUNDS: the plot's rectangle and its
    series' samples as (tick, value) pairs, once its baseline lies along
    the row below it; or None while it shows none."""

    plane = offer.retained
    if plane is None:
        return None
    left, top, right, bottom = bounds
    plots, lines = [], []
    for region in plane.regions:
        for draw in region.draws:
            if not isinstance(draw, (PlotDraw, PolylineDraw)):
                continue
            logical, visible = _visible_draw_rectangle(
                region, draw, offer.cell.cols, offer.cell.rows)
            if not (left <= logical.left and logical.right <= right
                    and top <= logical.top and logical.bottom <= bottom):
                continue
            if visible != logical:
                raise PhysicalDesktopAcceptanceError("Observatory's plot is clipped")
            (plots if isinstance(draw, PlotDraw) else lines).append((region, logical, draw))
    if not plots and not lines:
        return None
    if len(plots) != 1 or len(lines) != 1:
        raise PhysicalDesktopAcceptanceError(
            f"Observatory shows {len(plots)} plots and {len(lines)} lines")
    (region, plot, draw), (_, baseline, line) = plots[0], lines[0]
    color = (draw.line.red, draw.line.green, draw.line.blue, draw.line.alpha)
    if color != OBSERVATORY_PLOT_LINE or draw.fill_to_minimum:
        raise PhysicalDesktopAcceptanceError("Observatory's plot changed its style")
    shade = (line.color.red, line.color.green, line.color.blue, line.color.alpha)
    if (shade != OBSERVATORY_BASELINE or line.closed
            or (baseline.left, baseline.right, baseline.top) != (plot.left, plot.right, plot.bottom)
            or baseline.bottom - baseline.top != 1
            or [(point.x, point.y) for point in line.points]
            != [(0, 0x7FFFFFFF), (0xFFFFFFFF, 0x7FFFFFFF)]):
        raise PhysicalDesktopAcceptanceError("Observatory's baseline is not the row below its plot")
    histories = [history for history in plane.series
                 if history.key == (region.owner_id, region.owner_generation, draw.series_id)]
    if len(histories) != 1:
        raise PhysicalDesktopAcceptanceError("Observatory's plot names no series of its own")
    samples = tuple((sample.timestamp_us, sample.value) for sample in histories[0].samples)
    if samples:
        values = [value for _, value in samples]
        low, high = min(values), max(values)
        if low == high:
            low, high = low - 1, high + 1
        if (draw.minimum, draw.maximum) != (low, high):
            raise PhysicalDesktopAcceptanceError("Observatory's plot range is not its series' own")
        if draw.draw_points != (len(samples) <= plot.right - plot.left):
            raise PhysicalDesktopAcceptanceError("Observatory's plot marks the wrong samples")
    return plot, samples


def _observatory_table(offer, bounds) -> tuple[tuple[int, int], ...]:
    """The samples Observatory's table shows inside BOUNDS, as (tick, value)."""

    plane = offer.retained
    grids = [draw for region in plane.regions for draw in region.draws
             if isinstance(draw, TextGridDraw)
             and bounds[0] <= _visible_draw_rectangle(region, draw, offer.cell.cols,
                                                      offer.cell.rows)[0].left < bounds[2]]
    if len(grids) != 1:
        raise PhysicalDesktopAcceptanceError(f"Observatory shows {len(grids)} tables")
    cells = {(item.row, item.column): item.text for item in grids[0].content.items}
    rows = sorted({row for row, _ in cells if row > 0})
    return tuple((int(cells[row, 0]), int(cells[row, 1])) for row in rows)


class ObservatoryJourney(_AppletJourney):
    """Desk with Observatory and Worlds: Observatory's plot goes out as a
    PLOT over an exact series, its baseline a line along the row below.

    Observatory first plots its own starting series.  Worlds then steps its
    run and Analyze hands the run's telemetry over: Desk brings Observatory
    forward, its series is replaced, and the plot's series holds exactly the
    samples its table shows.  R profiles the series again and the plot
    stays.
    """

    focus_marker = OBSERVATORY_FOCUS_MARKER
    (READY, WORLDS, STEPPED, ANALYZE, ANALYZED, RERUN) = range(6)

    def __init__(self, ready_markers):
        super().__init__(ready_markers)
        self._steps = 0
        self._analyzed = None

    def _send(self, method, value, target_stage, offer, generation, sender):
        super()._send(method, value, target_stage, offer, generation, sender)
        # A step counts once its press reaches Worlds.  A backpressured press
        # is retried on its own frame or dropped for a newer one, which sends
        # it again.
        if value == "s" and self._pending is None:
            self._steps += 1

    @property
    def final_stage(self) -> int:
        return self.RERUN

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        return (OBSERVATORY_FOCUS_MARKER, OBSERVATORY_PLOT_CAPTION)

    def _admit(self, offer, generation, projection, sender) -> bool:
        """As every applet journey admits a frame, except that focus moves
        to Worlds and back, which each stage checks for itself."""

        if self.stage == self.READY:
            return super()._admit(offer, generation, projection, sender)
        if self._frame_lineage(offer, generation) != self._lineage:
            raise PhysicalDesktopAcceptanceError(
                "physical acceptance frame left its original session lineage")
        if offer.offer_id <= self.frame_barrier:
            return False
        self._pending = None
        if not self._deliver_owed_pointer(offer, generation, sender):
            self.waiting = "the rest of a pointer gesture"
            return False
        return True

    def _shown(self, offer, observatory):
        shown = _observatory_plot(offer, observatory)
        if shown is None:
            return None
        plot, samples = shown
        table = _observatory_table(offer, observatory)
        if samples[:len(table)] != table:
            raise PhysicalDesktopAcceptanceError(
                "Observatory's plot holds other samples than its table shows")
        _require_cell_text_in(offer, OBSERVATORY_PLOT_CAPTION, observatory, "Observatory's tile")
        return samples

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        observatory, worlds = _desk_halves(projection)
        if self.stage == self.READY:
            samples = self._shown(offer, observatory)
            if samples is None:
                return self._wait("Observatory's plot of its starting series")
            if samples != OBSERVATORY_DEMO_SERIES:
                raise PhysicalDesktopAcceptanceError(
                    f"Observatory's starting plot holds {samples!r}")
            return self._step("observatory-plot-shown", "send_key", "alt+2",
                              self.WORLDS, offer, generation, sender)
        if self.stage in (self.WORLDS, self.STEPPED):
            if not _taskbar_has_focus(projection, WORLDS_FOCUS_MARKER):
                if self.stage == self.WORLDS:
                    return self._wait(f"{WORLDS_FOCUS_MARKER} after Alt+2")
                raise PhysicalDesktopAcceptanceError("Worlds lost focus")
        if self.stage in (self.WORLDS, self.STEPPED):
            if self._steps < WORLDS_STEPS:
                return self._step(f"worlds-step-{self._steps + 1}", "send_key", "s",
                                  self.STEPPED, offer, generation, sender)
            return self._step("worlds-analyze", "send_key", "a",
                              self.ANALYZE, offer, generation, sender)
        if self.stage == self.ANALYZE:
            # Worlds' notice that Observatory accepted the run lasts a moment
            # only; the plot itself shows the handover.
            samples = self._shown(offer, observatory)
            if samples is None or samples == OBSERVATORY_DEMO_SERIES:
                return self._wait("Observatory's plot of Worlds' telemetry")
            # Worlds' run starts with one sample and adds one a step.
            if len(samples) != WORLDS_STEPS + 1:
                raise PhysicalDesktopAcceptanceError(
                    f"Worlds handed over {len(samples)} samples after {WORLDS_STEPS} steps")
            # Observatory takes the run in a request handler, outside its own
            # UIDL context, and shows it from its own tick before the paint
            # that publishes the plot, so its status and CELL panel come in
            # the same frame.
            profiled = OBSERVATORY_PROFILED + f"{len(samples)} samples"
            if not _status_shows(projection, profiled, observatory):
                raise PhysicalDesktopAcceptanceError(
                    f"Observatory's plot holds Worlds' run but its status lacks {profiled!r}")
            self._analyzed = samples
            if not _taskbar_has_focus(projection, OBSERVATORY_FOCUS_MARKER):
                return self._step("observatory-plots-telemetry", "send_key", "alt+1",
                                  self.ANALYZED, offer, generation, sender)
            return self._step("observatory-plots-telemetry", "send_key", "r",
                              self.RERUN, offer, generation, sender)
        if not _taskbar_has_focus(projection, OBSERVATORY_FOCUS_MARKER):
            if self.stage == self.ANALYZED:
                return self._wait(f"{OBSERVATORY_FOCUS_MARKER} after Alt+1")
            raise PhysicalDesktopAcceptanceError("Observatory lost focus")
        samples = self._shown(offer, observatory)
        if samples != self._analyzed:
            raise PhysicalDesktopAcceptanceError("Observatory's plot changed before its rerun")
        if self.stage == self.ANALYZED:
            return self._step("observatory-rerun", "send_key", "r",
                              self.RERUN, offer, generation, sender)
        profiled = OBSERVATORY_PROFILED + f"{len(samples)} samples"
        if not _status_shows(projection, profiled, observatory):
            return self._wait(f"Observatory's status {profiled!r}")
        return self._done("observatory-rerun-kept-plot", offer)



# Desk with the Agent and Probe sharing the sandbox (akashic_tui's
# desktop-apt1-sandbox), as the emulator's desktop-sandbox-modules journey
# takes it.  The Agent's scripted provider answers each request below with
# one sandbox call: it installs module inc revision 1 behind its review,
# invokes inc's entry main on 41, is refused a wrong input and an unknown
# entry, and runs a long invoke whose result is 2041.  Probe, a second
# consumer, answers each request with one line in its tile: I invokes inc
# on 41 and A asks for a grant, which Desk's Module access prompt asks the
# user for, Refuse first and then Allow.  Desk's module inspector, Sandbox
# modules, lists the module and Probe's grant: R withdraws the grant chosen
# or revokes the module chosen.
SANDBOX_AGENT_FOCUS_MARKER = AGENT_ALONE_FOCUS_MARKER
SANDBOX_PROBE_FOCUS_MARKER = "[2:Probe*]"
SANDBOX_INSTALL_TOOL = "org.akashic.sandbox/install"
SANDBOX_ACCESS_TITLE = "Module access"
SANDBOX_ACCESS_QUESTION = "org.test.applet asks to use inc revision 1"
SANDBOX_INSPECTOR_TITLE = "Sandbox modules"
SANDBOX_GRANT_ROW = "org.test.applet uses inc 1"
SANDBOX_MODULE_ROW = "inc 1"
SANDBOX_WITHDRAWN = "grant withdrawn"
SANDBOX_REVOKED = "inc 1: revoked"
PROBE_NONE = "reply none"
PROBE_REFUSED = "reply access not-granted"
PROBE_ALLOWED = "reply ok"
PROBE_SERVED = "reply ok 42"
# The status polls after the last answer over which the sandbox's workers
# must stay idle.
SANDBOX_IDLE_POLLS = 3


def _tile_lines(projection, bounds) -> tuple[str, ...]:
    """The text of the rows inside BOUNDS, each cut to its columns and
    stripped."""

    left, top, right, bottom = bounds
    return tuple(line[left:right].strip()
                 for line in projection.lines[top:bottom])


def _probe_reply(lines: tuple[str, ...]) -> str | None:
    """Probe's one line, from its "reply" to the end of the text on its
    row, or None while its tile shows none."""

    found = [line[line.index("reply "):].rstrip(" │")
             for line in lines if "reply " in line]
    if len(found) > 1:
        raise PhysicalDesktopAcceptanceError(f"Probe shows {len(found)} replies: {found!r}")
    return found[0] if found else None


def _overlay(projection, title: str):
    """Desk's overlay dialog titled TITLE, or None while it is closed."""

    found = [claim for claim in projection.semantic_dialog_claims
             if claim.title == title]
    if not found:
        return None
    if len(found) != 1:
        raise PhysicalDesktopAcceptanceError(f"{len(found)} dialogs are titled {title!r}")
    return found[0]


def _overlay_text(projection, claim) -> str:
    """Everything DIALOG shows: its message, the rows of any list inside it,
    and the text drawn over its rectangle."""

    bounds = (claim.left, claim.top, claim.right, claim.bottom)
    parts = [" ".join(claim.content.lines)]
    for view in projection.semantic_item_view_claims:
        if (claim.left <= view.left and view.right <= claim.right
                and claim.top <= view.top and view.bottom <= claim.bottom):
            parts.extend(field.text for item in view.content.items
                         for field in item.fields)
    parts.extend(_tile_lines(projection, bounds))
    return "\n".join(parts)


def _core_steps(cores) -> dict[int, int]:
    return {core["core"]: core["semantic_steps"] for core in cores}


def _step_rises(before, after) -> dict[int, int]:
    """Each core's semantic steps between two of the server's statuses."""

    start = _core_steps(before)
    return {core: steps - start.get(core, 0)
            for core, steps in _core_steps(after).items()}


class SandboxJourney(_AppletJourney):
    """Desk with the Agent and Probe sharing the sandbox, the physical form
    of the emulator's desktop-sandbox-modules journey; a sandbox job runs
    on a worker core while core 0 serves Desk's frames.

    The Agent installs module inc revision 1: its review of the install, a
    dialog over its tile, lets Approve once be chosen only once its last
    line has shown.  It then invokes inc, is refused a wrong input and an
    unknown entry, and runs a long invoke.  Probe asks to invoke inc and is
    refused, since it holds no grant; it asks for one, Desk's access prompt
    asks the user, who chooses Allow, and Probe invokes inc on 41 and shows
    42.  In Desk's module inspector R withdraws Probe's grant, and Probe is
    refused again; R then revokes the module, and the Agent's next invoke
    is refused as revoked.  Desk then idles.

    The journey keeps each core's state and semantic steps from the
    server's status as the runner polls it, and measures over the Agent's
    short and long invokes and Probe's served invoke, from the frame that
    sends each request to the first status after its answer.  On a machine
    with several full cores Desk lends the sandbox's jobs to the other
    cores, so Probe's job must raise some worker's steps, and the long run's
    work beyond the short run's must show on a worker.  The emulator's
    journey also requires that work not to show as extra cycles for Desk's
    core; core 0's semantic steps over a turn grow with what Desk paints, so
    this journey records them instead.  After the last answer the workers'
    steps must stay still over a few statuses.

    Each step is a phase of a plan, so the journey grows by phases.
    """

    focus_marker = SANDBOX_AGENT_FOCUS_MARKER
    # The journey acts on a status newer than an answer, while the screen
    # may stay the same.
    acts_between_frames = True

    def __init__(self, ready_markers):
        super().__init__(ready_markers)
        agent, probe = self._agent_turn, self._probe_key
        self._plan = (
            (self._ready,),
            (agent, "sandbox install", ('"ok":true',), True, None),
            (agent, "sandbox invoke", ('"42"',), False, "short"),
            (agent, "sandbox wrong input", ('"input"', '"schema"'), False, None),
            (agent, "sandbox unknown entry", ('"unknown"', '"nope"'), False, None),
            (agent, "sandbox long", ('"2041"',), False, "long"),
            (self._focus, "alt+2", SANDBOX_PROBE_FOCUS_MARKER),
            (probe, "i", PROBE_REFUSED, None),
            (self._allow,),
            (probe, "i", PROBE_SERVED, "probe"),
            (self._inspect, "withdraw"),
            (probe, "i", PROBE_REFUSED, None),
            (self._inspect, "revoke"),
            (self._focus, "alt+1", SANDBOX_AGENT_FOCUS_MARKER),
            (agent, "sandbox invoke", ('"revoked"',), False, None),
            (self._idle,),
        )
        self._phase = 0
        self._sub = "start"
        # The phase and step that the input in flight leads to once it is
        # delivered.
        self._on_delivery: tuple[int, str] | None = None
        # The cores of the latest status the runner polled, and how many
        # statuses it has polled.
        self._cores: tuple[dict, ...] | None = None
        self._polls = 0
        # Per phase: the cores when its request went out, the poll count
        # when its answer showed, and the transcript's cards before it.
        self._cores_at_request: tuple[dict, ...] | None = None
        self._polls_at_answer = 0
        self._cards_before = 0
        self._reply_before: str | None = None
        self._review_paged = False
        self._frames = 0
        self._last_offer = 0
        self.evidence = {"rises": {}, "frames_during_job": {}}

    @property
    def final_stage(self) -> int:
        # Each input moves the stage by one; the journey's length depends on
        # how many pages its review takes, so the last stage is set apart.
        return 1_000

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        return (SANDBOX_PROBE_FOCUS_MARKER, PROBE_REFUSED)

    def observe_status(self, status) -> None:
        cores = status.get("cores") if isinstance(status, dict) else None
        if cores:
            self._cores = tuple(dict(core) for core in cores)
        self._polls += 1

    def _admit(self, offer, generation, projection, sender) -> bool:
        """As every applet journey admits a frame, except that focus moves
        between the Agent and Probe, which each phase checks for itself."""

        if self.stage == 0:
            return super()._admit(offer, generation, projection, sender)
        if self._frame_lineage(offer, generation) != self._lineage:
            raise PhysicalDesktopAcceptanceError(
                "physical acceptance frame left its original session lineage")
        if offer.offer_id <= self.frame_barrier:
            return False
        # A newer frame drops a backpressured input, which the phase sends
        # again if it still holds.
        self._pending = None
        self._on_delivery = None
        if not self._deliver_owed_pointer(offer, generation, sender):
            self.waiting = "the rest of a pointer gesture"
            return False
        return True

    def _send(self, method, value, target_stage, offer, generation, sender):
        super()._send(method, value, target_stage, offer, generation, sender)
        # A backpressured input is retried on its own frame; the phase moves
        # on once it is delivered.
        if self._pending is None and self._on_delivery is not None:
            self._phase, self._sub = self._on_delivery
            self._on_delivery = None

    def _name(self, milestone: str) -> str:
        """MILESTONE named by its phase, so that a repeated step keeps its
        own frame."""

        return f"sandbox-{self._phase:02d}-{milestone}"

    def _act(self, milestone, method, value, sub, offer, generation, sender):
        """Send one input, after which the phase goes on at SUB."""

        self._on_delivery = (self._phase, sub)
        return self._step(self._name(milestone), method, value, self.stage + 1,
                          offer, generation, sender)

    def _next_phase(self) -> None:
        self._phase += 1
        self._sub = "start"

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        if offer.offer_id != self._last_offer:
            self._frames += 1
            self._last_offer = offer.offer_id
        while True:
            phase = self._plan[self._phase]
            progress = phase[0](offer, generation, projection, sender, *phase[1:])
            if progress is not None:
                return progress

    # -- phases ---------------------------------------------------------------
    #
    # Each returns the frame's progress, or None once its phase is done and
    # the next may act on the same frame.

    def _ready(self, offer, generation, projection, sender):
        reply = _probe_reply(_tile_lines(projection, _desk_halves(projection)[1]))
        if reply is None:
            return self._wait(f"Probe's {PROBE_NONE!r}")
        if reply != PROBE_NONE:
            raise PhysicalDesktopAcceptanceError(f"Probe starts showing {reply!r}")
        self._next_phase()
        return None

    def _agent_turn(self, offer, generation, projection, sender, request, evidence,
                    review_expected, measure):
        """One request the Agent's scripted provider answers with a sandbox
        call, from its Ask prompt through its answer in the transcript."""

        agent = _desk_halves(projection)[0]
        name = request.replace(" ", "-")
        prompt = _prompt_claim(projection, AGENT_PROMPT_MARKER, agent)
        review = AgentAloneJourney._review(projection, agent)
        if not _taskbar_has_focus(projection, SANDBOX_AGENT_FOCUS_MARKER):
            raise PhysicalDesktopAcceptanceError(
                f"the Agent lost focus before {request!r}: "
                f"{self._taskbar_line(projection).strip()!r}")
        if self._sub == "start":
            if prompt is not None or review is not None:
                raise PhysicalDesktopAcceptanceError(
                    "the Agent's prompt or a review is open before a request")
            return self._act(f"{name}-asked", "send_key", "ctrl+l", "prompt",
                             offer, generation, sender)
        if self._sub == "prompt":
            if prompt is None:
                return self._wait("the Agent's Ask prompt")
            return self._act(f"{name}-prompt", "send_text", request, "typed",
                             offer, generation, sender)
        if self._sub == "typed":
            if prompt is None:
                raise PhysicalDesktopAcceptanceError("the Agent's Ask prompt closed early")
            if prompt.content.text != request:
                return self._wait(f"the typed request {request!r}")
            transcript = AgentAloneJourney._transcript(projection, agent)
            self._cards_before = 0 if transcript is None else len(transcript.content.items)
            self._cores_at_request = self._cores
            self._frames = 0
            return self._act(f"{name}-typed", "send_key", "enter",
                             "review" if review_expected else "answer",
                             offer, generation, sender)
        if self._sub == "review":
            if review is None:
                return self._wait(f"the Agent's review of {request!r}")
            # The review names the install as it opens; paging moves its
            # first lines out of view.
            approve = AgentAloneJourney._approve_of_review(
                projection, review, agent,
                markers=() if self._review_paged else (SANDBOX_INSTALL_TOOL,))
            chosen = bool(approve.state & ControlState.ENABLED)
            if review.content.lines[-1:] == (DIALOG_MORE,):
                if chosen:
                    raise PhysicalDesktopAcceptanceError(
                        "Approve once could be chosen before the review was read")
                self._review_paged = True
                return self._act(f"{name}-review-paged", "send_key", "pagedown",
                                 "review", offer, generation, sender)
            if not chosen:
                return self._wait("Approve once after the review's last line")
            identity = approve.identity
            value = f"{identity.owner_id},{identity.owner_generation},{identity.control_id}"
            return self._act(f"{name}-approved", "activate_button", value, "answer",
                             offer, generation, sender)
        if self._sub == "answer":
            if review is not None:
                if not review_expected:
                    raise PhysicalDesktopAcceptanceError(f"{request!r} asked for a review")
                return self._wait("the Agent's review closed by the approval")
            transcript = AgentAloneJourney._transcript(projection, agent)
            texts = () if transcript is None else tuple(
                field.text for item in transcript.content.items[self._cards_before:]
                for field in item.fields)
            if not all(any(word in text for text in texts) for word in evidence):
                return self._wait(f"the answer to {request!r} holding {evidence!r}")
            if review_expected and not any(text.startswith(SANDBOX_INSTALL_TOOL)
                                           for text in texts):
                raise PhysicalDesktopAcceptanceError(
                    "the Agent's transcript holds an answer but names no install")
            self._polls_at_answer = self._polls
            self._sub = "measured" if measure else "done"
            return JourneyProgress(self._milestone(self._name(f"{name}-answered")))
        if self._sub == "measured":
            if not self._measure(measure):
                return self._wait("a status polled after the answer")
        self._next_phase()
        return None

    def _measure(self, name) -> bool:
        """Record each core's rise in semantic steps since the request, once
        a status newer than its answer has come; false until then."""

        if self._polls <= self._polls_at_answer or self._cores is None:
            return False
        if self._cores_at_request is None:
            raise PhysicalDesktopAcceptanceError("no status gave the cores at the request")
        rises = _step_rises(self._cores_at_request, self._cores)
        self.evidence["rises"][name] = rises
        self.evidence["frames_during_job"][name] = self._frames
        workers = [core for core in rises if core != 0]
        if name == "probe" and workers and not any(rises[core] > 0 for core in workers):
            raise PhysicalDesktopAcceptanceError(
                f"Probe's job ran on no worker core: the steps rose by {rises!r}")
        if name == "long" and workers:
            # The long run's own work, beyond the short run's, shows on a
            # worker.  Core 0's steps over a turn grow with what Desk paints,
            # and the transcript grows turn by turn, so they are recorded
            # rather than compared.
            short = self.evidence["rises"]["short"]
            extra = {core: rises[core] - short.get(core, 0) for core in rises}
            busiest = max(workers, key=lambda core: extra[core])
            self.evidence["long_run"] = {"busiest_worker": busiest,
                                         "extra_steps_by_core": extra}
            if extra[busiest] <= 0:
                raise PhysicalDesktopAcceptanceError(
                    "the long run did not move its work to a worker core: the "
                    f"steps beyond the short run's were {extra!r}")
        return True

    def _focus(self, offer, generation, projection, sender, key, marker):
        if self._sub == "start":
            return self._act(f"focus-{marker.strip('[]*')}", "send_key", key, "focused",
                             offer, generation, sender)
        if not _taskbar_has_focus(projection, marker):
            return self._wait(f"{marker} after {key}")
        self._next_phase()
        return None

    def _probe_key(self, offer, generation, projection, sender, key, expected, measure):
        """A key Probe answers with one line: the line it shows next."""

        reply = _probe_reply(_tile_lines(projection, _desk_halves(projection)[1]))
        if not _taskbar_has_focus(projection, SANDBOX_PROBE_FOCUS_MARKER):
            raise PhysicalDesktopAcceptanceError(
                f"Probe lost focus: {self._taskbar_line(projection).strip()!r}")
        if self._sub == "start":
            if reply is None:
                return self._wait("Probe's line")
            self._reply_before = reply
            self._cores_at_request = self._cores
            self._frames = 0
            return self._act(f"probe-{key}-for-{expected.replace(' ', '-')}", "send_key",
                             key, "answer", offer, generation, sender)
        if self._sub == "answer":
            # Probe keeps its last line until the request is answered; the
            # answer may repeat it, which a later status shows as settled.
            if reply != expected:
                if reply != self._reply_before:
                    raise PhysicalDesktopAcceptanceError(
                        f"Probe answered {reply!r} where {expected!r} was due")
                return self._wait(f"Probe's {expected!r}")
            self._polls_at_answer = self._polls
            self._sub = "measured" if measure else "done"
            return JourneyProgress(self._milestone(
                self._name(f"probe-shows-{expected.replace(' ', '-')}")))
        if self._sub == "measured":
            if not self._measure(measure):
                return self._wait("a status polled after Probe's answer")
        self._next_phase()
        return None

    def _allow(self, offer, generation, projection, sender):
        """Probe asks for a grant and the user allows it in Desk's access
        prompt, whose first choice, Refuse, Enter alone would take."""

        access = _overlay(projection, SANDBOX_ACCESS_TITLE)
        if access is not None and SANDBOX_ACCESS_QUESTION not in _overlay_text(projection, access):
            raise PhysicalDesktopAcceptanceError(
                f"Desk's access prompt asks {access.content.lines!r}")
        reply = _probe_reply(_tile_lines(projection, _desk_halves(projection)[1]))
        if self._sub == "start":
            if access is not None:
                raise PhysicalDesktopAcceptanceError("Desk's access prompt is open unasked")
            self._reply_before = reply
            return self._act("probe-asks-for-a-grant", "send_key", "a", "prompt",
                             offer, generation, sender)
        if self._sub == "prompt":
            if access is None:
                return self._wait("Desk's access prompt for Probe")
            return self._act("access-prompt-shown", "send_key", "down", "chosen",
                             offer, generation, sender)
        if self._sub == "chosen":
            if access is None:
                raise PhysicalDesktopAcceptanceError("Desk's access prompt closed unanswered")
            return self._act("access-allow-chosen", "send_key", "enter", "answered",
                             offer, generation, sender)
        if access is not None:
            return self._wait("Desk's access prompt closed by the answer")
        if reply == self._reply_before:
            return self._wait(f"Probe's {PROBE_ALLOWED!r}")
        if reply != PROBE_ALLOWED:
            raise PhysicalDesktopAcceptanceError(f"Probe was not allowed: {reply!r}")
        self._next_phase()
        return None

    def _inspect(self, offer, generation, projection, sender, action):
        """Desk's module inspector: R withdraws Probe's grant, chosen below
        the module, or revokes the module, the first row; Esc closes it."""

        inspector = _overlay(projection, SANDBOX_INSPECTOR_TITLE)
        text = "" if inspector is None else _overlay_text(projection, inspector)
        row, result = ((SANDBOX_GRANT_ROW, SANDBOX_WITHDRAWN) if action == "withdraw"
                       else (SANDBOX_MODULE_ROW, SANDBOX_REVOKED))
        if self._sub == "start":
            if inspector is not None:
                raise PhysicalDesktopAcceptanceError("Desk's module inspector is open unasked")
            return self._act(f"inspector-opened-to-{action}", "send_key", "alt+s", "listed",
                             offer, generation, sender)
        if self._sub == "listed":
            if inspector is None or row not in text:
                return self._wait(f"the module inspector listing {row!r}")
            if action == "withdraw":
                return self._act("inspector-grant-chosen", "send_key", "down", "chosen",
                                 offer, generation, sender)
            self._sub = "chosen"
        if self._sub == "chosen":
            if inspector is None:
                raise PhysicalDesktopAcceptanceError("Desk's module inspector closed early")
            return self._act(f"inspector-{action}", "send_key", "r", "acted",
                             offer, generation, sender)
        if self._sub == "acted":
            if inspector is None:
                raise PhysicalDesktopAcceptanceError("Desk's module inspector closed early")
            if result not in text:
                return self._wait(f"the module inspector's {result!r}")
            return self._act(f"inspector-{action}-done", "send_key", "escape", "closed",
                             offer, generation, sender)
        if inspector is not None:
            return self._wait("the module inspector closed by Esc")
        self._next_phase()
        return None

    def _idle(self, offer, generation, projection, sender):
        """Desk idles: no worker runs over a few statuses after the last
        answer.  Alt+2 then gives Probe focus, for a final frame."""

        if self._sub == "start":
            self._polls_at_answer = self._polls
            self._cores_at_request = self._cores
            self._sub = "watching"
        if self._sub == "watching":
            if self._polls < self._polls_at_answer + SANDBOX_IDLE_POLLS:
                return self._wait("the sandbox's workers idle over a few statuses")
            rises = _step_rises(self._cores_at_request, self._cores)
            self.evidence["rises"]["idle"] = rises
            busy = {core: rise for core, rise in rises.items() if core != 0 and rise}
            if busy:
                raise PhysicalDesktopAcceptanceError(
                    f"worker cores ran after the last answer: {busy!r}")
            return self._act("desk-idle", "send_key", "alt+2", "final",
                             offer, generation, sender)
        if not _taskbar_has_focus(projection, SANDBOX_PROBE_FOCUS_MARKER):
            return self._wait(f"{SANDBOX_PROBE_FOCUS_MARKER} after Alt+2")
        reply = _probe_reply(_tile_lines(projection, _desk_halves(projection)[1]))
        if reply != PROBE_REFUSED:
            raise PhysicalDesktopAcceptanceError(f"Probe's line became {reply!r}")
        return self._done(self._name("sandbox-journey-done"), offer)

KEYRING_TITLE = "Keyring"
KEYRING_ABSENT = "No passphrase is set. Set one up to keep secrets on this machine."
KEYRING_UNLOCKED = "Unlocked. Applets can open the secrets they saved."
KEYRING_SETUP_ROW = "Set up a passphrase"
KEYRING_LOCK_ROW = "Lock now"
KEYRING_NEW_LABEL = "New keyring passphrase:"
# A new passphrase is asked for twice under one label; the second time the
# empty field says to type it again.
KEYRING_AGAIN_HINT = "type it again to confirm"
KEYRING_PASSPHRASE = "correct horse battery"
KEYRING_SET_UP = "Keyring set up and unlocked"
KEYRING_LOCKED = "Keyring locked"
KEYRING_LOCKED_STATUS = "Locked. Unlock it so that applets can open their saved secrets."
KEYRING_UNLOCK_ROW = "Unlock"
KEYRING_START_OVER_ROW = "Start over, losing the saved secrets"
# Starting over, the empty field first says what is lost.
KEYRING_LOST_HINT = "the saved secrets will be lost"
KEYRING_NEW_PASSPHRASE = "staple orbit lantern"
KEYRING_STARTED_OVER = "New keyring set up and unlocked"


class KeyringJourney(_AppletJourney):
    """Desk with Pad: the machine's keyring set up and locked through Desk's
    own screen and prompt.

    Alt+K opens Desk's keyring screen, a dialog whose status line says no
    passphrase is set and whose one row offers to set one up.  Enter on it
    closes the screen and Desk's prompt asks for the new passphrase across
    the taskbar row: a TEXT field that is MASKED, whose value is one mask
    character for each character typed, while CELL never shows what was
    typed.  It asks again under the same label, the empty field saying to
    type it again, and the derivation then runs in Desk's ticks until a
    notice says the keyring is set up and unlocked.  Alt+K again shows the
    keyring unlocked, with Lock now first, and Enter locks it, which a
    notice says.  Alt+K once more shows the keyring locked, with Unlock and
    then Start over; Down and Enter choose Start over, and Desk's prompt
    asks for a new passphrase twice, its empty field first saying that the
    saved secrets will be lost, until a notice says a new keyring is set
    up and unlocked.
    """

    focus_marker = PAD_ALONE_FOCUS_MARKER
    (READY, SCREEN, FIRST, FIRST_TYPED, AGAIN, AGAIN_TYPED, DERIVING,
     SCREEN_AGAIN, LOCKING, SCREEN_LOCKED, OVER_CHOSEN, OVER_FIRST, OVER_FIRST_TYPED,
     OVER_AGAIN, OVER_AGAIN_TYPED, OVER_DERIVING) = range(16)

    # Each new passphrase's prompts: the stage asking for its first entry,
    # its name, the passphrase typed and the hint its first empty field shows.
    _ENTRIES = {FIRST: ("keyring", KEYRING_PASSPHRASE, ""),
                OVER_FIRST: ("keyring-start-over", KEYRING_NEW_PASSPHRASE, KEYRING_LOST_HINT)}

    @property
    def final_stage(self) -> int:
        return self.OVER_DERIVING

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        # The last frame shows the notice that a new keyring is set up.
        return (KEYRING_STARTED_OVER,)

    def _desk_prompt_expected(self) -> bool:
        # A frame drawn before Desk takes the last Enter still shows its
        # prompt, so the derivation's first frames may hold the row too.
        return (self.FIRST <= self.stage <= self.DERIVING
                or self.OVER_FIRST <= self.stage <= self.OVER_DERIVING)

    def _desk_prompt_held(self, projection) -> bool:
        return self._prompt(projection, KEYRING_NEW_LABEL) is not None

    @staticmethod
    def _prompt(projection, label: str):
        """Desk's prompt labelled LABEL across the taskbar row, masked."""

        row = (0, projection.rows - 1, projection.cols, projection.rows)
        prompt = _prompt_claim(projection, label, row)
        if prompt is not None and not prompt.content.masked:
            raise PhysicalDesktopAcceptanceError(f"Desk's prompt {label!r} is not masked")
        return prompt

    def _screen(self, projection, status: str, row: str) -> bool:
        """Whether Desk's keyring screen shows STATUS with ROW first."""

        screen = _overlay(projection, KEYRING_TITLE)
        if screen is None:
            return False
        text = _overlay_text(projection, screen)
        return status in text and row in text

    def _noticed(self, offer, projection, text: str) -> bool:
        """Whether the notice TEXT has shown at this stage.  A notice lasts
        a moment, and the key sent after it may be backpressured and wait
        for a later frame that no longer shows it."""

        seen = self.__dict__.setdefault("_notices_seen", set())
        if self.stage in seen:
            return True
        notice = _notice_claim(projection, text)
        if notice is None:
            return False
        _require_notice(offer, notice, StatusSeverity.NEUTRAL)
        seen.add(self.stage)
        return True

    @staticmethod
    def _selected_row(projection) -> str | None:
        """The row the keyring screen's list shows selected."""

        for claim in projection.semantic_item_view_claims:
            for item in claim.content.items:
                if (item.state & ItemState.SELECTED
                        and item.fields[0].text in (KEYRING_UNLOCK_ROW,
                                                    KEYRING_START_OVER_ROW)):
                    return item.fields[0].text
        return None

    def _entry(self, offer, generation, projection, sender) -> JourneyProgress:
        """A stage of a new passphrase's two entries: its empty prompt, then
        the passphrase masked in it, the first time and again."""

        first = self.FIRST if self.stage <= self.DERIVING else self.OVER_FIRST
        name, passphrase, first_hint = self._ENTRIES[first]
        step = self.stage - first
        which = "first" if step < 2 else "again"
        prompt = self._prompt(projection, KEYRING_NEW_LABEL)
        if step in (0, 2):
            hint = first_hint if step == 0 else KEYRING_AGAIN_HINT
            if prompt is None or prompt.content.text or prompt.content.placeholder != hint:
                return self._wait(f"Desk's empty prompt {KEYRING_NEW_LABEL!r} "
                                  f"showing {hint!r}")
            return self._step(f"{name}-{which}-prompt", "send_text", passphrase,
                              self.stage + 1, offer, generation, sender)
        if prompt is None or prompt.content.text != "*" * len(passphrase):
            return self._wait("the passphrase masked in Desk's prompt")
        return self._step(f"{name}-{which}-typed-masked", "send_key", "enter",
                          self.stage + 1, offer, generation, sender)

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        if offer.cell.find(KEYRING_PASSPHRASE) or offer.cell.find(KEYRING_NEW_PASSPHRASE):
            raise PhysicalDesktopAcceptanceError("CELL shows the passphrase typed")
        if self.stage == self.READY:
            return self._step("keyring-ready", "send_key", "alt+k", self.SCREEN,
                              offer, generation, sender)
        if self.stage == self.SCREEN:
            if not self._screen(projection, KEYRING_ABSENT, KEYRING_SETUP_ROW):
                return self._wait("Desk's keyring screen offering a setup")
            return self._step("keyring-screen-offers-setup", "send_key", "enter",
                              self.FIRST, offer, generation, sender)
        if (self.FIRST <= self.stage < self.DERIVING
                or self.OVER_FIRST <= self.stage < self.OVER_DERIVING):
            return self._entry(offer, generation, projection, sender)
        if self.stage == self.DERIVING:
            if not self._noticed(offer, projection, KEYRING_SET_UP):
                return self._wait(f"the notice {KEYRING_SET_UP!r}")
            return self._step("keyring-set-up", "send_key", "alt+k", self.SCREEN_AGAIN,
                              offer, generation, sender)
        if self.stage == self.SCREEN_AGAIN:
            if not self._screen(projection, KEYRING_UNLOCKED, KEYRING_LOCK_ROW):
                return self._wait("Desk's keyring screen offering a lock")
            return self._step("keyring-screen-offers-lock", "send_key", "enter",
                              self.LOCKING, offer, generation, sender)
        if self.stage == self.LOCKING:
            if not self._noticed(offer, projection, KEYRING_LOCKED):
                return self._wait(f"the notice {KEYRING_LOCKED!r}")
            return self._step("keyring-locked", "send_key", "alt+k", self.SCREEN_LOCKED,
                              offer, generation, sender)
        if self.stage == self.SCREEN_LOCKED:
            if (not self._screen(projection, KEYRING_LOCKED_STATUS, KEYRING_UNLOCK_ROW)
                    or not self._screen(projection, KEYRING_LOCKED_STATUS,
                                        KEYRING_START_OVER_ROW)):
                return self._wait("Desk's keyring screen offering Unlock and Start over")
            return self._step("keyring-screen-offers-start-over", "send_key", "down",
                              self.OVER_CHOSEN, offer, generation, sender)
        if self.stage == self.OVER_CHOSEN:
            if self._selected_row(projection) != KEYRING_START_OVER_ROW:
                return self._wait(f"the row {KEYRING_START_OVER_ROW!r} selected")
            return self._step("keyring-start-over-selected", "send_key", "enter",
                              self.OVER_FIRST, offer, generation, sender)
        notice = _notice_claim(projection, KEYRING_STARTED_OVER)
        if notice is None:
            return self._wait(f"the notice {KEYRING_STARTED_OVER!r}")
        _require_notice(offer, notice, StatusSeverity.NEUTRAL)
        return self._done("keyring-started-over", offer)


PASTE_TEXT = (
    "Pasted from the host: http://127.0.0.1/?state=s1&iss=https%3A%2F%2Fexample.test&code=c1"
)


class PasteJourney(_AppletJourney):
    """Desk with Pad: a line from the host's clipboard pasted into Pad's
    empty editor as the viewer pastes it, through the ordinary text input
    marked as a paste, which the rich terminal carries as TEXT events with
    the paste flag.  Pad's editor holds the line whole, with its caret after
    it, and CELL shows its start.
    """

    focus_marker = PAD_ALONE_FOCUS_MARKER
    (READY, PASTED) = range(2)

    @property
    def final_stage(self) -> int:
        return self.PASTED

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        return (self.focus_marker, PASTE_TEXT[:32])

    @staticmethod
    def _editor(projection):
        """Pad's editor: of its text areas, the one with keyboard focus."""

        claims = _collection_claims_in(
            projection, ControlKind.TEXT_AREA, _desk_content_bounds(projection)
        )
        focused = [claim for claim in claims if claim.state & ControlState.SELECTED]
        return focused[0] if len(focused) == 1 else None

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        claim = self._editor(projection)
        if claim is None:
            return self._wait("Pad's editor")
        text = _claim_item_text(claim, 1) or ""
        state = _text_area_pointer_state(claim)
        if self.stage == self.READY:
            if text:
                raise PhysicalDesktopAcceptanceError(
                    f"Pad did not start with an empty buffer: {text!r}"
                )
            return self._step("paste-pad-ready", "paste_text", PASTE_TEXT, self.PASTED,
                              offer, generation, sender)
        if not PASTE_TEXT.startswith(text):
            raise PhysicalDesktopAcceptanceError(
                f"Pad's pasted line diverged from the text sent: {text!r}"
            )
        if text != PASTE_TEXT or state.primary != (1, len(PASTE_TEXT)):
            return self._wait(
                f"the pasted line with the caret at its end: {text!r} at {state.primary!r}"
            )
        return self._done("paste-pad-pasted", offer)


ACCOUNT_TITLE = "Bluesky"
ACCOUNT_SIGNED_OUT = "Not signed in to Bluesky"
ACCOUNT_SIGN_IN_ROW = "Sign in"
ACCOUNT_HANDLE_LABEL = "Bluesky handle:"
ACCOUNT_HANDLE_HINT = "alice.bsky.social, or a DID"
ACCOUNT_HANDLE = "bsky.app"
ACCOUNT_NO_ROUTE = "This machine is not connected to the internet."
ACCOUNT_FINDING = "Finding the account and its server"
# An address of the shape and length a browser ends on after approving a
# sign-in, which the person pastes back from the host's clipboard.
ACCOUNT_ADDRESS = (
    "http://127.0.0.1/?iss=https%3A%2F%2Fbsky.social"
    "&state=Xq7cN2vR9tLm4KpW8sYe1BdJ6hFz3GuA0iOyCnVb5Ts"
    "&code=cod-4f0c1e9a7b3d5c2e8f6a0b4d9c1e7f3a5b8d2c6e0f4a9b7c3d1e5f8a2b6c0d4e"
)
STREAMS_SIGN_IN_HINT = "I sign in"


class AccountJourney(_AppletJourney):
    """Desk with Streams: the Bluesky account's sheet, which Desk loads the
    first time it is asked for, opened from Streams and again with Alt+B,
    and a sign-in refused at once on a machine without a network.

    B opens Streams' Bluesky page, whose key line offers I to sign in.  I
    asks Desk, through the account service, for the account's sheet: Desk
    loads its account part, which no boot loads, and opens the sheet, a
    dialog titled Bluesky saying that no account is signed in and offering
    Sign in.  Enter on it closes the sheet and Desk's prompt asks for the
    handle across the taskbar row, unmasked and empty, its field naming
    what it takes.  An address of the length a browser ends on, pasted as
    the viewer pastes the host's clipboard, arrives in the prompt whole.
    Escape leaves the prompt, and the sheet opens again.
    Enter asks again, and a handle typed and entered is refused at once:
    the machine has no network card, so its network has no gateway, and
    the sheet opens again saying that the machine is not connected to the
    internet, where an attempt would have gone on to find the account and
    waited out its time.  Escape closes the sheet.  Alt+B then opens it at
    once from the part already loaded, and Escape closes it again; a last
    Escape returns Streams to its Timeline.  No request goes out.
    """

    focus_marker = STREAMS_ALONE_FOCUS_MARKER
    (READY, BLUESKY, SHEET, PROMPT, PASTED, BACK, ASKED, TYPED, REFUSED, CLOSED, AGAIN,
     SHUT, TIMELINE) = range(13)

    @property
    def final_stage(self) -> int:
        return self.TIMELINE

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        return (self.focus_marker, *self.ready_markers)

    def _desk_prompt_expected(self) -> bool:
        return self.stage in (self.PROMPT, self.PASTED, self.BACK, self.ASKED, self.TYPED,
                              self.REFUSED)

    def _desk_prompt_held(self, projection) -> bool:
        return self._prompt(projection) is not None

    @staticmethod
    def _prompt(projection):
        """Desk's prompt asking for the handle across the taskbar row."""

        row = (0, projection.rows - 1, projection.cols, projection.rows)
        prompt = _prompt_claim(projection, ACCOUNT_HANDLE_LABEL, row)
        if prompt is not None and prompt.content.masked:
            raise PhysicalDesktopAcceptanceError("Desk's handle prompt is masked")
        return prompt

    @staticmethod
    def _sheet(projection) -> bool:
        """Whether the sheet shows the account signed out, offering Sign in."""

        sheet = _overlay(projection, ACCOUNT_TITLE)
        if sheet is None:
            return False
        text = _overlay_text(projection, sheet)
        return ACCOUNT_SIGNED_OUT in text and ACCOUNT_SIGN_IN_ROW in text

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        if self.stage == self.READY:
            return self._step("account-streams-ready", "send_key", "b", self.BLUESKY,
                              offer, generation, sender)
        if self.stage == self.BLUESKY:
            if STREAMS_SIGN_IN_HINT not in projection.text:
                return self._wait(f"Streams' Bluesky page offering {STREAMS_SIGN_IN_HINT!r}")
            return self._step("account-bluesky-page", "send_key", "i", self.SHEET,
                              offer, generation, sender)
        if self.stage == self.SHEET:
            if not self._sheet(projection):
                return self._wait("the account's sheet, loaded on first use")
            return self._step("account-sheet-loaded", "send_key", "enter", self.PROMPT,
                              offer, generation, sender)
        if self.stage == self.PROMPT:
            prompt = self._prompt(projection)
            if (prompt is None or prompt.content.text
                    or prompt.content.placeholder != ACCOUNT_HANDLE_HINT):
                return self._wait(f"Desk's empty prompt {ACCOUNT_HANDLE_LABEL!r}")
            return self._step("account-handle-prompt", "paste_text", ACCOUNT_ADDRESS,
                              self.PASTED, offer, generation, sender)
        if self.stage == self.PASTED:
            prompt = self._prompt(projection)
            if prompt is None:
                raise PhysicalDesktopAcceptanceError("Desk's prompt closed during a paste")
            text = prompt.content.text
            if not ACCOUNT_ADDRESS.startswith(text):
                raise PhysicalDesktopAcceptanceError(
                    f"the pasted address diverged from the text sent: {text!r}"
                )
            if text != ACCOUNT_ADDRESS:
                return self._wait(f"the pasted address whole: {len(text)} characters so far")
            return self._step("account-address-pasted", "send_key", "escape", self.BACK,
                              offer, generation, sender)
        if self.stage == self.BACK:
            if not self._sheet(projection):
                return self._wait("the account's sheet again")
            return self._step("account-sheet-again", "send_key", "enter", self.ASKED,
                              offer, generation, sender)
        if self.stage == self.ASKED:
            prompt = self._prompt(projection)
            if (prompt is None or prompt.content.text
                    or prompt.content.placeholder != ACCOUNT_HANDLE_HINT):
                return self._wait(f"Desk's empty prompt {ACCOUNT_HANDLE_LABEL!r} again")
            return self._step("account-handle-asked", "send_text", ACCOUNT_HANDLE,
                              self.TYPED, offer, generation, sender)
        if self.stage == self.TYPED:
            prompt = self._prompt(projection)
            if prompt is None:
                raise PhysicalDesktopAcceptanceError("Desk's handle prompt closed early")
            if prompt.content.text != ACCOUNT_HANDLE:
                return self._wait("the typed handle")
            return self._step("account-handle-typed", "send_key", "enter", self.REFUSED,
                              offer, generation, sender)
        if self.stage == self.REFUSED:
            sheet = _overlay(projection, ACCOUNT_TITLE)
            text = "" if sheet is None else _overlay_text(projection, sheet)
            if ACCOUNT_FINDING in text:
                raise PhysicalDesktopAcceptanceError(
                    "the sign-in started on a machine without a way out to the network"
                )
            if not self._sheet(projection) or ACCOUNT_NO_ROUTE not in text:
                return self._wait(f"the sheet saying {ACCOUNT_NO_ROUTE!r}")
            return self._step("account-sign-in-refused", "send_key", "escape", self.CLOSED,
                              offer, generation, sender)
        if self.stage == self.CLOSED:
            if _overlay(projection, ACCOUNT_TITLE) is not None:
                return self._wait("the account's sheet closed")
            return self._step("account-sheet-closed", "send_key", "alt+b", self.AGAIN,
                              offer, generation, sender)
        if self.stage == self.AGAIN:
            if not self._sheet(projection):
                return self._wait("the account's sheet from Alt+B")
            return self._step("account-sheet-alt-b", "send_key", "escape", self.SHUT,
                              offer, generation, sender)
        if self.stage == self.SHUT:
            if _overlay(projection, ACCOUNT_TITLE) is not None:
                return self._wait("the account's sheet closed again")
            return self._step("account-sheet-shut", "send_key", "escape", self.TIMELINE,
                              offer, generation, sender)
        if not all(marker in projection.text for marker in self.ready_markers):
            return self._wait("Streams' Timeline again")
        return self._done("account-streams-timeline", offer)


# The recorded network's account (local_testing/account-recorded.f), and
# what the sign-in shows and is given on the way.
ACCOUNT_SIGNIN_HANDLE = "alice.example.com"
ACCOUNT_SIGNIN_PASSPHRASE = "quiet meadow lantern"
ACCOUNT_WAITING = "Waiting for the browser"
ACCOUNT_ADDRESS_LABEL = "Address from the browser:"
ACCOUNT_ADDRESS_HINT = "paste the whole address"
ACCOUNT_SIGNED_IN = "Signed in as @alice.example.com until "
ACCOUNT_SIGN_OUT_ROW = "Sign out"
# What the sheet says after signing out: the recorded authorization server
# publishes a revocation endpoint and accepts the request.
ACCOUNT_SIGNED_OUT_ASKED = (
    "Signed out. The account's server accepted the request to end the session."
)
# The request the recorded network names in its answer to the pushed
# request carries the request's state, as the link shows it encoded.
ACCOUNT_REQUEST_URI = "request_uri=urn%3Aietf%3Aparams%3Aoauth%3Arequest_uri%3A"
ACCOUNT_STATE_LENGTH = 43
ACCOUNT_ISSUER = "https%3A%2F%2Fauth.example"


class AccountSignInSteps:
    """The steps that sign Desk's Bluesky account in over a recorded network.

    Alt+B opens the account's sheet, which Desk loads the first time; Enter
    on Sign in closes it and Desk's prompt asks for the handle, which is
    typed and entered.  The composition lends the account a recorded
    network (local_testing/account-recorded.f), so no request leaves the
    machine: the handle's DNS lookup finds no name server and the account
    is found at the handle's HTTPS address, then its DID document, its
    PDS's and authorization server's metadata.  The machine has no keyring
    yet, so Desk asks for a new passphrase twice, masked, and the sign-in
    goes on once it is set up.  The sheet then shows the browser link; the
    steps read it from the sheet's rows, as a copy from the screen takes
    it, and make the address a browser ends on after approving: the
    redirect with the request's state, the issuer and a code.  Paste the
    address is the action selected, Enter asks for the address, it is
    pasted as the viewer pastes the host's clipboard and entered, and the
    sheet then says the account is signed in.  A journey holds the steps as
    SIGN_IN_STEPS consecutive stages from the one that sends Alt+B; the
    stage after them is the sheet saying the account is signed in, which
    the journey reads itself.
    """

    SIGN_IN_STEPS = 11

    @staticmethod
    def _prompt(projection, label: str):
        """Desk's prompt labelled LABEL across the taskbar row: masked for a
        passphrase, unmasked for the handle and the address."""

        row = (0, projection.rows - 1, projection.cols, projection.rows)
        prompt = _prompt_claim(projection, label, row)
        if prompt is not None and prompt.content.masked != (label == KEYRING_NEW_LABEL):
            raise PhysicalDesktopAcceptanceError(
                f"Desk's prompt {label!r} is {'' if prompt.content.masked else 'not '}masked"
            )
        return prompt

    @staticmethod
    def _signin_prompt_held(projection) -> bool:
        """Whether Desk's prompt or one of its notices holds the taskbar row:
        the handle's, a new passphrase's or the address's prompt, the notice
        saying a secret needs a keyring, or the derivation's count."""

        if any(AccountSignInSteps._prompt(projection, label) is not None
               for label in (ACCOUNT_HANDLE_LABEL, KEYRING_NEW_LABEL,
                             ACCOUNT_ADDRESS_LABEL)):
            return True
        return any(claim.content.notice for claim in projection.semantic_dialog_claims)

    @staticmethod
    def _selected_row(projection, sheet) -> str | None:
        """The row selected in the list inside the sheet, or None."""

        for view in projection.semantic_item_view_claims:
            if (sheet.left <= view.left and view.right <= sheet.right
                    and sheet.top <= view.top and view.bottom <= sheet.bottom):
                selected = view.selected
                if selected is not None:
                    return selected.fields[0].text
        return None

    @staticmethod
    def _rows(projection, sheet) -> list[str]:
        """The rows of the list inside the sheet, in order."""

        rows: list[str] = []
        for view in projection.semantic_item_view_claims:
            if (sheet.left <= view.left and view.right <= sheet.right
                    and sheet.top <= view.top and view.bottom <= sheet.bottom):
                rows.extend(item.fields[0].text for item in view.content.items)
        return rows

    @staticmethod
    def _address(projection) -> str | None:
        """The address a browser ends on after approving the link the sheet
        shows, or None until the sheet shows it."""

        sheet = _overlay(projection, ACCOUNT_TITLE)
        if sheet is None or ACCOUNT_WAITING not in " ".join(sheet.content.lines):
            return None
        rows = AccountSignInSteps._rows(projection, sheet)
        start = next((index for index, row in enumerate(rows)
                      if row.startswith("https://")), None)
        if start is None:
            return None
        link = ""
        for row in rows[start:]:
            if not row.strip():
                break
            link += row
        if ACCOUNT_REQUEST_URI not in link:
            raise PhysicalDesktopAcceptanceError(f"the link names no request: {link!r}")
        state = link.split(ACCOUNT_REQUEST_URI, 1)[1][:ACCOUNT_STATE_LENGTH]
        if len(state) != ACCOUNT_STATE_LENGTH:
            raise PhysicalDesktopAcceptanceError(f"the link's request is cut: {link!r}")
        return (f"http://127.0.0.1/?state={state}&iss={ACCOUNT_ISSUER}"
                "&code=code-recorded")

    def _sign_in(self, first, offer, generation, projection, sender) -> JourneyProgress:
        """The step of the sign-in this frame takes, the journey's stage
        being FIRST, the stage that sends Alt+B, or one of the steps after
        it."""

        if offer.cell.find(ACCOUNT_SIGNIN_PASSPHRASE):
            raise PhysicalDesktopAcceptanceError("CELL shows the passphrase typed")
        step = self.stage - first
        if step == 0:
            return self._step("account-signin-ready", "send_key", "alt+b", first + 1,
                              offer, generation, sender)
        if step == 1:
            sheet = _overlay(projection, ACCOUNT_TITLE)
            text = "" if sheet is None else _overlay_text(projection, sheet)
            if ACCOUNT_SIGNED_OUT not in text or ACCOUNT_SIGN_IN_ROW not in text:
                return self._wait("the account's sheet, loaded on first use")
            return self._step("account-signin-sheet", "send_key", "enter", first + 2,
                              offer, generation, sender)
        if step == 2:
            prompt = self._prompt(projection, ACCOUNT_HANDLE_LABEL)
            if (prompt is None or prompt.content.text
                    or prompt.content.placeholder != ACCOUNT_HANDLE_HINT):
                return self._wait(f"Desk's empty prompt {ACCOUNT_HANDLE_LABEL!r}")
            return self._step("account-signin-handle-prompt", "send_text",
                              ACCOUNT_SIGNIN_HANDLE, first + 3, offer, generation, sender)
        if step == 3:
            prompt = self._prompt(projection, ACCOUNT_HANDLE_LABEL)
            if prompt is None or prompt.content.text != ACCOUNT_SIGNIN_HANDLE:
                return self._wait("the typed handle")
            return self._step("account-signin-handle-typed", "send_key", "enter",
                              first + 4, offer, generation, sender)
        if 4 <= step <= 7:
            # A new passphrase's prompt, first and again: empty, then the
            # passphrase masked.
            again = step >= 6
            prompt = self._prompt(projection, KEYRING_NEW_LABEL)
            hint = KEYRING_AGAIN_HINT if again else ""
            which = "again" if again else "first"
            if step in (4, 6):
                if prompt is None or prompt.content.text or prompt.content.placeholder != hint:
                    return self._wait(f"Desk's empty prompt {KEYRING_NEW_LABEL!r} ({which})")
                return self._step(f"account-keyring-{which}-prompt", "send_text",
                                  ACCOUNT_SIGNIN_PASSPHRASE, self.stage + 1,
                                  offer, generation, sender)
            if prompt is None or prompt.content.text != "*" * len(ACCOUNT_SIGNIN_PASSPHRASE):
                return self._wait("the passphrase masked in Desk's prompt")
            return self._step(f"account-keyring-{which}-typed", "send_key", "enter",
                              self.stage + 1, offer, generation, sender)
        if step == 8:
            address = self._address(projection)
            if address is None:
                return self._wait("the sheet's browser link")
            self.__dict__["_account_address"] = address
            return self._step("account-signin-link", "send_key", "enter", first + 9,
                              offer, generation, sender)
        if step == 9:
            prompt = self._prompt(projection, ACCOUNT_ADDRESS_LABEL)
            if (prompt is None or prompt.content.text
                    or prompt.content.placeholder != ACCOUNT_ADDRESS_HINT):
                return self._wait(f"Desk's empty prompt {ACCOUNT_ADDRESS_LABEL!r}")
            return self._step("account-signin-address-prompt", "paste_text",
                              self.__dict__["_account_address"], first + 10,
                              offer, generation, sender)
        if step == 10:
            address = self.__dict__["_account_address"]
            prompt = self._prompt(projection, ACCOUNT_ADDRESS_LABEL)
            if prompt is None:
                raise PhysicalDesktopAcceptanceError("Desk's prompt closed during a paste")
            if prompt.content.text != address:
                return self._wait("the pasted address whole")
            return self._step("account-signin-address-pasted", "send_key", "enter",
                              first + 11, offer, generation, sender)
        raise PhysicalDesktopAcceptanceError(f"no sign-in step at stage {self.stage}")


class AccountSignInJourney(AccountSignInSteps, _AppletJourney):
    """Desk with Streams signs in to Bluesky over a recorded network
    (AccountSignInSteps), then signs out.  Once the sheet says the account
    is signed in, with the session's end, Down selects Sign out and Enter
    chooses it: the recorded authorization server publishes a revocation
    endpoint, so the account asks it to end the session, which it accepts,
    before wiping the session on the machine, and the sheet opens again
    saying the account is not signed in and that the server accepted the
    request.  Escape closes it, on Streams' Timeline.
    """

    focus_marker = STREAMS_ALONE_FOCUS_MARKER
    (READY, SHEET, PROMPT, TYPED, KEY_FIRST, KEY_FIRST_TYPED, KEY_AGAIN, KEY_AGAIN_TYPED,
     LINK, ADDRESS, PASTED, SIGNED_IN, SIGN_OUT, SIGNED_OUT, CLOSED) = range(15)

    @property
    def final_stage(self) -> int:
        return self.CLOSED

    @property
    def final_cell_markers(self) -> tuple[str, ...]:
        return (self.focus_marker, *self.ready_markers)

    def _desk_prompt_expected(self) -> bool:
        # A frame drawn before Desk takes an Enter still shows its prompt,
        # so the stage after each prompt may hold the row too.
        return self.PROMPT <= self.stage <= self.SIGNED_IN

    def _desk_prompt_held(self, projection) -> bool:
        return self._signin_prompt_held(projection)

    def after_present(self, offer, generation, projection, sender) -> JourneyProgress:
        if not self._admit(offer, generation, projection, sender):
            return JourneyProgress()
        if self.stage < self.SIGNED_IN:
            return self._sign_in(self.READY, offer, generation, projection, sender)
        if offer.cell.find(ACCOUNT_SIGNIN_PASSPHRASE):
            raise PhysicalDesktopAcceptanceError("CELL shows the passphrase typed")
        if self.stage == self.SIGNED_IN:
            sheet = _overlay(projection, ACCOUNT_TITLE)
            text = "" if sheet is None else _overlay_text(projection, sheet)
            if ACCOUNT_SIGNED_IN not in text:
                return self._wait(f"the sheet saying {ACCOUNT_SIGNED_IN!r}")
            return self._step("account-signin-signed-in", "send_key", "down", self.SIGN_OUT,
                              offer, generation, sender)
        if self.stage == self.SIGN_OUT:
            sheet = _overlay(projection, ACCOUNT_TITLE)
            if sheet is None or self._selected_row(projection, sheet) != ACCOUNT_SIGN_OUT_ROW:
                return self._wait(f"{ACCOUNT_SIGN_OUT_ROW!r} selected in the sheet")
            return self._step("account-signin-sign-out", "send_key", "enter", self.SIGNED_OUT,
                              offer, generation, sender)
        if self.stage == self.SIGNED_OUT:
            sheet = _overlay(projection, ACCOUNT_TITLE)
            text = "" if sheet is None else " ".join(_overlay_text(projection, sheet).split())
            if ACCOUNT_SIGNED_OUT not in text or ACCOUNT_SIGNED_OUT_ASKED not in text:
                return self._wait(f"the sheet saying {ACCOUNT_SIGNED_OUT_ASKED!r}")
            return self._step("account-signin-signed-out", "send_key", "escape", self.CLOSED,
                              offer, generation, sender)
        if _overlay(projection, ACCOUNT_TITLE) is not None:
            return self._wait("the account's sheet closed")
        if not all(marker in projection.text for marker in self.ready_markers):
            return self._wait("Streams' Timeline")
        return self._done("account-signin-closed", offer)


def applet_journey(
    name: str,
    ready_markers: tuple[str, ...],
    *,
    paced_link: bool = False,
    user_volume: bool = False,
) -> FrameBoundJourney:
    """The journey for Desk holding only the applet NAME, or for the check
    NAME of Desk holding one applet.  On a PACED_LINK, File Explorer's also
    checks that the screen answers input while a picture uploads.  In a
    build with the USER_VOLUME, File Explorer's and Pad's follow the
    shipping form's places and work across them; the others run as in the
    linked build."""

    journeys = {
        "pad": PadAloneJourney,
        "fexp": FexpAloneJourney,
        "daybook": DaybookAloneJourney,
        "streams": StreamsAloneJourney,
        "agent": AgentAloneJourney,
        "soundlab": SoundLabAloneJourney,
        "observatory": ObservatoryJourney,
        "folio": FolioAloneJourney,
        "library": LibraryAloneJourney,
        "small-terminal": SmallTerminalJourney,
        "photo": PhotoJourney,
        "damaged": DamagedPictureJourney,
        "sandbox": SandboxJourney,
        "keyring": KeyringJourney,
        "account": AccountJourney,
        "account-signin": AccountSignInJourney,
        "paste": PasteJourney,
    }
    if name not in journeys:
        raise ValueError(f"no journey for Desk with only {name!r}")
    if name == "fexp":
        return FexpAloneJourney(ready_markers, paced_link=paced_link,
                                user_volume=user_volume)
    if name == "pad":
        return PadAloneJourney(ready_markers, user_volume=user_volume)
    return journeys[name](ready_markers)
