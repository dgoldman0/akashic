\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  vfs-practice-policy.f - The two slots of a Practice's policy
\ =====================================================================
\  A Practice keeps its policy record (runtime/practice-policy.f) in two
\  files in the place that holds its head: /practice-policy-a.bin and
\  /practice-policy-b.bin.  The head names the accepted record by the
\  SHA3-256 digest of its bytes (PHEAD.GRANT-ROOT).  The store is a store
\  of runtime/vfs-practice-record.f bound to the policy's kind, which
\  says how a slot is read, checked against the pin and written.
\ =====================================================================

PROVIDED akashic-runtime-ppolvfs

REQUIRE practice-policy.f
REQUIRE vfs-practice-record.f

: _PPOLVFS-PATH  ( slot -- a u )
    IF S" /practice-policy-b.bin" ELSE S" /practice-policy-a.bin" THEN ;

CREATE _PPOLVFS-KIND PRK-SIZE ALLOT
' _PPOLVFS-PATH 0x31305350504B41 PPOL-HEADER-SIZE ' PPOL-VALID? ' PPOL-SIZE@
    _PPOLVFS-KIND PRK-INIT            \ envelope magic "AKPPS01"

\ Keeps the policy's slots in PLACE, the place that holds the head, in
\ STORE, a store of PRECVFS-SIZE bytes; PRECVFS-LOAD, PRECVFS-SAVE,
\ PRECVFS-RECORD and PRECVFS-CLOSE work it.
: PPOLVFS-INIT  ( place store -- status ) _PPOLVFS-KIND -ROT PRECVFS-INIT ;
