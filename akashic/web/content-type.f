\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ content-type.f - the media type a server sends for a file's name
\ =====================================================================
\ WEB-CONTENT-TYPE gives the Content-Type a server sends for a file by its
\ name's extension, compared without regard to case: text formats in
\ UTF-8, the feed formats by their registered types, pictures, PDF and
\ fonts, and application/octet-stream for any other name.  It reads the
\ name and keeps no state.
\ =====================================================================

PROVIDED akashic-web-content-type

REQUIRE ../utils/string.f

\ The extension of NAME, after its last dot in its last segment, or an
\ empty span.
: WEB-NAME-EXTENSION  ( name-a name-u -- ext-a ext-u )
    DUP BEGIN
        DUP 0= IF DROP + 0 EXIT THEN
        1- 2 PICK OVER + C@
        DUP [CHAR] / = IF DROP DROP + 0 EXIT THEN
        [CHAR] . =
    UNTIL
    1+ ROT OVER + -ROT - ;

: _WCT-IS?  ( ext-a ext-u text-a text-u -- ext-a ext-u flag )
    2OVER STR-STRI= ;

\ The Content-Type for a file named NAME.
: WEB-CONTENT-TYPE  ( name-a name-u -- type-a type-u )
    WEB-NAME-EXTENSION
    S" html" _WCT-IS? >R S" htm" _WCT-IS? R> OR IF
        2DROP S" text/html; charset=utf-8" EXIT
    THEN
    S" css" _WCT-IS? IF 2DROP S" text/css; charset=utf-8" EXIT THEN
    S" js" _WCT-IS? >R S" mjs" _WCT-IS? R> OR IF
        2DROP S" text/javascript; charset=utf-8" EXIT
    THEN
    S" txt" _WCT-IS? IF 2DROP S" text/plain; charset=utf-8" EXIT THEN
    S" md" _WCT-IS? IF 2DROP S" text/markdown; charset=utf-8" EXIT THEN
    S" json" _WCT-IS? IF 2DROP S" application/json" EXIT THEN
    S" atom" _WCT-IS? IF 2DROP S" application/atom+xml" EXIT THEN
    S" rss" _WCT-IS? IF 2DROP S" application/rss+xml" EXIT THEN
    S" xml" _WCT-IS? IF 2DROP S" application/xml" EXIT THEN
    S" svg" _WCT-IS? IF 2DROP S" image/svg+xml" EXIT THEN
    S" png" _WCT-IS? IF 2DROP S" image/png" EXIT THEN
    S" jpg" _WCT-IS? >R S" jpeg" _WCT-IS? R> OR IF
        2DROP S" image/jpeg" EXIT
    THEN
    S" gif" _WCT-IS? IF 2DROP S" image/gif" EXIT THEN
    S" webp" _WCT-IS? IF 2DROP S" image/webp" EXIT THEN
    S" ico" _WCT-IS? IF 2DROP S" image/vnd.microsoft.icon" EXIT THEN
    S" pdf" _WCT-IS? IF 2DROP S" application/pdf" EXIT THEN
    S" woff2" _WCT-IS? IF 2DROP S" font/woff2" EXIT THEN
    2DROP S" application/octet-stream" ;
