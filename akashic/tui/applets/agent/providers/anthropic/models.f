\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  models.f - The Anthropic provider's model catalog
\ =====================================================================
\  The catalog is the provider's run-settings port (run-settings.f): the
\  models a user picks from in the Agent's settings, each with the effort
\  levels the API takes.  It is fixed, so it is ready at once and needs no
\  request: Claude Opus 5.5, the default, Claude Sonnet 5.5 and Claude
\  Haiku 5.5, by their exact API ids.  Every model takes the efforts low,
\  medium, high, xhigh and max; medium is each one's default, set in every
\  request rather than left to the API's own default.  None has a service
\  tier or a verbosity setting.  Claude Opus 5.5 and Claude Sonnet 5.5
\  have server-side fallback, which retries a request their safety
\  classifiers decline on the model Anthropic names for it; Claude Haiku
\  5.5 has none, and its requests carry no fallbacks field.
\
\  A choice writes the model's id, the effort's and whether to ask for
\  fallback into the configuration the catalog drives, the provider's
\  own.  A turn that names its model in a designation gets a copy
\  configured the same way (ANTMC-DESIGNATE).  Each model keeps the
\  configuration flags it takes in its record's provider cell.
\ =====================================================================

PROVIDED akashic-ant-models

REQUIRE config.f
REQUIRE ../../run-settings.f

3 CONSTANT ANTMC-MODELS
5 CONSTANT ANTMC-EFFORTS

\ The effort selected when a model is chosen: medium.
1 CONSTANT ANTMC-DEFAULT-EFFORT

  0 CONSTANT _ANTMC-SETTINGS
_ANTMC-SETTINGS AGENT-RUN-SETTINGS-SIZE + CONSTANT _ANTMC-CONFIG
_ANTMC-CONFIG 8 + CONSTANT _ANTMC-MODEL-DESCS
_ANTMC-MODEL-DESCS ANTMC-MODELS AGENT-RUN-MODEL-SIZE * + CONSTANT _ANTMC-MODEL-PTRS
_ANTMC-MODEL-PTRS ANTMC-MODELS CELLS + CONSTANT _ANTMC-EFFORT-DESCS
_ANTMC-EFFORT-DESCS ANTMC-EFFORTS AGENT-RUN-CHOICE-SIZE * + CONSTANT _ANTMC-EFFORT-PTRS
_ANTMC-EFFORT-PTRS ANTMC-EFFORTS CELLS + CONSTANT ANTHROPIC-CATALOG-SIZE

: ANTMC.SETTINGS     ( catalog -- settings ) _ANTMC-SETTINGS + ;
: ANTMC.CONFIG       ( catalog -- a ) _ANTMC-CONFIG + ;
: ANTMC.MODEL-PTRS   ( catalog -- a ) _ANTMC-MODEL-PTRS + ;
: ANTMC.EFFORT-PTRS  ( catalog -- a ) _ANTMC-EFFORT-PTRS + ;

: _ANTMC-MODEL  ( index catalog -- model )
    _ANTMC-MODEL-DESCS + SWAP AGENT-RUN-MODEL-SIZE * + ;

: _ANTMC-EFFORT  ( index catalog -- choice )
    _ANTMC-EFFORT-DESCS + SWAP AGENT-RUN-CHOICE-SIZE * + ;

: _ANTMC-BUMP  ( catalog -- ) 1 SWAP ANTMC.SETTINGS ARSET.REVISION +! ;

\ ---------------------------------------------------------------------
\  Writing the choice into the configuration
\ ---------------------------------------------------------------------

VARIABLE _ANTMCW-M

\ Asks for fallback in CONFIG when MODEL has it, and not otherwise.
: _ANTMC-FALLBACKS!  ( model config -- )
    SWAP ARMODEL.CONTEXT @ ANTC-F-FALLBACKS AND
    OVER ANTC.FLAGS @ ANTC-F-FALLBACKS INVERT AND OR SWAP ANTC.FLAGS ! ;

