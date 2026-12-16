\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  desk-account.f - Desk's Bluesky account part, loaded on first use
\ =====================================================================
\  Desk loads this part through KDOS's module loader the first time the
\  person asks for the Bluesky account, with Alt+B or through the account
\  service an applet borrows, and keeps it loaded.  It holds the account
\  owner (atproto/account.f) for Desk: the owner's vault lives in the
\  folder "bluesky" of Desk's home, under Desk's keyring; its requests go
\  through Desk's external I/O service over a KDOS TLS lease of the
\  part's own; and it reads the wall clock, since proofs, tokens and the
\  session's end are calendar instants.  The sheet (account-surface.f)
\  shows the owner's phase, and Desk's prompt asks for the handle and for
\  the address the browser ends on.  A sign-in starts only while Desk's
\  network service runs and the machine's network has a gateway;
\  otherwise the sheet says which at once, rather than after a request
\  has waited out its time.  A composition that lends the account a
\  network of its own (DESK-ACCOUNT-NET!) binds its ports and says
\  whether it can reach out.
\
\  A session saved before a restart opens as the part loads, once the
\  keyring is unlocked, and Desk then checks it when the network allows,
\  so that after a restart only the passphrase is asked.  Signing out
\  asks the account's server to end the session when the clock is set
\  and the network allows; the session is wiped on the machine either
\  way.
\
\  The owner steps in each of Desk's ticks.  The sheet carries no action
\  out itself: what the person chose is done once it has closed, and the
\  sheet opens again on what follows.  While the owner waits for the
\  locked keyring, the sheet closes once so that Desk's keyring asks for
\  the passphrase; it opens again when the owner goes on, or when the
\  person declines the passphrase.
\ =====================================================================

PROVIDED akashic-desk-account

REQUIRE desk.f
REQUIRE account-surface.f
REQUIRE ../../../atproto/account.f
REQUIRE ../../../net/transports/kdos-tls-lease.f
REQUIRE ../../../utils/datetime.f
REQUIRE ../../../utils/fs/places.f

\ =====================================================================
\  State
\ =====================================================================

0
DUP CONSTANT _DA-ACCOUNT    ATACCT-SIZE +
DUP CONSTANT _DA-LEASE      KTLEASE-SIZE +
DUP CONSTANT _DA-VIEW       ACSV-SIZE +
DUP CONSTANT _DA-ROOT-A     8 +     \ the vault's folder, as the volume names it
DUP CONSTANT _DA-ROOT-U     8 +
DUP CONSTANT _DA-ID-A       8 +     \ what the person typed, for a new link
DUP CONSTANT _DA-ID-U       8 +
DUP CONSTANT _DA-CHOSEN     8 +     \ the sheet's action, carried out once closed
DUP CONSTANT _DA-ASKING     8 +     \ what Desk's prompt asks for
DUP CONSTANT _DA-REOPEN     8 +     \ open the sheet again once nothing else is
DUP CONSTANT _DA-STOPPING   8 +     \ a cancel waits for its cleanup
DUP CONSTANT _DA-RESTART    8 +     \ then sign in again, for a new link
DUP CONSTANT _DA-LOCK-SEEN  8 +     \ the sheet closed once for the keyring
DUP CONSTANT _DA-BOUND      8 +     \ the owner holds Desk's I/O service
DUP CONSTANT _DA-REFUSED    8 +     \ why Desk refused the last attempt, or 0
CONSTANT _DA-SIZE

: _DA.ACCOUNT   ( da -- a ) _DA-ACCOUNT + ;
: _DA.LEASE     ( da -- a ) _DA-LEASE + ;
: _DA.VIEW      ( da -- a ) _DA-VIEW + ;
: _DA.ROOT-A    ( da -- a ) _DA-ROOT-A + ;
: _DA.ROOT-U    ( da -- a ) _DA-ROOT-U + ;
: _DA.ID-A      ( da -- a ) _DA-ID-A + ;
: _DA.ID-U      ( da -- a ) _DA-ID-U + ;
: _DA.CHOSEN    ( da -- a ) _DA-CHOSEN + ;
: _DA.ASKING    ( da -- a ) _DA-ASKING + ;
: _DA.REOPEN    ( da -- a ) _DA-REOPEN + ;
: _DA.STOPPING  ( da -- a ) _DA-STOPPING + ;
: _DA.RESTART   ( da -- a ) _DA-RESTART + ;
: _DA.LOCK-SEEN ( da -- a ) _DA-LOCK-SEEN + ;
: _DA.BOUND     ( da -- a ) _DA-BOUND + ;
: _DA.REFUSED   ( da -- a ) _DA-REFUSED + ;

