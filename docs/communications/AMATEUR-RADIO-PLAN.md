# Akashic communications and the Amateur Radio Practice

Base plan adopted 2026-12-04. The stage order, library ownership and first
packet exchange are settled. This work has its own development track alongside
the five Practices in Fantasy Engine’s first-release plan
(`fantasy-engine/dev/PLAN.md`, decision 26).

An operator should be able to take Leviathan to a station, receive a packet,
inspect what the other station sent, reply and find the contact in the log
after a restart. At home, the same operator can replay the few seconds of a
recording in which the decoder lost the signal. Reading that recording on
Leviathan is the first piece the project can build and test.

Akashic will own the general-purpose signal processing, framing and message
delivery libraries. Amateur packet radio supplies their first interoperable
formats and an independent test of timing. An acoustic telemetry instrument can
use the sample and modem layers directly. A station with an external packet
modem can enter at the frame layer. Both can run headless. MegaPad owns any
new device interface, Fantasy Engine supplies the repeatable machine setup,
and the Amateur Radio Practice will bring the qualified capabilities together
for an operator.

## What the existing system supplies

The starting revisions are Akashic `c05d3a1e`, MegaPad `95d0c6a3` and
Fantasy Engine `36780570`. These findings come from their source and
documentation. The performance and reception measurements below are work for
the implementation stages.

| Existing facility | Consequence for the radio work |
| --- | --- |
| Akashic’s pulse-code modulation (PCM) buffers, oscillators and WAV files | Use them to make and exchange recordings. The WAV decoder produces half-precision floating-point samples, while the encoder writes signed 16-bit PCM. Specify the representation at each boundary. The current PCM resampler selects the nearest input sample. [PCM buffers](../audio/pcm.md) · [WAV conversion](../audio/wav.md) · [Oscillators](../audio/osc.md) |
| Filters, Fourier transforms and numeric kernels | Akashic already has finite impulse response (FIR) filters, a biquad, cross-correlation and spectral analysis. The biquad clears its history on each call, and the half-precision fast Fourier transform (FFT) uses module-wide scratch. Extend the relevant computation with caller-owned history or scratch when a streaming consumer needs it. Fixed point, wider accumulation and tile operations are available for measurement. [Filters](../math/filter.md) · [FFT](../math/fft.md) · [Accumulators](../math/accum.md) · [Spectral analysis](../audio/analysis/spectral.md) |
| Byte transport, queues and integrity checks | The cooperative byte port (NIO) reports short reads and writes, and its in-memory duplex adapter can force both. Use it to exercise an external modem connection. Channels already buffer bounded work between tasks. Akashic’s hardware-backed cyclic redundancy checks (CRCs) cover 32 and 64 bits. The packet frame needs a particular 16-bit CRC. [NIO](../net/io-port.md) · [Memory duplex adapter](../../akashic/net/transports/memory-duplex.f) · [Channels](../concurrency/channel.md) · [CRC](../math/crc.md) |
| MegaPad audio output | The hosted device captures a buffer submitted by the guest. That makes the transmitted waveform available for inspection. Live receiver input, continuous audio and transmitter control each need device qualification. See MegaPad’s `docs/audio-output.md` at the revision above. |
| Durable records | Use Akashic’s transactional storage for station records and its named volume access, called places, for recordings. Its Concise Binary Object Representation (CBOR) codec is available for structured local records. Each radio protocol determines its own over-the-air format. [Storage](../persistence/storage.md) · [Places](../utils/fs/places.md) · [CBOR](../cbor/cbor.md) |

## Stage 1. Foundation

**First slice.** Feed a short mono recording through a headless guest in
uneven blocks. Start with little-endian signed 16-bit PCM at 48,000 frames per
second. Number frames from the start of the capture and identify the clock
that produced them. With this format, one second occupies 96,000 bytes.
A caller should be able to process a minute of audio with a small working
buffer, including when the original recording is longer than available RAM.
Read the signed samples directly for the byte-exact fixture. Reuse the WAV
format reader where the source is a WAV file and extend it for incremental
input when necessary.

Use three interfaces so a caller can choose the unit its equipment supplies.

- **Samples.** A block describes its encoding and layout, rate, clock,
  first frame index, frame count and gap status. For complex signals, identify
  the in-phase and quadrature components (I/Q) explicitly. The first modem
  uses real mono audio. A producer can attach a UTC time and its uncertainty
  when it knows them. A receiver can recover symbol timing from changes in the
  waveform and the spacing between samples, even with an unknown UTC time.
