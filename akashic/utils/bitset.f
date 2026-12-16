\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  bitset.f - Checked caller-bounded LSB0 bitmap algebra
\ =====================================================================
\  A view is a byte buffer plus a nonnegative logical bit count.  Bits
\  are numbered least-significant-first within each byte.  The logical
\  count bounds every query and mutation; padding bits are never implied
\  members of the set.
\
\  Query words return validity separately from their value.  Mutation
\  words return a validity flag and validate a whole range before changing
\  its first bit.  A null empty view is valid; a null nonempty view is not.
\ =====================================================================

PROVIDED akashic-bitset

REQUIRE uint-range.f
REQUIRE byte-fill.f

: BITSET-BYTES?  ( bit-count -- byte-count valid? )
    DUP 0< IF DROP 0 FALSE EXIT THEN
    8 /MOD SWAP 0<> IF 1+ THEN TRUE ;

: _BITSET-VALID?  ( buffer bit-count -- valid? )
    DUP BITSET-BYTES? 0= IF DROP 2DROP FALSE EXIT THEN
    >R
    OVER 0= OVER 0<> AND IF
        2DROP R> DROP FALSE EXIT
    THEN
    DROP R> URANGE-VALID? ;

: _BITSET-RANGE-VALID?  ( buffer bit-count first count -- valid? )
    2OVER _BITSET-VALID? 0= IF 2DROP 2DROP FALSE EXIT THEN
    2DUP URANGE-VALID? 0= IF 2DROP 2DROP FALSE EXIT THEN
    + OVER U> 0= NIP NIP ;

: _BITSET-RAW@  ( buffer bit -- set? )
    DUP 8 / ROT + C@
    SWAP 8 MOD 1 SWAP LSHIFT AND 0<> ;

: _BITSET-RAW-SET  ( buffer bit -- )
    DUP 8 / ROT +
    DUP C@ ROT 8 MOD 1 SWAP LSHIFT OR SWAP C! ;

: _BITSET-RAW-CLEAR  ( buffer bit -- )
    DUP 8 / ROT +
    DUP C@ ROT 8 MOD 1 SWAP LSHIFT INVERT AND SWAP C! ;

\ Whether each of COUNT bits from FIRST holds FILL's state, set for a
\ nonzero FILL and clear for zero, tested one bit at a time.
: _BITSET-BITS=?  ( buffer first count fill -- same? )
    SWAP 0 ?DO
        2 PICK 2 PICK I + _BITSET-RAW@
        OVER 0<> <> IF 2DROP DROP FALSE UNLOOP EXIT THEN
    LOOP
    2DROP DROP TRUE ;

\ Whether each of COUNT bits from FIRST is set, for FILL 255, or clear,
\ for FILL 0: the bits before the run's first whole byte and after its
\ last one at a time, and the whole bytes between as one span, every byte
\ equal to FILL (BYTES-FILLED?).  The answer is that of a bit loop.
: _BITSET-RUN?  ( buffer first count fill -- same? )
    >R
    OVER NEGATE 7 AND OVER MIN
    3 PICK 3 PICK 2 PICK R@ _BITSET-BITS=? 0= IF
        2DROP 2DROP R> DROP FALSE EXIT
    THEN
    TUCK - >R + R>
    DUP 8 / ?DUP IF
        3 PICK 3 PICK 8 / + OVER R@ BYTES-FILLED? 0= IF
            2DROP 2DROP R> DROP FALSE EXIT
        THEN
        8 * TUCK - >R + R>
    THEN
    R> _BITSET-BITS=? ;

: BITSET-ALL-SET?  ( buffer bit-count first count -- all-set? valid? )
    2OVER 2OVER _BITSET-RANGE-VALID? 0= IF
        2DROP 2DROP FALSE FALSE EXIT
    THEN
    ROT DROP 255 _BITSET-RUN? TRUE ;

: BITSET-ALL-CLEAR?  ( buffer bit-count first count -- all-clear? valid? )
    2OVER 2OVER _BITSET-RANGE-VALID? 0= IF
        2DROP 2DROP FALSE FALSE EXIT
    THEN
    ROT DROP 0 _BITSET-RUN? TRUE ;

: BITSET-RANGE-SET?  ( buffer bit-count first count -- valid? )
    2OVER 2OVER _BITSET-RANGE-VALID? 0= IF
        2DROP 2DROP FALSE EXIT
    THEN
    ROT DROP
    0 ?DO
        2DUP I + _BITSET-RAW-SET
    LOOP
    2DROP TRUE ;

: BITSET-RANGE-CLEAR?  ( buffer bit-count first count -- valid? )
    2OVER 2OVER _BITSET-RANGE-VALID? 0= IF
        2DROP 2DROP FALSE EXIT
    THEN
    ROT DROP
    0 ?DO
        2DUP I + _BITSET-RAW-CLEAR
    LOOP
    2DROP TRUE ;

: BITSET-TEST?  ( buffer bit-count bit -- set? valid? )
    1 BITSET-ALL-SET? ;

: BITSET-BIT-SET?  ( buffer bit-count bit -- valid? )
    1 BITSET-RANGE-SET? ;

: BITSET-BIT-CLEAR?  ( buffer bit-count bit -- valid? )
    1 BITSET-RANGE-CLEAR? ;

: _BITSET-BYTE-POPCOUNT  ( byte -- set-count )
    DUP 1 RSHIFT 0x55 AND -
    DUP 0x33 AND SWAP 2 RSHIFT 0x33 AND +
    DUP 4 RSHIFT + 0x0F AND ;

