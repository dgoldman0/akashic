# Timed samples, bytes and packet frames

A recording supplies sample frames. A serial modem supplies bytes. A packet modem can supply a complete packet. A guest program can enter at any of these three interfaces. All three work headlessly. The producer and consumer choose the storage they can afford.

## Acquire or replay samples

A sample frame contains one simultaneous measurement per channel. A block holds consecutive frames in interleaved order. Its clock identifies the producer’s sample counter. Its rate measures frames per second. Stereo is two real channels. The in-phase and quadrature components of a complex signal use the explicit `SAMPLE-IQ` layout, in that order.

| Public word | Stack effect | Contract |
|---|---|---|
| `SAMPLE-INIT` | `encoding channels layout rate clock stream -- ior` | Initialize a `SAMPLE-STREAM-SIZE` record. The first expected frame is zero. |
| `SAMPLE-PUBLISH` | `addr bytes first stream block -- ior` | Borrow a nonempty span containing whole frames. Publish a `SAMPLE-BLOCK-SIZE` record and advance the expected index. |
| `SAMPLE-ANCHOR!` | `frame utc-ns uncertainty-ns stream --` | Associate a frame index with signed nanoseconds since the Unix epoch and a nonnegative uncertainty in nanoseconds. |
| `SAMPLE-RESET` | `next-index stream --` | Start a sequence at a specified index and clear its UTC anchor. |

The stream and block are separate cell-aligned records. The caller keeps the borrowed sample bytes intact until the consumer releases them. Each published block retains its own metadata, so the stream can advance while an earlier block is in use. Supported representations are unsigned 8-bit PCM, signed little-endian 16-, 24- and 32-bit PCM, and little-endian IEEE binary16. The `SAMPLE.ENCODING` field distinguishes integer samples from floating-point samples of the same width.

`SAMPLE.FIRST @` is the block’s first index. `SAMPLE.FRAMES @` counts frames and `SAMPLE.MISSED @` counts the missing frames immediately before it. If the next expected index is 2 and the producer delivers frame 9, the block reports seven missing frames beginning at index 2. An overlap, a backward or wrapping index, or an incomplete frame returns `-24` and preserves both records. Callers inspect `SAMPLE.UTC? @` before using the anchor. Recorded and live samples can carry a clock and precise relative indices with unknown UTC.

### Read a recording into a bounded window

`audio/wav-source.f` takes a live Akashic media source. A memory source and an open virtual filesystem file use the same reader. The reader borrows the source until the caller finishes replay. The caller then releases the source with `MEDSRC-RELEASE`. Use a separate reader for each replay cursor and a separate file handle for each concurrent file reader.

| Public word | Stack effect | Contract |
|---|---|---|
| `WAV-SOURCE-OPEN` | `source clock reader -- ior` | Inspect RIFF/WAVE chunks and record the integer PCM format, data offset and extent. WAV channels initially describe real measurements. |
| `PCM-SOURCE-OPEN` | `source encoding channels layout rate clock reader -- ior` | Supply the format of a headerless recording, including I/Q when the acquisition order establishes it. |
| `WAV-FRAMES@` | `reader -- count` | Number of complete frames in the recording. |
| `WAV-SOURCE-READ` | `dest room block reader -- frames ior` | Fill the caller’s window with complete frames, publish their metadata and advance the cursor. The destination, block and reader occupy disjoint storage. |
| `WAV-SOURCE-SEEK` | `frame reader -- ior` | Reposition to a frame or to the end. A seek in the same recording preserves its UTC anchor. |

Allocate `WAV-READER-SIZE` bytes for each reader. Its first field is the complete sample-stream record. After a successful open, the reader can take a UTC anchor or report its format with the same words as a live producer. The RIFF reader checks chunk extents and padding, the PCM tag, the frame alignment, the byte rate and the payload length. It skips ancillary chunks by offset. Classic RIFF uses 32-bit chunk lengths. Headerless replay uses the media source’s full extent. A final odd-sized data chunk can end immediately after its last sample. An empty recording opens and immediately reports end of input.

For example, `window 3840 block reader WAV-SOURCE-READ` returns up to 1,920 signed 16-bit mono frames. At 48,000 frames per second this covers 40 milliseconds. Process those frames before reusing the window. A successful read of zero frames marks the end. A window too small for one remaining frame returns `0 WAV-E-SPACE`. A failed device read passes back its error and preserves the cursor and the previous block. Treat the requested destination bytes as unspecified after an I/O error.

## Carry bits across a byte transport

Each bit reader or writer owns a cell-aligned `BITSTREAM-SIZE` record. Initialize it with `BITS-LSB-FIRST` or `BITS-MSB-FIRST` and `BITS-INIT`. Bit order describes which position travels first within an octet. Multi-octet fields retain the byte order of their protocol.

A producer calls `BITW-PUT ( bit writer -- accepted? )`. Once eight bits accumulate, further puts return false. `BITW-PEEK ( writer -- octet valid-bits )` leaves the octet available while the transport is busy. Call `BITW-ACK` only after the destination accepts it. At a message boundary the producer can deliberately transmit a partial octet and convey the valid-bit count according to its framing protocol. The unused positions contain zero.

A consumer calls `BITR-FEED ( octet valid-bits reader -- accepted? )` with one through eight valid bits, then `BITR-NEXT ( reader -- bit available? )` for each bit it consumes. A partially consumed reader refuses another feed and keeps the remaining bits. `BITS-RESET` discards pending bits and preserves the configured order.

Akashic’s byte port returns both a count and a status. Advance a send or receive buffer by the actual count. A live, empty read can yield zero bytes and success. End of stream and cancellation have distinct statuses. The guest test forces a short send and holds the next octet in its writer while the peer’s one-byte buffer is full. [Byte port](../net/io-port.md)