- **Bytes.** Keep NIO’s existing progress and cancellation rules. A busy
  port may consume part of a buffer, and a zero-byte successful read means
  the caller can poll again. A consumer retains the unfinished portion and
  handles an explicit end of stream.
- **Packet frames.** Deliver one whole packet frame with its length, port and
  source. For an external modem, distinguish the time the host received the
  frame from any sampling time the modem actually supplies. Define when the
  consumer takes ownership and when the producer may reuse storage. An
  undersized destination reports the required space. A full queue reports
  backpressure, while a live sampler that overruns reports the gap. Buffer
  sizes follow the caller’s resources and the wire format’s own limits.

Alongside the sample reader, build an incremental bit reader and writer with
explicit bit order, then add the software frame check used by AX.25 amateur
packet radio. For the CRC-16/X-25 profile, the nine ASCII bytes
`123456789` must produce `0x906E`. Compare the two check bytes and their
wire order with an independently encoded frame. That catches a byte-order
error even when the numeric CRC is correct. [AX.25 v2.2, sections 3.6–3.8](https://tapr.org/pdf/AX25.2.2.pdf) · [16-bit frame-check algorithm, RFC 1662 Appendix C.2](https://www.rfc-editor.org/rfc/rfc1662.html#appendix-C.2)

**Foundation is complete when** the guest produces the expected samples,
indices, bits and CRCs for each fixture delivered whole, one sample or bit
at a time and in irregular blocks. Interleave two independently owned
contexts, stall one consumer, split an octet and inject a sample gap. Check
the reported position of the gap, recovery after reset and whole-frame retry
with a larger destination. Keep the source bytes, expected values and chunk
schedule with the tests.

**Implemented in the guest.** Bounded recording replay, timed sample blocks, incremental bit I/O, the X-25 frame check and a whole-frame port now have working Akashic interfaces. The guest regression exercises byte-exact replay, split delivery, two independent readers, a missing sample interval and a stalled packet consumer. [Foundation interfaces and reproduction](foundation.md)

## Stage 2. Primary packet radio

The first station-to-station exchange uses an AX.25 unnumbered information
(UI) frame. It carries a source, destination and payload without opening a
connection. Implement the address fields, optional repeater path, control
and protocol identifier once. Both ways of attaching a modem use the same
frame bytes, from the first address through the last information octet.

| Attachment | Who does the work |
| --- | --- |
| Native audio modem | Akashic appends the frame check and inserts a zero after five consecutive one bits inside the frame. It adds High-Level Data Link Control (HDLC) flags at the boundaries, then encodes zero bits as tone changes (NRZI). Its audio frequency-shift keying (AFSK) modem uses 1,200 and 2,200 Hz tones at 1,200 symbols per second. The receiver recovers timing and validates the frame before delivery. [AX.25 v2.2, section 3](https://tapr.org/pdf/AX25.2.2.pdf) · [Dire Wolf reference generator](https://raw.githubusercontent.com/wb2osz/direwolf/1.7/src/gen_packets.c) |
| External terminal node controller (TNC) | The KISS host protocol wraps the same bytes with a port/command byte, delimiters and escaping for NIO. The TNC handles the radio frame check, flags, modulation and channel access. Test literal delimiter and escape bytes in the payload, an escape split across two reads, back-to-back frames and a disconnect partway through a write. [Original KISS protocol, sections 2–4](https://www.ka9q.net/papers/kiss.html) |

Build and check the KISS path as soon as the frame codec works. In the
sample path, start with a detector that compares energy at the two tone
frequencies and uses transitions to correct its estimate of symbol timing.
Preserve oscillator phase, filter history and fractional symbol phase across
calls. Start the receiver at different offsets from the transmitter. A
second fixture at 44,100 samples per second yields 36.75 samples per symbol
and exposes a modem that silently rounds the symbol period.

Where rates differ, add a band-limited streaming resampler. Measure its
passband and alias rejection with known tones before choosing filter length
and accumulator precision. At 48,000 frames per second a 480-frame input
block spans 10 milliseconds. Use decoded frames, guest cycles per sample
and peak working bytes to choose a numeric format for the shared kernel.
Evaluate the MegaPad tile engine if the measurements warrant it, including
the time spent moving data onto and off the tiles in the comparison.

**Primary qualification.** Two independently booted Leviathan instances
exchange addressed frames in both directions through a simulated audio
channel in Fantasy Engine. The receiving machine gets the samples, rate
and block positions and must find the symbol and frame boundaries for itself.
The channel model first copies samples unchanged, then adds
repeatable noise with a declared bandwidth and seed. Give each direction
ten numbered frames with known payloads. Require all ten exactly once at
the peer on clean audio and on a fixed, seeded noisy recording at a proposed
reference point of +18 dB signal-to-noise ratio. Measure that ratio over the
active signal interval at the receiver input. Verify the noisy fixture with
an independent decoder before freezing it. Silence and a deliberately bad
frame check must each yield zero delivered frames in their control cases,
and the next good frame must arrive intact.

Use Dire Wolf in both directions as a separate interoperability check. Its
`gen_packets` tool writes a WAV file for Akashic to receive, and its
`atest` tool decodes guest-generated audio. Connect NIO to the software
TNC over a local serial or TCP byte stream with radio output disconnected.
Compare addresses and payload bytes in both directions. Record tool
revision and settings, fixture hashes, seeds, sent and received counts and
unexpected deliveries. Disable optional frame repair for the bad-check
control. Sweep noise, frequency offset and sample-clock drift separately
to find where reception fails, and report the share of frames lost at each
point. Register guest fixtures with Fantasy Engine’s test selector so a
second checkout can reproduce the result.
[Dire Wolf generator](https://raw.githubusercontent.com/wb2osz/direwolf/1.7/src/gen_packets.c) · [Dire Wolf decoder](https://raw.githubusercontent.com/wb2osz/direwolf/1.7/src/atest.c) · [Dire Wolf KISS interface](https://raw.githubusercontent.com/wb2osz/direwolf/1.7/src/kiss_frame.c)

**Offline packet exchange qualified.** Two independently booted Leviathan stations delivered all ten addressed frames in each direction under both clean and seeded +18 dB conditions, at 44.1 and 48 kHz. Dire Wolf decoded the same four noisy captures with repair disabled. A private serial TNC exchanged binary frames in both directions, and both guest rate conversions delivered their packets. The Akashic implementation is in `35bb7165`. Fantasy Engine's qualification and frozen fixture identities are in `b381e584` on `amateur-radio-channel`. The hosted cost comparison covers scalar arithmetic and operand transfer to the tile engine. On one emulated 100 MHz MP64 core, transmitting 48 samples took 0.330 ms and receiving them took 1.285 ms. The samples span 1 ms at 48 kHz. Those figures describe the original modem. [Guest interfaces and measurements](packet-radio.md)

**Sustained guest reception measured.** Receiver candidate `de685f84` met every 10 ms callback deadline on one 100 MHz MP64 core through clean and noisy packet streams at 44.1 and 48 kHz, including delivery to the frame consumer. The narrowest margin was 280.97 microseconds at 48 kHz. A 1 ms cadence missed deadlines at both rates. The 10 ms measurements set the cadence for the live-input check. Fantasy Engine `f10cca4` retains the recordings' identities and cycle traces. [Sustained receive timing](packet-radio.md#sustained-receive-timing)

**Live software input measured.** At 48 kHz the hosted station delivered each packet from a separately clocked virtual audio source. One minute met all 6,000 deadlines. Over ten minutes five of 60,000 blocks finished late, and all 200 packets arrived intact with zero capture overruns. An induced gap discarded the interrupted packet and the next complete packet arrived intact. Fantasy Engine `7be5413` records the measurements. A second ten-minute run met all 60,000 deadlines on byte-identical captured audio. Its slowest block finished in 9.310 ms. Fantasy Engine `e06aa37` retains the host timing trace. The two trials establish a clean ten-minute run and leave repeatability and physical analog input open. [Clocked receiver results](packet-radio.md#clocked-software-input)

**Two-way packet monitor qualified in software.** Akashic and Dire Wolf each recovered the same 32-byte request and 37-byte reply from the saved clips at 48 kHz. A 960-sample input gap interrupted the request. Replay preserved the gap and delivered the following reply at its original completion sample. Akashic runs the headless monitor and owns recording creation, inspection, WAV extraction and gap-aware modem replay on a mounted volume. KDOS reopened and re-exported all four reference archives with their original sample bytes, packet metadata and exact statistics. Fantasy Engine retains the four bench recordings and the independent modem measurements under `dev/radio/evidence/`. [Monitor design and guest interfaces](packet-monitor.md)

**Native station and recorder.** KDOS services addressed APRS text, retries and acknowledgements through a serial KISS modem or a managed audio device. Two guests exchanged a message and acknowledgement through private clocked audio ports. The headless recorder schedules packet and manual windows, retains the outgoing clock at a restart, and publishes a WAV for each measured span with a text report. A standalone disk boot exercises the station and recorder on the mounted filesystem. Physical audio, transmitter keying and sustained recording under load still require qualification. [Station operation](aprs-station.md) · [Recorder operation](packet-monitor.md)

## Stage 3. High-level communications

**Links on a shared channel.** Add connected AX.25 for an ordered exchange
between two peers. Name the supported connection procedures, sequence-number
mode and timers before claiming interoperability. Exercise connection setup,
busy receivers, lost acknowledgements, retransmission, sequence wrap and
disconnect. On the native half-duplex path, listen for a busy channel and
schedule retries with a bounded airtime budget. On KISS, let the TNC arbitrate
access. A collision fixture with overlapping transmissions should account for
both the lost frame and the airtime spent recovering it. [AX.25 v2.2, sections 4–6](https://tapr.org/pdf/AX25.2.2.pdf) · [KISS channel access](https://www.ka9q.net/papers/kiss.html)

**Reports and messages.** Begin the Automatic Packet Reporting System
(APRS) with a position report, a telemetry report and an addressed text
message over UI frames. Preserve the original frame alongside the parsed
values, units, source and observation time so a user can inspect an
unrecognized extension or a stale position. For numbered messages, match an
APRS acknowledgement to the addressed exchange. A link acknowledgement,
submission to a TNC and a peer’s message acknowledgement have different
meanings in the station history. [APRS protocol reference, chapters 8, 13 and 14](https://www.aprs.org/doc/APRS101.PDF) · [APRS 1.1 addendum](https://www.aprs.org/aprs11.html)

**Delivery across an interruption.** Build a durable outbox above the links.
Assign a stable message identity, destination, expiry, retry policy and
record of attempts. Commit the intent before handing it to a transport.
After a restart between handoff and confirmation, recover the attempt as
having an unknown outcome. Resend under the chosen policy with the same
identity, and suppress duplicate delivery at peers that support it. For APRS,
map the local identity to the on-air message number and apply duplicate
checks within the exchange with that peer. Bound stored bytes by the
assigned volume and expose queue pressure to the sender.
Add fragmentation when a selected delivery protocol defines how the peer
reassembles it. Multi-hop store-and-forward and Bundle Protocol v7 depend
on an identified peer and a compatible wire format. [Bundle Protocol v7](https://www.rfc-editor.org/rfc/rfc9171.html)

**High-level qualification.** Queue a message while two stations are
disconnected. Restore the link and let the peer record the message. Drop its
first acknowledgement and restart the sender before it records an outcome.
After the retry, the receiving application should still have one message and
the sender should account for both attempts. An expired message must stay
unsent. If the receiver’s volume fills, it must report failure to store the
message and withhold the application-level acknowledgement. Cross-check the
connected exchange with an independent peer and decode the APRS position,
telemetry and text examples from the published specification.

**Addressed text and durable delivery qualified in software.** A headless station queues an APRS message while disconnected, carries it over either the native modem or a KISS frame port, and keeps its inbox and outbox on Akashic’s transactional store. The lost-acknowledgement trial recovered one inbox entry and both send attempts across cold restart. A full receiver disk withheld its acknowledgement until space returned. The station operator can inspect messages and attempts in a dedicated MegaPad disk image. Position reports, telemetry and connected AX.25 remain planned. [Station interfaces and qualification](aprs-station.md)

Further modes enter one at a time, with an independent recording or peer
and a reason to build the underlying primitive. The following choices stay
open through this stage.

| Candidate | What would justify it |
| --- | --- |
| Morse (CW), radioteletype (RTTY) or PSK31 | CW would add keyed-duration recovery and a useful practice exercise. RTTY would exercise tone decisions and character framing. PSK31 would add phase tracking. Choose with the operators and recorded signals available for comparison. |
| Forward error correction and weak-signal work | FX.25 adds Reed–Solomon correction around existing packets. Compare the number recovered and the extra airtime on the same recording of channel noise. Hamming or convolutional codes, interleaving, quadrature amplitude modulation and the JS8 weak-signal mode each need a consumer and reference vectors of their own. [Dire Wolf FX.25 implementation](https://raw.githubusercontent.com/wb2osz/direwolf/1.7/src/fx25_init.c) · [JS8Call](https://js8call.com/) |
| Signal analysis and radio-frequency (RF) planning | Add gain control or frequency estimation when a measured receiver failure calls for it. Windowed spectra and a spectrogram would help an operator inspect drift. A link-budget worksheet could combine transmitter power, antenna gains and path losses in stated units. Label estimated signal levels separately from calibrated readings, and extend the channel model to fading or Doppler for a named path. |

## Stage 4. Full Amateur Radio Practice

The operator opens a station with their call sign, equipment profiles,
operating references and logbook. They can select recorded audio for a
lesson or a live receiver for a session, inspect a decoded report and
compose a reply. For a voice or Morse contact, they enter the other call
sign, UTC time, band, mode and signal report by hand. At the end of
the session they can export the contact log in the Amateur Data Interchange
Format (ADIF) and reopen the recording that explains a disputed decode.
Export on-air contacts by default. A lesson can export its practice log
separately, with replay and bench observations identified. [ADIF specifications](https://www.adif.org/)

Practice binds the station’s stable resource references and narrows the
authority available on activation. A station service owns radio settings and
live connections, and the logbook and messaging components own their durable
records. Recordings belong in a selected place with a retention budget, so
File Explorer can open them and the operator can decide what to keep.
Desk hosts ordinary applets and realizes the Practice’s entry views. An
integrated station view or separate monitor and logbook views can use the
same services. Today Akashic persists one accepted Practice head, and the
release plan assigns enrollment and entry views to Part 5. Use one configured
image for the first station. [Practice ownership](../runtime/practice.md) · [Places](../utils/fs/places.md) · [Applet descriptors](../tui/app-desc.md)

Open live equipment in receive mode. To transmit, the operator selects the
station, port, mode, destination and exact message under an applicable station
profile. Repeat that authority check at dispatch, including after queueing,
reconnection or Practice reactivation. Once a KISS modem has accepted a
frame, an operator needs to know whether that device can retract queued
traffic or confirm transmission. Show the last event the equipment confirms
and mark the subsequent outcome as unknown. Verify the means of stopping
transmission on the bench before enabling the live profile.

The operating profile records the jurisdiction, operator privileges,
permitted bands and modes, identification procedure and station-control
arrangements. Keep cryptography available for appropriate services such as
local storage. For a U.S. amateur station, review Part 97 at commissioning,
including station control, identification and the restriction on encoding
messages to obscure their meaning, with its specified exceptions. The
licensed control operator determines which operations the station may perform.
[U.S. amateur service rules, §§ 97.109, 97.113 and 97.119](https://www.ecfr.gov/current/title-47/chapter-I/subchapter-D/part-97)

**Practice qualification proceeds in three settings.**

1. **Offline.** From a cold boot, open a lesson, replay a known recording,
   inspect its frame and log a practice contact. Queue a message with the
   station disconnected, close the Practice, reopen it and export the log.
   Check that the exported contacts and UTC times survive import by an
   independent log reader. Revoke transmit authority on a queued test item
   and verify zero submissions to the simulated modem. Run Desk with the
   station applet, verify the character-cell view, then run the shipping
   Desktop journey.
2. **At the bench.** Prefer a KISS modem if one is available, since it tests
   the packet service before a continuous audio device is ready. A sound
   interface on a transceiver can qualify the native modem instead. Record
   equipment and firmware, connections, levels and observed loss. Check
   receive and reconnect on each selected route. On transmit-capable
   equipment, check transmission into a dummy load or isolated test setup,
   operator stop and return to receive. For a live sample interface, report
   the clock rate, overruns and underruns over a stated session duration.
3. **On the air.** A licensed control operator and a cooperating station
   complete an identified two-way exchange under the local rules. Match the
   remote report to the local log and record the equipment, mode, band and
   time. Record the scope of qualification by interface and operating
   profile. An operator can use the offline Practice while field verification
   for their equipment is pending.

The primary AX.25 exchange and native addressed-message station have passed their software checks. Physical equipment qualification and the Stage 3 connected-link procedures have separate acceptance criteria above.
