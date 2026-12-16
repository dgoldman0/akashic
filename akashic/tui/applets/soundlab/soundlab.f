\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  soundlab.f - Signal renderer, analyzer, playback, and WAV workbench
\ =====================================================================
\  Sound Lab renders a bounded mono FP16 signal, analyzes the exact PCM,
\  visualizes it in the TUI, atomically publishes /soundlab.wav, and can
\  submit the current render through Akashic's public AudioOut boundary.
\
\  Entry: SOUNDLAB-ENTRY ( desc -- )  for Desk
\         SOUNDLAB-RUN   ( -- )       standalone
\ =====================================================================

PROVIDED akashic-tui-soundlab

REQUIRE ../../widgets/prompt.f
REQUIRE ../../widgets/dialog.f
REQUIRE ../../widgets/data-graphics.f
REQUIRE ../../widgets/field.f
REQUIRE ../../app-desc.f
REQUIRE ../../app-shell.f
REQUIRE ../../uidl-tui.f
REQUIRE ../../draw.f
REQUIRE ../../region.f
REQUIRE ../../keys.f
REQUIRE ../../widget.f
REQUIRE ../../../utils/fs/vfs.f
REQUIRE ../../../utils/fs/vfs-replace.f
REQUIRE ../../../utils/fs/place-replace.f
REQUIRE ../../../utils/string.f
REQUIRE ../../../runtime/state-layout.f
REQUIRE ../../../interop/capability.f
REQUIRE ../../../interop/endpoint.f
REQUIRE ../../../interop/intent.f
REQUIRE ../../../interop/resource.f
REQUIRE ../../../interop/place-resource.f
REQUIRE ../../../audio/osc.f
REQUIRE ../../../audio/pcm-fp16.f
REQUIRE ../../../audio/wav.f
REQUIRE ../../../audio/analysis/metrics.f
REQUIRE ../../../audio/analysis/spectral.f
REQUIRE ../../../audio/output.f

\ ---------------------------------------------------------------------
\ Bounded signal contract
\ ---------------------------------------------------------------------

8000 CONSTANT _SL-RATE
40   CONSTANT _SL-FREQ-MIN
2000 CONSTANT _SL-FREQ-MAX
100  CONSTANT _SL-DURATION-MIN
2000 CONSTANT _SL-DURATION-MAX
0    CONSTANT _SL-AMP-MIN
100  CONSTANT _SL-AMP-MAX
16000 CONSTANT _SL-MAX-FRAMES
32044 CONSTANT _SL-WAV-CAP       \ 44-byte header + 16,000 mono s16 frames
5000 CONSTANT _SL-PLAY-TIMEOUT-MS
768  CONSTANT _SL-SUMMARY-CAP
64   CONSTANT _SL-PROMPT-CAP

\ The base graph has eight READOUTs, two METERs and three STATUS objects.
\ A visible rendered waveform adds one SERIES containing every PCM frame
\ and one WAVEFORM, and a panel with room for the frequency landmarks adds
\ their line and its two marks as POLYLINEs.  Two immutable banks and fixed
\ conversion scratch are caller-owned; graph rebuilding never allocates a
\ new sample buffer.
1960 CONSTANT _SL-DGRAPH-BASE-BYTES
2 UDG-POLYLINE-RECORD-BYTES 3 * CONSTANT _SL-DGRAPH-LANDMARK-BYTES
_SL-MAX-FRAMES 8 * CONSTANT _SL-DGRAPH-SAMPLE-BYTES
_SL-DGRAPH-BASE-BYTES UDG-SERIES-HEADER-SIZE + UDG-WAVEFORM-RECORD-SIZE +
    _SL-DGRAPH-SAMPLE-BYTES + _SL-DGRAPH-LANDMARK-BYTES +
    CONSTANT _SL-DGRAPH-CAP
   1 CONSTANT _SL-DGRAPH-ROOT-KEY
  13 CONSTANT _SL-DGRAPH-OBJECT-COUNT

0xEEEEEEFF CONSTANT _SL-DG-TEXT
0x00000000 CONSTANT _SL-DG-TRANSPARENT
0x3A3A3AFF CONSTANT _SL-DG-TRACK
0x5FAF5FFF CONSTANT _SL-DG-PEAK
0x00AFAFFF CONSTANT _SL-DG-RMS
0x666666FF CONSTANT _SL-DG-INACTIVE
0xFFFF00FF CONSTANT _SL-DG-DEVICE
0x5FD7FFFF CONSTANT _SL-DG-TRACE
\ The landmark line and its marks: the pitch mark takes the trace's color
\ and the centroid's the color its letter always had.
0x808080FF CONSTANT _SL-DG-LANDMARK-LINE
0x5FD7FFFF CONSTANT _SL-DG-PITCH-MARK
0xFFD700FF CONSTANT _SL-DG-CENTROID-MARK
0x20000000 CONSTANT _SL-DG-LANDMARK-STROKE
\ The landmark points, a line across one row and a mark down one cell,
\ are the same for every panel.
CREATE _SL-LANDMARK-SPACE 64 7 + ALLOT
: _SL-LANDMARK-POINTS  ( -- a ) _SL-LANDMARK-SPACE 7 + -8 AND ;
0x4E4E4EFF CONSTANT _SL-DG-ZERO

-1 CONSTANT _SL-PLAY-S-NEVER

0 CONSTANT _SL-PM-NONE
1 CONSTANT _SL-PM-FREQUENCY
2 CONSTANT _SL-PM-AMPLITUDE
3 CONSTANT _SL-PM-DURATION

0 CONSTANT _SL-SEL-SHAPE
1 CONSTANT _SL-SEL-FREQUENCY
2 CONSTANT _SL-SEL-AMPLITUDE
3 CONSTANT _SL-SEL-DURATION
4 CONSTANT _SL-SEL-COUNT

\ Largest field is Waveform: header, eight-byte outer label, and five
\ choice records with labels of at most eight bytes.  All four fields use
\ this caller-owned stride in two immutable binding banks.
UFLD-HEADER-SIZE 8 + UFLD-CHOICE-HEADER-SIZE 8 + 5 * +
    CONSTANT _SL-FIELD-MODEL-CAP
_SL-FIELD-MODEL-CAP _SL-SEL-COUNT * CONSTANT _SL-FIELD-BANK-CAP

\ ---------------------------------------------------------------------
\ Per-instance state
\ ---------------------------------------------------------------------

VARIABLE _SL-CURRENT-STATE
VARIABLE _SL-CURRENT-INSTANCE
0 _SL-CURRENT-STATE !
0 _SL-CURRENT-INSTANCE !
CMP-LAYOUT-BEGIN

_SL-CURRENT-STATE CMP-CELL: _SL-E-BODY
_SL-CURRENT-STATE CMP-CELL: _SL-E-SBAR
_SL-CURRENT-STATE CMP-CELL: _SL-E-SBAR-SIGNAL
_SL-CURRENT-STATE CMP-CELL: _SL-E-SBAR-STATE
_SL-CURRENT-STATE CMP-CELL: _SL-E-SBAR-PLAYBACK

_SL-CURRENT-STATE 40 CMP-FIELD: _SL-PANEL
_SL-CURRENT-STATE CMP-CELL: _SL-PANEL-RGN
_SL-CURRENT-STATE CMP-CELL: _SL-DGRAPH-WIDGET
_SL-CURRENT-STATE CMP-CELL: _SL-DGRAPH-ACTIVE-A
_SL-CURRENT-STATE CMP-CELL: _SL-DGRAPH-ACTIVE-U
_SL-CURRENT-STATE _SL-DGRAPH-CAP CMP-FIELD: _SL-DGRAPH-BANK-A
_SL-CURRENT-STATE _SL-DGRAPH-CAP CMP-FIELD: _SL-DGRAPH-BANK-B
_SL-CURRENT-STATE _SL-DGRAPH-SAMPLE-BYTES CMP-FIELD: _SL-DGRAPH-SAMPLES
_SL-CURRENT-STATE UDG-BUILDER-SIZE CMP-FIELD: _SL-DGRAPH-BUILDER
_SL-CURRENT-STATE UDG-SUMMARY-SIZE CMP-FIELD: _SL-DGRAPH-SUMMARY
_SL-CURRENT-STATE CMP-CELL: _SL-DGRAPH-BOUND-H
_SL-CURRENT-STATE CMP-CELL: _SL-DGRAPH-BOUND-W
_SL-CURRENT-STATE CMP-CELL: _SL-DGRAPH-OWNED-ACTIVE
_SL-CURRENT-STATE CMP-CELL: _SL-DGRAPH-AUDIO-PRESENT
_SL-CURRENT-STATE CMP-CELL: _SL-STATUS-SINK
_SL-CURRENT-STATE CMP-CELL: _SL-PROMPT
_SL-CURRENT-STATE CMP-CELL: _SL-PROMPT-RGN
_SL-CURRENT-STATE CMP-CELL: _SL-PROMPT-MODE
_SL-CURRENT-STATE _SL-PROMPT-CAP CMP-FIELD: _SL-PROMPT-BUF

_SL-CURRENT-STATE CMP-CELL: _SL-SHAPE
_SL-CURRENT-STATE CMP-CELL: _SL-FREQUENCY
_SL-CURRENT-STATE CMP-CELL: _SL-AMPLITUDE
_SL-CURRENT-STATE CMP-CELL: _SL-DURATION
_SL-CURRENT-STATE CMP-CELL: _SL-SELECTED
_SL-CURRENT-STATE 32 CMP-FIELD: _SL-FIELD-WIDGETS
_SL-CURRENT-STATE 32 CMP-FIELD: _SL-FIELD-REGIONS
_SL-CURRENT-STATE 32 CMP-FIELD: _SL-FIELD-BYTES
_SL-CURRENT-STATE CMP-CELL: _SL-FIELD-ACTIVE
_SL-CURRENT-STATE CMP-CELL: _SL-FIELD-READY
_SL-CURRENT-STATE CMP-CELL: _SL-FIELD-DIRTY
_SL-CURRENT-STATE CMP-CELL: _SL-FIELD-WIDTH
_SL-CURRENT-STATE CMP-CELL: _SL-FIELD-REVISION
_SL-CURRENT-STATE _SL-FIELD-BANK-CAP CMP-FIELD: _SL-FIELD-BANK-A
_SL-CURRENT-STATE _SL-FIELD-BANK-CAP CMP-FIELD: _SL-FIELD-BANK-B
_SL-CURRENT-STATE UFLD-BUILDER-SIZE CMP-FIELD: _SL-FIELD-BUILDER

_SL-CURRENT-STATE CMP-CELL: _SL-PCM
_SL-CURRENT-STATE CMP-CELL: _SL-RENDER-VALID
_SL-CURRENT-STATE CMP-CELL: _SL-UNSAVED
\ Set when the user agreed to discard the unsaved render and close, so the
\ close Sound Lab then asks for goes ahead.
_SL-CURRENT-STATE CMP-CELL: _SL-DISCARD-ARMED
_SL-CURRENT-STATE CMP-CELL: _SL-LAST-ERROR
_SL-CURRENT-STATE CMP-CELL: _SL-LAST-PLAY-STATUS
_SL-CURRENT-STATE CMP-CELL: _SL-LAST-PLAY-ERROR
_SL-CURRENT-STATE CMP-CELL: _SL-LAST-PLAY-GENERATION
_SL-CURRENT-STATE CMP-CELL: _SL-PLAY-GEN-BEFORE
_SL-CURRENT-STATE CMP-CELL: _SL-PLAY-OWNED
_SL-CURRENT-STATE CMP-CELL: _SL-OWNED-GENERATION

_SL-CURRENT-STATE CMP-CELL: _SL-M-PEAK
_SL-CURRENT-STATE CMP-CELL: _SL-M-PEAK-FRAME
_SL-CURRENT-STATE CMP-CELL: _SL-M-RMS
_SL-CURRENT-STATE CMP-CELL: _SL-M-DC
_SL-CURRENT-STATE CMP-CELL: _SL-M-ZC
_SL-CURRENT-STATE CMP-CELL: _SL-M-CLIPS
_SL-CURRENT-STATE CMP-CELL: _SL-M-PITCH
_SL-CURRENT-STATE CMP-CELL: _SL-M-CENTROID

_SL-CURRENT-STATE VREPL-SIZE CMP-FIELD: _SL-REPLACE
_SL-CURRENT-STATE CMP-CELL: _SL-OUTPUT-BLOCKED
_SL-CURRENT-STATE CMP-CELL: _SL-SAVED-ONCE
_SL-CURRENT-STATE CMP-CELL: _SL-WAV-BUF

_SL-CURRENT-STATE _SL-SUMMARY-CAP CMP-FIELD: _SL-SUMMARY-BUF
_SL-CURRENT-STATE CMP-CELL: _SL-SUMMARY-U
_SL-CURRENT-STATE 128 CMP-FIELD: _SL-STATUS-BUF
_SL-CURRENT-STATE CMP-CELL: _SL-STATUS-U

CMP-LAYOUT-SIZE CONSTANT _SL-STATE-SIZE

: _SL-ACTIVATE  ( instance -- )
    DUP _SL-CURRENT-INSTANCE !
    CINST-STATE _SL-CURRENT-STATE ! ;

\ ---------------------------------------------------------------------
\ Small bounded text builders
\ ---------------------------------------------------------------------

VARIABLE _SL-TA
VARIABLE _SL-TU
VARIABLE _SL-TN

: _SL-SUMMARY-RESET  ( -- ) 0 _SL-SUMMARY-U ! ;

: _SL-SUMMARY+  ( addr len -- )
    _SL-TU ! _SL-TA !
    _SL-SUMMARY-CAP _SL-SUMMARY-U @ - 0 MAX _SL-TU @ MIN _SL-TN !
    _SL-TA @ _SL-SUMMARY-BUF _SL-SUMMARY-U @ + _SL-TN @ CMOVE
    _SL-TN @ _SL-SUMMARY-U +! ;

