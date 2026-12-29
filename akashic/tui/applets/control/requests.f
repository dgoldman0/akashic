\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Interoperation with other components. The endpoint identifies Control
\ as the caller. Desk chooses an intent handler and applies its policy.

PROVIDED akashic-tui-control-requests

REQUIRE objects.f
REQUIRE ../../../interop/intent.f
REQUIRE ../../../interop/codecs/json-value.f

: _CON-BUS-STATUS  ( status -- a u )
    CASE
        CBUS-S-OK OF S" Complete" ENDOF
        CBUS-S-NO-EFFECT OF S" No change" ENDOF
        CBUS-S-CANCELLED OF S" Cancelled" ENDOF
        CBUS-S-INVALID OF S" Invalid input" ENDOF
        CBUS-S-NOT-FOUND OF S" Not found" ENDOF
        CBUS-S-STALE-INSTANCE OF S" Closed" ENDOF
        CBUS-S-STALE-REVISION OF S" Changed" ENDOF
        CBUS-S-NEEDS-APPROVAL OF S" Needs approval" ENDOF
        CBUS-S-DENIED OF S" Denied" ENDOF
        CBUS-S-NO-HANDLER OF S" No handler" ENDOF
        CBUS-S-AMBIGUOUS-HANDLER OF S" Ambiguous" ENDOF
        CBUS-S-BUSY OF S" Busy" ENDOF
        CBUS-S-TIMEOUT OF S" Timed out" ENDOF
        CBUS-S-NOMEM OF S" Out of memory" ENDOF
        >R S" Failed" R>
    ENDCASE ;

\ Keep the type of nested results. Opening a container expands one level.
\ Child storage belongs to its value, independent of the moving row array.
: _CON-VALUES-ROW  ( value -- )
    DUP CV-TYPE@ CV-T-LIST = IF S" List" ELSE S" Map" THEN
    _CON-MSG-RST 2 PICK CV-LEN@ NUM>STR _CON-MSG+ S"  entries" _CON-MSG+
    _CON-MSG _CON-VALUES 0 0 _CON-ADD
    _CON-NOMEM @ IF DROP EXIT THEN
    _CON-SEL @ _CON-ITEM _CON-R-VALUE + CV-COPY IF _CON-OOM THEN ;

: _CON-VALUE  ( value -- )
    DUP CV-TYPE@ CASE
        CV-T-RESOURCE OF _CON-STR _CON-RESOURCE _CON-ERROR ! ENDOF
        CV-T-STRING OF _CON-STR S" Text" 2SWAP _CON-LINES ENDOF
        CV-T-BYTES OF CV-LEN@ S" Bytes" ROT _CON-NUM ENDOF
        CV-T-MAP OF _CON-VALUES-ROW ENDOF
        CV-T-LIST OF _CON-VALUES-ROW ENDOF
        >R _CON-JSON IVJSON-ENCODE-GROWN IF DROP _CON-OOM
        ELSE S" Result" ROT _CON-JSON @ SWAP _CON-LINE THEN R>
    ENDCASE ;

: _CON-EXPAND  ( -- )
    _CON-TARGET _CON-R-VALUE + CV-LEN@ 0 ?DO
        I _CON-TARGET _CON-R-VALUE + DUP CV-TYPE@ CV-T-MAP = IF
            CV-MAP-NTH DUP CV-MAP-KEY _CON-STR S" Key" 2SWAP _CON-LINE
            CV-MAP-VALUE
        ELSE CV-LIST-NTH THEN _CON-VALUE
    LOOP ;

: _CON-FINISH  ( row -- )
    DUP _CON-R-REQUEST + DUP @ >R 0 SWAP !
    -1 _CON-PENDING +!
    R@ CBR.STATUS @ OVER _CON-R-ID + !
    R@ CBR.STATUS @ _CON-BUS-STATUS 2 PICK _CON-TAG!
    _CON-MSG-RST DUP _CON-REF _CON-MSG+ S"  " _CON-MSG+ _CON-TEXT _CON-MSG+
    R@ CBR.STATUS @ _CON-BUS-STATUS _CON-MSG _CON-LINE
    R@ CBR.STATUS @ CBUS-RESULT-BEARING? IF
        R@ CBR.RESULT _CON-VALUE
    ELSE
        R@ CBR.ERROR-U @ ?DUP IF S" Reason" ROT R@ CBR.ERROR-A @ SWAP _CON-LINE THEN
        S" Bus status" R@ CBR.STATUS @ _CON-NUM
    THEN
    R> CBR-FREE ;

