\ Headless Date objects use the guest wall clock and UTC calendar.
PROVIDED akashic-js-date
REQUIRE wrappers.f
REQUIRE ../utils/datetime.f

: _JS-DATE-CTOR  ( ctx -- ctor )
    DUP _JS-DCTOR @ ?DUP IF NIP EXIT THEN
    >R _JS-FN-DATE 7 S" Date" R@ _JS-NATIVE-FUNCTION
    JS-OBJECT R@ _JS-PLAIN R@ _JS-LINK-PROTO
    DUP _JS-FN-DATE-VALUE 0 S" valueOf" R@ _JS-NATIVE-METHOD
    DUP _JS-FN-DATE-VALUE 0 S" getTime" R@ _JS-NATIVE-METHOD
    DUP _JS-FN-DATE-TEXT 0 S" toString" R@ _JS-NATIVE-METHOD
    _JS-FN-DATE-PRIM 1 S" [Symbol.toPrimitive]" R@ _JS-NATIVE-FUNCTION
    R@ _JS-TO-PRIM-KEY ROT TRUE R@ _JS-READONLY-PROP DUP R> _JS-DCTOR ! ;
: _JS-DATE-VALUE  ( object -- number )
    DUP _JS-TAG JS-OBJECT <> IF JS-E-TYPE THROW THEN _JS-B @ DUP 0= IF JS-E-TYPE THROW THEN ;
: _JS-TIME-CLIP  ( bits -- bits' )
    DUP 0x7FFFFFFFFFFFFFFF AND 8640000000000000 S>F64 SWAP F64< OVER _JS-NAN? OR
    IF DROP _JS-QNAN ELSE F64>S S>F64 THEN ;
: _JS-FLOOR/MOD  ( n divisor -- remainder quotient )
    DUP >R /MOD OVER 0< IF 1- SWAP R@ + SWAP THEN R> DROP ;
: _JS-DATE-YMD  ( days -- year month day )
    146097 _JS-FLOOR/MOD 400 * >R _DT-DAYS>YMD ROT R> + -ROT ;
: _JS-DATE-COPY  ( dst addr bytes -- dst' )
    2 PICK OVER + >R ROT SWAP CMOVE R> ;
: _JS-DATE-CHAR  ( dst char -- dst' )  OVER C! 1+ ;
: _JS-DATE-DIGITS  ( dst unsigned min-width -- dst' )
    OVER 1 SWAP BEGIN DUP 10 >= WHILE 10 / SWAP 1+ SWAP REPEAT DROP MAX
    ROT OVER + DUP >R SWAP 0 ?DO SWAP 10 /MOD ROT 1- ROT [CHAR] 0 + OVER C! LOOP
    2DROP R> ;
: _JS-DATE-2  ( dst n -- dst' )  2 _JS-DATE-DIGITS ;
: _JS-DATE-ABBR  ( dst index table -- dst' )
    SWAP 3 * + 3 _JS-DATE-COPY BL _JS-DATE-CHAR ;
: _JS-DATE-CALENDAR  ( dst days -- dst' )
    2DUP 4 + 7 _JS-FLOOR/MOD DROP S" SunMonTueWedThuFriSat" DROP _JS-DATE-ABBR
    ROT DROP SWAP _JS-DATE-YMD ( dst year month day )
    >R 1- ROT SWAP S" JanFebMarAprMayJunJulAugSepOctNovDec" DROP _JS-DATE-ABBR
    R> _JS-DATE-2 BL _JS-DATE-CHAR SWAP DUP 0< IF SWAP [CHAR] - _JS-DATE-CHAR SWAP NEGATE THEN
    4 _JS-DATE-DIGITS BL _JS-DATE-CHAR ;
: _JS-DATE-TEXT  ( number ctx -- string )
    >R _JS-DATA @ DUP _JS-NAN? IF DROP S" Invalid Date" R> _JS-COPY-NAME EXIT THEN
    F64>S 86400000 _JS-FLOOR/MOD
    72 _JS-LINK R@ _JS-ALLOC _JS-HEADER + DUP >R SWAP _JS-DATE-CALENDAR
    SWAP 1000 / 3600 /MOD ROT SWAP _JS-DATE-2 [CHAR] : _JS-DATE-CHAR
    SWAP 60 /MOD ROT SWAP _JS-DATE-2 [CHAR] : _JS-DATE-CHAR SWAP _JS-DATE-2
    S"  GMT+0000 (Coordinated Universal Time)" _JS-DATE-COPY R> TUCK - R> _JS-COPY-NAME ;
