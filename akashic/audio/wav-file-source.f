\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Own one WAV reader and its open file on a mounted volume. Any word
\ accepting a WAV reader can borrow the result until WAV-VFS-CLOSE.
REQUIRE wav-source.f
REQUIRE ../media/vfs-source.f
PROVIDED akashic-audio-wav-file-source

: _WVF-SOURCE ( reader -- source ) WAV-READER-SIZE + ;
: WAV-VFS-CLOSE ( reader|0 -- )
    ?DUP IF DUP _WVF-SOURCE MEDSRC-RELEASE FREE THEN ;
: _WVF-OPEN ( path n vfs clock reader -- )
    >R >R 2R@ DROP _WVF-SOURCE MEDSRC-VFS-OPEN THROW R> R@ _WVF-SOURCE SWAP R> WAV-SOURCE-OPEN THROW ;
: WAV-VFS-OPEN ( path n vfs clock -- reader|0 ior )
    WAV-READER-SIZE MEDSRC-VFS-SIZE + ALLOCATE ?DUP IF >R DROP 2DROP 2DROP 0 R> EXIT THEN
    DUP >R WAV-READER-SIZE MEDSRC-VFS-SIZE + 0 FILL R@ ['] _WVF-OPEN CATCH ?DUP IF
        >R DROP 2DROP 2DROP R> R> WAV-VFS-CLOSE 0 SWAP EXIT THEN R> 0 ;