\ What Desk's prompt asks for.
0 CONSTANT _DA-Q-NONE
1 CONSTANT _DA-Q-HANDLE
2 CONSTANT _DA-Q-ADDRESS

: _DA-FOLDER$  ( -- a u ) S" bluesky" ;

\ Calendar milliseconds, or 0 while the clock has not been set.
: _DA-NOW  ( -- ms )  DT-CLOCK-VALID? IF DT-NOW-MS ELSE 0 THEN ;

: _DA-ERROR  ( a u -- )  2400 ASHELL-TOAST-ERROR ;

\ =====================================================================
\  Opening and giving up the owner
\ =====================================================================

VARIABLE _DAN-DA
VARIABLE _DAN-PLACE
VARIABLE _DAN-BUF
VARIABLE _DAN-VFS

\ Frees what a setup made, and says why it failed.
: _DA-NEW-FAIL  ( a u -- 0 )
    _DA-ERROR
    _DAN-BUF @ ?DUP IF FREE THEN 0 _DAN-BUF !
    _DAN-DA @ ?DUP IF DUP _DA.ROOT-A @ ?DUP IF FREE THEN FREE THEN
    0 _DAN-DA !  0 ;

\ The vault's folder in Desk's home, made when it is missing, as the
\ volume names it, in a copy of its own.
: _DA-FOLDER  ( -- ok? )
    0 _DAN-BUF !
    _DESK-OWN-PLACES _DESK-HOME-IN DUP _DAN-PLACE ! 0= IF
        S" Desk has no home to keep the Bluesky account in" _DA-NEW-FAIL EXIT
    THEN
    _DA-FOLDER$ _DAN-PLACE @ PLACE-MKDIR DROP
    VFS-PATH-MAX ALLOCATE IF
        DROP S" No memory is left for the Bluesky account" _DA-NEW-FAIL EXIT
    THEN _DAN-BUF !
    _DA-FOLDER$ _DAN-PLACE @ _DAN-BUF @ VFS-PATH-MAX PLACE-BIND-WRITE
    IF 2DROP S" The Bluesky account's folder could not be opened" _DA-NEW-FAIL EXIT THEN
    SWAP _DAN-VFS !
    DUP ALLOCATE IF
        2DROP S" No memory is left for the Bluesky account" _DA-NEW-FAIL EXIT
    THEN
    _DAN-DA @ _DA.ROOT-A !  DUP _DAN-DA @ _DA.ROOT-U !
    _DAN-BUF @ _DAN-DA @ _DA.ROOT-A @ ROT MOVE
    _DAN-BUF @ FREE  0 _DAN-BUF !  -1 ;

\ The part's state, with its owner opened over Desk's keyring and a lease
\ of its own, or 0 with a notice saying why not.  The owner takes Desk's
\ external I/O service once it is there (_DA-BIND).
: _DA-NEW  ( -- da | 0 )
    _DA-SIZE ALLOCATE IF
        DROP 0 _DAN-DA ! S" No memory is left for the Bluesky account" _DA-NEW-FAIL EXIT
    THEN
    DUP _DAN-DA ! _DA-SIZE 0 FILL
    _DESK-KEYRING @ 0= IF S" The keyring is unavailable" _DA-NEW-FAIL EXIT THEN
    _DA-FOLDER 0= IF 0 EXIT THEN
    _DAN-VFS @ _DAN-DA @ DUP _DA.ROOT-A @ SWAP _DA.ROOT-U @
    _DESK-KEYRING @ _DAN-DA @ _DA.ACCOUNT ATACCT-INIT IF
        S" The Bluesky account could not be opened" _DA-NEW-FAIL EXIT
    THEN
    _DAN-DA @ _DA.LEASE KTLEASE-INIT IF
        S" The Bluesky account could not reach the network" _DA-NEW-FAIL EXIT
    THEN
    _DAN-DA @ ;