\ Writes MODEL's id, its selected effort and its fallback into CONFIG.
: _ANTMC-CONFIGURE  ( model config -- status )
    2DUP _ANTMC-FALLBACKS!
    SWAP _ANTMCW-M ! >R
    _ANTMCW-M @ ARMODEL-ID R@ ANTC-MODEL! IF R> DROP ARSET-S-CAPACITY EXIT THEN
    _ANTMCW-M @ ARMODEL-SELECTED-EFFORT ?DUP IF ARCH-ID ELSE 0 0 THEN
    R> ANTC-EFFORT! IF ARSET-S-CAPACITY ELSE ARSET-S-OK THEN ;

\ Points the catalog at CONFIG, the configuration its choices drive, and
\ writes the current choice into it.
: ANTMC-CONFIG!  ( config catalog -- status )
    2DUP ANTMC.CONFIG !
    ANTMC.SETTINGS ARSET-SELECTED-MODEL ?DUP 0= IF DROP ARSET-S-OK EXIT THEN
    SWAP _ANTMC-CONFIGURE ;

: _ANTMC-APPLY  ( catalog -- status )
    DUP ANTMC.CONFIG @ ?DUP 0= IF DROP ARSET-S-OK EXIT THEN
    SWAP ANTMC.SETTINGS ARSET-SELECTED-MODEL ?DUP 0= IF DROP ARSET-S-OK EXIT THEN
    SWAP _ANTMC-CONFIGURE ;

\ ---------------------------------------------------------------------
\  The run-settings port
\ ---------------------------------------------------------------------

VARIABLE _ANTMCS-C
VARIABLE _ANTMCS-I
VARIABLE _ANTMCS-M

\ Clears the SELECTED flag of each of MODEL's efforts.
: _ANTMC-UNSELECT-EFFORTS  ( model -- )
    ANTMC-EFFORTS 0 ?DO
        I OVER ARMODEL-EFFORT-NTH ?DUP IF
            DUP ARCH.FLAGS @ ARCH-F-SELECTED INVERT AND SWAP ARCH.FLAGS !
        THEN
    LOOP
    DROP ;

: _ANTMC-MODEL-SELECT  ( index catalog -- status )
    _ANTMCS-C ! _ANTMCS-I !
    _ANTMCS-I @ 0< _ANTMCS-I @ ANTMC-MODELS >= OR IF ARSET-S-INVALID EXIT THEN
    ANTMC-MODELS 0 DO
        I _ANTMCS-C @ _ANTMC-MODEL DUP ARMODEL.FLAGS @
        ARMODEL-F-SELECTED INVERT AND SWAP ARMODEL.FLAGS !
    LOOP
    _ANTMCS-I @ _ANTMCS-C @ _ANTMC-MODEL DUP _ANTMCS-M !
    DUP ARMODEL.FLAGS @ ARMODEL-F-SELECTED OR SWAP ARMODEL.FLAGS !
    _ANTMCS-I @ _ANTMCS-C @ ANTMC.SETTINGS ARSET.SELECTED !
    _ANTMCS-M @ _ANTMC-UNSELECT-EFFORTS
    ANTMC-DEFAULT-EFFORT _ANTMCS-M @ ARMODEL-EFFORT-NTH
    DUP ARCH.FLAGS @ ARCH-F-SELECTED OR SWAP ARCH.FLAGS !
    ARVERB-AUTO _ANTMCS-C @ ANTMC.SETTINGS ARSET.VERBOSITY !
    _ANTMCS-C @ _ANTMC-BUMP
    _ANTMCS-C @ _ANTMC-APPLY ;

: _ANTMC-EFFORT-SELECT  ( index catalog -- status )
    _ANTMCS-C ! _ANTMCS-I !
    _ANTMCS-C @ ANTMC.SETTINGS ARSET-SELECTED-MODEL DUP 0= IF
        DROP ARSET-S-INVALID EXIT
    THEN
    _ANTMCS-M !
    _ANTMCS-I @ 0< _ANTMCS-I @ _ANTMCS-M @ ARMODEL.EFFORTS-N @ >= OR IF
        ARSET-S-INVALID EXIT
    THEN
    _ANTMCS-M @ _ANTMC-UNSELECT-EFFORTS
    _ANTMCS-I @ _ANTMCS-M @ ARMODEL-EFFORT-NTH
    DUP ARCH.FLAGS @ ARCH-F-SELECTED OR SWAP ARCH.FLAGS !
    _ANTMCS-C @ _ANTMC-BUMP
    _ANTMCS-C @ _ANTMC-APPLY ;

