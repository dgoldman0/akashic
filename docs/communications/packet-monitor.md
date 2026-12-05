# Two-way packet monitor

A station operator can select a sent or received AX.25 packet, inspect the bytes and callsigns, and replay the audio around it. When the receiver loses a packet, the recording also lets the operator select the affected time interval without a decoded frame. The monitor runs headlessly. A guest modem, a recording and a KISS terminal node controller can all contribute observations.

## 1. Retain samples on the source clock

Give each monitored stream its own caller-sized rolling history. The primary modem supplies mono, signed 16-bit little-endian PCM. Preserve every sample bit and the source rate, clock identifier and frame indices. Retain elapsed sample positions across a gap. A lookup distinguishes recorded audio, known missing frames, and a range outside retention. A clock restart begins a new history. A recording that crosses a restart describes each clock separately.

Choose retention from the station's memory and the interval of interest. Two seconds at 48,000 frames per second requires 192,000 bytes for sample values, plus history bookkeeping. Handle blocks larger than the ring and ranges that cross its end. The producer's work per block is bounded by the supplied storage. Export and analysis run under the consumer's control after the samples have been secured.

A shared signed-PCM meter takes a chosen measurement window in any block sizes. Report the number of observed samples, maximum absolute amplitude, root mean square, signed mean and number at either numerical rail. Missing samples contribute to none of those statistics. Preserve integer precision through accumulation and give the caller the exact sums for independent checking. A caller can compare the emitted and received waveforms with identical units.

### Guest interfaces

`signal/sample-history.f` stores two bytes of PCM per frame, one presence bit per frame rounded up to a byte, and a five-cell header. Size the block with `HISTORY-BYTES ( frames -- bytes )`. Initialize it with `HISTORY-INIT ( frames storage room -- ior )`. Give `HISTORY-PUSH ( block history -- ior )` a published mono PCM16 sample block. A format change on the same clock or a repeated interval returns −24 and preserves the old history. The caller serializes access to each history.

`HISTORY-SPAN ( first limit clock history -- addr count status )` returns a nonempty prefix of a valid request. A data span borrows packed PCM until the next write. Other statuses identify a gap, an expired interval, a future interval or a different clock. Advance by the returned count, including at ring wrap. `HISTORY.FIRST` and `HISTORY.END` hold the retained half-open interval. Sample indices and clock identifiers are unsigned cells.

`signal/levels.f` takes a caller-owned record of `S16-METER-SIZE` bytes. Clear it with `S16-METER-RESET`, then call `S16-METER-ADD ( data frames meter -- ior )` on each data span. `S16.COUNT`, `S16.PEAK` and `S16.RAILS` each name a cell. `S16.SUM` and `S16.SUMSQ` each name two cells representing the exact integer as low + high × 2³². `S16-METER-MEAN` and `S16-METER-RMS` return binary32 values in sample units and return zero for an empty measurement. The signed count can accommodate over six million years of continuous 48 kHz samples.

## 2. Associate packets and clips

Keep the complete frame bytes with the existing descriptor's port, source and monotonic arrival time. Record transmit or receive from the local station's perspective. The native transmitter can identify the last sample it generated. The native receiver supplies the sample at which it completed the frame. Label each event accordingly. KISS carries a frame and port; an external modem observation can have no corresponding sample index. Copy owned observation data before returning a borrowed buffer to its producer.

A caller selects a half-open interval on one stream and clock. Store recorded spans as lossless PCM, together with rate, absolute start and end, any internal gaps and any unavailable part of the requested window. A saved gap has a length and a position. Playback into the modem resumes at the next recorded index so an interrupted partial packet is discarded. A packet with expired audio remains inspectable. A station can retain clips from both directions independently even when the two clocks use the same numerical indices.

### Retain a frame in guest memory

Allocate `OBSERVATION-BYTES ( payload-length -- bytes )` for each observation the station keeps. `PACKET-OBSERVE ( frame direction storage room -- required ior )` accepts `PACKET-TX` or `PACKET-RX`. It copies the descriptor and its payload into one aligned allocation and redirects `FRAME.DATA` to the owned bytes. Its other frame fields retain their original values. `OBS.DIRECTION @` gives the local direction. A short buffer returns the required size and −18 with the destination intact. Independent records can outlive the same reusable queue descriptor. Unsupported frame types can still be retained as raw bytes.

## 3. Operate the monitor