: _BITSET-LOW-MASK  ( bit-count -- mask )
    1 SWAP LSHIFT 1- ;

: BITSET-COUNT-SET?  ( buffer bit-count -- set-count valid? )
    2DUP _BITSET-VALID? 0= IF 2DROP 0 FALSE EXIT THEN
    8 /MOD
    DUP 0 SWAP
    0 ?DO
        3 PICK I + C@ _BITSET-BYTE-POPCOUNT +
    LOOP
    2 PICK IF
        2 PICK _BITSET-LOW-MASK
        4 PICK 3 PICK + C@ AND _BITSET-BYTE-POPCOUNT +
    THEN
    NIP NIP NIP TRUE ;

: BITSET-FIND-CLEAR?  ( buffer bit-count first -- bit found? valid? )
    2 PICK 2 PICK 2 PICK 0 _BITSET-RANGE-VALID? 0= IF
        2DROP DROP 0 FALSE FALSE EXIT
    THEN
    0 FALSE 2SWAP
    ?DO
        2 PICK I _BITSET-RAW@ 0= IF
            2DROP I TRUE LEAVE
        THEN
    LOOP
    ROT DROP TRUE ;

\ The run search's two scans read a view that is already checked.  The
\ clear-bit scan passes a byte-aligned byte whose eight bits are all set
\ in one comparison; the run-end scan does the same for a byte whose bits
\ are all clear.  Neither moves past its limit, so bits at or beyond the
\ logical count are never read as members.

\ Lowest clear bit in [I, BIT-COUNT), or BIT-COUNT when none remains.
: _BITSET-NEXT-CLEAR  ( buffer bit-count i -- i' )
    BEGIN 2DUP > WHILE
        DUP 7 AND 0= IF 2 PICK OVER 3 RSHIFT + C@ 0xFF = ELSE FALSE THEN
        IF
            2DUP - 8 MIN +
        ELSE
            2 PICK OVER _BITSET-RAW@ 0= IF NIP NIP EXIT THEN
            1+
        THEN
    REPEAT
    DROP NIP ;

\ Lowest set bit in [I, LIMIT), or LIMIT when every bit there is clear.
: _BITSET-CLEAR-END  ( buffer limit i -- end )
    BEGIN 2DUP > WHILE
        DUP 7 AND 0= IF 2 PICK OVER 3 RSHIFT + C@ 0= ELSE FALSE THEN
        IF
            2DUP - 8 MIN +
        ELSE
            2 PICK OVER _BITSET-RAW@ IF NIP NIP EXIT THEN
            1+
        THEN
    REPEAT
    DROP NIP ;

\ The lowest bit at or after FIRST that starts COUNT consecutive clear bits,
\ all below BIT-COUNT.  The view and FIRST are checked once, as
\ BITSET-FIND-CLEAR? checks them, before any byte is read.  A zero COUNT
\ finds the empty run at FIRST; a negative COUNT is invalid.
: BITSET-FIND-CLEAR-RUN?  ( buffer bit-count first count -- bit found? valid? )
    DUP 0< IF 2DROP 2DROP 0 FALSE FALSE EXIT THEN
    >R
    2 PICK 2 PICK 2 PICK 0 _BITSET-RANGE-VALID? 0= IF
        R> DROP 2DROP DROP 0 FALSE FALSE EXIT
    THEN
    R@ 0= IF R> DROP NIP NIP TRUE TRUE EXIT THEN
    BEGIN
        >R 2DUP R> _BITSET-NEXT-CLEAR          ( buffer bit-count c )
        2DUP > WHILE
        \ The limit is c plus the smaller of COUNT and the bits left, so
        \ the sum c + COUNT, which could pass the largest cell, is never
        \ formed.
        2DUP - R@ MIN OVER +                    ( buffer bit-count c limit )
        3 PICK SWAP 2 PICK _BITSET-CLEAR-END    ( buffer bit-count c end )
        2DUP SWAP - R@ < 0= IF
            DROP NIP NIP R> DROP TRUE TRUE EXIT
        THEN
        \ A shorter run ends at a set bit, and the search resumes past
        \ it; a run that reached BIT-COUNT leaves nothing after it.
        NIP 2DUP > IF 1+ THEN
    REPEAT
    R> DROP 2DROP DROP 0 FALSE TRUE ;

\ The lowest clear bit at or after FIRST and the length of the clear run
\ that starts there, capped at MAX.  An allocator takes such a run when it
\ is long enough and otherwise continues its search past the run.  The view
\ and FIRST are checked once, before any byte is read.  A negative MAX is
\ invalid; a zero MAX asks for nothing and finds nothing.
: BITSET-CLEAR-RUN?  ( buffer bit-count first max -- bit length found? valid? )
    DUP 0< IF 2DROP 2DROP 0 0 FALSE FALSE EXIT THEN
    >R
    2 PICK 2 PICK 2 PICK 0 _BITSET-RANGE-VALID? 0= IF
        R> DROP 2DROP DROP 0 0 FALSE FALSE EXIT
    THEN
    R@ 0= IF R> DROP 2DROP DROP 0 0 FALSE TRUE EXIT THEN
    >R 2DUP R> _BITSET-NEXT-CLEAR              ( buffer bit-count c )
    2DUP > 0= IF R> DROP 2DROP DROP 0 0 FALSE TRUE EXIT THEN
    2DUP - R> MIN OVER +                        ( buffer bit-count c limit )
    3 PICK SWAP 2 PICK _BITSET-CLEAR-END        ( buffer bit-count c end )
    OVER - 2SWAP 2DROP TRUE TRUE ;
