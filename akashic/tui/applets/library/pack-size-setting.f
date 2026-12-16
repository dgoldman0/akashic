\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  pack-size-setting.f - the Library's pack size from the system settings
\ =====================================================================
\  Megapad-64 / KDOS Forth      Prefix: LIBRARY-PACK-SIZE-
\
\  Desk's system settings may set the size in bytes the Library cuts its
\  packs at, [desk.library] pack-size-bytes in system.toml.  Desk's
\  settings reader (tui/desk-system-settings.f) reads it as Desk starts,
\  Desk's composition (tui/desk-apt1.f) puts it here, and the Library's
\  controller gives it to its repository before each open.  0 leaves the
\  size to the Library (LIBPA-PACK-POLICY).
\ =====================================================================

PROVIDED akashic-library-pack-size-setting

\ LIBRARY-PACK-SIZE-SETTING ( -- addr )
\   The pack size the system settings ask for, in bytes, or 0.
VARIABLE LIBRARY-PACK-SIZE-SETTING
0 LIBRARY-PACK-SIZE-SETTING !