: _SL-SUMMARY-N  ( n -- ) NUM>STR _SL-SUMMARY+ ;
: _SL-SUMMARY-NL ( -- ) 10 _SL-SUMMARY-BUF _SL-SUMMARY-U @ + C! 1 _SL-SUMMARY-U +! ;

\ ---------------------------------------------------------------------
\ Parameter and state descriptions
\ ---------------------------------------------------------------------

: _SL-SHAPE-NAME  ( shape -- addr len )
    CASE
        OSC-SINE OF S" sine" ENDOF
        OSC-SQUARE OF S" square" ENDOF
        OSC-SAW OF S" saw" ENDOF
        OSC-TRI OF S" triangle" ENDOF
        OSC-PULSE OF S" pulse" ENDOF
        S" unknown" ROT
    ENDCASE ;

: _SL-SHAPE-FROM-NAME  ( addr len -- shape flag )
    2DUP S" sine" STR-STR= IF 2DROP OSC-SINE -1 EXIT THEN
    2DUP S" square" STR-STR= IF 2DROP OSC-SQUARE -1 EXIT THEN
    2DUP S" saw" STR-STR= IF 2DROP OSC-SAW -1 EXIT THEN
    2DUP S" triangle" STR-STR= IF 2DROP OSC-TRI -1 EXIT THEN
    S" pulse" STR-STR= IF OSC-PULSE -1 ELSE 0 0 THEN ;

: _SL-FP16-PERCENT  ( fp16 -- n )
    100 INT>FP16 FP16-MUL FP16>INT ;

: _SL-FP16-PERMILLE  ( fp16 -- n )
    1000 INT>FP16 FP16-MUL FP16>INT ;

: _SL-AUDIO-DEVICE-NAME  ( -- addr len )
    AUDIO-OUT-PRESENT? 0= IF S" absent" EXIT THEN
    AUDIO-OUT-SINK? IF
        S" audible-sink"
    ELSE
        S" deterministic-capture-only"
    THEN ;

: _SL-PLAY-STATUS-NAME  ( status -- addr len )
    DUP _SL-PLAY-S-NEVER = IF DROP S" never" EXIT THEN
    CASE
        AUDIO-OUT-S-OK OF S" ok" ENDOF
        AUDIO-OUT-S-ABSENT OF S" absent" ENDOF
        AUDIO-OUT-S-INVALID OF S" invalid" ENDOF
        AUDIO-OUT-S-TOO-LARGE OF S" too-large" ENDOF
        AUDIO-OUT-S-BUSY OF S" busy" ENDOF
        AUDIO-OUT-S-ALLOC OF S" allocation-failed" ENDOF
        AUDIO-OUT-S-DEVICE OF S" device-failed" ENDOF
        AUDIO-OUT-S-TIMEOUT OF S" timeout" ENDOF
        AUDIO-OUT-S-UNSUPPORTED OF S" unsupported" ENDOF
        AUDIO-OUT-S-IO OF S" io-failed" ENDOF
        AUDIO-OUT-S-CORE OF S" core-rejected" ENDOF
        S" unknown" ROT
    ENDCASE ;

: _SL-PLAY-ERROR-TEXT  ( status -- addr len )
    CASE
        AUDIO-OUT-S-ABSENT OF S" Audio output device is absent" ENDOF
        AUDIO-OUT-S-INVALID OF S" Current render is invalid for audio output" ENDOF
        AUDIO-OUT-S-TOO-LARGE OF S" Current render exceeds the audio output limit" ENDOF
        AUDIO-OUT-S-BUSY OF S" Audio output is busy" ENDOF
        AUDIO-OUT-S-ALLOC OF S" Audio output could not allocate staging memory" ENDOF
        AUDIO-OUT-S-DEVICE OF
            S" Audio device failed; inspect playback status for its error code"
        ENDOF
        AUDIO-OUT-S-TIMEOUT OF S" Audio output timed out and was stopped" ENDOF
        AUDIO-OUT-S-UNSUPPORTED OF S" Audio device cannot capture PCM16" ENDOF
        AUDIO-OUT-S-IO OF S" Audio output I/O failed" ENDOF
        AUDIO-OUT-S-CORE OF S" Audio output mutation requires the owner core" ENDOF
        S" Audio output request failed" ROT
    ENDCASE ;

: _SL-OWNED-ACTIVE?  ( -- flag )
    _SL-PLAY-OWNED @ 0= IF 0 EXIT THEN
    AUDIO-OUT-PLAYING? 0= IF 0 EXIT THEN
    AUDIO-OUT-GENERATION _SL-OWNED-GENERATION @ = ;

: _SL-BUILD-SUMMARY  ( -- )
    _SL-SUMMARY-RESET
    S" shape=" _SL-SUMMARY+ _SL-SHAPE @ _SL-SHAPE-NAME _SL-SUMMARY+ _SL-SUMMARY-NL
    S" frequency_hz=" _SL-SUMMARY+ _SL-FREQUENCY @ _SL-SUMMARY-N _SL-SUMMARY-NL
    S" amplitude_percent=" _SL-SUMMARY+ _SL-AMPLITUDE @ _SL-SUMMARY-N _SL-SUMMARY-NL
    S" duration_ms=" _SL-SUMMARY+ _SL-DURATION @ _SL-SUMMARY-N _SL-SUMMARY-NL
    S" sample_rate_hz=" _SL-SUMMARY+ _SL-RATE _SL-SUMMARY-N _SL-SUMMARY-NL
    S" render=" _SL-SUMMARY+
    _SL-LAST-ERROR @ IF
        S" failed" _SL-SUMMARY+
    ELSE _SL-RENDER-VALID @ IF
        S" ready" _SL-SUMMARY+
    ELSE _SL-PCM @ IF
        S" stale" _SL-SUMMARY+
    ELSE
        S" absent" _SL-SUMMARY+
    THEN THEN THEN _SL-SUMMARY-NL
    S" unsaved_render=" _SL-SUMMARY+
    _SL-UNSAVED @ IF S" true" ELSE S" false" THEN _SL-SUMMARY+ _SL-SUMMARY-NL
    _SL-RENDER-VALID @ IF
        S" peak_percent=" _SL-SUMMARY+ _SL-M-PEAK @ _SL-FP16-PERCENT _SL-SUMMARY-N _SL-SUMMARY-NL
        S" peak_frame=" _SL-SUMMARY+ _SL-M-PEAK-FRAME @ _SL-SUMMARY-N _SL-SUMMARY-NL
        S" rms_percent=" _SL-SUMMARY+ _SL-M-RMS @ _SL-FP16-PERCENT _SL-SUMMARY-N _SL-SUMMARY-NL
        S" dc_permille=" _SL-SUMMARY+ _SL-M-DC @ _SL-FP16-PERMILLE _SL-SUMMARY-N _SL-SUMMARY-NL
        S" zero_crossings=" _SL-SUMMARY+ _SL-M-ZC @ _SL-SUMMARY-N _SL-SUMMARY-NL
        S" clipped_samples=" _SL-SUMMARY+ _SL-M-CLIPS @ _SL-SUMMARY-N _SL-SUMMARY-NL
        S" pitch_estimate_hz=" _SL-SUMMARY+ _SL-M-PITCH @ FP16>INT _SL-SUMMARY-N _SL-SUMMARY-NL
        S" spectral_centroid_hz=" _SL-SUMMARY+ _SL-M-CENTROID @ FP16>INT _SL-SUMMARY-N _SL-SUMMARY-NL
    THEN
    S" audio_device=" _SL-SUMMARY+ _SL-AUDIO-DEVICE-NAME _SL-SUMMARY+ _SL-SUMMARY-NL
    S" audio_status_bits=" _SL-SUMMARY+ AUDIO-OUT-STATUS _SL-SUMMARY-N _SL-SUMMARY-NL
    S" audio_generation=" _SL-SUMMARY+ AUDIO-OUT-GENERATION _SL-SUMMARY-N _SL-SUMMARY-NL
    S" last_play_status=" _SL-SUMMARY+
    _SL-LAST-PLAY-STATUS @ _SL-PLAY-STATUS-NAME _SL-SUMMARY+ _SL-SUMMARY-NL
    S" last_play_generation=" _SL-SUMMARY+
    _SL-LAST-PLAY-GENERATION @ _SL-SUMMARY-N _SL-SUMMARY-NL
    S" last_play_device_error=" _SL-SUMMARY+
    _SL-LAST-PLAY-ERROR @ _SL-SUMMARY-N _SL-SUMMARY-NL
    S" owned_active_voice=" _SL-SUMMARY+
    _SL-OWNED-ACTIVE? IF S" true" ELSE S" false" THEN
    _SL-SUMMARY+ _SL-SUMMARY-NL
    S" output=" _SL-SUMMARY+
    _SL-CURRENT-INSTANCE @ CINST-HOME ?DUP IF
        IRES-VFS-PREFIX$ _SL-SUMMARY+ PLACE-NAME _SL-SUMMARY+
        S" /soundlab.wav" _SL-SUMMARY+
    THEN ;

\ ---------------------------------------------------------------------
\ Status and invalidation
\ ---------------------------------------------------------------------

: _SL-STATUS-RESET  ( -- ) 0 _SL-STATUS-U ! ;

: _SL-STATUS+  ( addr len -- )
    _SL-TU ! _SL-TA !
    128 _SL-STATUS-U @ - 0 MAX _SL-TU @ MIN _SL-TN !
    _SL-TA @ _SL-STATUS-BUF _SL-STATUS-U @ + _SL-TN @ CMOVE
    _SL-TN @ _SL-STATUS-U +! ;

: _SL-STATUS-N  ( n -- ) NUM>STR _SL-STATUS+ ;

: _SL-UPDATE-STATUS  ( -- )
    _SL-E-SBAR-SIGNAL @ ?DUP IF
        _SL-STATUS-RESET
        _SL-SHAPE @ _SL-SHAPE-NAME _SL-STATUS+
        S"  " _SL-STATUS+ _SL-FREQUENCY @ _SL-STATUS-N S" Hz  " _SL-STATUS+
        _SL-AMPLITUDE @ _SL-STATUS-N S" %  " _SL-STATUS+
        _SL-DURATION @ _SL-STATUS-N S" ms" _SL-STATUS+
        S" text" _SL-STATUS-BUF _SL-STATUS-U @ UTUI-SET-ATTR
    THEN
    _SL-E-SBAR-STATE @ ?DUP IF
        _SL-OUTPUT-BLOCKED @ IF
            S" Output recovery blocked"
        ELSE _SL-LAST-ERROR @ IF
            S" Render failed"
        ELSE _SL-RENDER-VALID @ 0= IF
            S" Render required"
        ELSE _SL-UNSAVED @ IF
            S" Rendered / unsaved"
        ELSE
            S" Rendered / saved"
        THEN THEN THEN THEN
        S" text" 2SWAP UTUI-SET-ATTR
    THEN
    AUDIO-OUT-SINK? _SL-STATUS-SINK !
    _SL-E-SBAR-PLAYBACK @ ?DUP IF
        AUDIO-OUT-PRESENT? 0= IF
            S" Audio absent"
        ELSE AUDIO-OUT-SINK? IF
            S" Audible sink"
        ELSE
            S" Capture only"
        THEN THEN
        S" text" 2SWAP UTUI-SET-ATTR
    THEN ;

DEFER _SL-DGRAPH-REBUILD-D
' NOOP IS _SL-DGRAPH-REBUILD-D

: _SL-INVALIDATE  ( -- )
    -1 _SL-FIELD-DIRTY !
    _SL-BUILD-SUMMARY
    _SL-PANEL WDG-DIRTY
    _SL-UPDATE-STATUS ;

: _SL-DGRAPH-INVALIDATE  ( -- )
    _SL-DGRAPH-REBUILD-D
    _SL-INVALIDATE ;

: _SL-PARAM-CHANGED  ( -- )
    \ Revision exhaustion leaves canonical publication unavailable until a
    \ new app instance; the independent ordinary fallback stays usable.
    _SL-FIELD-REVISION @ DUP IF 1+ THEN _SL-FIELD-REVISION !
    0 _SL-RENDER-VALID !
    0 _SL-LAST-ERROR !
    _SL-DGRAPH-INVALIDATE ;

\ ---------------------------------------------------------------------
\ Rendering and native analysis
\ ---------------------------------------------------------------------

VARIABLE _SL-R-CANDIDATE
VARIABLE _SL-R-OSC
VARIABLE _SL-R-DATA
VARIABLE _SL-R-AMP
VARIABLE _SL-R-PEAK
VARIABLE _SL-R-PEAK-FRAME
VARIABLE _SL-R-RMS
VARIABLE _SL-R-DC
VARIABLE _SL-R-ZC
VARIABLE _SL-R-CLIPS
VARIABLE _SL-R-PITCH
VARIABLE _SL-R-CENTROID

: _SL-RENDER-CLEANUP  ( -- )
    _SL-R-OSC @ ?DUP IF OSC-FREE 0 _SL-R-OSC ! THEN
    _SL-R-CANDIDATE @ ?DUP IF PCM-FREE 0 _SL-R-CANDIDATE ! THEN ;