\ No model has a tier: only "none", -1, is a choice.
: _ANTMC-TIER-SELECT  ( index catalog -- status )
    DROP -1 = IF ARSET-S-OK ELSE ARSET-S-UNSUPPORTED THEN ;

\ No model takes a verbosity: only its own, automatic, is a choice.
: _ANTMC-VERBOSITY  ( verbosity catalog -- status )
    DROP ARVERB-AUTO = IF ARSET-S-OK ELSE ARSET-S-UNSUPPORTED THEN ;

\ The catalog is fixed, so it is always ready: a refresh has nothing to
\ fetch, and a cancellation nothing to stop.  Both keep the user's choice.
: _ANTMC-REFRESH  ( catalog -- status )
    ARSET-STATE-READY OVER ANTMC.SETTINGS ARSET.STATE !
    _ANTMC-BUMP ARSET-S-OK ;

: _ANTMC-POLL  ( catalog -- status ) DROP ARSET-S-OK ;

: _ANTMC-CANCEL  ( catalog -- status ) DROP ARSET-S-OK ;

\ ---------------------------------------------------------------------
\  Designations
\ ---------------------------------------------------------------------

VARIABLE _ANTMCD-D
VARIABLE _ANTMCD-CONFIG

\ Configures CONFIG, a copy of the provider's, for the model and effort
\ DESIGNATION names, when the catalog offers exactly those: an ARSET-
\ status.
: ANTMC-DESIGNATE  ( designation config catalog -- status )
    SWAP _ANTMCD-CONFIG ! SWAP DUP _ANTMCD-D !
    SWAP ANTMC.SETTINGS ARSET-DESIGNATION ?DUP IF NIP EXIT THEN
    DUP _ANTMCD-CONFIG @ _ANTMC-FALLBACKS!
    ARMODEL-ID _ANTMCD-CONFIG @ ANTC-MODEL! IF ARSET-S-CAPACITY EXIT THEN
    _ANTMCD-D @ ARDES-EFFORT _ANTMCD-CONFIG @ ANTC-EFFORT!
    IF ARSET-S-CAPACITY ELSE ARSET-S-OK THEN ;

\ ---------------------------------------------------------------------
\  Construction
\ ---------------------------------------------------------------------

: _ANTMC-CHOICE  ( id-a id-u label-a label-u desc-a desc-u flags choice -- )
    >R R@ AGENT-RUN-CHOICE-SIZE 0 FILL
    R@ ARCH.FLAGS !
    R@ ARCH.DESC-U ! R@ ARCH.DESC-A !
    R@ ARCH.LABEL-U ! R@ ARCH.LABEL-A !
    R@ ARCH.ID-U ! R> ARCH.ID-A ! ;

VARIABLE _ANTMCI-C

: _ANTMC-EFFORTS  ( -- )
    S" low" S" Low" S" Least thinking; the quickest, cheapest replies" 0
    0 _ANTMCI-C @ _ANTMC-EFFORT _ANTMC-CHOICE
    S" medium" S" Medium" S" Balanced thinking for everyday work" ARCH-F-DEFAULT
    1 _ANTMCI-C @ _ANTMC-EFFORT _ANTMC-CHOICE
    S" high" S" High" S" Deeper thinking for harder work" 0
    2 _ANTMCI-C @ _ANTMC-EFFORT _ANTMC-CHOICE
    S" xhigh" S" Extra high" S" More thinking for long, hard tasks" 0
    3 _ANTMCI-C @ _ANTMC-EFFORT _ANTMC-CHOICE
    S" max" S" Max" S" As much thinking as the task takes" 0
    4 _ANTMCI-C @ _ANTMC-EFFORT _ANTMC-CHOICE
    ANTMC-EFFORTS 0 DO
        I _ANTMCI-C @ _ANTMC-EFFORT
        _ANTMCI-C @ ANTMC.EFFORT-PTRS I CELLS + !
    LOOP ;