: _CON-REPLIES  ( -- changed? )
    _CON-PENDING @ 0= IF FALSE EXIT THEN
    _CON-COUNT DUP 0 ?DO
        I _CON-ITEM _CON-R-REQUEST + @ ?DUP IF
            CBR.FLAGS @ CBR-F-COMPLETE AND IF I _CON-ITEM _CON-FINISH THEN
        THEN
    LOOP
    _CON-SERVICE! _CON-COUNT <> ;

: _CON-CANCEL-REQUEST  ( -- )
    _CON-TARGET _CON-R-REQUEST + @ ?DUP IF
        DUP CBR.FLAGS @ CBR-F-COMPLETE AND 0= IF
            CBR-CANCEL S" Cancelling" _CON-TARGET _CON-TAG!
            _CON-SUBJECT @ _CON-SEL ! EXIT
        THEN DROP
    THEN S" Request already finished" _CON-FAIL ;

: _CON-REQUEST-DETAIL  ( -- )
    \ Copy the inline tag before appending can move the row table.
    _CON-MSG-RST _CON-TARGET DUP _CON-TAG _CON-MSG+ _CON-MSG ROT _CON-TEXT _CON-LINE
    _CON-TARGET _CON-R-REQUEST + @ ?DUP IF
        CBR-DEFERRED? IF S" Owner" S" Accepted for later completion" _CON-LINE THEN
    ELSE S" Bus status" _CON-TARGET _CON-R-ID + @ _CON-NUM THEN
    _CON-SUBJECT @ _CON-SEL ! ;

\ Install the row before dispatch, so a pending request always has a
\ place to report completion. No completion callback enters a UI context.
: _CON-QUEUE  ( a u req intent? -- )
    >R >R S" Pending" 2SWAP _CON-REQUEST 0 0 _CON-ADD
    R> R> _CON-NOMEM @ IF DROP CBR-FREE EXIT THEN
    OVER >R CPRINC-COMPONENT 2 PICK CBR.PRINCIPAL !
    IF
        _CON-SEL @ _CON-ITEM _CON-TEXT ROT _CON-CURRENT-INSTANCE @ CINST-POST-INTENT
    ELSE _CON-CURRENT-INSTANCE @ CINST-POST THEN
    ?DUP IF
        DUP _CON-SEL @ _CON-ITEM _CON-R-ID + !
        DUP _CON-ERROR ! _CON-BUS-STATUS _CON-SEL @ _CON-ITEM _CON-TAG!
        R> CBR-FREE EXIT
    THEN
    R> _CON-SEL @ _CON-ITEM _CON-R-REQUEST + !
    1 _CON-PENDING +! _CON-SERVICE! ;

: _CON-SEND-FILE  ( intent-a intent-u -- )
    _CON-KIND _CON-FILE <> IF 2DROP S" Choose a file" _CON-FAIL EXIT THEN
    _CON-TARGET _CON-GRANT 0= IF 2DROP _CON-STALE EXIT THEN
    CBR-NEW IF DROP 2DROP _CON-OOM EXIT THEN
    >R _CON-TARGET _CON-TEXT R@ CBR.ARGS CV-RESOURCE! IF
        2DROP R> CBR-FREE _CON-OOM EXIT
    THEN R> TRUE _CON-QUEUE ;

\ JSON arguments are decoded under the operation's own schema. Check
\ its file operands against the caller as well as the receiving owner.
: _CON-ACCESS?  ( value -- flag )
    DUP CV-TYPE@ CASE
        CV-T-RESOURCE OF _CON-PLACES IRES-PLACE@ >R DROP 2DROP R> 0= ENDOF
        CV-T-LIST OF
            DUP CV-LEN@ 0 ?DO I OVER CV-LIST-NTH RECURSE 0= IF
                DROP FALSE UNLOOP EXIT THEN LOOP DROP TRUE
        ENDOF
        CV-T-MAP OF
            DUP CV-LEN@ 0 ?DO I OVER CV-MAP-NTH CV-MAP-VALUE RECURSE 0= IF
                DROP FALSE UNLOOP EXIT THEN LOOP DROP TRUE
        ENDOF
        NIP TRUE SWAP
    ENDCASE ;