On KDOS, load `radio/monitor-file.f` to inspect a mounted recording. In the following example `station-volume` supplies the open Akashic filesystem. The arguments to `PMON-NEW` select the sample rate in frames per second, the largest accepted frame in bytes, retained samples per direction and samples per working block. Use the recording's rate. The last argument before the monitor in `PMON-INSPECT-FILE` is the source clock identifier.

```forth
REQUIRE radio/monitor-file.f
48000 287 96000 480 PMON-NEW THROW CONSTANT station-monitor
0 1 station-monitor PMON-ORIGIN!
S" /received.wav" station-volume 1 station-monitor PMON-INSPECT-FILE THROW
station-monitor PMON-FREE
```

The monitor opens the file through the supplied filesystem, decodes complete blocks and prints each frame's addresses when available, port, clock, completion sample and exact octets. Choose a fresh clock identifier when starting another recording whose sample indices start again at zero. `PMON-REPLAY-FILE` accepts an observation consumer and context before the monitor, so an application can keep or process the frame itself. Its consumer takes `( observation context -- ior )`. File replay stamps observations with the guest uptime at the start of replay, in nanoseconds with millisecond resolution. The clock identifier and sample position describe the recorded signal.

For a byte stream of PCM, `PMON-FEED ( data bytes first clock monitor -- ior )` starts a block. For the MegaPad capture device, `PMON-CAPTURE ( monitor -- ior )` takes the next available block and returns one when the device is empty. `PMON-RX-NEXT ( stamp-ns monitor -- observation-or-zero ior )` continues the active block. A zero observation marks completion. `PMON-DRAIN` delivers every observation to a consumer in the guest. A caller keeps borrowed input valid until the block is complete. A consumer error leaves the remainder available to drain. `PMON-RX-CANCEL` abandons it and resets the demodulator.

`PMON-TX-START ( frame bytes lead-flags trail-flags amplitude first clock monitor -- ior )` copies the frame. `PMON-TX-NEXT ( stamp-ns monitor -- sample-block-or-zero observation-or-zero ior )` generates one block and returns the transmit observation when modulation ends. `PMON-RENDER ( stamp-ns consumer context monitor -- observation ior )` runs the loop in KDOS, lending generated blocks to `( block context -- ior )`. Select a file or playback device in the consumer. The observation identifies the last generated sample. A sink error can be followed by `PMON-TX-CANCEL`. Neither replay nor waveform generation selects a radio transmitter.

Each monitor owns independent receive and transmit histories. `PMON-RX-HISTORY` and `PMON-TX-HISTORY` lend them to the sample-history API. `PMON-EXTERNAL ( bytes count direction port source stamp-ns monitor -- observation ior )` records a frame with no sample position. Operations on an instance are serialized. A block or observation consumer copies the data it needs to retain before the next publication. Separate stations can use separate instances.

Expose the headless guest operations and a way to inspect a saved exchange with its files closed and reopened. Show direction, addresses where the frame format supplies them, port, timing provenance and the complete frame in hexadecimal. Allow a selected contiguous clip to be replayed as an ordinary WAV file. A discontinuous clip exposes individual spans and their coordinates. Defer meter passes, file writes and independent decoding to the consumer. The previously measured guest receiver had about 0.30 ms spare on its most expensive 10 ms live-input block; any new sustained timing claim needs a new measurement.

### Save and reopen a packet recording on KDOS

Load `radio/clip-file.f` for recordings on a mounted Akashic filesystem. The optional `radio/clip-console.f` adds a console report and ordinary WAV extraction. An application holding a live monitor can save receive or transmit history directly to a new filename. It supplies a half-open sample interval, the source clock, the direction, and either a retained observation or zero. Keep that monitor's history stable until the synchronous save returns. A serial modem can instead save its unsampled observation with `PCLIP-SAVE-PACKET ( path len vfs observation -- ior )`.

This example saves samples 16,000 through 23,999 on receive clock 2, including any holes, and reopens the archive. The station supplies the open filesystem and its live monitor. The callback prints the completion sample of each frame that a fresh decoder recovers.

```forth
REQUIRE radio/clip-console.f
: station-replayed ( observation context -- ior )
    DROP FRAME.SAMPLE-INDEX @ U. CR 0 ;
: station-save-window ( -- )
    S" /window.pktclip" station-volume 16000 24000 2 PACKET-RX 0 station-monitor PCLIP-SAVE-HISTORY THROW ;
station-save-window
S" /window.pktclip" station-volume PCLIP-OPEN THROW CONSTANT saved-window
saved-window PCLIP-INSPECT
: station-replay-window ( -- )
    MS@ 1000000 * ['] station-replayed 0 480 saved-window PCLIP-REPLAY THROW ;
station-replay-window
saved-window PCLIP-CLOSE
```