\ Why no request can go out now, or 0: Desk's external I/O service is not
\ running, or the machine's network has no gateway, so that every public
\ host would be sought on the local link and each request would wait out
\ its time.  An attempt is refused at once for either.  A network the
\ composition lent says for itself.
: _DA-NETWORK-REFUSAL  ( -- reason | 0 )
    _DESK-XIO-READY? 0= IF ACS-R-NO-SERVICE EXIT THEN
    _DESK-ACCOUNT-NET @ ?DUP IF
        DUP DANET-CONTEXT + @ SWAP DANET-REFUSAL + @ EXECUTE EXIT
    THEN
    GW-IP IP-ZERO? IF ACS-R-NO-ROUTE EXIT THEN
    0 ;

\ Lends the owner Desk's external I/O service, with the part as the owner
\ the service knows, and HTTPS ports, once the service is up: the network
\ the composition lent, or the part's own lease.
: _DA-BIND  ( da -- )
    DUP _DA.BOUND @ IF DROP EXIT THEN
    _DESK-XIO-READY? 0= IF DROP EXIT THEN
    >R _DESK-EXTERNAL-IO R@ 1
    _DESK-ACCOUNT-NET @ ?DUP IF
        DUP DANET-CONTEXT + @ OVER DANET-BIND + @ ROT DANET-RELEASE + @
    ELSE
        R@ _DA.LEASE ['] KTLEASE-BIND ['] KTLEASE-RELEASE
    THEN
    R@ _DA.ACCOUNT ATACCT-BIND! 0= R> _DA.BOUND ! ;

\ Forgets what the person typed.
: _DA-ID-FREE  ( da -- )
    DUP _DA.ID-A @ ?DUP IF FREE THEN
    0 OVER _DA.ID-A !  0 SWAP _DA.ID-U ! ;

\ Gives the owner up: Desk has drained its I/O, so nothing is in flight.
: _DA-FREE  ( da -- )
    DUP _DA.ACCOUNT ATACCT-CANCEL DROP
    DUP _DA.ACCOUNT ATACCT-FINI DROP
    DUP _DA.LEASE KTLEASE-FREE DROP
    DUP _DA.ROOT-A @ ?DUP IF FREE THEN
    DUP _DA-ID-FREE
    DUP _DA-SIZE 0 FILL FREE ;

\ =====================================================================
\  The view and the sheet
\ =====================================================================

VARIABLE _DAV-CHANGED
: _DAV!  ( value addr -- )  2DUP @ <> IF -1 _DAV-CHANGED ! THEN ! ;

\ Brings the sheet's view up to the owner, and to Desk's refusal of the
\ last attempt when it refused one; true when it moved.
: _DA-VIEW-UPDATE  ( da -- changed? )
    0 _DAV-CHANGED !
    DUP _DA.VIEW >R
    DUP _DA.REFUSED @ ?DUP 0= IF DUP _DA.ACCOUNT ATACCT-REASON@ THEN
    R@ ACSV.REASON _DAV!
    _DA.ACCOUNT
    DUP ATACCT-PHASE@ R@ ACSV.PHASE _DAV!
    DUP ATACCT-SESSION-END@ R@ ACSV.END-MS _DAV!
    DUP ATACCT-HANDLE$ R@ ACSV.HANDLE-U _DAV! R@ ACSV.HANDLE-A _DAV!
    DUP ATACCT-DID$ R@ ACSV.DID-U _DAV! R@ ACSV.DID-A _DAV!
    ATACCT-LINK$ R@ ACSV.LINK-U _DAV! R> ACSV.LINK-A _DAV!
    _DAV-CHANGED @ ;

\ The open screen's instance when it is the sheet, or 0.
: _DA-SHEET  ( -- instance | 0 )
    _DESK-SCREEN-SLOT ?DUP 0= IF 0 EXIT THEN
    DUP _SL-DESC @ ACS-OVERLAY? IF _SL-INST @ ELSE DROP 0 THEN ;

