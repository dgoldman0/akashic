\ =====================================================================
\  practice-development.f - The Practice development images start with
\ =====================================================================
\  A development image's boot provisions this Practice into a home that
\  holds no head, until release enrollment writes an image's own Practice
\  when the image is built.  Its identity is fixed: the number 1 in its
\  first cell, with the number 2 as its current root.  Its policy holds
\  the rules the Desktop's applets have had:
\
\  - 26 operations the Agent's presets may reach: 11 observations in
\    Practice read only, Practice assist and Practice Library Burrow; 5
\    reviewed changes to Daybook, Pad, File Explorer and Grid, and
\    Library's status, document and collection rows, in Assist and
\    Library Burrow; Streams' burrow rows, its status in all three and
\    its create, start and stop in Library Burrow alone; and the
\    sandbox's test in Assist and Library Burrow, with its install and
\    invoke in Assist alone;
\  - the four presets: Chat only, Practice read only, Practice assist and
\    Practice Library Burrow, with their budgets;
\  - the Agent as the agent principal;
\  - the resource owner directory lent to Library and the Bluesky
\    account's sign-in lent to Streams;
\  - Library as the one publisher of Library's documents' owner;
\  - Daybook as the source of scheduled work, and the Agent as the
\    handler of scheduled Agent runs.
\
\  Its manifest runs two residents: the Agent's, which keeps the Agent's
\  runtime and scheduled runs and takes every shell role (notices, the
\  status field, Desk's quick prompt and focusing its lens), and then
\  Daybook's, which keeps the Daybook document and the reminders and may
\  show a notice.  It names no lens yet: the image's boot still queues
\  the configuration's applets.
\
\  PRACTICE-DEV-PROVISION writes the policy and the manifest into their
\  first slots and then the head that pins both.  It leaves a home that
\  holds either head slot as it is, so a damaged Practice stays Desk's
\  recovery work, and it leaves a home that is not there, which is not
\  blank media.
\ =====================================================================

PROVIDED akashic-runtime-pdev

REQUIRE practice-head.f
REQUIRE vfs-practice-head.f
REQUIRE practice-policy.f
REQUIRE vfs-practice-policy.f
REQUIRE practice-manifest.f
REQUIRE vfs-practice-manifest.f
REQUIRE ../interop/resource.f
REQUIRE ../interop/scheduled-action.f
REQUIRE ../utils/fs/places.f

0 CONSTANT PDEV-S-OK
1 CONSTANT PDEV-S-POLICY      \ the policy did not build
2 CONSTANT PDEV-S-STORE       \ the policy's slot refused it
3 CONSTANT PDEV-S-HEAD        \ the head's slots refused it
4 CONSTANT PDEV-S-MANIFEST    \ the manifest did not build

CREATE _PDEV-BUILDER-RAW PPB-SIZE 7 + ALLOT
: _PDEV-BUILDER  ( -- a ) _PDEV-BUILDER-RAW 7 + -8 AND ;
CREATE _PDEV-PROFILE-RAW AGENT-ACCESS-PROFILE-SIZE 7 + ALLOT
: _PDEV-PROFILE  ( -- a ) _PDEV-PROFILE-RAW 7 + -8 AND ;
VARIABLE _PDEV-STATUS
VARIABLE _PDEV-INDEX
VARIABLE _PDEV-MASK

: _PDEV-STATUS!  ( status -- )
    _PDEV-STATUS @ IF DROP ELSE _PDEV-STATUS ! THEN ;

\ Which presets an operation is in: a bit for each selector.
1 AAP-PRESET-PRACTICE-READ LSHIFT CONSTANT _PDEV-R
1 AAP-PRESET-PRACTICE-ASSIST LSHIFT CONSTANT _PDEV-A
1 AAP-PRESET-PRACTICE-LIBRARY-BURROW LSHIFT CONSTANT _PDEV-B
_PDEV-A _PDEV-B OR CONSTANT _PDEV-AB
_PDEV-R _PDEV-AB OR CONSTANT _PDEV-RAB

: _PDEV-INCLUDE  ( selector -- )
    1 OVER LSHIFT _PDEV-MASK @ AND IF
        _PDEV-INDEX @ _PDEV-BUILDER PPB-INCLUDE _PDEV-STATUS!
    ELSE
        DROP
    THEN ;

: _PDEV-OP  ( component-a component-u id-a id-u effects flags max mask -- )
    _PDEV-MASK !
    _PDEV-BUILDER PPB-OPERATION+ _PDEV-STATUS! _PDEV-INDEX !
    _PDEV-INDEX @ 0< IF EXIT THEN
    AAP-PRESET-PRACTICE-READ _PDEV-INCLUDE
    AAP-PRESET-PRACTICE-ASSIST _PDEV-INCLUDE
    AAP-PRESET-PRACTICE-LIBRARY-BURROW _PDEV-INCLUDE ;

: _PDEV-OBSERVE  ( component-a component-u id-a id-u max mask -- )
    >R >R CAP-E-OBSERVE PPOL-OBSERVE-FLAGS R> R> _PDEV-OP ;

: _PDEV-CHANGE  ( component-a component-u id-a id-u effects max mask -- )
    >R >R PPOL-REVIEW-FLAGS R> R> _PDEV-OP ;

\ A preset: its selector, id and label, flags, effects, disposition, tool
\ budget and disclosure budget.  Each keeps twelve history items in 4096
\ bytes and ten minutes, and sets no memory or token budget.
: _PDEV-PRESET
  ( selector id-a id-u label-a label-u flags effects disposition tools disclosure -- )
    _PDEV-PROFILE AAP-INIT
    _PDEV-PROFILE AAP.DISCLOSURE-BUDGET !
    _PDEV-PROFILE AAP.TOOL-BUDGET !
    _PDEV-PROFILE AAP.DISPOSITION !
    _PDEV-PROFILE AAP.EFFECTS !
    _PDEV-PROFILE AAP.FLAGS !
    _PDEV-PROFILE AAP.LABEL-U ! _PDEV-PROFILE AAP.LABEL-A !
    _PDEV-PROFILE AAP.ID-U ! _PDEV-PROFILE AAP.ID-A !
    12 _PDEV-PROFILE AAP.HISTORY-ITEMS !
    4096 _PDEV-PROFILE AAP.HISTORY-BYTES !
    600000 _PDEV-PROFILE AAP.TIME-BUDGET-MS !
    DUP _PDEV-PROFILE AAP.PRESET !
    _PDEV-PROFILE _PDEV-BUILDER PPB-PRESET+ _PDEV-STATUS! ;

AAP-F-CHAT-HISTORY AAP-F-CONTEXT-OBSERVE OR CONSTANT _PDEV-F-READ
_PDEV-F-READ AAP-F-REVIEW-CHANGES OR CONSTANT _PDEV-F-ASSIST
PPOL-EFFECTS-ALLOWED CONSTANT _PDEV-E-ASSIST

: _PDEV-PRESETS  ( -- )
    AAP-PRESET-CHAT-ONLY S" desk.chat-only" S" Chat only"
        AAP-F-CHAT-HISTORY 0 MAND-D-READ-ONLY 0 8192 _PDEV-PRESET
    AAP-PRESET-PRACTICE-READ S" desk.practice-read" S" Practice read only"
        _PDEV-F-READ CAP-E-OBSERVE MAND-D-READ-ONLY 4 32768 _PDEV-PRESET
    AAP-PRESET-PRACTICE-ASSIST S" desk.practice-assist" S" Practice assist"
        _PDEV-F-ASSIST _PDEV-E-ASSIST MAND-D-COMMIT 8 49152 _PDEV-PRESET
    AAP-PRESET-PRACTICE-LIBRARY-BURROW S" desk.practice-library-burrow"
        S" Practice Library Burrow"
        _PDEV-F-ASSIST _PDEV-E-ASSIST MAND-D-COMMIT 12 49152 _PDEV-PRESET ;

: _PDEV-OBSERVATIONS  ( -- )
    S" org.akashic.daybook" S" daybook.agenda.markdown"
        PPOL-RESULT-ANY _PDEV-RAB _PDEV-OBSERVE
    S" org.akashic.daybook" S" daybook.source"
        IRES-VFS-URI-MAX _PDEV-RAB _PDEV-OBSERVE
    S" org.akashic.pad" S" pad.document.active"
        IRES-VFS-URI-MAX _PDEV-RAB _PDEV-OBSERVE
    S" org.akashic.pad" S" pad.document.text"
        PPOL-RESULT-ANY _PDEV-RAB _PDEV-OBSERVE
    S" org.akashic.fexplorer" S" fexplorer.resource.selected"
        IRES-VFS-URI-MAX _PDEV-RAB _PDEV-OBSERVE
    S" org.akashic.fexplorer" S" fexplorer.preview.text"
        PPOL-RESULT-ANY _PDEV-RAB _PDEV-OBSERVE
    S" org.akashic.grid" S" grid.cell.selected"
        PPOL-RESULT-ANY _PDEV-RAB _PDEV-OBSERVE
    S" org.akashic.grid" S" grid.workbook.csv"
        PPOL-RESULT-ANY _PDEV-RAB _PDEV-OBSERVE
    S" org.akashic.grid" S" grid.source"
        IRES-VFS-URI-MAX _PDEV-RAB _PDEV-OBSERVE
    S" org.akashic.streams" S" streams.connector.query"
        PPOL-RESULT-ANY _PDEV-RAB _PDEV-OBSERVE
    S" org.akashic.streams" S" streams.connector.read"
        PPOL-RESULT-ANY _PDEV-RAB _PDEV-OBSERVE ;

: _PDEV-CHANGES  ( -- )
    S" org.akashic.daybook" S" daybook.task.capture"
        CAP-E-MUTATE CAP-E-PERSIST OR 8 _PDEV-AB _PDEV-CHANGE
    S" org.akashic.pad" S" pad.document.open"
        CAP-E-NAVIGATE IRES-VFS-URI-MAX _PDEV-AB _PDEV-CHANGE
    S" org.akashic.fexplorer" S" fexplorer.resource.reveal"
        CAP-E-NAVIGATE IRES-VFS-URI-MAX _PDEV-AB _PDEV-CHANGE
    S" org.akashic.grid" S" grid.cell.set-selected"
        CAP-E-MUTATE PPOL-RESULT-ANY _PDEV-AB _PDEV-CHANGE
    S" org.akashic.grid" S" grid.workbook.save"
        CAP-E-PERSIST 8 _PDEV-AB _PDEV-CHANGE ;

: _PDEV-LIBRARY-STREAMS  ( -- )
    S" org.akashic.library.applet" S" library.status"
        56 _PDEV-RAB _PDEV-OBSERVE
    S" org.akashic.library.applet" S" library.document.create"
        CAP-E-MUTATE CAP-E-PERSIST OR 357 _PDEV-AB _PDEV-CHANGE
    S" org.akashic.library.applet" S" library.collection.create"
        CAP-E-MUTATE CAP-E-PERSIST OR 270 _PDEV-AB _PDEV-CHANGE
    S" org.akashic.streams" S" streams.burrow.create"
        CAP-E-MUTATE 806 _PDEV-B _PDEV-CHANGE
    S" org.akashic.streams" S" streams.burrow.status"
        744 _PDEV-RAB _PDEV-OBSERVE
    S" org.akashic.streams" S" streams.burrow.start"
        CAP-E-MUTATE 806 _PDEV-B _PDEV-CHANGE
    S" org.akashic.streams" S" streams.burrow.stop"
        CAP-E-MUTATE 806 _PDEV-B _PDEV-CHANGE ;

\ Pure computation with no effects for the presets that do work, and the
\ modules the Agent keeps, each install reviewed, in Assist alone.
: _PDEV-SANDBOX  ( -- )
    S" org.akashic.sandbox" S" org.akashic.sandbox/test"
        PPOL-RESULT-ANY _PDEV-AB _PDEV-OBSERVE
    S" org.akashic.sandbox" S" org.akashic.sandbox/install"
        CAP-E-PERSIST PPOL-RESULT-ANY _PDEV-A _PDEV-CHANGE
    S" org.akashic.sandbox" S" org.akashic.sandbox/invoke"
        PPOL-RESULT-ANY _PDEV-A _PDEV-OBSERVE ;

: _PDEV-RELATIONS  ( -- )
    S" org.akashic.agent" _PDEV-BUILDER PPB-PRINCIPAL!
    S" org.akashic.runtime.resource-owners" S" org.akashic.library.applet"
        _PDEV-BUILDER PPB-LEND+ _PDEV-STATUS!
    S" org.akashic.atproto.account" S" org.akashic.streams"
        _PDEV-BUILDER PPB-LEND+ _PDEV-STATUS!
    S" org.akashic.library" S" org.akashic.library.applet"
        _PDEV-BUILDER PPB-PUBLISHER+ _PDEV-STATUS!
    S" org.akashic.daybook" _PDEV-BUILDER PPB-SOURCE+ _PDEV-STATUS!
    SACT-AGENT-RUN S" org.akashic.agent"
        _PDEV-BUILDER PPB-HANDLER+ _PDEV-STATUS! ;

\ The development Practice's policy record, allocated, or 0 with the
\ builder's refusal.
: PRACTICE-DEV-POLICY  ( -- record status )
    _PDEV-BUILDER PPB-INIT 0 _PDEV-STATUS !
    _PDEV-PRESETS _PDEV-OBSERVATIONS _PDEV-CHANGES
    _PDEV-LIBRARY-STREAMS _PDEV-SANDBOX _PDEV-RELATIONS
    _PDEV-STATUS @ ?DUP IF _PDEV-BUILDER PPB-FREE 0 SWAP EXIT THEN
    _PDEV-BUILDER PPB-BUILD >R DROP R>
    _PDEV-BUILDER PPB-FREE ;

CREATE _PDEV-MANIFEST-B-RAW PMB-SIZE 7 + ALLOT
: _PDEV-MANIFEST-B  ( -- a ) _PDEV-MANIFEST-B-RAW 7 + -8 AND ;

\ The Agent's resident takes every shell role: its notices, the status
\ field, Desk's quick prompt and the focus of its lens.
RES-ROLE-NOTICE RES-ROLE-STATUS OR RES-ROLE-PROMPT OR RES-ROLE-FOCUS OR
    CONSTANT _PDEV-AGENT-ROLES

\ The development Practice's manifest record, allocated, or 0 with the
\ builder's refusal.  The Agent's resident comes first, so Desk ticks its
\ runtime and dispatcher before Daybook's reminders, as it did when it
\ hosted them itself.
: PRACTICE-DEV-MANIFEST  ( -- record status )
    _PDEV-MANIFEST-B PMB-INIT
    S" org.akashic.agent" _PDEV-AGENT-ROLES _PDEV-MANIFEST-B PMB-RESIDENT+
    ?DUP IF _PDEV-MANIFEST-B PMB-FREE 0 SWAP EXIT THEN
    S" org.akashic.daybook" RES-ROLE-NOTICE _PDEV-MANIFEST-B PMB-RESIDENT+
    ?DUP IF _PDEV-MANIFEST-B PMB-FREE 0 SWAP EXIT THEN
    _PDEV-MANIFEST-B PMB-BUILD >R DROP R>
    _PDEV-MANIFEST-B PMB-FREE ;

CREATE _PDEV-HEAD-RAW PHEAD-SIZE 7 + ALLOT
: _PDEV-HEAD  ( -- a ) _PDEV-HEAD-RAW 7 + -8 AND ;
CREATE _PDEV-OUT-RAW PHEAD-SIZE 7 + ALLOT
: _PDEV-OUT  ( -- a ) _PDEV-OUT-RAW 7 + -8 AND ;
CREATE _PDEV-HEADS-RAW PHEADVFS-SIZE 7 + ALLOT
: _PDEV-HEADS  ( -- a ) _PDEV-HEADS-RAW 7 + -8 AND ;
CREATE _PDEV-POLICIES-RAW PRECVFS-SIZE 7 + ALLOT
: _PDEV-POLICIES  ( -- a ) _PDEV-POLICIES-RAW 7 + -8 AND ;
CREATE _PDEV-MANIFESTS-RAW PRECVFS-SIZE 7 + ALLOT
: _PDEV-MANIFESTS  ( -- a ) _PDEV-MANIFESTS-RAW 7 + -8 AND ;
VARIABLE _PDEV-HOME
VARIABLE _PDEV-RECORD
VARIABLE _PDEV-MANIFEST

: _PDEV-SLOT?  ( path-a path-u -- flag )
    VFS-FF-READ _PDEV-HOME @ PLACE-OPEN IF DROP 0 ELSE VFS-CLOSE -1 THEN ;

: _PDEV-ID!  ( value id -- ) DUP RID-CLEAR ! ;

: _PDEV-FAIL  ( status -- status )
    _PDEV-RECORD @ PPOL-FREE 0 _PDEV-RECORD !
    _PDEV-MANIFEST @ PMAN-FREE 0 _PDEV-MANIFEST ! ;

\ Writes the development Practice into SET's home when that home is
\ there and holds neither head slot: the policy and the manifest into
\ their first slots, then the head that pins their digests.  PDEV-S-OK
\ when it wrote it or left the home as it was.
: PRACTICE-DEV-PROVISION  ( set -- status )
    DUP 0= IF DROP PDEV-S-OK EXIT THEN
    PLSET-HOME DUP 0= IF DROP PDEV-S-OK EXIT THEN
    DUP PLACE-STATUS IF DROP PDEV-S-OK EXIT THEN
    _PDEV-HOME !
    S" /practice-head-a.bin" _PDEV-SLOT?
    S" /practice-head-b.bin" _PDEV-SLOT? OR IF PDEV-S-OK EXIT THEN
    PRACTICE-DEV-POLICY IF DROP PDEV-S-POLICY EXIT THEN _PDEV-RECORD !
    PRACTICE-DEV-MANIFEST IF DROP PDEV-S-MANIFEST _PDEV-FAIL EXIT THEN
    _PDEV-MANIFEST !
    _PDEV-HOME @ _PDEV-POLICIES PPOLVFS-INIT IF
        PDEV-S-STORE _PDEV-FAIL EXIT
    THEN
    _PDEV-RECORD @ _PDEV-POLICIES PRECVFS-SAVE IF
        PDEV-S-STORE _PDEV-FAIL EXIT
    THEN
    _PDEV-HOME @ _PDEV-MANIFESTS PMANVFS-INIT IF
        PDEV-S-STORE _PDEV-FAIL EXIT
    THEN
    _PDEV-MANIFEST @ _PDEV-MANIFESTS PRECVFS-SAVE IF
        PDEV-S-STORE _PDEV-FAIL EXIT
    THEN
    _PDEV-HOME @ _PDEV-HEADS PHEADVFS-INIT PHEADVFS-S-OK <> IF
        PDEV-S-HEAD _PDEV-FAIL EXIT
    THEN
    _PDEV-OUT _PDEV-HEADS PHEADVFS-LOAD PHEADVFS-S-RECOVERY <> IF
        PDEV-S-HEAD _PDEV-FAIL EXIT
    THEN
    _PDEV-HEAD PHEAD-INIT
    1 _PDEV-HEAD PHEAD.ID _PDEV-ID!
    2 _PDEV-HEAD PHEAD.CURRENT-ROOT _PDEV-ID!
    _PDEV-RECORD @ _PDEV-HEAD PHEAD.GRANT-ROOT PPOL-DIGEST
    _PDEV-MANIFEST @ _PDEV-HEAD PHEAD.MANIFEST-ROOT PMAN-DIGEST
    _PDEV-RECORD @ PPOL-FREE 0 _PDEV-RECORD !
    _PDEV-MANIFEST @ PMAN-FREE 0 _PDEV-MANIFEST !
    _PDEV-HEAD _PDEV-HEADS PHEADVFS-REINITIALIZE PHEADVFS-S-OK <> IF
        PDEV-S-HEAD EXIT
    THEN
    PDEV-S-OK ;