| Guest operation | Result |
| --- | --- |
| `PCLIP-RANGE`, `PCLIP-STREAM` | The requested endpoints, then the local direction, clock, rate in frames per second, port and source. A zero rate identifies a packet-only recording. Clock zero is a valid sampled clock. |
| `PCLIP-OBSERVATION`, `PCLIP-STATIONS` | The owned frame descriptor, or zero when no packet was selected, and the saved sender and destination strings. A null station label returns a zero address and length. These values stay valid until close. |
| `PCLIP-SPANS`, `PCLIP-SPAN ( index clip -- first frames kind )` | The row count and each row's absolute start, length and availability. Data, missing samples, expired history, future samples and a different clock have distinct values. |
| `PCLIP-LEVELS` | The signed-PCM meter for the measured samples. It contains the exact sum and sum of squares. The console also shows the mean and RMS in sample units. |
| `PCLIP-EXPORT-WAV ( path len vfs index clip -- ior )` | A mono PCM16 WAV for a selected data row, at its original rate. Selecting an unavailable row returns an error before creating a file. |
| `PCLIP-SAVE-AS ( path len vfs clip -- ior )` | A complete new archive for a verified recording. Both archive and WAV publication refuse an existing destination. A failed producer closes and removes its staging file. |
| `PCLIP-REPLAY-WITH ( stamp xt context frame-room block-frames clip -- ior )` | Replay with the caller's maximum decoded frame size in bytes. `PCLIP-REPLAY` supplies the station's default AX.25 UI frame size. Both create a separate decoder, use the original sample positions and return the consumer's error. An unsampled modem observation returns −24. |

The v1 archive uses a single-disk stored ZIP with a UTF-8 `manifest.json`. Each contiguous run of measured samples has one RIFF/WAVE member named for its row, such as `span-0003.wav`. Adjacent pieces of a wrapped history share one member. The manifest records exact integer statistics, the raw frame in hexadecimal, and a SHA-256 digest over each span's PCM bytes. Unavailable rows record their positions and lengths. A packet from an external modem can carry an arrival time with null clock and sample fields.

Opening checks the directory against its local members, requires the spans to cover the stated interval in order, and verifies each WAV's format, ZIP CRC, PCM digest and measured statistics before returning a handle. The reader streams PCM through a 4 KiB window. Available memory bounds the manifest and row index, and RIFF bounds the size of an individual WAV. ZIP64 carries larger archive offsets and directory counts. The input file stays open until `PCLIP-CLOSE`. Serialize operations on one handle and keep its source file stable while it is open.

## 4. Qualify a two-way exchange

1. Generate a binary UI request on Akashic and retain its transmitted waveform. Deliver it to a private Dire Wolf modem with frame repair disabled. Read the actual received bytes over its KISS serial endpoint before sending a distinct addressed reply.
2. Play the modem's reply on a private virtual audio graph into the ordinary MegaPad input device. Receive it through Akashic's timed sample reader, modem and frame queue. Preserve both packet observations and both selected clips. Decode each saved complete clip with Akashic and independently with Dire Wolf, and compare every frame octet at both ends.
3. Interrupt a packet inside its audio data. Verify the recorded gap, exclusion of missing samples from the measurements, rejection of that frame on replay, and intact delivery of the following frame. Exercise retention wrap, a new clock, an unsampled KISS observation and a short destination separately.
4. Record the component revisions, independent modem identity, sample rate, frame and clip identities, and the checks performed. This exchange qualifies software interoperability. Clocked playback directly from the guest, sustained monitor timing, and a physical cable loopback each have a separate qualification.

**Software qualification completed.** Akashic commits `d090ca4c` and `a06600a9` supply the histories, signed meters and owned packet observations. KDOS generates and receives packets and reads and writes gap-bearing recordings on a mounted volume. Fantasy Engine retains the four original reference archives in its radio evidence directory. The guest reopened and re-exported all four with the same samples, metadata and statistics. Akashic replay completed the request at sample 21,520 and the clean reply at sample 45,361. The original independent modem also decoded the same frame bytes. In the interrupted recording, replay found the following reply at sample 44,641 and the meter counted only the 47,521 recorded samples. The software check used private audio ports. Sustained monitor deadlines, clocked guest output and analog loopback remain open.

The first consumer is packet radio. The sample history and meter can also serve a level display or inspection of the 1,200 and 2,200 Hz modem tones. Higher-level packet interpretation can consume the same observations when the station work reaches it.