: _SL-RENDER-BODY  ( -- )
    _SL-DURATION @ _SL-RATE * 1000 /
    DUP 1 MAX _SL-MAX-FRAMES MIN
    _SL-RATE 16 1 PCM-ALLOC DUP _SL-R-CANDIDATE !
    _SL-FREQUENCY @ INT>FP16 _SL-SHAPE @ _SL-RATE OSC-CREATE
    DUP _SL-R-OSC !
    _SL-R-CANDIDATE @ SWAP OSC-FILL
    _SL-R-OSC @ OSC-FREE 0 _SL-R-OSC !

    _SL-AMPLITUDE @ INT>FP16 100 INT>FP16 FP16-DIV _SL-R-AMP !
    _SL-R-CANDIDATE @ PCM-DATA _SL-R-DATA !
    _SL-R-CANDIDATE @ PCM-LEN 0 DO
        _SL-R-DATA @ I 2* + DUP W@
        _SL-R-AMP @ FP16-MUL SWAP W!
    LOOP

    _SL-R-CANDIDATE @ PCM-FP16-PEAK
    _SL-R-PEAK-FRAME ! _SL-R-PEAK !
    _SL-R-CANDIDATE @ PCM-RMS _SL-R-RMS !
    _SL-R-CANDIDATE @ PCM-DC-OFFSET _SL-R-DC !
    _SL-R-CANDIDATE @ PCM-ZERO-CROSSINGS _SL-R-ZC !
    _SL-R-CANDIDATE @ PCM-CLIP-COUNT _SL-R-CLIPS !
    _SL-R-CANDIDATE @ PCM-PITCH-ESTIMATE _SL-R-PITCH !
    _SL-R-CANDIDATE @ PCM-SPECTRAL-CENTROID _SL-R-CENTROID ! ;

: _SL-COMMIT-RENDER  ( -- )
    _SL-PCM @ ?DUP IF PCM-FREE THEN
    _SL-R-CANDIDATE @ _SL-PCM ! 0 _SL-R-CANDIDATE !
    _SL-R-PEAK @ _SL-M-PEAK !
    _SL-R-PEAK-FRAME @ _SL-M-PEAK-FRAME !
    _SL-R-RMS @ _SL-M-RMS !
    _SL-R-DC @ _SL-M-DC !
    _SL-R-ZC @ _SL-M-ZC !
    _SL-R-CLIPS @ _SL-M-CLIPS !
    _SL-R-PITCH @ _SL-M-PITCH !
    _SL-R-CENTROID @ _SL-M-CENTROID !
    -1 _SL-RENDER-VALID !
    -1 _SL-UNSAVED !
    0 _SL-LAST-ERROR ! ;