\ A single resource operand may be positional or named in a map.
\ Never guess which field to fill if the operation declares several.
: _CON-FILE-ARG  ( a u value schema -- ior )
    DUP CS.TYPE-MASK @ CV-T-MAP CS-TYPE-BIT =
    OVER CS.FIELD-N @ 1 = AND IF
        CS.FIELDS @ DUP CSF.SCHEMA @ ?DUP IF
            CS.TYPE-MASK @ CV-T-RESOURCE CS-TYPE-BIT AND IF
                >R 1 OVER CV-MAP! IF R> DROP DROP 2DROP -1 EXIT THEN
                R@ CSF.KEY-A @ R> CSF.KEY-U @ 0 3 ROLL CV-MAP-SLOT! IF
                    DROP 2DROP -1 EXIT
                THEN CV-RESOURCE! EXIT
            THEN
        THEN
    THEN DROP CV-RESOURCE! ;

: _CON-ARGS  ( a u req -- ok? )
    >R R@ CBR.CAP @ CAP.IN-SCHEMA @ ?DUP 0= IF
        R> DROP NIP 0= EXIT
    THEN
    >R DUP IF
        2DUP _CON-HASH? IF
            _CON-INDEX _CON-AT ?DUP 0= IF 2R> 2DROP FALSE EXIT THEN
            DUP _CON-R-KIND + @ _CON-FILE <> OVER _CON-GRANT 0= OR IF
                DROP 2R> 2DROP FALSE EXIT
            THEN
            _CON-TEXT R> R@ CBR.ARGS SWAP DUP >R _CON-FILE-ARG
        ELSE
            R> R@ CBR.ARGS OVER >R IVJSON-DECODE-AS
        THEN
        IF 2R> 2DROP FALSE EXIT THEN
    ELSE 2DROP THEN
    R> R@ CBR.ARGS SWAP CS-VALIDATE-DEEP IF R> DROP FALSE EXIT THEN
    R> CBR.ARGS _CON-ACCESS? ;

: _CON-CALL  ( args-a args-u -- )
    _CON-OP@ ?DUP 0= IF 2DROP _CON-STALE EXIT THEN
    CBR-NEW IF DROP DROP 2DROP _CON-OOM EXIT THEN
    >R R@ CBR.CAP ! _CON-TARGET _CON-INSTANCE R@ CBR-TARGET!
    R@ _CON-ARGS 0= IF
        R> CBR-FREE S" Check the arguments and your file access" _CON-FAIL EXIT
    THEN
    R@ CBR.CAP @ CAP-ID R> FALSE _CON-QUEUE ;

\ A name alone is sufficient only when it has exactly one live owner.
\ Otherwise inspect an instance and name its operation row explicitly.
: _CON-OWNER  ( a u -- instance|0 )
    _CON-REG ?DUP 0= IF 2DROP 0 EXIT THEN
    0 SWAP DUP CREG.INST-N @ 0 ?DO
        I OVER CREG-INST-NTH DUP CINST-DESC 5 PICK 5 PICK ROT COMP-CAP-FIND IF
            2 PICK IF DROP 2DROP 2DROP 0 UNLOOP EXIT THEN
            ROT DROP SWAP
        ELSE DROP THEN
    LOOP DROP NIP NIP ;

: _CON-CALL-NAMED  ( a u -- )
    BL STR-SPLIT DROP STR-TRIM-L 2>R
    2DUP _CON-HASH? IF
        _CON-CHOOSE 0= _CON-KIND _CON-OP <> OR IF
            2R> 2DROP S" Choose an operation number" _CON-FAIL EXIT
        THEN
    ELSE
        2DUP _CON-OWNER ?DUP 0= IF
            2DROP 2R> 2DROP S" No unique owner. Choose an operation under a component." _CON-FAIL EXIT
        THEN
        DUP >R CINST-DESC COMP-CAP-FIND R> _CON-OP-ROW
        _CON-SEL @ _CON-SUBJECT !
    THEN 2R> _CON-CALL ;