: _DA-SHOW  ( da -- )
    _DESK-ACCOUNT-FREE? 0= IF DROP EXIT THEN
    DUP _DA-VIEW-UPDATE DROP
    ACS-DESC _DESK-HOST AHOST-TRY-LAUNCH-OVERLAY IF 2DROP EXIT THEN
    DUP _DESK-SCREEN-ID !
    _DESK-FIND-ID ?DUP 0= IF DROP EXIT THEN _SL-INST @ >R
    _DA.VIEW ['] _DESK-LAUNCHER-STYLE R> ACS-BIND
    ACS-HEIGHT-CHANGED? IF DESK-RELAYOUT THEN
    ASHELL-DIRTY! ;

\ =====================================================================
\  Desk's prompt
\ =====================================================================

: _DA-PROMPT-END  ( prompt -- )
    DUP PRM-WIPE  0 0 2 PICK PRM-PLACEHOLDER!  DROP
    _DESK-PM-ASK _DESK-PROMPT-MODE !
    _DESK-ACCOUNT @ ?DUP IF _DA-Q-NONE SWAP _DA.ASKING ! THEN ;

: _DA-ASK  ( label-a label-u hint-a hint-u what -- )
    _DESK-PROMPT @ ?DUP 0= IF DROP 2DROP 2DROP EXIT THEN >R
    _DESK-ACCOUNT @ _DA.ASKING !
    _DESK-PM-ACCOUNT _DESK-PROMPT-MODE !
    R@ PRM-WIPE  0 R@ PRM-MASK!  R@ PRM-PLACEHOLDER!
    0 0 R> PRM-SHOW
    ASHELL-DIRTY! ;

: _DA-ASK-HANDLE  ( -- )
    S" Bluesky handle:" S" alice.bsky.social, or a DID" _DA-Q-HANDLE _DA-ASK ;

: _DA-ASK-ADDRESS  ( -- )
    S" Address from the browser:" S" paste the whole address"
    _DA-Q-ADDRESS _DA-ASK ;

\ Keeps what the person typed, for a new link.
: _DA-ID!  ( a u da -- )
    DUP _DA-ID-FREE >R
    DUP 0= IF 2DROP R> DROP EXIT THEN
    DUP ALLOCATE IF DROP 2DROP R> DROP EXIT THEN
    DUP R@ _DA.ID-A !  SWAP DUP R> _DA.ID-U !  MOVE ;

\ Starts a sign-in for A U, saying why one cannot start.  Without a way
\ out to the network the sheet says why at once, as the last attempt's
\ reason.
: _DA-BEGIN  ( a u da -- )
    DT-CLOCK-VALID? 0= IF
        DROP 2DROP S" Signing in needs the date and time, which are not set" _DA-ERROR EXIT
    THEN
    >R  0 R@ _DA.REFUSED !
    _DA-NETWORK-REFUSAL ?DUP IF R> _DA.REFUSED ! 2DROP EXIT THEN
    R@ _DA-BIND
    _DA-NOW R@ _DA.ACCOUNT ATACCT-BEGIN
    CASE
        ATACCT-S-OK OF ENDOF
        ATACCT-S-NOMEM OF S" No memory is left for the sign-in" _DA-ERROR ENDOF
        ATACCT-S-OFFLINE OF ACS-R-NO-SERVICE R@ _DA.REFUSED ! ENDOF
        ATACCT-S-BUSY OF S" The account is busy; try again in a moment" _DA-ERROR ENDOF
        >R S" That is not a handle or a DID" _DA-ERROR R>
    ENDCASE
    R> DROP ;

: _DA-SUBMIT  ( prompt -- )
    _DESK-ACCOUNT @ ?DUP 0= IF _DA-PROMPT-END EXIT THEN >R
    DUP PRM-GET-TEXT R@ _DA.ASKING @ CASE
        _DA-Q-HANDLE OF
            2DUP R@ _DA-ID!  R@ _DA-BEGIN
        ENDOF
        _DA-Q-ADDRESS OF
            _DA-NOW R@ _DA.ACCOUNT ATACCT-ANSWER ATACCT-S-OK <> IF
                S" That is not this sign-in's address: paste the one the browser ends on"
                _DA-ERROR
            THEN
        ENDOF
        >R 2DROP R>
    ENDCASE
    _DA-PROMPT-END
    -1 R> _DA.REOPEN ! ;

: _DA-CANCEL  ( prompt -- )
    _DA-PROMPT-END
    _DESK-ACCOUNT @ ?DUP IF -1 SWAP _DA.REOPEN ! THEN
    ASHELL-DIRTY! ;

\ =====================================================================
\  Carrying out the sheet's choice
\ =====================================================================

: _DA-CARRY-OUT  ( action da -- )
    SWAP CASE
        ACS-SIGN-IN OF DROP _DA-ASK-HANDLE ENDOF
        ACS-PASTE OF DROP _DA-ASK-ADDRESS ENDOF
        ACS-NEW-LINK OF
            -1 OVER _DA.STOPPING !  -1 OVER _DA.RESTART !  -1 SWAP _DA.REOPEN !
        ENDOF
        ACS-CANCEL OF
            -1 OVER _DA.STOPPING !  -1 SWAP _DA.REOPEN !
        ENDOF
        ACS-CHECK OF
            DT-CLOCK-VALID? 0= IF
                S" Checking the session needs the date and time, which are not set"
                _DA-ERROR
            ELSE _DA-NETWORK-REFUSAL ?DUP IF
                ACS-REASON$ _DA-ERROR
            ELSE
                DUP _DA-BIND
                DUP _DA-NOW SWAP _DA.ACCOUNT ATACCT-CHECK ATACCT-S-OK <> IF
                    S" The session cannot be checked now" _DA-ERROR
                THEN
            THEN THEN
            -1 SWAP _DA.REOPEN !
        ENDOF
        ACS-SIGN-OUT OF
            DUP _DA-BIND
            DT-CLOCK-VALID? _DA-NETWORK-REFUSAL 0= AND
            OVER _DA.ACCOUNT ATACCT-SIGN-OUT ATACCT-S-OK <> IF
                S" The account is busy; try again in a moment" _DA-ERROR
            THEN
            -1 SWAP _DA.REOPEN !
        ENDOF
        >R DROP R>
    ENDCASE ;

\ A cancel asked for goes on until no operation holds the I/O service;
\ a new link then signs in again with what the person typed.
: _DA-STOP-TICK  ( da -- )
    DUP _DA.STOPPING @ 0= IF DROP EXIT THEN
    DUP _DA.ACCOUNT ATACCT-CANCEL 0= IF DROP EXIT THEN
    0 OVER _DA.STOPPING !
    DUP _DA.RESTART @ 0= IF DROP EXIT THEN
    DUP _DA.ACCOUNT ATACCT-PHASE@ ATACCT-SIGNED-OUT <> IF DROP EXIT THEN
    0 OVER _DA.RESTART !
    DUP _DA.ID-U @ 0= IF DROP EXIT THEN
    DUP _DA.ID-A @ OVER _DA.ID-U @ ROT _DA-BEGIN ;

\ The owner waits for the keyring: Desk asks for the passphrase once no
\ screen is open, so the sheet closes, once for each wait.
: _DA-WAITS-FOR-KEYRING?  ( da -- flag )
    _DA.ACCOUNT DUP ATACCT-REASON@ ATACCT-R-LOCKED =
    SWAP ATACCT-PHASE@ ATACCT-SIGNED-OUT <> AND
    _DESK-KEYRING @ ?DUP IF KEYRING-STATE@ KEYRING-UNLOCKED <> AND THEN ;

: _DA-LOCK-TICK  ( da -- )
    DUP _DA-WAITS-FOR-KEYRING? 0= IF 0 SWAP _DA.LOCK-SEEN ! EXIT THEN
    DUP _DA.LOCK-SEEN @ IF DROP EXIT THEN
    _DA-SHEET 0= IF DROP EXIT THEN
    -1 OVER _DA.LOCK-SEEN !  -1 SWAP _DA.REOPEN !
    _DESK-SCREEN-CLOSE ;

\ =====================================================================
\  Desk's entries
\ =====================================================================

\ A session saved before a restart is checked once it opens, when the
\ clock is set and the network allows; the check asks for the keyring's
\ passphrase if opening has not already.
: _DA-CHECK-SAVED  ( da -- )
    DUP _DA.ACCOUNT ATACCT-PHASE@ ATACCT-OPENING <> IF DROP EXIT THEN
    DT-CLOCK-VALID? 0= IF DROP EXIT THEN
    _DA-NETWORK-REFUSAL IF DROP EXIT THEN
    DUP _DA-BIND
    _DA-NOW SWAP _DA.ACCOUNT ATACCT-CHECK DROP ;

: _DA-OPEN  ( -- )
    _DESK-ACCOUNT @ 0= IF
        _DA-NEW ?DUP 0= IF EXIT THEN DUP _DESK-ACCOUNT ! _DA-CHECK-SAVED
    THEN
    _DESK-ACCOUNT @ _DA-SHOW ;

\ Steps the owner, follows it in the open sheet, and carries out what the
\ sheet or the prompt left to do once nothing else is open.
: _DA-TICK  ( -- )
    _DESK-ACCOUNT @ ?DUP 0= IF EXIT THEN >R
    _DA-NOW R@ _DA.ACCOUNT ATACCT-TICK DROP
    R@ _DA-STOP-TICK
    R@ _DA-VIEW-UPDATE IF
        _DA-SHEET ?DUP IF ACS-REFRESH ASHELL-DIRTY! THEN
        ACS-HEIGHT-CHANGED? IF DESK-RELAYOUT THEN
    THEN
    R@ _DA-LOCK-TICK
    _DESK-ACCOUNT-PROMPT? IF
        _DESK-PROMPT @ ?DUP IF
            DUP PRM-ACTIVE? IF DROP ELSE _DA-PROMPT-END THEN
        THEN
    THEN
    _DESK-SCREEN-ID @ IF R> DROP EXIT THEN
    R@ _DA.CHOSEN @ ?DUP IF
        0 R@ _DA.CHOSEN !  R@ _DA-CARRY-OUT  ASHELL-DIRTY!  R> DROP EXIT
    THEN
    R@ _DA.REOPEN @ IF
        R@ _DA-WAITS-FOR-KEYRING? R@ _DA.LOCK-SEEN @ AND
        _DESK-KEYRING @ ?DUP IF KEYRING-WANTED? AND THEN
        0= IF
            _DESK-ACCOUNT-FREE? IF 0 R@ _DA.REOPEN !  R@ _DA-SHOW THEN
        THEN
    THEN
    R> DROP ;

: _DA-SERVICE  ( instance -- )
    DUP ACS-SERVICE 0= IF DROP EXIT THEN
    ACS-CHOSEN _DESK-ACCOUNT @ ?DUP IF _DA.CHOSEN ! ELSE DROP THEN
    _DESK-SCREEN-CLOSE ;

\ The account service's borrowers: the session lent to an exchange of
\ theirs, given back, and the handle and DID it is signed in as.  An
\ account never opened in this run has no session to lend.
: _DA-LEND  ( exchange -- status )
    _DESK-ACCOUNT @ ?DUP 0= IF DROP ATACCT-S-SIGNED-OUT EXIT THEN
    _DA.ACCOUNT ATACCT-LEND ;

: _DA-RETURN  ( exchange -- status )
    _DESK-ACCOUNT @ ?DUP 0= IF DROP ATACCT-S-INVALID EXIT THEN
    _DA.ACCOUNT ATACCT-RETURN ;

: _DA-HANDLE  ( -- a u )
    _DESK-ACCOUNT @ ?DUP 0= IF 0 0 EXIT THEN
    _DA.ACCOUNT DUP ATACCT-PHASE@ ATACCT-SIGNED-IN <> IF DROP 0 0 EXIT THEN
    ATACCT-HANDLE$ ;

: _DA-DID  ( -- a u )
    _DESK-ACCOUNT @ ?DUP 0= IF 0 0 EXIT THEN
    _DA.ACCOUNT DUP ATACCT-PHASE@ ATACCT-SIGNED-IN <> IF DROP 0 0 EXIT THEN
    ATACCT-DID$ ;

: _DA-FINI  ( -- )
    _DESK-ACCOUNT-PROMPT? IF _DESK-PROMPT @ ?DUP IF _DA-PROMPT-END THEN THEN
    _DESK-ACCOUNT @ ?DUP IF _DA-FREE THEN
    0 _DESK-ACCOUNT ! ;

CREATE _DA-PART DACP-SIZE ALLOT
' _DA-OPEN       _DA-PART DACP-OPEN + !
' _DA-TICK       _DA-PART DACP-TICK + !
' ACS-OVERLAY?   _DA-PART DACP-OVERLAY? + !
' ACS-BOX        _DA-PART DACP-BOX + !
' _DA-SERVICE    _DA-PART DACP-SERVICE + !
' _DA-SUBMIT     _DA-PART DACP-SUBMIT + !
' _DA-CANCEL     _DA-PART DACP-CANCEL + !
' _DA-FINI       _DA-PART DACP-FINI + !
' _DA-LEND       _DA-PART DACP-LEND + !
' _DA-RETURN     _DA-PART DACP-RETURN + !
' _DA-HANDLE     _DA-PART DACP-HANDLE + !
' _DA-DID        _DA-PART DACP-DID + !
_DA-PART DESK-ACCOUNT-PART!