: _SL-RENDER  ( -- ior )
    0 _SL-R-CANDIDATE ! 0 _SL-R-OSC !
    ['] _SL-RENDER-BODY CATCH DUP IF
        DUP _SL-LAST-ERROR !
        0 _SL-RENDER-VALID !
        _SL-RENDER-CLEANUP
        _SL-DGRAPH-INVALIDATE EXIT
    THEN
    DROP _SL-COMMIT-RENDER _SL-DGRAPH-INVALIDATE 0 ;

\ ---------------------------------------------------------------------
\ Atomic WAV publication
\ ---------------------------------------------------------------------

: _SL-RECOVER-OUTPUT  ( -- status )
    _SL-REPLACE VREPL-RECOVER
    DUP VREPL-S-OK = IF DROP 0 EXIT THEN
    DUP VREPL-S-ROLLED-BACK = IF DROP 0 EXIT THEN
    VREPL-S-COMMITTED-CLEANUP = IF 0 ELSE -1 THEN ;

: _SL-SAVE  ( -- ior )
    _SL-RENDER-VALID @ 0= IF -1 EXIT THEN
    _SL-OUTPUT-BLOCKED @ IF
        _SL-RECOVER-OUTPUT IF -2 EXIT THEN
        0 _SL-OUTPUT-BLOCKED !
    THEN
    _SL-PCM @ _SL-WAV-BUF @ _SL-WAV-CAP WAV-ENCODE
    DUP 0= IF DROP -3 EXIT THEN
    _SL-WAV-BUF @ SWAP _SL-REPLACE VREPL-REPLACE
    DUP VREPL-S-OK = IF DROP 0 ELSE
        DUP VREPL-S-COMMITTED-CLEANUP = IF DROP 0 THEN
    THEN
    DUP 0= IF
        0 _SL-UNSAVED ! -1 _SL-SAVED-ONCE !
    THEN
    _SL-INVALIDATE ;

\ ---------------------------------------------------------------------
\ Bounded AudioOut submission
\ ---------------------------------------------------------------------

: _SL-PLAY  ( -- status )
    _SL-RENDER-VALID @ 0= IF
        AUDIO-OUT-S-INVALID DUP _SL-LAST-PLAY-STATUS !
        0 _SL-LAST-PLAY-ERROR !
        AUDIO-OUT-GENERATION _SL-LAST-PLAY-GENERATION !
        _SL-INVALIDATE EXIT
    THEN
    AUDIO-OUT-GENERATION _SL-PLAY-GEN-BEFORE !
    _SL-PCM @ _SL-PLAY-TIMEOUT-MS AUDIO-OUT-SUBMIT-FP16
    DUP _SL-LAST-PLAY-STATUS !
    AUDIO-OUT-ERROR _SL-LAST-PLAY-ERROR !
    AUDIO-OUT-GENERATION DUP _SL-LAST-PLAY-GENERATION !
    AUDIO-OUT-PLAYING? IF
        \ A capture generation created by this call belongs to Sound Lab
        \ even when the host callback failed after starting a voice.
        DUP _SL-PLAY-GEN-BEFORE @ <> IF
            -1 _SL-PLAY-OWNED !
            DUP _SL-OWNED-GENERATION !
        THEN
    ELSE
        0 _SL-PLAY-OWNED !
    THEN
    DROP
    _SL-DGRAPH-INVALIDATE ;

: _SL-STOP-OWNED-VOICE  ( -- )
    _SL-OWNED-ACTIVE? IF AUDIO-OUT-STOP DROP THEN
    0 _SL-PLAY-OWNED ! ;

\ ---------------------------------------------------------------------
\ Exact-value prompt
\ ---------------------------------------------------------------------

VARIABLE _SL-SUB-A
VARIABLE _SL-SUB-U
VARIABLE _SL-SUB-N
VARIABLE _SL-SUB-MODE
VARIABLE _SL-SHOW-MODE
VARIABLE _SL-SHOW-LA
VARIABLE _SL-SHOW-LU
VARIABLE _SL-SHOW-IA
VARIABLE _SL-SHOW-IU

: _SL-SHOW-PROMPT  ( mode label-a label-u n -- )
    NUM>STR _SL-SHOW-IU ! _SL-SHOW-IA !
    _SL-SHOW-LU ! _SL-SHOW-LA ! _SL-SHOW-MODE !
    _SL-PROMPT @ 0= IF EXIT THEN
    _SL-SHOW-MODE @ _SL-PROMPT-MODE !
    _SL-SHOW-LA @ _SL-SHOW-LU @
    _SL-SHOW-IA @ _SL-SHOW-IU @ _SL-PROMPT @ PRM-SHOW ;

: _SL-CYCLE-SHAPE  ( delta -- )
    \ OSC-SINE..OSC-PULSE is the application's five-value enum.  Reduce
    \ before addition so even a minimum signed count is a bounded step.
    OSC-PULSE 1+ MOD _SL-SHAPE @ +
    DUP 0< IF OSC-PULSE 1+ + THEN
    DUP OSC-PULSE > IF OSC-PULSE 1+ - THEN
    DUP _SL-SHAPE @ <> IF _SL-SHAPE ! _SL-PARAM-CHANGED ELSE DROP THEN ;

: _SL-BEGIN-EDIT  ( -- )
    _SL-SELECTED @ CASE
        _SL-SEL-SHAPE OF 1 _SL-CYCLE-SHAPE ENDOF
        _SL-SEL-FREQUENCY OF
            _SL-PM-FREQUENCY S" Frequency (40-2000 Hz):" _SL-FREQUENCY @ _SL-SHOW-PROMPT
        ENDOF
        _SL-SEL-AMPLITUDE OF
            _SL-PM-AMPLITUDE S" Amplitude (0-100 percent):" _SL-AMPLITUDE @ _SL-SHOW-PROMPT
        ENDOF
        _SL-SEL-DURATION OF
            _SL-PM-DURATION S" Duration (100-2000 ms):" _SL-DURATION @ _SL-SHOW-PROMPT
        ENDOF
    ENDCASE ;

: _SL-PROMPT-SUBMIT  ( prompt -- )
    PRM-GET-TEXT STR-TRIM _SL-SUB-U ! _SL-SUB-A !
    \ The prompt overwrote this row even when its status values did not change.
    _SL-E-SBAR @ ?DUP IF UIDL-MARK! THEN
    _SL-PROMPT-MODE @ _SL-SUB-MODE !
    _SL-PM-NONE _SL-PROMPT-MODE !
    _SL-SUB-A @ _SL-SUB-U @ STR>NUM 0= IF
        DROP S" Enter a whole number" 1800 ASHELL-TOAST-WARNING
    ELSE
        _SL-SUB-N !
        _SL-SUB-MODE @ CASE
            _SL-PM-FREQUENCY OF
                _SL-SUB-N @ DUP _SL-FREQ-MIN < SWAP _SL-FREQ-MAX > OR IF
                    S" Frequency must be 40-2000 Hz" 2200 ASHELL-TOAST-WARNING
                ELSE _SL-SUB-N @ _SL-FREQUENCY ! _SL-PARAM-CHANGED THEN
            ENDOF
            _SL-PM-AMPLITUDE OF
                _SL-SUB-N @ DUP _SL-AMP-MIN < SWAP _SL-AMP-MAX > OR IF
                    S" Amplitude must be 0-100 percent" 2200 ASHELL-TOAST-WARNING
                ELSE _SL-SUB-N @ _SL-AMPLITUDE ! _SL-PARAM-CHANGED THEN
            ENDOF
            _SL-PM-DURATION OF
                _SL-SUB-N @ DUP _SL-DURATION-MIN < SWAP _SL-DURATION-MAX > OR IF
                    S" Duration must be 100-2000 ms" 2200 ASHELL-TOAST-WARNING
                ELSE _SL-SUB-N @ _SL-DURATION ! _SL-PARAM-CHANGED THEN
            ENDOF
        ENDCASE
    THEN
    _SL-E-BODY @ ?DUP IF UTUI-FOCUS! THEN
    _SL-INVALIDATE ;

: _SL-PROMPT-CANCEL  ( prompt -- )
    DROP _SL-PM-NONE _SL-PROMPT-MODE !
    _SL-E-SBAR @ ?DUP IF UIDL-MARK! THEN
    _SL-E-BODY @ ?DUP IF UTUI-FOCUS! THEN
    _SL-INVALIDATE ;

\ ---------------------------------------------------------------------
\ Responsive direct-TUI drawing
\ ---------------------------------------------------------------------

VARIABLE _SL-DW
VARIABLE _SL-DH
VARIABLE _SL-VALUE-COL
VARIABLE _SL-VALUE-W

DEFER _SL-FIELDS-DRAW-D
: _SL-NO-FIELDS ( -- flag ) 0 ;
' _SL-NO-FIELDS IS _SL-FIELDS-DRAW-D
DEFER _SL-FIELD-ACTIVATE-D
DEFER _SL-FIELD-ADJUST-D

\ The settings are typed parameter fields; a panel too narrow for them shows
\ none.
: _SL-DRAW-SETTINGS  ( -- ) _SL-FIELDS-DRAW-D DROP ;

VARIABLE _SL-PLOT-ROW
VARIABLE _SL-PLOT-H
VARIABLE _SL-PLOT-W
VARIABLE _SL-PLOT-MID
VARIABLE _SL-ANALYSIS-ROW
VARIABLE _SL-LANDMARK-W
VARIABLE _SL-PITCH-X
VARIABLE _SL-CENTROID-X
VARIABLE _SL-METER-W

: _SL-LAYOUT  ( -- )
    _SL-PANEL-RGN @ ?DUP IF
        DUP RGN-W _SL-DW ! RGN-H _SL-DH !
    ELSE
        0 _SL-DW ! 0 _SL-DH !
    THEN
    _SL-DW @ 4 - 4 MAX _SL-PLOT-W !
    _SL-DH @ 18 >= IF
        11 _SL-PLOT-ROW !
        _SL-DH @ 17 - 3 MAX 12 MIN _SL-PLOT-H !
        _SL-PLOT-ROW @ _SL-PLOT-H @ 2 / + _SL-PLOT-MID !
        _SL-PLOT-ROW @ _SL-PLOT-H @ + 1+ _SL-ANALYSIS-ROW !
    ELSE
        0 _SL-PLOT-ROW ! 0 _SL-PLOT-H ! 0 _SL-PLOT-MID !
        10 _SL-ANALYSIS-ROW !
    THEN
    _SL-DW @ 16 - 4 MAX 52 MIN _SL-METER-W ! ;

\ The frequency landmarks: a caption, then a row of letters naming the
\ marks, then the line from 0 Hz to 4 kHz with a mark at the pitch and one
\ at the spectral centroid.  Shown with a valid render when the panel has
\ the rows.  The marks' columns serve the graph and the letters alike.
: _SL-LANDMARKS-SHOWN?  ( -- flag )
    _SL-ANALYSIS-ROW @ 6 + _SL-DH @ < ;

: _SL-LANDMARK-X  ( hz -- column )
    0 MAX 4000 MIN _SL-LANDMARK-W @ 1- * 4000 / 2 + ;

: _SL-LANDMARKS-LAYOUT  ( -- )
    _SL-DW @ 6 - 4 MAX _SL-LANDMARK-W !
    _SL-M-PITCH @ FP16>INT _SL-LANDMARK-X _SL-PITCH-X !
    _SL-M-CENTROID @ FP16>INT _SL-LANDMARK-X _SL-CENTROID-X ! ;

\ ---------------------------------------------------------------------
\ Canonical typed parameter fields.  Models contain application meaning;
\ widgets own ordinary paint and input, and no renderer-specific API is
\ used here.  A panel too narrow for the full labels gives label and value
\ half the width each.
\ ---------------------------------------------------------------------

: _SL-FIELD-WIDGET ( index -- widget ) 8 * _SL-FIELD-WIDGETS + @ ;
: _SL-FIELD-REGION ( index -- region ) 8 * _SL-FIELD-REGIONS + @ ;
: _SL-FIELD-MODEL ( index bank -- model ) SWAP _SL-FIELD-MODEL-CAP * + ;

VARIABLE _SL-FB-INDEX
VARIABLE _SL-FB-DST
VARIABLE _SL-FB-BANK

: _SL-FIELD-CONTENT ( -- status )
    _SL-FB-INDEX @ CASE
        _SL-SEL-SHAPE OF
            _SL-SHAPE @ _SL-FIELD-BUILDER UFLD-CHOICE-VALUE DUP IF EXIT THEN DROP
            OSC-SINE S" sine" _SL-FIELD-BUILDER UFLD-CHOICE DUP IF EXIT THEN DROP
            OSC-SQUARE S" square" _SL-FIELD-BUILDER UFLD-CHOICE DUP IF EXIT THEN DROP
            OSC-SAW S" saw" _SL-FIELD-BUILDER UFLD-CHOICE DUP IF EXIT THEN DROP
            OSC-TRI S" triangle" _SL-FIELD-BUILDER UFLD-CHOICE DUP IF EXIT THEN DROP
            OSC-PULSE S" pulse" _SL-FIELD-BUILDER UFLD-CHOICE EXIT
        ENDOF
        _SL-SEL-FREQUENCY OF
            _SL-FREQUENCY @ _SL-FREQ-MIN _SL-FREQ-MAX 10
        ENDOF
        _SL-SEL-AMPLITUDE OF
            _SL-AMPLITUDE @ _SL-AMP-MIN _SL-AMP-MAX 5
        ENDOF
        _SL-SEL-DURATION OF
            _SL-DURATION @ _SL-DURATION-MIN _SL-DURATION-MAX 100
        ENDOF
        DROP UFLD-S-INVALID EXIT
    ENDCASE _SL-FIELD-BUILDER UFLD-INTEGER ;

: _SL-FIELD-BUILD ( index destination -- bytes status )
    _SL-FB-DST ! _SL-FB-INDEX !
    _SL-FB-DST @ _SL-FIELD-MODEL-CAP _SL-FIELD-BUILDER UFLD-BUILDER-INIT
        ?DUP IF 0 SWAP EXIT THEN
    _SL-FB-INDEX @ 1+
    _SL-FB-INDEX @ _SL-SEL-SHAPE = IF UFLD-K-CHOICE ELSE UFLD-K-INTEGER THEN
    _SL-FIELD-REVISION @ _SL-DW @ 1
    3 _SL-FB-INDEX @ _SL-SELECTED @ = IF UFLD-STATE-SELECTED OR THEN
    0 _SL-FIELD-BUILDER UFLD-BEGIN ?DUP IF 0 SWAP EXIT THEN
    0 2 1 _SL-VALUE-COL @ 2 -
    0 _SL-VALUE-COL @ 1 _SL-VALUE-W @
        _SL-FIELD-BUILDER UFLD-SLOTS ?DUP IF 0 SWAP EXIT THEN
    _SL-FB-INDEX @ CASE
        _SL-SEL-SHAPE OF S" Waveform" ENDOF
        _SL-SEL-FREQUENCY OF S" Frequency (Hz)" ENDOF
        _SL-SEL-AMPLITUDE OF S" Amplitude (%)" ENDOF
        _SL-SEL-DURATION OF S" Duration (ms)" ENDOF
        DROP 0 UFLD-S-INVALID EXIT
    ENDCASE _SL-FIELD-BUILDER UFLD-LABEL ?DUP IF 0 SWAP EXIT THEN
    _SL-FIELD-CONTENT ?DUP IF 0 SWAP EXIT THEN
    _SL-FIELD-BUILDER UFLD-FINISH ;

: _SL-FIELDS-UNBIND ( -- )
    _SL-SEL-COUNT 0 DO I _SL-FIELD-WIDGET ?DUP IF FLD-UNBIND THEN LOOP
    0 _SL-FIELD-READY ! -1 _SL-FIELD-DIRTY ! ;

: _SL-FIELDS-POSITION ( -- )
    _SL-SEL-COUNT 0 DO
        I _SL-FIELD-REGION ?DUP IF
            _SL-PANEL-RGN @ RGN-ROW I 3 + +
            _SL-PANEL-RGN @ RGN-COL 1 _SL-DW @
            4 PICK RGN-BOUNDS! DROP
        THEN
    LOOP ;

: _SL-FIELD-COLUMNS? ( -- fits? )
    _SL-DW @ 16 - 18 MAX _SL-VALUE-COL !
    _SL-DW @ _SL-VALUE-COL @ - 2 - 1 MAX _SL-VALUE-W !
    _SL-VALUE-COL @ _SL-VALUE-W @ + _SL-DW @ > IF
        _SL-DW @ 2 / 1+ _SL-VALUE-COL !
        _SL-DW @ _SL-VALUE-COL @ - 1- _SL-VALUE-W !
    THEN
    _SL-VALUE-COL @ 3 < 0= _SL-VALUE-W @ 0> AND ;

: _SL-FIELDS-REBUILD ( -- ready? )
    _SL-FIELD-COLUMNS? 0= IF
        _SL-FIELDS-UNBIND 0 EXIT
    THEN
    _SL-FIELD-ACTIVE @ _SL-FIELD-BANK-A = IF
        _SL-FIELD-BANK-B ELSE _SL-FIELD-BANK-A THEN _SL-FB-BANK !
    _SL-SEL-COUNT 0 DO
        I I _SL-FB-BANK @ _SL-FIELD-MODEL _SL-FIELD-BUILD
        IF DROP _SL-FIELDS-UNBIND 0 UNLOOP EXIT THEN
        I 8 * _SL-FIELD-BYTES + !
    LOOP
    _SL-SEL-COUNT 0 DO
        I _SL-FB-BANK @ _SL-FIELD-MODEL I 8 * _SL-FIELD-BYTES + @
        I _SL-FIELD-WIDGET FLD-BIND IF _SL-FIELDS-UNBIND 0 UNLOOP EXIT THEN
    LOOP
    _SL-FB-BANK @ _SL-FIELD-ACTIVE ! _SL-DW @ _SL-FIELD-WIDTH !
    0 _SL-FIELD-DIRTY ! -1 _SL-FIELD-READY ! -1 ;

: _SL-FIELDS-ENSURE ( -- ready? )
    0 _SL-FIELD-WIDGET 0= IF 0 EXIT THEN
    _SL-FIELDS-POSITION
    _SL-FIELD-DIRTY @ _SL-FIELD-WIDTH @ _SL-DW @ <> OR IF
        _SL-FIELDS-REBUILD EXIT
    THEN _SL-FIELD-READY @ ;

: _SL-FIELDS-DRAW ( -- ready? )
    _SL-FIELDS-ENSURE 0= IF 0 EXIT THEN
    _SL-SEL-COUNT 0 DO I _SL-FIELD-WIDGET _SL-PANEL-RGN @ WDG-DRAW-IN LOOP -1 ;
' _SL-FIELDS-DRAW IS _SL-FIELDS-DRAW-D

: _SL-FIELDS-NEW ( -- )
    _SL-SEL-COUNT 0 DO
        _SL-PANEL-RGN @ I 3 + 0 1 _SL-PANEL-RGN @ RGN-W RGN-SUB
        DUP I 8 * _SL-FIELD-REGIONS + ! FLD-NEW
        DUP I 8 * _SL-FIELD-WIDGETS + ! >R
        253 234 0 R@ FLD-STYLE! 15 24 CELL-A-BOLD R@ FLD-SELECTED-STYLE!
        ['] _SL-FIELD-ACTIVATE-D R@ FLD-ON-ACTIVATE
        ['] _SL-FIELD-ADJUST-D R> FLD-ON-ADJUST
    LOOP ;

: _SL-FIELDS-FREE ( -- )
    _SL-SEL-COUNT 0 DO
        I _SL-FIELD-WIDGET ?DUP IF FLD-FREE THEN
        I _SL-FIELD-REGION ?DUP IF RGN-FREE THEN
    LOOP
    _SL-FIELD-WIDGETS 32 0 FILL _SL-FIELD-REGIONS 32 0 FILL
    0 _SL-FIELD-ACTIVE ! 0 _SL-FIELD-READY ! ;

\ ---------------------------------------------------------------------
\ Renderer-neutral analysis instrument
\ ---------------------------------------------------------------------

VARIABLE _SL-DG-DEST
VARIABLE _SL-DG-U
VARIABLE _SL-DG-FLAGS
VARIABLE _SL-DG-SAMPLE-COUNT
VARIABLE _SL-DG-EXPECTED-BYTES
VARIABLE _SL-DG-EXPECTED-OBJECTS

: _SL-DGRAPH-INACTIVE  ( -- address )
    _SL-DGRAPH-ACTIVE-A @ _SL-DGRAPH-BANK-A = IF
        _SL-DGRAPH-BANK-B
    ELSE
        _SL-DGRAPH-BANK-A
    THEN ;

: _SL-DGRAPH-WAVEFORM ( -- status )
    _SL-RENDER-VALID @ 0= _SL-DH @ 18 < OR IF UDG-S-OK EXIT THEN
    _SL-PCM @ DUP 0= IF DROP UDG-S-INVALID EXIT THEN
    DUP PCM-FP16-MONO? 0= IF DROP UDG-S-INVALID EXIT THEN
    DUP PCM-RATE _SL-RATE <> IF DROP UDG-S-INVALID EXIT THEN
    PCM-LEN DUP 0= OVER _SL-MAX-FRAMES U> OR IF DROP UDG-S-INVALID EXIT THEN
    _SL-DG-SAMPLE-COUNT !
    _SL-DG-SAMPLE-COUNT @ 0 DO
        I 0 _SL-PCM @ PCM-SAMPLE@ PCM-FP16>S16
        _SL-DGRAPH-SAMPLES I 8 * + !
    LOOP
    40 _SL-DG-SAMPLE-COUNT @ UDG-SERIES-UNIFORM 125 0
        _SL-DGRAPH-SAMPLES _SL-DG-SAMPLE-COUNT @
        _SL-DGRAPH-BUILDER UDG-SERIES DUP IF EXIT THEN DROP
    41 _SL-PLOT-ROW @ 2 _SL-PLOT-H @ _SL-PLOT-W @ 0 UDG-OBJECT-VISIBLE
        40 -32768 32767 _SL-DG-TRACE _SL-DG-ZERO 0 UDG-WAVEFORM-ZERO-LINE
        _SL-DGRAPH-BUILDER UDG-WAVEFORM DUP IF EXIT THEN DROP
    UDG-SERIES-HEADER-SIZE UDG-WAVEFORM-RECORD-SIZE +
        _SL-DG-SAMPLE-COUNT @ 8 * + _SL-DG-EXPECTED-BYTES +!
    1 _SL-DG-EXPECTED-OBJECTS +! UDG-S-OK ;

\ A line across one row, and a mark down one cell.
: _SL-LANDMARK-POINTS!  ( -- )
    0 _SL-LANDMARK-POINTS ! 0x7FFFFFFF _SL-LANDMARK-POINTS 8 + !
    UDG-UNORM-ONE _SL-LANDMARK-POINTS 16 + !
    0x7FFFFFFF _SL-LANDMARK-POINTS 24 + !
    0x7FFFFFFF _SL-LANDMARK-POINTS 32 + ! 0 _SL-LANDMARK-POINTS 40 + !
    0x7FFFFFFF _SL-LANDMARK-POINTS 48 + !
    UDG-UNORM-ONE _SL-LANDMARK-POINTS 56 + ! ;

: _SL-DGRAPH-MARK  ( key column color -- status )
    >R >R _SL-ANALYSIS-ROW @ 6 + R> 1 1 1 _SL-DG-FLAGS @
        _SL-DG-LANDMARK-STROKE R> 0 _SL-LANDMARK-POINTS 32 + 2
        _SL-DGRAPH-BUILDER UDG-POLYLINE ;

: _SL-DGRAPH-LANDMARKS  ( -- status )
    _SL-LANDMARKS-SHOWN? 0= IF UDG-S-OK EXIT THEN
    _SL-LANDMARKS-LAYOUT _SL-LANDMARK-POINTS!
    50 _SL-ANALYSIS-ROW @ 6 + 2 1 _SL-LANDMARK-W @ 0 _SL-DG-FLAGS @
        _SL-DG-LANDMARK-STROKE _SL-DG-LANDMARK-LINE 0
        _SL-LANDMARK-POINTS 2 _SL-DGRAPH-BUILDER UDG-POLYLINE
    DUP IF EXIT THEN DROP
    51 _SL-PITCH-X @ _SL-DG-PITCH-MARK _SL-DGRAPH-MARK
    DUP IF EXIT THEN DROP
    52 _SL-CENTROID-X @ _SL-DG-CENTROID-MARK _SL-DGRAPH-MARK
    DUP IF EXIT THEN DROP
    _SL-DGRAPH-LANDMARK-BYTES _SL-DG-EXPECTED-BYTES +!
    3 _SL-DG-EXPECTED-OBJECTS +! UDG-S-OK ;

: _SL-DGRAPH-REBUILD  ( -- status )
    _SL-DGRAPH-WIDGET @ 0= IF DGRAPH-S-OK EXIT THEN
    _SL-LAYOUT
    _SL-DW @ 0> _SL-DH @ 0> AND 0= IF DGRAPH-S-INVALID EXIT THEN
    _SL-DGRAPH-BASE-BYTES _SL-DG-EXPECTED-BYTES !
    _SL-DGRAPH-OBJECT-COUNT _SL-DG-EXPECTED-OBJECTS !
    _SL-DGRAPH-INACTIVE DUP _SL-DG-DEST !
        _SL-DGRAPH-CAP _SL-DGRAPH-BUILDER UDG-BUILDER-INIT
    DUP IF EXIT THEN DROP
    _SL-DGRAPH-ROOT-KEY 0 0 _SL-DH @ _SL-DW @
        UDG-STATE-VISIBLE UDG-STATE-ENABLED OR
        _SL-DGRAPH-BUILDER UDG-BEGIN
    DUP IF EXIT THEN DROP

    _SL-RENDER-VALID @ IF UDG-OBJECT-VISIBLE ELSE 0 THEN
        _SL-DG-FLAGS !

    10 _SL-ANALYSIS-ROW @ 7 1 5 1 _SL-DG-FLAGS @
        _SL-DG-TEXT _SL-DG-TRANSPARENT
        UDG-READOUT-PERCENT 0
        _SL-M-PEAK @ _SL-FP16-PERCENT 0 MAX 100 MIN 100
        0 0 _SL-DGRAPH-BUILDER UDG-READOUT
    DUP IF EXIT THEN DROP
    11 _SL-ANALYSIS-ROW @ 21 1 7 1 _SL-DG-FLAGS @
        _SL-DG-TEXT _SL-DG-TRANSPARENT
        UDG-READOUT-INTEGER 0 _SL-M-PEAK-FRAME @ 1
        0 0 _SL-DGRAPH-BUILDER UDG-READOUT
    DUP IF EXIT THEN DROP
    12 _SL-ANALYSIS-ROW @ 35 1 5 1 _SL-DG-FLAGS @
        _SL-DG-TEXT _SL-DG-TRANSPARENT
        UDG-READOUT-PERCENT 0
        _SL-M-RMS @ _SL-FP16-PERCENT 0 MAX 100 MIN 100
        0 0 _SL-DGRAPH-BUILDER UDG-READOUT
    DUP IF EXIT THEN DROP
    13 _SL-ANALYSIS-ROW @ 46 1 11 1 _SL-DG-FLAGS @
        _SL-DG-TEXT _SL-DG-TRANSPARENT
        UDG-READOUT-INTEGER 0 _SL-M-DC @ _SL-FP16-PERMILLE 1
        S"  ppt" _SL-DGRAPH-BUILDER UDG-READOUT
    DUP IF EXIT THEN DROP
    14 _SL-ANALYSIS-ROW @ 1+ 8 1 10 1 _SL-DG-FLAGS @
        _SL-DG-TEXT _SL-DG-TRANSPARENT
        UDG-READOUT-INTEGER 0 _SL-M-PITCH @ FP16>INT 1
        S"  Hz" _SL-DGRAPH-BUILDER UDG-READOUT
    DUP IF EXIT THEN DROP
    15 _SL-ANALYSIS-ROW @ 1+ 30 1 11 1 _SL-DG-FLAGS @
        _SL-DG-TEXT _SL-DG-TRANSPARENT
        UDG-READOUT-INTEGER 0 _SL-M-CENTROID @ FP16>INT 1
        S"  Hz" _SL-DGRAPH-BUILDER UDG-READOUT
    DUP IF EXIT THEN DROP
    16 _SL-ANALYSIS-ROW @ 1+ 53 1 9 1 _SL-DG-FLAGS @
        _SL-DG-TEXT _SL-DG-TRANSPARENT
        UDG-READOUT-INTEGER 0 _SL-M-ZC @ 1
        0 0 _SL-DGRAPH-BUILDER UDG-READOUT
    DUP IF EXIT THEN DROP
    17 _SL-ANALYSIS-ROW @ 1+ 70 1 8 1 _SL-DG-FLAGS @
        _SL-DG-TEXT _SL-DG-TRANSPARENT
        UDG-READOUT-INTEGER 0 _SL-M-CLIPS @ 1
        0 0 _SL-DGRAPH-BUILDER UDG-READOUT
    DUP IF EXIT THEN DROP

    20 _SL-ANALYSIS-ROW @ 2 + 14 1 _SL-METER-W @ 0 _SL-DG-FLAGS @
        _SL-DG-PEAK _SL-DG-TRACK UDG-METER-HORIZONTAL 0
        0 100 _SL-M-PEAK @ _SL-FP16-PERCENT 0 MAX 100 MIN
        _SL-DGRAPH-BUILDER UDG-METER
    DUP IF EXIT THEN DROP
    21 _SL-ANALYSIS-ROW @ 3 + 14 1 _SL-METER-W @ 0 _SL-DG-FLAGS @
        _SL-DG-RMS _SL-DG-TRACK UDG-METER-HORIZONTAL 0
        0 100 _SL-M-RMS @ _SL-FP16-PERCENT 0 MAX 100 MIN
        _SL-DGRAPH-BUILDER UDG-METER
    DUP IF EXIT THEN DROP

    30 8 2 1 1 2 UDG-OBJECT-VISIBLE
        _SL-DG-INACTIVE _SL-DG-RMS _SL-RENDER-VALID @
        UDG-STATUS-CIRCLE _SL-DGRAPH-BUILDER UDG-STATUS
    DUP IF EXIT THEN DROP
    31 8 30 1 1 2 UDG-OBJECT-VISIBLE
        _SL-DG-INACTIVE _SL-DG-PEAK _SL-OWNED-ACTIVE?
        UDG-STATUS-DIAMOND _SL-DGRAPH-BUILDER UDG-STATUS
    DUP IF EXIT THEN DROP
    32 8 14 1 1 2 UDG-OBJECT-VISIBLE
        _SL-DG-INACTIVE _SL-DG-DEVICE AUDIO-OUT-PRESENT?
        UDG-STATUS-SQUARE _SL-DGRAPH-BUILDER UDG-STATUS
    DUP IF EXIT THEN DROP

    _SL-DGRAPH-WAVEFORM DUP IF EXIT THEN DROP
    _SL-DGRAPH-LANDMARKS DUP IF EXIT THEN DROP
    _SL-DGRAPH-BUILDER UDG-END
    DUP IF EXIT THEN DROP
    _SL-DGRAPH-BUILDER UDG-BUILDER-FINISH
    DUP IF NIP EXIT THEN DROP
    DUP _SL-DG-EXPECTED-BYTES @ <> IF DROP DGRAPH-S-INVALID EXIT THEN
    _SL-DG-U !
    _SL-DG-DEST @ UDG-OBJECT-COUNT@
        _SL-DG-EXPECTED-OBJECTS @ <> IF DGRAPH-S-INVALID EXIT THEN
    _SL-DG-DEST @ _SL-DG-U @ _SL-DGRAPH-SUMMARY
        _SL-DGRAPH-WIDGET @ DGRAPH-BIND
    DUP IF EXIT THEN DROP
    _SL-DG-DEST @ _SL-DGRAPH-ACTIVE-A !
    _SL-DG-U @ _SL-DGRAPH-ACTIVE-U !
    _SL-DH @ _SL-DGRAPH-BOUND-H !
    _SL-DW @ _SL-DGRAPH-BOUND-W !
    _SL-OWNED-ACTIVE? _SL-DGRAPH-OWNED-ACTIVE !
    AUDIO-OUT-PRESENT? _SL-DGRAPH-AUDIO-PRESENT !
    _SL-DGRAPH-WIDGET @ WDG-SHOW
    DGRAPH-S-OK ;

: _SL-DGRAPH-REBUILD!  ( -- )
    _SL-DGRAPH-WIDGET @ 0= IF EXIT THEN
    _SL-DGRAPH-REBUILD DGRAPH-S-OK <>
        ABORT" soundlab: instrument graph rebuild" ;

: _SL-DGRAPH-ENSURE-LAYOUT  ( -- )
    _SL-DGRAPH-WIDGET @ 0= IF EXIT THEN
    _SL-DH @ _SL-DGRAPH-BOUND-H @ <>
    _SL-DW @ _SL-DGRAPH-BOUND-W @ <> OR IF
        _SL-DGRAPH-REBUILD!
    THEN ;

' _SL-DGRAPH-REBUILD! IS _SL-DGRAPH-REBUILD-D

: _SL-DRAW-WAVEFORM  ( -- )
    _SL-DH @ 18 < IF EXIT THEN
    244 234 0 DRW-STYLE!
    S" Waveform (rendered PCM)" 10 2 DRW-TEXT
    \ The bound data-graphics widget paints rendered samples from its
    \ immutable series.  Only the empty-state line and hint remain here.
    _SL-RENDER-VALID @ IF EXIT THEN
    _SL-PLOT-ROW @ _SL-PLOT-H @ 2 / + _SL-PLOT-MID !
    239 234 0 DRW-STYLE!
    9472 _SL-PLOT-MID @ 2 _SL-PLOT-W @ DRW-HLINE
    220 234 CELL-A-DIM DRW-STYLE!
    S" Press F5 or R to render current settings"
    _SL-PLOT-MID @ 4 DRW-TEXT ;

: _SL-DRAW-ANALYSIS  ( -- )
    _SL-RENDER-VALID @ 0= IF EXIT THEN
    250 234 0 DRW-STYLE!
    S" Peak" _SL-ANALYSIS-ROW @ 2 DRW-TEXT
    S" @ frame" _SL-ANALYSIS-ROW @ 13 DRW-TEXT
    S" RMS" _SL-ANALYSIS-ROW @ 30 DRW-TEXT
    S" DC" _SL-ANALYSIS-ROW @ 43 DRW-TEXT
    S" Pitch" _SL-ANALYSIS-ROW @ 1+ 2 DRW-TEXT
    S" centroid" _SL-ANALYSIS-ROW @ 1+ 21 DRW-TEXT
    S" crossings" _SL-ANALYSIS-ROW @ 1+ 43 DRW-TEXT
    S" clips" _SL-ANALYSIS-ROW @ 1+ 64 DRW-TEXT
    S" Peak level" _SL-ANALYSIS-ROW @ 2 + 2 DRW-TEXT
    S" RMS level" _SL-ANALYSIS-ROW @ 3 + 2 DRW-TEXT

    \ The line and its marks are the graph's; the caption and the letters
    \ naming the marks are painted above them.
    _SL-LANDMARKS-SHOWN? IF
        _SL-LANDMARKS-LAYOUT
        244 234 CELL-A-DIM DRW-STYLE!
        \ The right-aligned label blanks its whole field, so it goes first.
        S" 4 kHz" _SL-ANALYSIS-ROW @ 4 + 2 _SL-LANDMARK-W @ DRW-TEXT-RIGHT
        S" Frequency landmarks: 0 Hz" _SL-ANALYSIS-ROW @ 4 + 2 DRW-TEXT
        81 234 CELL-A-BOLD DRW-STYLE!
        [CHAR] P _SL-ANALYSIS-ROW @ 5 + _SL-PITCH-X @ DRW-CHAR
        220 DRW-FG!
        _SL-CENTROID-X @ _SL-PITCH-X @ = IF [CHAR] * ELSE [CHAR] C THEN
        _SL-ANALYSIS-ROW @ 5 + _SL-CENTROID-X @ DRW-CHAR
    THEN ;

: _SL-PANEL-DRAW  ( widget -- )
    DROP _SL-LAYOUT _SL-DGRAPH-ENSURE-LAYOUT
    253 234 0 DRW-STYLE!
    32 0 0 _SL-DH @ _SL-DW @ DRW-FILL-RECT
    255 24 CELL-A-BOLD DRW-STYLE!
    32 0 0 1 _SL-DW @ DRW-FILL-RECT
    S" SOUND LAB" 0 2 DRW-TEXT
    244 234 0 DRW-STYLE!
    S" FP16 renderer / analyzer  |  arrows edit  |  F5 render  |  P play"
    _SL-DW @ 4 - 0 MAX MIN 1 2 DRW-TEXT
    _SL-DRAW-SETTINGS
    239 234 0 DRW-STYLE!
    9472 7 1 _SL-DW @ 2 - 0 MAX DRW-HLINE
    \ The lamps' captions.  What the output and playback are now is the
    \ status bar's to say.
    203 234 CELL-A-DIM DRW-STYLE!
    S" rendered" 8 4 DRW-TEXT
    S" audio device" 8 16 DRW-TEXT
    S" playing" 8 32 DRW-TEXT
    _SL-DRAW-WAVEFORM
    _SL-DRAW-ANALYSIS
    _SL-DGRAPH-WIDGET @ ?DUP IF
        _SL-PANEL-RGN @ WDG-DRAW-IN
    THEN
    DRW-STYLE-RESET ;

\ ---------------------------------------------------------------------
\ Input and menu actions
\ ---------------------------------------------------------------------

: _SL-MOVE-SELECTION  ( delta -- )
    _SL-SELECTED @ + 0 MAX _SL-SEL-COUNT 1- MIN _SL-SELECTED !
    _SL-INVALIDATE ;

VARIABLE _SL-ADJUST-COUNT

: _SL-ADJUST  ( signed-count -- )
    _SL-ADJUST-COUNT !
    _SL-SELECTED @ CASE
        _SL-SEL-SHAPE OF _SL-ADJUST-COUNT @ _SL-CYCLE-SHAPE ENDOF
        _SL-SEL-FREQUENCY OF
            _SL-FREQUENCY @ _SL-FREQ-MIN _SL-FREQ-MAX 10
            _SL-ADJUST-COUNT @ UFLD-INTEGER-CLAMP IF DROP EXIT THEN
            DUP _SL-FREQUENCY @ <> IF _SL-FREQUENCY ! _SL-PARAM-CHANGED ELSE DROP THEN
        ENDOF
        _SL-SEL-AMPLITUDE OF
            _SL-AMPLITUDE @ _SL-AMP-MIN _SL-AMP-MAX 5
            _SL-ADJUST-COUNT @ UFLD-INTEGER-CLAMP IF DROP EXIT THEN
            DUP _SL-AMPLITUDE @ <> IF _SL-AMPLITUDE ! _SL-PARAM-CHANGED ELSE DROP THEN
        ENDOF
        _SL-SEL-DURATION OF
            _SL-DURATION @ _SL-DURATION-MIN _SL-DURATION-MAX 100
            _SL-ADJUST-COUNT @ UFLD-INTEGER-CLAMP IF DROP EXIT THEN
            DUP _SL-DURATION @ <> IF _SL-DURATION ! _SL-PARAM-CHANGED ELSE DROP THEN
        ENDOF
    ENDCASE ;

: _SL-FIELD-SELECT ( widget -- )
    FLD-MODEL@ DROP UFLD-KEY@ 1-
    DUP _SL-SELECTED @ <> IF _SL-SELECTED ! _SL-INVALIDATE ELSE DROP THEN ;
: _SL-FIELD-ACTIVATED ( widget -- ) _SL-FIELD-SELECT _SL-BEGIN-EDIT ;
: _SL-FIELD-ADJUSTED ( signed-count widget -- ) _SL-FIELD-SELECT _SL-ADJUST ;
' _SL-FIELD-ACTIVATED IS _SL-FIELD-ACTIVATE-D
' _SL-FIELD-ADJUSTED IS _SL-FIELD-ADJUST-D

VARIABLE _SL-FIELD-EVENT
: _SL-FIELDS-HANDLE ( event -- consumed? )
    _SL-FIELD-EVENT ! _SL-LAYOUT
    _SL-FIELDS-ENSURE 0= IF 0 EXIT THEN
    _SL-FIELD-EVENT @ @ KEY-T-MOUSE = IF
        _SL-SEL-COUNT 0 DO
            _SL-FIELD-EVENT @ I _SL-FIELD-WIDGET WDG-HANDLE IF -1 UNLOOP EXIT THEN
        LOOP 0 EXIT
    THEN
    _SL-FIELD-EVENT @ _SL-SELECTED @ _SL-FIELD-WIDGET WDG-HANDLE ;

: _SL-RENDER-ACTION  ( -- )
    _SL-RENDER IF
        S" Signal render failed; previous PCM was kept" 2800 ASHELL-TOAST-ERROR
    ELSE
        S" Signal rendered and analyzed" 1600 ASHELL-TOAST
    THEN ;

: _SL-SAVE-ACTION  ( -- )
    _SL-SAVE IF
        _SL-RENDER-VALID @ IF
            S" WAV save failed; rendered PCM was kept" 2600 ASHELL-TOAST-ERROR
        ELSE
            S" Render current settings before saving" 2600 ASHELL-TOAST-WARNING
        THEN
    ELSE
        S" Saved /soundlab.wav" 1600 ASHELL-TOAST
    THEN ;

: _SL-PLAYBACK-ACTION  ( -- )
    _SL-RENDER-VALID @ 0= IF
        S" Render current settings before playback" 2200 ASHELL-TOAST-WARNING EXIT
    THEN
    _SL-PLAY
    DUP AUDIO-OUT-S-OK = IF
        DROP AUDIO-OUT-SINK? IF
            S" Playing the current render through the audible sink"
        ELSE
            S" Captured the current render deterministically; no audible sink"
        THEN
        2800 ASHELL-TOAST EXIT
    THEN
    _SL-PLAY-ERROR-TEXT 3200 ASHELL-TOAST-ERROR ;

VARIABLE _SL-H-WIDGET

: _SL-PANEL-HANDLE  ( event widget -- consumed? )
    _SL-H-WIDGET !
    DUP _SL-FIELDS-HANDLE IF DROP -1 EXIT THEN
    DUP @ KEY-T-SPECIAL = IF
        8 + @ CASE
            KEY-UP OF -1 _SL-MOVE-SELECTION -1 EXIT ENDOF
            KEY-DOWN OF 1 _SL-MOVE-SELECTION -1 EXIT ENDOF
            KEY-LEFT OF -1 _SL-ADJUST -1 EXIT ENDOF
            KEY-RIGHT OF 1 _SL-ADJUST -1 EXIT ENDOF
            KEY-ENTER OF _SL-BEGIN-EDIT -1 EXIT ENDOF
            KEY-F2 OF _SL-BEGIN-EDIT -1 EXIT ENDOF
            KEY-F5 OF _SL-RENDER-ACTION -1 EXIT ENDOF
        ENDCASE
        0 EXIT
    THEN
    DUP @ KEY-T-CHAR = IF
        DUP 16 + @ 0= IF
            8 + @ CASE
                [CHAR] r OF _SL-RENDER-ACTION -1 EXIT ENDOF
                [CHAR] s OF _SL-SAVE-ACTION -1 EXIT ENDOF
                [CHAR] p OF _SL-PLAYBACK-ACTION -1 EXIT ENDOF
                BL OF _SL-RENDER-ACTION -1 EXIT ENDOF
            ENDCASE
            0 EXIT
        THEN
    THEN
    DROP 0 ;

: _SL-PANEL-INIT  ( rgn -- )
    DUP _SL-PANEL-RGN !
    _SL-PANEL 33 ROT ['] _SL-PANEL-DRAW ['] _SL-PANEL-HANDLE WDG-INIT ;

: _SL-DO-SAVE  ( elem -- ) DROP _SL-SAVE-ACTION ;
: _SL-DO-RENDER  ( elem -- ) DROP _SL-RENDER-ACTION ;
: _SL-DO-PLAY  ( elem -- ) DROP _SL-PLAYBACK-ACTION ;
: _SL-DO-EDIT  ( elem -- ) DROP _SL-BEGIN-EDIT ;
: _SL-DO-PREV-SHAPE  ( elem -- ) DROP -1 _SL-CYCLE-SHAPE ;
: _SL-DO-NEXT-SHAPE  ( elem -- ) DROP 1 _SL-CYCLE-SHAPE ;
: _SL-DO-QUIT  ( elem -- ) DROP ASHELL-QUIT ;

: _SL-DO-RESET  ( elem -- )
    DROP OSC-SINE _SL-SHAPE ! 440 _SL-FREQUENCY !
    75 _SL-AMPLITUDE ! 500 _SL-DURATION !
    _SL-PARAM-CHANGED S" Defaults restored; press F5 to render" 1800 ASHELL-TOAST ;

: _SL-DO-ABOUT  ( elem -- )
    DROP S" Sound Lab - deterministic synthesis, analysis, AudioOut, and WAV export"
    3200 ASHELL-TOAST ;

VARIABLE _SL-SOURCE-REQ

: _SL-REVEAL-COMPLETE  ( request -- )
    DUP CBR.STATUS @ CBUS-S-OK <> IF
        S" Could not reveal the Sound Lab output" 2000 ASHELL-TOAST-ERROR
    THEN
    CBR-FREE ;

: _SL-DO-REVEAL-OUTPUT  ( elem -- )
    DROP
    _SL-SAVED-ONCE @ 0= IF
        S" Save a WAV before revealing the output" 1800 ASHELL-TOAST-WARNING EXIT
    THEN
    CBR-NEW DUP IF
        2DROP S" Could not allocate reveal request" 1800 ASHELL-TOAST-ERROR EXIT
    THEN
    DROP _SL-SOURCE-REQ !
    CPRINC-COMPONENT _SL-SOURCE-REQ @ CBR.PRINCIPAL !
    S" /soundlab.wav" _SL-CURRENT-INSTANCE @ CINST-HOME
        _SL-SOURCE-REQ @ CBR.ARGS IRES-PLACE! IF
        _SL-SOURCE-REQ @ CBR-FREE EXIT
    THEN
    ['] _SL-REVEAL-COMPLETE _SL-SOURCE-REQ @ CBR.COMPLETE-XT !
    _SL-SOURCE-REQ @ _SL-CURRENT-INSTANCE @ CINST-POST-INTENT
    DUP CBUS-S-OK <> IF
        DROP _SL-SOURCE-REQ @ CBR-FREE
        S" Output reveal is unavailable outside Desk" 1800 ASHELL-TOAST-WARNING
    ELSE DROP THEN ;

\ ---------------------------------------------------------------------
\ App lifecycle
\ ---------------------------------------------------------------------

VARIABLE _SL-INIT-RENDER-IOR

: SOUNDLAB-INIT-CB  ( instance -- )
    _SL-ACTIVATE
    _SL-FIELD-WIDGETS 32 0 FILL _SL-FIELD-REGIONS 32 0 FILL
    _SL-FIELD-BYTES 32 0 FILL 0 _SL-FIELD-ACTIVE ! 0 _SL-FIELD-READY !
    -1 _SL-FIELD-DIRTY ! 0 _SL-FIELD-WIDTH ! 1 _SL-FIELD-REVISION !
    0 _SL-PROMPT ! 0 _SL-PROMPT-RGN ! 0 _SL-PANEL-RGN !
    0 _SL-DGRAPH-WIDGET !
    0 _SL-DGRAPH-ACTIVE-A ! 0 _SL-DGRAPH-ACTIVE-U !
    0 _SL-DGRAPH-BOUND-H ! 0 _SL-DGRAPH-BOUND-W !
    0 _SL-DGRAPH-OWNED-ACTIVE !
    0 _SL-DGRAPH-AUDIO-PRESENT !
    _SL-PM-NONE _SL-PROMPT-MODE !
    OSC-SINE _SL-SHAPE ! 440 _SL-FREQUENCY !
    75 _SL-AMPLITUDE ! 500 _SL-DURATION !
    _SL-SEL-SHAPE _SL-SELECTED !
    0 _SL-PCM ! 0 _SL-RENDER-VALID ! 0 _SL-UNSAVED ! 0 _SL-LAST-ERROR !
    _SL-PLAY-S-NEVER _SL-LAST-PLAY-STATUS !
    0 _SL-LAST-PLAY-ERROR ! 0 _SL-LAST-PLAY-GENERATION !
    0 _SL-PLAY-OWNED ! 0 _SL-OWNED-GENERATION !
    0 _SL-OUTPUT-BLOCKED ! 0 _SL-SAVED-ONCE ! 0 _SL-WAV-BUF !

    \ Sound Lab keeps /soundlab.wav in its home.
    S" /soundlab.wav" _SL-CURRENT-INSTANCE @ CINST-HOME DUP PLACE-WRITABLE?
        _SL-REPLACE PLACE-VREPL!
    0<> ABORT" soundlab: its home cannot keep /soundlab.wav"
    _SL-RECOVER-OUTPUT IF -1 _SL-OUTPUT-BLOCKED ! THEN
    S" /soundlab.wav" _SL-CURRENT-INSTANCE @ CINST-HOME PLACE-RESOLVE NIP 0= IF
        -1 _SL-SAVED-ONCE !
    THEN
    _SL-WAV-CAP ALLOCATE
    0<> ABORT" soundlab: WAV scratch allocation failed" _SL-WAV-BUF !

    S" soundlab-body" UTUI-BY-ID _SL-E-BODY !
    S" sbar" UTUI-BY-ID _SL-E-SBAR !
    S" sbar-signal" UTUI-BY-ID _SL-E-SBAR-SIGNAL !
    S" sbar-state" UTUI-BY-ID _SL-E-SBAR-STATE !
    S" sbar-playback" UTUI-BY-ID _SL-E-SBAR-PLAYBACK !

    _SL-E-SBAR @ ?DUP IF
        UTUI-ELEM-RGN RGN-NEW DUP _SL-PROMPT-RGN !
        _SL-PROMPT-BUF _SL-PROMPT-CAP PRM-NEW DUP _SL-PROMPT !
        ['] _SL-PROMPT-SUBMIT OVER PRM-ON-SUBMIT
        ['] _SL-PROMPT-CANCEL OVER PRM-ON-CANCEL
        15 23 ROT PRM-COLORS!
    THEN
    _SL-E-BODY @ ?DUP IF
        UTUI-ELEM-RGN RGN-NEW _SL-PANEL-INIT
        _SL-FIELDS-NEW
        _SL-PANEL-RGN @ DGRAPH-NEW _SL-DGRAPH-WIDGET !
        _SL-DGRAPH-REBUILD DGRAPH-S-OK <>
            ABORT" soundlab: initial instrument graph"
        _SL-PANEL _SL-E-BODY @ UTUI-WIDGET-SET
    THEN
    S" save" ['] _SL-DO-SAVE UTUI-DO!
    S" reveal-output" ['] _SL-DO-REVEAL-OUTPUT UTUI-DO!
    S" render" ['] _SL-DO-RENDER UTUI-DO!
    S" play" ['] _SL-DO-PLAY UTUI-DO!
    S" edit" ['] _SL-DO-EDIT UTUI-DO!
    S" previous-shape" ['] _SL-DO-PREV-SHAPE UTUI-DO!
    S" next-shape" ['] _SL-DO-NEXT-SHAPE UTUI-DO!
    S" reset" ['] _SL-DO-RESET UTUI-DO!
    S" quit" ['] _SL-DO-QUIT UTUI-DO!
    S" about" ['] _SL-DO-ABOUT UTUI-DO!
    _SL-E-BODY @ ?DUP IF UTUI-FOCUS! THEN
    _SL-RENDER _SL-INIT-RENDER-IOR !
    _SL-INIT-RENDER-IOR @ IF
        S" Initial signal render failed; controls remain available"
        3000 ASHELL-TOAST-ERROR
    THEN ;

: SOUNDLAB-EVENT-CB  ( event instance -- consumed? )
    _SL-ACTIVATE
    _SL-PROMPT @ ?DUP IF
        DUP PRM-ACTIVE? IF WDG-HANDLE EXIT THEN DROP
    THEN
    \ Pointer input is the prompt's or UIDL's; the panel gets it through UIDL.
    DUP @ KEY-T-MOUSE = IF DROP 0 EXIT THEN
    _UTUI-MENU-OPEN @ IF DROP 0 EXIT THEN
    _SL-PANEL WDG-HANDLE ;

: SOUNDLAB-PAINT-CB  ( instance -- )
    _SL-ACTIVATE
    _SL-PROMPT @ ?DUP 0= IF EXIT THEN
    DUP PRM-ACTIVE? 0= IF DROP EXIT THEN DROP
    _SL-E-SBAR @ ?DUP IF UTUI-ELEM-RGN _SL-PROMPT @ PRM-SET-BOUNDS THEN
    _SL-PROMPT @ WDG-DRAW ;

: SOUNDLAB-TICK-CB  ( instance -- )
    _SL-ACTIVATE
    _SL-DGRAPH-WIDGET @ IF
        _SL-OWNED-ACTIVE? _SL-DGRAPH-OWNED-ACTIVE @ <>
        AUDIO-OUT-PRESENT? _SL-DGRAPH-AUDIO-PRESENT @ <> OR IF
            _SL-DGRAPH-INVALIDATE EXIT
        THEN
    THEN
    \ An audible sink that comes or goes changes only the playback label.
    AUDIO-OUT-SINK? _SL-STATUS-SINK @ <> IF _SL-UPDATE-STATUS THEN ;

: _SL-CLOSE-CONFIRMED  ( confirmed? context -- )
    DROP IF -1 _SL-DISCARD-ARMED ! ASHELL-QUIT THEN ;

\ An unsaved render defers the close to a question; agreeing to discard it
\ asks to close again, and that close goes ahead.
: SOUNDLAB-REQUEST-CLOSE-CB  ( reason instance -- decision )
    SWAP DROP _SL-ACTIVATE
    _SL-PROMPT @ ?DUP IF
        PRM-ACTIVE? IF
            S" Finish or cancel the Sound Lab prompt before closing"
            2400 ASHELL-TOAST-WARNING APP-CLOSE-D-CANCEL EXIT
        THEN
    THEN
    _SL-UNSAVED @ 0= IF APP-CLOSE-D-ALLOW EXIT THEN
    _SL-DISCARD-ARMED @ IF 0 _SL-DISCARD-ARMED ! APP-CLOSE-D-ALLOW EXIT THEN
    S" Close Sound Lab and discard the unsaved render?" S" Discard"
        ['] _SL-CLOSE-CONFIRMED 0 DLG-CONFIRM
    IF APP-CLOSE-D-DEFER ELSE APP-CLOSE-D-CANCEL THEN ;

: SOUNDLAB-SHUTDOWN-CB  ( instance -- )
    _SL-ACTIVATE
    _SL-STOP-OWNED-VOICE
    _SL-REPLACE VREPL-FINI DROP
    _SL-E-BODY @ ?DUP IF 0 SWAP UTUI-WIDGET-SET THEN
    _SL-PROMPT @ ?DUP IF PRM-FREE THEN
    _SL-PROMPT-RGN @ ?DUP IF RGN-FREE THEN
    _SL-DGRAPH-WIDGET @ ?DUP IF DGRAPH-FREE THEN
    _SL-FIELDS-FREE
    _SL-PANEL-RGN @ ?DUP IF RGN-FREE THEN
    _SL-PCM @ ?DUP IF PCM-FREE THEN
    _SL-WAV-BUF @ ?DUP IF FREE THEN
    0 _SL-PROMPT ! 0 _SL-PROMPT-RGN ! 0 _SL-PANEL-RGN !
    0 _SL-DGRAPH-WIDGET !
    0 _SL-DGRAPH-ACTIVE-A ! 0 _SL-DGRAPH-ACTIVE-U !
    0 _SL-DGRAPH-BOUND-H ! 0 _SL-DGRAPH-BOUND-W !
    0 _SL-DGRAPH-OWNED-ACTIVE !
    0 _SL-DGRAPH-AUDIO-PRESENT !
    0 _SL-PCM ! 0 _SL-WAV-BUF ! ;

\ ---------------------------------------------------------------------
\ Agent-visible component capabilities
\ ---------------------------------------------------------------------

CREATE _SL-NULL-SCHEMA CS-SIZE ALLOT
CREATE _SL-BOOL-SCHEMA CS-SIZE ALLOT
CREATE _SL-SUMMARY-SCHEMA CS-SIZE ALLOT
CREATE _SL-SHAPE-SCHEMA CS-SIZE ALLOT
CREATE _SL-FREQUENCY-SCHEMA CS-SIZE ALLOT
CREATE _SL-AMPLITUDE-SCHEMA CS-SIZE ALLOT
CREATE _SL-DURATION-SCHEMA CS-SIZE ALLOT
CREATE _SL-RESOURCE-SCHEMA CS-SIZE ALLOT

10 CONSTANT _SL-CAP-COUNT
CREATE SOUNDLAB-CAPS _SL-CAP-COUNT CAP-DESC * ALLOT
: SOUNDLAB-CAP-SHAPE      SOUNDLAB-CAPS ;
: SOUNDLAB-CAP-FREQUENCY  SOUNDLAB-CAPS CAP-DESC + ;
: SOUNDLAB-CAP-AMPLITUDE  SOUNDLAB-CAPS CAP-DESC 2 * + ;
: SOUNDLAB-CAP-DURATION   SOUNDLAB-CAPS CAP-DESC 3 * + ;
: SOUNDLAB-CAP-RENDER     SOUNDLAB-CAPS CAP-DESC 4 * + ;
: SOUNDLAB-CAP-ANALYSIS   SOUNDLAB-CAPS CAP-DESC 5 * + ;
: SOUNDLAB-CAP-SAVE       SOUNDLAB-CAPS CAP-DESC 6 * + ;
: SOUNDLAB-CAP-OUTPUT     SOUNDLAB-CAPS CAP-DESC 7 * + ;
: SOUNDLAB-CAP-PLAYBACK   SOUNDLAB-CAPS CAP-DESC 8 * + ;
: SOUNDLAB-CAP-PLAY       SOUNDLAB-CAPS CAP-DESC 9 * + ;

VARIABLE _SL-CAP-REQ
VARIABLE _SL-CAP-N

: _SL-CAP-FAIL  ( addr len -- status )
    CBUS-S-FAILED _SL-CAP-REQ @ CBR-ERROR!
    CBUS-S-FAILED ;

: _SL-CAP-SUMMARY-RESULT  ( request -- status )
    _SL-BUILD-SUMMARY
    _SL-SUMMARY-BUF _SL-SUMMARY-U @ ROT CBR.RESULT CV-STRING!
    IF S" Could not allocate Sound Lab result" _SL-CAP-FAIL
    ELSE CBUS-S-OK THEN ;

: _SL-CAP-SHAPE-HANDLER  ( request instance -- status )
    _SL-ACTIVATE DUP _SL-CAP-REQ !
    DUP CBR.ARGS DUP CV-DATA@ SWAP CV-LEN@ _SL-SHAPE-FROM-NAME
    0= IF 2DROP S" Shape must be sine, square, saw, triangle, or pulse" _SL-CAP-FAIL EXIT THEN
    DUP _SL-SHAPE @ <> IF _SL-SHAPE ! _SL-PARAM-CHANGED ELSE DROP THEN
    _SL-CAP-SUMMARY-RESULT ;

: _SL-CAP-FREQUENCY-HANDLER  ( request instance -- status )
    _SL-ACTIVATE DUP _SL-CAP-REQ !
    DUP CBR.ARGS CV-DATA@ DUP _SL-FREQ-MIN < OVER _SL-FREQ-MAX > OR IF
        DROP DROP S" Frequency is outside 40-2000 Hz" _SL-CAP-FAIL EXIT
    THEN
    DUP _SL-FREQUENCY @ <> IF _SL-FREQUENCY ! _SL-PARAM-CHANGED ELSE DROP THEN
    _SL-CAP-SUMMARY-RESULT ;

: _SL-CAP-AMPLITUDE-HANDLER  ( request instance -- status )
    _SL-ACTIVATE DUP _SL-CAP-REQ !
    DUP CBR.ARGS CV-DATA@ DUP _SL-AMP-MIN < OVER _SL-AMP-MAX > OR IF
        DROP DROP S" Amplitude is outside 0-100 percent" _SL-CAP-FAIL EXIT
    THEN
    DUP _SL-AMPLITUDE @ <> IF _SL-AMPLITUDE ! _SL-PARAM-CHANGED ELSE DROP THEN
    _SL-CAP-SUMMARY-RESULT ;

: _SL-CAP-DURATION-HANDLER  ( request instance -- status )
    _SL-ACTIVATE DUP _SL-CAP-REQ !
    DUP CBR.ARGS CV-DATA@ DUP _SL-DURATION-MIN < OVER _SL-DURATION-MAX > OR IF
        DROP DROP S" Duration is outside 100-2000 ms" _SL-CAP-FAIL EXIT
    THEN
    DUP _SL-DURATION @ <> IF _SL-DURATION ! _SL-PARAM-CHANGED ELSE DROP THEN
    _SL-CAP-SUMMARY-RESULT ;

: _SL-CAP-RENDER-HANDLER  ( request instance -- status )
    _SL-ACTIVATE DUP _SL-CAP-REQ !
    _SL-RENDER IF
        DROP S" Sound Lab render failed; previous PCM was kept" _SL-CAP-FAIL
    ELSE
        _SL-CAP-SUMMARY-RESULT
    THEN ;

: _SL-CAP-ANALYSIS-HANDLER  ( request instance -- status )
    _SL-ACTIVATE DUP _SL-CAP-REQ ! _SL-CAP-SUMMARY-RESULT ;

: _SL-CAP-SAVE-HANDLER  ( request instance -- status )
    _SL-ACTIVATE DUP _SL-CAP-REQ !
    _SL-SAVE 0= DUP ROT CBR.RESULT CV-BOOL!
    IF CBUS-S-OK ELSE
        S" Sound Lab WAV save failed" _SL-CAP-FAIL
    THEN ;

: _SL-CAP-OUTPUT-HANDLER  ( request instance -- status )
    _SL-ACTIVATE
    S" /soundlab.wav" ROT CBR.RESULT
        _SL-CURRENT-INSTANCE @ CINST-HOME SWAP IRES-PLACE!
    IF CBUS-S-FAILED ELSE CBUS-S-OK THEN ;

: _SL-CAP-PLAYBACK-HANDLER  ( request instance -- status )
    _SL-ACTIVATE DUP _SL-CAP-REQ ! _SL-CAP-SUMMARY-RESULT ;

: _SL-CAP-PLAY-HANDLER  ( request instance -- status )
    _SL-ACTIVATE DUP _SL-CAP-REQ !
    _SL-RENDER-VALID @ 0= IF
        DROP S" Render current settings before playback" _SL-CAP-FAIL EXIT
    THEN
    _SL-PLAY _SL-CAP-N !
    _SL-CAP-N @ AUDIO-OUT-S-OK = IF _SL-CAP-SUMMARY-RESULT EXIT THEN
    DROP _SL-CAP-N @ _SL-PLAY-ERROR-TEXT _SL-CAP-FAIL ;

: _SL-CAP-COMMON  ( cap -- )
    DUP CAP-DESC-INIT
    CAP-F-NEEDS-TARGET SWAP CAP.FLAGS ! ;

: _SL-CAP-SETUP  ( -- )
    _SL-NULL-SCHEMA CS-INIT CV-T-NULL _SL-NULL-SCHEMA CS-ALLOW!
    _SL-BOOL-SCHEMA CS-INIT CV-T-BOOL _SL-BOOL-SCHEMA CS-ALLOW!
    _SL-SUMMARY-SCHEMA CS-INIT CV-T-STRING _SL-SUMMARY-SCHEMA CS-ALLOW!
    _SL-SUMMARY-CAP _SL-SUMMARY-SCHEMA CS-MAX-LEN!
    _SL-SHAPE-SCHEMA CS-INIT CV-T-STRING _SL-SHAPE-SCHEMA CS-ALLOW!
    8 _SL-SHAPE-SCHEMA CS-MAX-LEN!
    _SL-FREQUENCY-SCHEMA CS-INIT CV-T-INT _SL-FREQUENCY-SCHEMA CS-ALLOW!
    _SL-FREQ-MIN _SL-FREQUENCY-SCHEMA CS-MIN!
    _SL-FREQ-MAX _SL-FREQUENCY-SCHEMA CS-MAX!
    _SL-AMPLITUDE-SCHEMA CS-INIT CV-T-INT _SL-AMPLITUDE-SCHEMA CS-ALLOW!
    _SL-AMP-MIN _SL-AMPLITUDE-SCHEMA CS-MIN!
    _SL-AMP-MAX _SL-AMPLITUDE-SCHEMA CS-MAX!
    _SL-DURATION-SCHEMA CS-INIT CV-T-INT _SL-DURATION-SCHEMA CS-ALLOW!
    _SL-DURATION-MIN _SL-DURATION-SCHEMA CS-MIN!
    _SL-DURATION-MAX _SL-DURATION-SCHEMA CS-MAX!
    _SL-RESOURCE-SCHEMA CS-INIT CV-T-RESOURCE _SL-RESOURCE-SCHEMA CS-ALLOW!
    IRES-VFS-URI-MAX _SL-RESOURCE-SCHEMA CS-MAX-LEN!

    SOUNDLAB-CAP-SHAPE _SL-CAP-COMMON
    CAP-K-COMMAND SOUNDLAB-CAP-SHAPE CAP.KIND !
    S" soundlab.shape.set" SOUNDLAB-CAP-SHAPE CAP.ID-U ! SOUNDLAB-CAP-SHAPE CAP.ID-A !
    S" Set waveform" SOUNDLAB-CAP-SHAPE CAP.TITLE-U ! SOUNDLAB-CAP-SHAPE CAP.TITLE-A !
    S" Select sine, square, saw, triangle, or pulse; render separately"
    SOUNDLAB-CAP-SHAPE CAP.DESC-U ! SOUNDLAB-CAP-SHAPE CAP.DESC-A !
    _SL-SHAPE-SCHEMA SOUNDLAB-CAP-SHAPE CAP.IN-SCHEMA !
    _SL-SUMMARY-SCHEMA SOUNDLAB-CAP-SHAPE CAP.OUT-SCHEMA !
    CAP-E-MUTATE SOUNDLAB-CAP-SHAPE CAP.EFFECTS !
    ['] _SL-CAP-SHAPE-HANDLER SOUNDLAB-CAP-SHAPE CAP.HANDLER-XT !

    SOUNDLAB-CAP-FREQUENCY _SL-CAP-COMMON
    CAP-K-COMMAND SOUNDLAB-CAP-FREQUENCY CAP.KIND !
    S" soundlab.frequency.set" SOUNDLAB-CAP-FREQUENCY CAP.ID-U ! SOUNDLAB-CAP-FREQUENCY CAP.ID-A !
    S" Set frequency" SOUNDLAB-CAP-FREQUENCY CAP.TITLE-U ! SOUNDLAB-CAP-FREQUENCY CAP.TITLE-A !
    S" Set oscillator frequency in Hz from 40 through 2000; render separately"
    SOUNDLAB-CAP-FREQUENCY CAP.DESC-U ! SOUNDLAB-CAP-FREQUENCY CAP.DESC-A !
    _SL-FREQUENCY-SCHEMA SOUNDLAB-CAP-FREQUENCY CAP.IN-SCHEMA !
    _SL-SUMMARY-SCHEMA SOUNDLAB-CAP-FREQUENCY CAP.OUT-SCHEMA !
    CAP-E-MUTATE SOUNDLAB-CAP-FREQUENCY CAP.EFFECTS !
    ['] _SL-CAP-FREQUENCY-HANDLER SOUNDLAB-CAP-FREQUENCY CAP.HANDLER-XT !

    SOUNDLAB-CAP-AMPLITUDE _SL-CAP-COMMON
    CAP-K-COMMAND SOUNDLAB-CAP-AMPLITUDE CAP.KIND !
    S" soundlab.amplitude.set" SOUNDLAB-CAP-AMPLITUDE CAP.ID-U ! SOUNDLAB-CAP-AMPLITUDE CAP.ID-A !
    S" Set amplitude" SOUNDLAB-CAP-AMPLITUDE CAP.TITLE-U ! SOUNDLAB-CAP-AMPLITUDE CAP.TITLE-A !
    S" Set render amplitude from 0 through 100 percent; render separately"
    SOUNDLAB-CAP-AMPLITUDE CAP.DESC-U ! SOUNDLAB-CAP-AMPLITUDE CAP.DESC-A !
    _SL-AMPLITUDE-SCHEMA SOUNDLAB-CAP-AMPLITUDE CAP.IN-SCHEMA !
    _SL-SUMMARY-SCHEMA SOUNDLAB-CAP-AMPLITUDE CAP.OUT-SCHEMA !
    CAP-E-MUTATE SOUNDLAB-CAP-AMPLITUDE CAP.EFFECTS !
    ['] _SL-CAP-AMPLITUDE-HANDLER SOUNDLAB-CAP-AMPLITUDE CAP.HANDLER-XT !

    SOUNDLAB-CAP-DURATION _SL-CAP-COMMON
    CAP-K-COMMAND SOUNDLAB-CAP-DURATION CAP.KIND !
    S" soundlab.duration.set" SOUNDLAB-CAP-DURATION CAP.ID-U ! SOUNDLAB-CAP-DURATION CAP.ID-A !
    S" Set duration" SOUNDLAB-CAP-DURATION CAP.TITLE-U ! SOUNDLAB-CAP-DURATION CAP.TITLE-A !
    S" Set render duration in milliseconds from 100 through 2000; render separately"
    SOUNDLAB-CAP-DURATION CAP.DESC-U ! SOUNDLAB-CAP-DURATION CAP.DESC-A !
    _SL-DURATION-SCHEMA SOUNDLAB-CAP-DURATION CAP.IN-SCHEMA !
    _SL-SUMMARY-SCHEMA SOUNDLAB-CAP-DURATION CAP.OUT-SCHEMA !
    CAP-E-MUTATE SOUNDLAB-CAP-DURATION CAP.EFFECTS !
    ['] _SL-CAP-DURATION-HANDLER SOUNDLAB-CAP-DURATION CAP.HANDLER-XT !

    SOUNDLAB-CAP-RENDER _SL-CAP-COMMON
    CAP-K-COMMAND SOUNDLAB-CAP-RENDER CAP.KIND !
    S" soundlab.render" SOUNDLAB-CAP-RENDER CAP.ID-U ! SOUNDLAB-CAP-RENDER CAP.ID-A !
    S" Render signal" SOUNDLAB-CAP-RENDER CAP.TITLE-U ! SOUNDLAB-CAP-RENDER CAP.TITLE-A !
    S" Render current settings and return native PCM analysis"
    SOUNDLAB-CAP-RENDER CAP.DESC-U ! SOUNDLAB-CAP-RENDER CAP.DESC-A !
    _SL-NULL-SCHEMA SOUNDLAB-CAP-RENDER CAP.IN-SCHEMA !
    _SL-SUMMARY-SCHEMA SOUNDLAB-CAP-RENDER CAP.OUT-SCHEMA !
    CAP-E-MUTATE SOUNDLAB-CAP-RENDER CAP.EFFECTS !
    15000 SOUNDLAB-CAP-RENDER CAP.MAX-MS !
    ['] _SL-CAP-RENDER-HANDLER SOUNDLAB-CAP-RENDER CAP.HANDLER-XT !

    SOUNDLAB-CAP-ANALYSIS _SL-CAP-COMMON
    CAP-K-RESOURCE SOUNDLAB-CAP-ANALYSIS CAP.KIND !
    S" soundlab.analysis" SOUNDLAB-CAP-ANALYSIS CAP.ID-U ! SOUNDLAB-CAP-ANALYSIS CAP.ID-A !
    S" Signal analysis" SOUNDLAB-CAP-ANALYSIS CAP.TITLE-U ! SOUNDLAB-CAP-ANALYSIS CAP.TITLE-A !
    S" Read settings, render state, native metrics, output, and playback state"
    SOUNDLAB-CAP-ANALYSIS CAP.DESC-U ! SOUNDLAB-CAP-ANALYSIS CAP.DESC-A !
    _SL-SUMMARY-SCHEMA SOUNDLAB-CAP-ANALYSIS CAP.OUT-SCHEMA !
    CAP-E-OBSERVE SOUNDLAB-CAP-ANALYSIS CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR CAP-F-CONTEXT-DEFAULT OR
    SOUNDLAB-CAP-ANALYSIS CAP.FLAGS !
    ['] _SL-CAP-ANALYSIS-HANDLER SOUNDLAB-CAP-ANALYSIS CAP.HANDLER-XT !

    SOUNDLAB-CAP-SAVE _SL-CAP-COMMON
    CAP-K-COMMAND SOUNDLAB-CAP-SAVE CAP.KIND !
    S" soundlab.wav.save" SOUNDLAB-CAP-SAVE CAP.ID-U ! SOUNDLAB-CAP-SAVE CAP.ID-A !
    S" Save WAV" SOUNDLAB-CAP-SAVE CAP.TITLE-U ! SOUNDLAB-CAP-SAVE CAP.TITLE-A !
    S" Atomically publish the current render to /soundlab.wav"
    SOUNDLAB-CAP-SAVE CAP.DESC-U ! SOUNDLAB-CAP-SAVE CAP.DESC-A !
    _SL-NULL-SCHEMA SOUNDLAB-CAP-SAVE CAP.IN-SCHEMA !
    _SL-BOOL-SCHEMA SOUNDLAB-CAP-SAVE CAP.OUT-SCHEMA !
    CAP-E-PERSIST SOUNDLAB-CAP-SAVE CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR SOUNDLAB-CAP-SAVE CAP.FLAGS !
    15000 SOUNDLAB-CAP-SAVE CAP.MAX-MS !
    ['] _SL-CAP-SAVE-HANDLER SOUNDLAB-CAP-SAVE CAP.HANDLER-XT !

    SOUNDLAB-CAP-OUTPUT _SL-CAP-COMMON
    CAP-K-RESOURCE SOUNDLAB-CAP-OUTPUT CAP.KIND !
    S" soundlab.output" SOUNDLAB-CAP-OUTPUT CAP.ID-U ! SOUNDLAB-CAP-OUTPUT CAP.ID-A !
    S" WAV output" SOUNDLAB-CAP-OUTPUT CAP.TITLE-U ! SOUNDLAB-CAP-OUTPUT CAP.TITLE-A !
    S" Return the durable VFS resource reserved for Sound Lab WAV output"
    SOUNDLAB-CAP-OUTPUT CAP.DESC-U ! SOUNDLAB-CAP-OUTPUT CAP.DESC-A !
    _SL-RESOURCE-SCHEMA SOUNDLAB-CAP-OUTPUT CAP.OUT-SCHEMA !
    CAP-E-OBSERVE SOUNDLAB-CAP-OUTPUT CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR SOUNDLAB-CAP-OUTPUT CAP.FLAGS !
    ['] _SL-CAP-OUTPUT-HANDLER SOUNDLAB-CAP-OUTPUT CAP.HANDLER-XT !

    SOUNDLAB-CAP-PLAYBACK _SL-CAP-COMMON
    CAP-K-RESOURCE SOUNDLAB-CAP-PLAYBACK CAP.KIND !
    S" soundlab.playback.status" SOUNDLAB-CAP-PLAYBACK CAP.ID-U ! SOUNDLAB-CAP-PLAYBACK CAP.ID-A !
    S" Playback status" SOUNDLAB-CAP-PLAYBACK CAP.TITLE-U ! SOUNDLAB-CAP-PLAYBACK CAP.TITLE-A !
    S" Observe AudioOut device mode, status bits, generation, and last play result"
    SOUNDLAB-CAP-PLAYBACK CAP.DESC-U ! SOUNDLAB-CAP-PLAYBACK CAP.DESC-A !
    _SL-SUMMARY-SCHEMA SOUNDLAB-CAP-PLAYBACK CAP.OUT-SCHEMA !
    CAP-E-OBSERVE SOUNDLAB-CAP-PLAYBACK CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR SOUNDLAB-CAP-PLAYBACK CAP.FLAGS !
    ['] _SL-CAP-PLAYBACK-HANDLER SOUNDLAB-CAP-PLAYBACK CAP.HANDLER-XT !

    SOUNDLAB-CAP-PLAY _SL-CAP-COMMON
    CAP-K-COMMAND SOUNDLAB-CAP-PLAY CAP.KIND !
    S" soundlab.play" SOUNDLAB-CAP-PLAY CAP.ID-U ! SOUNDLAB-CAP-PLAY CAP.ID-A !
    S" Play render" SOUNDLAB-CAP-PLAY CAP.TITLE-U ! SOUNDLAB-CAP-PLAY CAP.TITLE-A !
    S" Submit the current valid render to AudioOut; host dispatch is synchronous"
    SOUNDLAB-CAP-PLAY CAP.DESC-U ! SOUNDLAB-CAP-PLAY CAP.DESC-A !
    _SL-NULL-SCHEMA SOUNDLAB-CAP-PLAY CAP.IN-SCHEMA !
    _SL-SUMMARY-SCHEMA SOUNDLAB-CAP-PLAY CAP.OUT-SCHEMA !
    CAP-E-EXTERNAL SOUNDLAB-CAP-PLAY CAP.EFFECTS !
    \ No hard capability deadline is advertised: the driver's five-second
    \ guest wait cannot preempt a synchronous emulator host callback.
    ['] _SL-CAP-PLAY-HANDLER SOUNDLAB-CAP-PLAY CAP.HANDLER-XT ! ;

CREATE SOUNDLAB-COMP-DESC COMP-DESC ALLOT

: _SOUNDLAB-COMP-SETUP  ( -- )
    _SL-CAP-SETUP
    SOUNDLAB-COMP-DESC COMP-DESC-INIT
    \ Sound Lab keeps its project in its home.
    PLACES-NEED-HOME SOUNDLAB-COMP-DESC COMP.PLACE-NEEDS !
    S" org.akashic.soundlab"
    SOUNDLAB-COMP-DESC COMP.ID-U ! SOUNDLAB-COMP-DESC COMP.ID-A !
    S" 0.2.0"
    SOUNDLAB-COMP-DESC COMP.VERSION-U ! SOUNDLAB-COMP-DESC COMP.VERSION-A !
    _SL-STATE-SIZE SOUNDLAB-COMP-DESC COMP.STATE-SIZE !
    SOUNDLAB-CAPS SOUNDLAB-COMP-DESC COMP.CAPS-A !
    _SL-CAP-COUNT SOUNDLAB-COMP-DESC COMP.CAPS-N ! ;

: SOUNDLAB-ENTRY  ( desc -- )
    _SOUNDLAB-COMP-SETUP
    DUP APP-DESC-INIT
    SOUNDLAB-COMP-DESC       OVER APP.COMP-DESC !
    ['] SOUNDLAB-INIT-CB OVER APP.INIT-XT !
    ['] SOUNDLAB-EVENT-CB OVER APP.EVENT-XT !
    ['] SOUNDLAB-TICK-CB OVER APP.TICK-XT !
    ['] SOUNDLAB-PAINT-CB OVER APP.PAINT-XT !
    ['] SOUNDLAB-SHUTDOWN-CB OVER APP.SHUTDOWN-XT !
    ['] _SL-ACTIVATE OVER APP.ACTIVATE-XT !
    ['] SOUNDLAB-REQUEST-CLOSE-CB OVER APP.REQUEST-CLOSE-XT !
    APP-F-TICK-WHEN-CLEAN OVER APP.FLAGS !
    S" tui/applets/soundlab/soundlab.uidl"
    ROT DUP >R APP.UIDL-FILE-U ! R@ APP.UIDL-FILE-A !
    0 R@ APP.WIDTH ! 0 R@ APP.HEIGHT !
    S" Sound Lab" R@ APP.TITLE-U ! R> APP.TITLE-A ! ;

CREATE SOUNDLAB-DESC APP-DESC ALLOT

: SOUNDLAB-RUN  ( -- )
    SOUNDLAB-DESC SOUNDLAB-ENTRY
    SOUNDLAB-DESC ASHELL-RUN ;