\ Incoming navigation only adopts a granted locator. It grants no access
\ to evaluation, token recording or cancellation of another session.
CREATE _CON-FILE-SCHEMA CS-SIZE ALLOT
CREATE _CON-MAYBE-SCHEMA CS-SIZE ALLOT
CREATE _CON-CAPS CAP-DESC 2 * ALLOT
CREATE _CON-INTENT CINT-DESC-SIZE ALLOT

: _CON-RECEIVE  ( request instance -- status )
    _CON-ACTIVATE DUP CBR.ARGS _CON-STR _CON-RESOURCE
    DUP IF NIP EXIT THEN DROP
    DUP CBR.ARGS SWAP CBR.RESULT CV-COPY IF CBUS-S-NOMEM ELSE CBUS-S-OK THEN ;

: _CON-SELECTED-FILE  ( request instance -- status )
    _CON-ACTIVATE CBR.RESULT >R
    _CON-SELECTED _CON-AT ?DUP IF
        DUP _CON-R-KIND + @ _CON-FILE = IF
            DUP _CON-GRANT 0= IF DROP R> DROP CBUS-S-DENIED EXIT THEN
            _CON-TEXT R> CV-RESOURCE! IF CBUS-S-NOMEM ELSE CBUS-S-OK THEN EXIT
        THEN DROP
    THEN R> CV-NULL! CBUS-S-OK ;

: _CON-CAPS!  ( comp receive-xt -- )
    _CON-FILE-SCHEMA CS-INIT CV-T-RESOURCE _CON-FILE-SCHEMA CS-ALLOW!
    IRES-VFS-URI-MAX _CON-FILE-SCHEMA CS-MAX-LEN!
    _CON-MAYBE-SCHEMA CS-INIT
    CV-T-RESOURCE CS-TYPE-BIT CV-T-NULL CS-TYPE-BIT OR _CON-MAYBE-SCHEMA CS-ALLOW-MASK!
    IRES-VFS-URI-MAX _CON-MAYBE-SCHEMA CS-MAX-LEN!
    _CON-CAPS >R R@ CAP-DESC-INIT
    R@ CAP.HANDLER-XT !
    CAP-K-COMMAND R@ CAP.KIND !
    S" control.resource.inspect" R@ CAP.ID-U ! R@ CAP.ID-A !
    S" Inspect saved file" R@ CAP.TITLE-U ! R@ CAP.TITLE-A !
    S" Select a file in Control and show its size" R@ CAP.DESC-U ! R@ CAP.DESC-A !
    _CON-FILE-SCHEMA R@ CAP.IN-SCHEMA ! _CON-FILE-SCHEMA R@ CAP.OUT-SCHEMA !
    CAP-E-NAVIGATE R@ CAP.EFFECTS ! CAP-F-NEEDS-TARGET R@ CAP.FLAGS !
    IRES-VFS-URI-MAX R@ CAP.MAX-RESULT !
    _CON-INTENT CINT-DESC-INIT
    S" resource.inspect" _CON-INTENT CINTD.ID-U ! _CON-INTENT CINTD.ID-A !
    CINT-KIND-FILE$ _CON-INTENT CINTD.KIND-U ! _CON-INTENT CINTD.KIND-A !
    R@ _CON-INTENT CINTD.CAP ! 100 _CON-INTENT CINTD.PRIORITY !
    R> CAP-DESC + >R R@ CAP-DESC-INIT
    ['] _CON-SELECTED-FILE R@ CAP.HANDLER-XT !
    CAP-K-RESOURCE R@ CAP.KIND !
    S" control.resource.selected" R@ CAP.ID-U ! R@ CAP.ID-A !
    S" Selected file" R@ CAP.TITLE-U ! R@ CAP.TITLE-A !
    S" Read the selected file locator, if any" R@ CAP.DESC-U ! R@ CAP.DESC-A !
    _CON-MAYBE-SCHEMA R@ CAP.OUT-SCHEMA !
    CAP-E-OBSERVE R@ CAP.EFFECTS ! CAP-F-NEEDS-TARGET CAP-F-IDEMPOTENT OR R@ CAP.FLAGS !
    IRES-VFS-URI-MAX R> CAP.MAX-RESULT !
    _CON-CAPS OVER COMP.CAPS-A ! 2 OVER COMP.CAPS-N !
    _CON-INTENT OVER COMP.INTENTS-A ! 1 SWAP COMP.INTENTS-N ! ;
