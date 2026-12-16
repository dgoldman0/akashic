\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  vfs-practice-binding.f - The two slots of a Practice's bindings
\ =====================================================================
\  A Practice keeps its binding record (runtime/practice-binding.f) in
\  two files in the place that holds its head: /practice-bindings-a.bin
\  and /practice-bindings-b.bin.  The head names the accepted record by
\  the SHA3-256 digest of its bytes (PHEAD.BINDING-ROOT); a head whose
\  binding root is zero names none and binds nothing.  The store is a
\  store of runtime/vfs-practice-record.f bound to the binding record's
\  kind.
\ =====================================================================

PROVIDED akashic-runtime-pbndvfs

REQUIRE practice-binding.f
REQUIRE vfs-practice-record.f

: _PBNDVFS-PATH  ( slot -- a u )
    IF S" /practice-bindings-b.bin" ELSE S" /practice-bindings-a.bin" THEN ;

CREATE _PBNDVFS-KIND PRK-SIZE ALLOT
' _PBNDVFS-PATH 0x31304250504B41 PBND-HEADER-SIZE ' PBND-VALID? ' PBND-SIZE@
    _PBNDVFS-KIND PRK-INIT            \ envelope magic "AKPPB01"

\ Keeps the binding record's slots in PLACE, the place that holds the
\ head, in STORE, a store of PRECVFS-SIZE bytes; PRECVFS-LOAD,
\ PRECVFS-SAVE, PRECVFS-RECORD and PRECVFS-CLOSE work it.
: PBNDVFS-INIT  ( place store -- status ) _PBNDVFS-KIND -ROT PRECVFS-INIT ;