## Check and transfer a packet

The X-25 frame check has a one-shot operation, `X25-FCS ( addr bytes -- fcs )`. For fragments, start with `X25-INITIAL`, call `X25-UPDATE ( remainder addr bytes -- remainder' )` for each fragment and call `X25-FINAL` once. `X25-FCS!` writes the low octet followed by the high octet. `X25-FRAME?` checks the received bytes including those two octets. The nine ASCII bytes `123456789` give hexadecimal `906E`. The regression also constructs an AX.25 UI frame, checks both transmitted octets against a separate encoder and rejects a one-bit corruption. [16-bit frame check](https://www.rfc-editor.org/rfc/rfc1662.html#appendix-C.2)

Use `FRAME-PORT-BYTES` with the desired number of queued frames to size the port’s cell-aligned storage. `FRAME-PORT-INIT ( lock# capacity storage bytes -- ior )` initializes that storage. Its slots hold references. The producer owns the separate `FRAME-DESC-SIZE` descriptor and the payload storage until an offer succeeds.

| Public word | Stack effect | Contract |
|---|---|---|
| `FRAME-INIT` | `addr bytes port-id source-id arrival-ns frame -- ior` | Describe a payload and the host’s monotonic arrival time in nanoseconds. A zero-length frame is valid. |
| `FRAME-SAMPLE!` | `index clock frame --` | Record a sampling index and clock supplied by the producer. `FRAME.SAMPLED? @` reports whether these exist. |
| `FRAME-OFFER` | `frame port -- status` | Transfer exclusive ownership of the descriptor and its bytes to the port on success. After backpressure the producer still owns them and can retry. |
| `FRAME-TAKE` | `room port -- frame required status` | Transfer the first whole frame to the consumer if its length fits. |
| `FRAME-RECV` | `dest room port -- frame required status` | Also copy that frame’s bytes to the consumer’s writable destination. The consumer receives the original descriptor for inspection and eventual reuse. |
| `FRAME-CLOSE` | `port --` | Close the input to further offers. Consumers can drain frames already accepted. |

The producer and consumer agree how to return storage, for example to their buffer pool. The receive destination belongs exclusively to the consumer and is separate from the port and all queued records. No caller may change or enqueue a borrowed descriptor until ownership returns. Independent ports can share a hardware lock.

`CHAN-OK` means ownership transferred. `CHAN-WOULD-BLOCK` means the queue was full on offer or temporarily empty on receive. `CHAN-NEED-SPACE` returns the required byte count and leaves the destination and queue untouched. `CHAN-END` signals a closed input on offer, or a closed and drained port on receive. The capacity check and dequeue take place under the same channel lock. [Bounded channels](../concurrency/channel.md)

## Reproduce the Foundation checks

From the fantasy-engine checkout run `python3 -m fantasy_engine.testing run --workspace <workspace> test_communications_foundation`. The guest checks use fixed sample values, explicit bit and sample schedules, a real file on Akashic’s virtual filesystem, the in-memory duplex byte port and an independent binary16 and CRC reference. A separate resource test exposes one day of generated PCM by offset and reads one full minute using a 3,840-byte window. The bounded generated source tests streaming volume. The file fixture tests file replay and sample identity. [Guest fixtures](../../local_testing/test_communications_foundation.py)


### Qualification on 4 December 2026

The Foundation implementation is Akashic commit `95d99ee1`. Its 44 guest cases passed. On the 48,000-frame-per-second mono fixture, adjacent integer samples 30,000 and 30,001 remained distinct under all three block schedules. The separate volume test consumed 5,760,000 bytes from the day-long generated source, then sought directly to its last frame, index 4,147,199,999. The AX.25 fixture produced the independently calculated frame-check octets `00 33` for the payload and header in the test.

The selection tool matched the committed inputs to Foundation run `20261204-221421.113-a1d7` and instruction-emulator channel run `20261204-221320.222-9ef8`. Both used Akashic `a936acbf+changes`, fantasy-engine `36780570`, LM1 `800cf80c` and MegaPad `95d0c6a3`. Run `20261204-221859.274-af7a` passed the packaging, interval-timer and multicore-profile files on the implementation commit. The multicore run included the existing audio contract.

Across the closing selections, 17 test files ran and passed. Three further files matched passes from earlier in this round. The release checks in run `20261204-222100.393-b52e` exercised the Forth language checker, dependency inventory and caller boundaries. The sandbox-structure file matched run `20261204-221214.419-9b4a` on the same pre-commit sources and toolchain as the Foundation and channel records above. The separate data-graphics series and Sound Lab waveform files passed in run `20261204-222402.679-bd06`, with the implementation commit and documentation edits present.

| Physical viewer regression | Acknowledged frames | Scripted inputs | Elapsed | Peak aggregate memory |
|---|---:|---:|---:|---:|
| Sound Lab in Desk | 6 | 5 | 33.0 s | 1.21 GiB |
| Shipping Desktop | 55 | 57 | 132.1 s | 1.29 GiB |

Both journeys used the native MegaPad simulator, token modules on the system volume, the user volume and the X11 viewer. Both supervisors reported success and both user volumes passed the filesystem check. The final Sound Lab capture shows the rendered 880 Hz waveform. The final Desktop capture shows the followed Forth source link open in Pad. The source bindings, frame manifests, supervisor and volume reports, and final capture from each run are retained in `~/.cache/fantasy-engine/notes/radio-foundation-20261204/{soundlab,desktop}/` on the qualification machine. Radio hardware and over-the-air operation have their own qualification stages in the [Amateur Radio plan](AMATEUR-RADIO-PLAN.md).