: _ANTMC-MODEL-DESC  ( id-a id-u label-a label-u desc-a desc-u flags priority model -- )
    >R R@ AGENT-RUN-MODEL-SIZE 0 FILL
    R@ ARMODEL.PRIORITY ! R@ ARMODEL.FLAGS !
    R@ ARMODEL.DESC-U ! R@ ARMODEL.DESC-A !
    R@ ARMODEL.LABEL-U ! R@ ARMODEL.LABEL-A !
    R@ ARMODEL.ID-U ! R@ ARMODEL.ID-A !
    1000000 R@ ARMODEL.CONTEXT-WINDOW !
    _ANTMCI-C @ ANTMC.EFFORT-PTRS R@ ARMODEL.EFFORTS-A !
    ANTMC-EFFORTS R> ARMODEL.EFFORTS-N ! ;

: _ANTMC-MODELS  ( -- )
    S" claude-opus-5-5" S" Claude Opus 5.5"
    S" Anthropic's most capable model for complex and agentic work"
    ARMODEL-F-TEXT ARMODEL-F-IMAGE OR ARMODEL-F-DEFAULT OR
    1 0 _ANTMCI-C @ _ANTMC-MODEL _ANTMC-MODEL-DESC
    S" claude-sonnet-5-5" S" Claude Sonnet 5.5"
    S" Fast and capable for everyday work"
    ARMODEL-F-TEXT ARMODEL-F-IMAGE OR
    2 1 _ANTMCI-C @ _ANTMC-MODEL _ANTMC-MODEL-DESC
    S" claude-haiku-5-5" S" Claude Haiku 5.5"
    S" The fastest and least costly"
    ARMODEL-F-TEXT ARMODEL-F-IMAGE OR
    3 2 _ANTMCI-C @ _ANTMC-MODEL _ANTMC-MODEL-DESC
    ANTC-F-FALLBACKS 0 _ANTMCI-C @ _ANTMC-MODEL ARMODEL.CONTEXT !
    ANTC-F-FALLBACKS 1 _ANTMCI-C @ _ANTMC-MODEL ARMODEL.CONTEXT !
    ANTMC-MODELS 0 DO
        I _ANTMCI-C @ _ANTMC-MODEL
        _ANTMCI-C @ ANTMC.MODEL-PTRS I CELLS + !
    LOOP ;

\ A catalog in CATALOG's memory, ready, with Claude Opus 5.5 at medium
\ effort chosen.  It drives no configuration until ANTMC-CONFIG!.
: ANTMC-INIT  ( catalog -- )
    DUP _ANTMCI-C ! ANTHROPIC-CATALOG-SIZE 0 FILL
    _ANTMCI-C @ ANTMC.SETTINGS ARSET-INIT
    _ANTMCI-C @ _ANTMCI-C @ ANTMC.SETTINGS ARSET.CONTEXT !
    _ANTMCI-C @ ANTMC.MODEL-PTRS _ANTMCI-C @ ANTMC.SETTINGS ARSET.MODELS-A !
    ANTMC-MODELS _ANTMCI-C @ ANTMC.SETTINGS ARSET.MODELS-N !
    ['] _ANTMC-REFRESH _ANTMCI-C @ ANTMC.SETTINGS ARSET.REFRESH-XT !
    ['] _ANTMC-POLL _ANTMCI-C @ ANTMC.SETTINGS ARSET.POLL-XT !
    ['] _ANTMC-CANCEL _ANTMCI-C @ ANTMC.SETTINGS ARSET.CANCEL-XT !
    ['] _ANTMC-MODEL-SELECT _ANTMCI-C @ ANTMC.SETTINGS ARSET.MODEL-XT !
    ['] _ANTMC-EFFORT-SELECT _ANTMCI-C @ ANTMC.SETTINGS ARSET.EFFORT-XT !
    ['] _ANTMC-TIER-SELECT _ANTMCI-C @ ANTMC.SETTINGS ARSET.TIER-XT !
    ['] _ANTMC-VERBOSITY _ANTMCI-C @ ANTMC.SETTINGS ARSET.VERBOSITY-XT !
    _ANTMC-EFFORTS
    _ANTMC-MODELS
    ARSET-STATE-READY _ANTMCI-C @ ANTMC.SETTINGS ARSET.STATE !
    0 _ANTMCI-C @ _ANTMC-MODEL-SELECT DROP ;
