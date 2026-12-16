\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  vfs-practice-manifest.f - The two slots of a Practice's manifest
\ =====================================================================
\  A Practice keeps its manifest record (runtime/practice-manifest.f) in
\  two files in the place that holds its head: /practice-manifest-a.bin
\  and /practice-manifest-b.bin.  The head names the accepted record by
\  the SHA3-256 digest of its bytes (PHEAD.MANIFEST-ROOT).  The store is
\  a store of runtime/vfs-practice-record.f bound to the manifest's kind.
\ =====================================================================

PROVIDED akashic-runtime-pmanvfs

REQUIRE practice-manifest.f
REQUIRE vfs-practice-record.f

: _PMANVFS-PATH  ( slot -- a u )
    IF S" /practice-manifest-b.bin" ELSE S" /practice-manifest-a.bin" THEN ;

CREATE _PMANVFS-KIND PRK-SIZE ALLOT
' _PMANVFS-PATH 0x31304D50504B41 PMAN-HEADER-SIZE ' PMAN-VALID? ' PMAN-SIZE@
    _PMANVFS-KIND PRK-INIT            \ envelope magic "AKPPM01"

\ Keeps the manifest's slots in PLACE, the place that holds the head, in
\ STORE, a store of PRECVFS-SIZE bytes; PRECVFS-LOAD, PRECVFS-SAVE,
\ PRECVFS-RECORD and PRECVFS-CLOSE work it.
: PMANVFS-INIT  ( place store -- status ) _PMANVFS-KIND -ROT PRECVFS-INIT ;
