<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Amateur radio records, 4 and 5 December 2026

The amateur radio track's development records. The bench qualification below
was kept in Fantasy Engine as `dev/radio/qualification.md` until 6 December
2026; the last two sections hold the run records taken out of the
communications guides. The bench and its tests live in Fantasy Engine, so
their commands run from a fantasy-engine checkout, and the paths marked
"Fantasy Engine" are paths in that repository. The evidence files sit in
`amateur-radio-20261205/` beside this note.

## Packet-radio bench

Two separately initialized Leviathan stations exchange binary AX.25 UI frames through an audio channel. Each station boots KDOS on its own MegaPad runtime, reads the identification record of its attached LM1, boots an assembled LM1 mailbox program and receives its reply. The radio code runs on MegaPad. Only mono signed PCM, the receiver rate and the block position cross the simulated audio link. Each receiving guest finds the flags, checks the frame and publishes its bytes to its own whole-frame queue.

### Exercise APRS on simulated station disks

Akashic’s `docs/communications/aprs-station.md` describes the KDOS operator interface. The coordinated test opens independent sender and receiver disk images, passes the bytes from each guest UART to the other, discards the first acknowledgement and reopens the volumes. The final comparison reads the callsigns, text, exact frame bytes and attempt history printed by KDOS. Run it from this checkout with the corresponding Akashic and MegaPad worktrees selected.

```sh
python3 -m fantasy_engine.testing run --set outside test_aprs_operator.py
```

The Akashic component regressions cover a three-byte write followed by disconnection, withheld acknowledgement on a full filesystem, duplicate messages, receive-only operation and offline expiry. The independent audio and reference-modem checks below qualify the other links.

### Reference exchange

N0CALL-1 and N0CALL-2 each send ten numbered frames. Each payload includes a zero byte, both KISS escape characters and an octet of all one bits. At each rate, each peer received all ten frames once and in order on clean audio, then again with seeded noise. Both frame directions and both rates together yielded 80 expected deliveries. Silence and a transmission with a deliberately wrong frame check yielded zero deliveries at either rate. Each following good frame arrived intact.

| Receiver rate | Sender | Active sample interval, end excluded | White-noise seed | Clean | Noisy | Dire Wolf, noisy |
| --- | --- | --- | --- | --- | --- | --- |
| 48,000 Hz | N0CALL-1 | 17–157737 | 262202 | 10/10 | 10/10 | 10/10 |
| 48,000 Hz | N0CALL-2 | 48–157728 | 262203 | 10/10 | 10/10 | 10/10 |
| 44,100 Hz | N0CALL-1 | 17–144928 | 262202 | 10/10 | 10/10 | 10/10 |
| 44,100 Hz | N0CALL-2 | 48–144922 | 262203 | 10/10 | 10/10 | 10/10 |

The channel generates independent uniform noise samples across the discrete baseband, from DC to half the sample rate. It scales the noise against the clean audio in the active interval, rounds and saturates each delivered sample, then measures signal energy divided by delivered error energy over the same interval. All four captures measured 18.000 dB to three decimal places. The fixture records the SHA-256 of each noisy PCM stream and the corresponding packet bytes after independent decoding. The tests regenerate the recordings in RAM. Frozen fixture identities (Fantasy Engine `tests/fixtures/packet-audio.json`)

### Independent modem and TNC

Dire Wolf 1.7 supplied three separate checks. Its `gen_packets` program generated a frame for each sample rate, and the guest and `atest -B 1200 -F 0 -h` returned the identical frame bytes. The independent decoder also recovered every numbered noisy frame and rejected the deliberately invalid checksum with repair disabled. Its hexadecimal dump includes all address flags and binary information octets.

For the serial exchange, one Dire Wolf process opened a private pseudoterminal. The guest sent and received through the ordinary NIO interface on its dedicated serial console. Dire Wolf took its incoming audio from a pipe and wrote transmitted PCM to an ALSA file backed by the null device. Its TCP listeners and service announcement were disabled. A guest waveform became an incoming KISS packet. In the reverse direction, the guest sent a different KISS packet and both the receiving guest and `atest` recovered it from the TNC's outgoing waveform. Each direction carried embedded zeros, delimiters and escapes.

The qualification used Ubuntu's amd64 `direwolf 1.7+dfsg-2build2` package, SHA-256 `dc1e9e734c8b55397a80a05ce0cced7b5b0fcec1e7ede72c9c031bba7de2f81e`. The three executable digests were `39f828de41f3afbc545b04dd73e8f1e254cd8130cb8e37a68c7ac3b1e9feae5b` for `atest`, `5d2f5821f301290a4f9a218d5e44ecb16f1dc1d2cddf3b7282b729f095af44a6` for `gen_packets` and `028ead60e7f3fc7cff7ed7f0df6f5baa7ebe3171ddba7774b3cbab45a5455623` for `direwolf`. [Dire Wolf 1.7](https://github.com/wb2osz/direwolf/tree/1.7)

### Receiver limits in the sampled conditions

Each sweep sends three distinct numbered frames at 48 kHz. The noise sweep changes only the noise amplitude. The frequency sweep changes both generated tones by the same offset while holding symbol timing fixed. The clock sweep samples the complete waveform on a uniformly faster or slower clock and keeps the nominal receiver rate at 48 kHz. The results give losses on those three-frame recordings. Physical RF performance, frequency-selective fading and interference from other transmitters require separate measurements.

| Variable | Settings in order | Frames lost out of three at each setting |
| --- | --- | --- |
| Delivered signal-to-noise ratio | +18, +6, 0, −5.80, −9.64 dB | 0, 0, 0, 3, 3 |
| Offset of both tones | −500, −250, −100, 0, +100, +250, +500 Hz | 3, 0, 0, 0, 0, 1, 3 |
| Receiver clock error | −100000, 0, +1000, +10000, +50000, +100000 ppm | 3, 0, 0, 0, 3, 3 |

The two lowest noise settings requested −6 and −12 dB. Saturation reduced the noise actually delivered to the values in the table. Mixed-rate checks separately sent a station packet through the guest's 64-tap, 32-phase converter in each direction between 44.1 and 48 kHz. Both peers recovered their original packet.

### Single-block timing

At 48 kHz, a 100 MHz MP64 core has 100,000 cycles per 48-sample block. On the original modem the instruction emulator measured 33,027 cycles to transmit the block and 128,549 to receive it. Reception took 1.285 ms for one millisecond of prepared audio. The optional 48-to-44.1 kHz converter took 271,056 cycles for 48 input samples in a separate measurement. Akashic's receiver candidate at `de685f84` reduced that same warmed receive operation to 97,162 cycles. Its shared oscillator table adds 3,576 bytes. The sustained measurements below include sample publication and frame delivery.

### Sustained receiver timing

The instruction emulator times a complete receive callback on one 100 MHz MP64 core. The input is signed 16-bit mono PCM already in guest RAM. Timing begins before the guest publishes the sample block. The receiver retains its oscillators, correlation ring, symbol clock and partial frame across every block in the recording. When a frame completes, the guest stamps its last sample, validates and copies the AX.25 frame, offers its descriptor to the queue, takes it back as the consumer, releases the receive buffer and processes any remaining samples. The consumer drains the one-slot queue immediately and retains each descriptor for verification. The timer stops after the entire block. PCM generation, instrumentation output, and the later byte comparison run outside that interval. A live audio input device has its own capture and interrupt costs.

Each recording begins with the ten numbered packets from N0CALL-1 and appends a packet carrying all 256 octet values in order, the maximum information-field length for this profile. Runs start with a freshly initialized receiver. Each rate has clean audio and seeded 18 dB noise. The two callback schedules use the same PCM at each rate and noise setting. A 1 ms callback carries 48 samples at 48 kHz. At 44.1 kHz the guest uses cumulative sample counts, giving nine blocks of 44 samples and one of 45 in every 10 ms. The 10 ms callbacks carry 480 or 441 samples. Final silence aligns the end of each recording to a complete 10 ms block.

The core has 100,000 cycles per 1 ms callback and 1,000,000 per 10 ms callback. A block misses its individual budget when its measured work exceeds that allowance. The serial scheduling calculation releases one block per period and permits work to start as soon as the block and core are both available. It carries unfinished work forward, and discards idle time before a block arrives. Peak lateness gives the largest accumulated delay beyond a deadline in that replay. The guest still processes the entire recording so the test can compare every packet, its completion sample and the final sample count.

All eight replays delivered the same eleven addressed packets once, in order, at the exact completion samples recorded by the hosted station. The four 48 kHz replays each covered 5.18 seconds and the four 44.1 kHz replays each covered 5.19 seconds. The empty guest counter bracket took 25 cycles. The table includes that cost. Reference waveforms and completion samples (Fantasy Engine `tests/fixtures/packet-receiver-timing.json`)

| Rate | Callback | Audio | Blocks | Mean core use | Worst block, cycles | Blocks over budget | Deadlines missed including carry |
| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: |
| 48 kHz | 1 ms | Clean | 5,180 | 99.48% | 115,820 | 1,262 | 1,627 |
| 48 kHz | 1 ms | 18 dB | 5,180 | 99.48% | 115,820 | 1,263 | 1,635 |
| 48 kHz | 10 ms | Clean | 518 | 95.67% | 971,903 | 0 | 0 |
| 48 kHz | 10 ms | 18 dB | 518 | 95.67% | 971,903 | 0 | 0 |
| 44.1 kHz | 1 ms | Clean | 5,190 | 91.86% | 107,792 | 11 | 11 |
| 44.1 kHz | 1 ms | 18 dB | 5,190 | 91.87% | 107,792 | 11 | 11 |
| 44.1 kHz | 10 ms | Clean | 519 | 88.05% | 895,956 | 0 | 0 |
| 44.1 kHz | 10 ms | 18 dB | 519 | 88.05% | 895,841 | 0 | 0 |

At 48 kHz with 1 ms callbacks, the two largest overruns occurred on delivery of the 256-byte payload. Across clean and noisy recordings another 2,503 blocks exceeded budget while delivering no frame. Peak lateness reached 158.20 microseconds and the longest late streak lasted 14 callbacks. At 44.1 kHz every frame delivery exceeded the 1 ms budget, and the following callback recovered its deadline. Peak lateness there was 77.92 microseconds. All eight schedules had cleared their backlog by the end of the recording.

At 10 ms, all 2,074 callbacks met their deadlines. The smallest measured margin was 28,097 cycles (280.97 microseconds) at 48 kHz and 104,044 cycles (1.04044 milliseconds) at 44.1 kHz. A 480-sample window at 48 kHz is the candidate for measuring capture, interrupts and station scheduling on a live input. It batches up to 9 ms more audio before dispatch than the 48-sample window.

The result file records each packet's length in octets, completion sample, callback number and observed callback cost, along with each replay's average, 99th percentile and peak lateness. In the compressed trace each callback occupies 16 bytes, two little-endian unsigned 64-bit integers giving elapsed cycles and the cumulative number of frames dequeued. The result file provides the uncompressed byte offset and SHA-256 for each replay. [Measured results](amateur-radio-20261205/packet-receiver-sustained-20261205.json) · [Per-callback trace](amateur-radio-20261205/packet-receiver-sustained-20261205.bin.gz)

### Live software input

A private PipeWire graph ran a virtual sample clock at 48,000 Hz. Its player sent one uniquely numbered AX.25 frame every three seconds, with a 256-byte payload in the first frame of each run. Its capture port delivered 480 mono samples per callback to MegaPad's input device. The clock advanced independently of the guest. The station took each block through the public Akashic reader, ran the Bell 202 receiver, handed complete frames to the consumer, and exchanged one mailbox message per second with its attached LM1. No hardware audio port was connected.

A deadline starts at the graph driver's monotonic timestamp and ends 10 ms later. The trace records time from that timestamp to the start of guest service, elapsed service time through packet and mailbox handling, and time to completion. The units check delivery, which host load cannot excuse: every received packet is byte-exact and in the sent order, and every packet arrives when the capture lost no audio. Lateness against the 10 ms deadline measures the host. The report records late completions with the wait and completion figures, and its clean-pass flag also requires sample continuity, zero overruns and zero late completions.

| Clock duration | Blocks | Packets delivered | Missing samples | Late blocks | 99th-percentile completion | Worst completion |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 60 s | 6,000 | 20/20 | 0 | 0 | 3.503 ms | 9.222 ms |
| 600 s, first trial | 60,000 | 200/200 | 0 | 5 | 3.549 ms | 10.928 ms |
| 600 s, diagnostic | 60,000 | 200/200 | 0 | 0 | 3.437 ms | 9.310 ms |

Both durations delivered every packet. The one-minute run also met every deadline. Five blocks of the first ten-minute run completed late. All 600 scheduled mailbox replies arrived. The input queue peaked at one block and the capture transport and graph reported zero drops or overruns. The worst block waited 4.778 ms for service and took another 6.150 ms to finish. All five late blocks occurred between packet deliveries and between mailbox exchanges. The trace includes host scheduling time within each interval. It cannot assign those delays to a particular operating-system thread. [One-minute measurements](amateur-radio-20261205/packet-live-input-20261205/live-60s.json) · [Ten-minute measurements](amateur-radio-20261205/packet-live-input-20261205/live-600s.json)

In a separate six-second trial the station paused for 85 ms during the maximum-length frame while the clock continued. Its two-block queue filled. The next accepted block reported a gap of 2,880 samples (60 ms) starting at sample 48,960. The receiver discarded the interrupted frame and delivered the following numbered frame intact. In this original recovery record the field `expected_packet_sha256` identifies both transmitted packets. The received digest identifies the single packet expected after the interruption. [Recovery measurement](amateur-radio-20261205/packet-live-input-20261205/live-6s.json)

The compressed traces contain one little-endian record per serviced block. Each record holds three signed 64-bit nanosecond counts in the order wait, service, completion. The SHA-256 of the uncompressed records is in the corresponding JSON. The source waveforms' mono PCM SHA-256 digests were `5a05648436506a534a6c863eba3b6b2bf0cc8a7da8f6129bf6590261f8a6c318` for one minute and `566a98e6acf56910669fd7bec02ab1cc3cd7390e0ae8511a7d76b0ad7852bdf6` for ten minutes. The result files identify the captured PCM separately. [Six-second trace](amateur-radio-20261205/packet-live-input-20261205/live-6s.bin.gz) · [One-minute trace](amateur-radio-20261205/packet-live-input-20261205/live-60s.bin.gz) · [Ten-minute trace](amateur-radio-20261205/packet-live-input-20261205/live-600s.bin.gz)

#### Ten-minute timing diagnostic

The diagnostic repeated the 600-second trial with the same waveform, graph, queue capacity, station workload and process priority. It recovered the same 200 packets and captured byte-for-byte identical PCM. Every one of its 60,000 blocks finished within 10 ms. The 99th percentile was 3.437 ms and the slowest completion was 9.310 ms. All sampled station, capture, server and playback threads used the ordinary Linux scheduling class at nice level zero. The earlier five late blocks did not recur. The two runs therefore demonstrate a clean ten-minute interval and variability at the deadline. The detailed timestamps cannot establish what delayed the earlier five. [Diagnostic measurements](amateur-radio-20261205/packet-live-input-20261205/live-600s-diagnostic.json) · [Sampled scheduling settings](amateur-radio-20261205/packet-live-input-20261205/live-diagnostic-scheduler.json)

On the diagnostic's slowest block, 3.132 ms elapsed between graph release and the native capture client's send. Socket delivery through receipt by the host reader took another 0.109 ms, and 2.631 ms elapsed between that receipt and the start of guest service. Service took 3.438 ms of wall time, including 3.408 ms of CPU time on the servicing thread. In the separate forced-pause control, the trace located 77.067 ms between the reader and the guest on the slowest block. Those segments place elapsed time at observable interfaces. [Diagnostic trace](amateur-radio-20261205/packet-live-input-20261205/live-600s-diagnostic.bin.gz) · [Forced-pause control](amateur-radio-20261205/packet-live-input-20261205/live-6s-diagnostic.json) · [Control trace](amateur-radio-20261205/packet-live-input-20261205/live-6s-diagnostic.bin.gz)

Each diagnostic trace record adds four signed 64-bit nanosecond values after the original three. They give graph release through native send, native send through host receipt, host receipt through the start of guest service, and servicing-thread CPU time. The first three sum to the measured wait on every block. Selector run `20261205-081732.701-e60d` passed in 604.2 seconds with a peak of 91 MiB on Fantasy Engine `f2a583a0`, MegaPad `647230ff`, Akashic `7fab7b1d` and LM1 `800cf80c`. The timed recovery control and source-clock check passed in run `20261205-081640.785-e337`.

MegaPad `d15bb0ac` moved the capture reader onto a native thread, which keeps receiving while a guest call holds Python's interpreter lock. In the closing radio run `20261205-223404.810-1a5f`, on Akashic `d82ece16`, Fantasy Engine `3d3d5c54` and LM1 `800cf80c`, both clocked durations and the ten-minute diagnostic delivered every packet intact and in order, with no capture gap, transport drop, overrun or clock restart, and every block completed within its 10 ms deadline. Completion took 1.923 ms at the 99th percentile and 3.687 ms at worst over one minute, 2.048 ms and 7.319 ms over ten minutes, and 1.967 ms and 9.905 ms in the diagnostic. On the diagnostic's slowest block, 5.675 ms elapsed between graph release and the native client's send, socket delivery to the reader took 1.893 ms, guest service began 0.033 ms after the reader's receipt, and service took 2.303 ms. The loopback unit took 663.3 seconds at a peak of 87 MiB, and the diagnostic 603.5 seconds at 91 MiB. [One minute](amateur-radio-20261205/packet-live-native-reader-20261205/live-60s.json) · [Ten minutes](amateur-radio-20261205/packet-live-native-reader-20261205/live-600s.json) · [Diagnostic](amateur-radio-20261205/packet-live-native-reader-20261205/live-600s-diagnostic.json)

#### MP64 instruction cost

The instruction emulator restored the same receiver state immediately before two 480-sample windows of a maximum-payload packet. It measured publication of a prepared guest buffer, capture and publication through the input registers, and the complete input service through the station consumer. Capture and publication used 5,353 guest cycles in both windows, against 1,596 cycles for publication of prepared PCM. The difference was 3,757 cycles (37.57 microseconds on a 100 MHz core). Full service used 962,103 cycles in the payload and 969,956 cycles in the window delivering the frame, leaving 300.44 microseconds in that delivery window. The emulated device copies PCM synchronously. Physical DMA, interrupt latency and host scheduling fall outside the guest cycle counter. [Matched cycle readings](amateur-radio-20261205/packet-live-input-20261205/live-mp64-cycles.json)

The live selector run `20261205-075236.089-a199` used the bridges committed in MegaPad `adf682ef` and Akashic `a597e9b8`, with LM1 `800cf80c`. Subsequent device and reader checks covered an unlocated graph overrun and a null guest destination. Run `20261205-080513.149-c3fb` passed both backends' input tests, the hosted platform table, existing audio output, the guest capture and source-line checks, the offline packet exchange and the live recovery control with those corrections. The first instruction benchmark exhausted its 250-million-instruction setup allowance while warming both transmitter and receiver. The corrected fixture loaded the same precomputed waveform into reserved guest memory and warmed only the receiver. Run `20261205-080730.737-caeb` passed the comparison at the original limits on the source committed in MegaPad `f7175a25` and Akashic `dae9389e`. The shipping Desktop journey passed on those committed sources, with 55 captured frames, 57 input records and a clean user-volume check. Its supervisor recorded 140.8 seconds and a peak of 1.29 GiB. [Desktop frame and input manifest](amateur-radio-20261205/packet-live-input-20261205/desktop-manifest.json.gz) · [Desktop bindings](amateur-radio-20261205/packet-live-input-20261205/desktop-bindings.json) · [Supervisor](amateur-radio-20261205/packet-live-input-20261205/desktop-supervisor.json) · [User volume](amateur-radio-20261205/packet-live-input-20261205/desktop-user-volume.json)

The physical analog-input trial remains open.

### Two-way packet monitor on the bench

Akashic can retain the actual waveform it generated for a packet and the samples its receiver saw. A recording identifies the local direction, port, source, sample clock, and half-open interval. An observed frame also carries its complete bytes and the monotonic time at which the station observed it. The transmit timestamp identifies the last generated sample, including closing flags. The receive timestamp identifies the sample that completed the frame. A serial KISS observation retains the modem's frame bytes and the host observation time.

#### Inspect and replay an exchange

On a station, KDOS provides the recording commands through Akashic's `radio/clip-console.f` and `radio/monitor-record.f`. `PCLIP-OPEN` opens an archive on a mounted volume and verifies its manifest and audio. `PCLIP-INSPECT` reports its frame bytes, timing, levels and available audio, `PCLIP-EXPORT-DIR` writes one WAV per recorded span and a report into a directory, and `PCLIP-REPLAY` decodes the saved spans on their original clock. `PMON-TRANSMIT-FILE` runs the Bell 202 transmitter on frame bytes, from the destination address through the information field, and saves the resulting clip. `PWATCH-FILE` runs the receiver over a mono PCM16 WAV file and saves each complete frame with the watch's pre-roll and post-roll, and `PWATCH-RANGE` also saves an interval where the receiver produced no packet. `PWATCH-LISTEN` runs the receiver on the capture device until a guest predicate ends the watch; a watch given a first path ends with the first frame's archive, which holds the retained audio through the end of that frame's capture block. KDOS measures and publishes the selected interval before the host closes its capture client. The station API also exposes individual timed blocks for a longer-running consumer. A saved interval preserves known gaps, overwritten samples and time beyond the end of the input as distinct states.

The bench in `tests/radio_bench/packet_monitor.py` moves archives and WAV files between the host and a private guest volume and calls these words, and `tests/test_packet_monitor.py` runs each of them. Their output can be compared with an independent decoder.

Each `.pktclip` is a ZIP file containing a JSON manifest and one ordinary PCM16 WAV per contiguous data span. The manifest gives each span's absolute index, length and PCM SHA-256. The station computes the sample count, peak, sum, sum of squares and number of full-scale samples from the recorded data. Mean and root mean square use those same samples. Replay advances across a gap on the original clock. A saved interval belongs to one clock, and a new epoch can have its own recording. Archives are published to new filenames so a retry preserves an earlier observation. Independent archive reader (Fantasy Engine `tests/radio_bench/packet_recording.py`)

The four saved reference archives also serve as inputs to a KDOS compatibility check. The guest opens each archive, verifies the WAV and manifest, and re-exports it. The independent reader compares its complete content, including every PCM byte and each original packet field. The test then replays all sampled recordings through the guest receiver and checks exact frame bytes, completion sample and source clock. It checks the explicit absence of sampled replay for the KISS observation. Four-archive compatibility regression (Fantasy Engine `tests/test_packet_clip_exchange.py`)

#### Qualified request and reply

At 48,000 frames per second, N0CALL-1 sent a 32-byte binary request to N0CALL-2. Dire Wolf 1.7 decoded it and delivered its exact bytes over a serial KISS endpoint. Only then did the peer submit the addressed 37-byte reply to Dire Wolf. Its transmitted audio crossed a private PipeWire graph into the ordinary MegaPad input and Akashic frame queue. The archive's received PCM matched every byte the input device delivered. Akashic and Dire Wolf independently decoded each saved clip once, with the expected addresses and payloads. Dire Wolf frame repair was disabled. Exchange record and tool digests (Fantasy Engine `tests/fixtures/radio/packet-monitor-20261205/exchange.json`)

| Observation | Retained samples | Sample timestamp |
| --- | ---: | --- |
| Generated request (Fantasy Engine `tests/fixtures/radio/packet-monitor-20261205/request.pktclip`) | 23,800 | Last generated sample 23,799 on clock 31. Akashic replay completed the frame at 21,561. |
| Received reply (Fantasy Engine `tests/fixtures/radio/packet-monitor-20261205/reply.pktclip`) | 72,960 | Original and replay completion both at 45,320 on clock 1. |
| External modem's request (Fantasy Engine `tests/fixtures/radio/packet-monitor-20261205/tnc-request.pktclip`) | 0 | KISS supplied no sample index. The observation retains the port, frame and monotonic arrival time. |

The interruption control delivered the generated request and the independent reply through the same guest input on a new clock. It withheld frames 16,441 through 17,400 inclusive, a 20 ms gap inside the request. The monitor retained 47,521 measured samples and the location of all 960 missing samples. Replay discarded the interrupted request and delivered the complete reply at sample 44,640. Dire Wolf decoded zero frames in the first WAV span and the same reply in the second. Interrupted recording (Fantasy Engine `tests/fixtures/radio/packet-monitor-20261205/interruption.pktclip`)

The closing radio run `20261205-223404.810-1a5f` regenerated the four archives and the exchange record with placeholder callsigns, on Akashic `d82ece16`, MegaPad `d15bb0ac`, LM1 `800cf80c` and Fantasy Engine `3d3d5c54`, and the figures above are its own. The exchange took 5.6 seconds and peaked at 90 MiB, and the four-archive comparison passed in 1.2 seconds at 53 MiB. The earlier runs below exercised the same exchange with real callsigns in the frames.

With the Akashic recording port at `41c90c29`, MegaPad at `647230ff` and LM1 at `800cf80c`, selector run `20261205-140236.009-5ac1` passed the four-file archive comparison, the monitor commands, the two-station messaging checks and the selector regression. The compatibility check took 1.4 seconds and peaked at 52 MiB. Run `20261205-140414.720-6248` passed a fresh request and reply through the independent Dire Wolf modem and private audio graph in 6.0 seconds, peaking at 89 MiB. The bench read the archive bytes written by KDOS in both cases. Archive comparison (Fantasy Engine `tests/test_packet_clip_exchange.py`) · Two-way exchange (Fantasy Engine `tests/test_packet_monitor_exchange.py`)

Selector run `20261205-091739.306-7e13` passed the monitor commands, the offline serial regression, and the two-way qualification. It used Akashic `a06600a9`, MegaPad `647230ff`, LM1 `800cf80c` and the monitor implementation in the working tree over Fantasy Engine `e06aa379`. The two-way qualification took 5.0 seconds and peaked at 69 MiB. This is a software interoperability result. Sustained monitor deadlines, direct clocked guest playback and physical analog loopback have separate qualifications.

KDOS now decides when a receive window is ready, writes the first selected live capture, and exports a collection of WAV spans and the operator’s text report on a mounted volume. The bench writes an external WAV into a guest volume for `PWATCH-FILE`, as a station with local media reads its own file, or connects clocked PipeWire ports. It copies published guest artifacts to the evidence directory. The independent exchange also uses the guest recorder for its outgoing request, incoming reply and interrupted recording.

On the native audio-station branch, two guests exchanged addressed text and the matching acknowledgement through managed playback and independent capture clients on a private PipeWire graph. Each guest submitted one waveform. The sender recorded one attempt, the receiver retained the original frame, and neither capture client reported a transport drop. The standalone boot regression also exercised serial and audio transmission and read back a recording made by the boot script. Selector run `20261205-152342.846-2f0c` ran 18 affected units successfully on the working sources over Akashic `8d50081a` and Fantasy Engine `09ee1815`, with MegaPad `647230ff` and LM1 `800cf80c`. The separate audio-input-block unit reused its matching pass from `20261205-091634.977-7b3f` on Akashic `a06600a9`, Fantasy Engine `e06aa379` with working changes, and the same MegaPad and LM1 revisions. The checks cover a private digital link. Physical analog equipment and deadlines during sustained recording remain open.

A busy player exposed a second delivery boundary. On Akashic `2e597958`, regression run `20261205-152648.004-3721` retained an expired attempt and played a redundant retry after the peer had acknowledged the message. Akashic `e99c30a4` checks the original claim up to the first irreversible device write. Run `20261205-153047.295-4118` passed 15 affected units and reused six matching passes, on working sources over Akashic `2e597958` and Fantasy Engine `12116023` with MegaPad `647230ff` and LM1 `800cf80c`. The six reused passes included the audio-input-block run identified above and five from `20261205-152342.846-2f0c`. The new serial checks blocked the entire frame in one test and accepted three bytes before expiry in another. The first emitted no packet and recorded a refusal. The second completed exactly the original frame. The audio checks also covered a peer acknowledging the message during preparation of a retry.

The shared audio driver also passed Sound Lab and the shipping Desktop on committed Akashic `e99c30a4` and MegaPad `647230ff`. Sound Lab took 33.7 seconds and recorded six frames and five inputs. Desktop took 134.3 seconds and recorded 55 frames and 57 inputs. Both read-only user-volume checks reported zero problems. [Sound Lab frame and input manifest](amateur-radio-20261205/packet-native-station-20261205/soundlab-manifest.json.gz) · [Sound Lab supervisor](amateur-radio-20261205/packet-native-station-20261205/soundlab-supervisor.json) · [Desktop frame and input manifest](amateur-radio-20261205/packet-native-station-20261205/desktop-manifest.json.gz) · [Desktop supervisor](amateur-radio-20261205/packet-native-station-20261205/desktop-supervisor.json)

#### Compiled station and recorder on the MP64 instruction emulator

One emulated MP64 core booted the MegaPad BIOS, loaded KDOS and compiled the Akashic station and recorder from source. The station queued the APRS message `Chip` from `N0CALL-14` to addressee `NOCALL` with message number `A1`. Its audio driver submitted one waveform through MegaPad’s playback registers, and its mailbox recorded one submitted attempt. The emulated output device accepted 2,727 signed 16-bit mono samples at 8,000 Hz. KDOS saved the transmit history on a 2 MiB RAM-backed volume. After closing the station and monitor, the guest reopened the archive and decoded the original 34-byte AX.25 frame exactly once. The guest’s SHA-256 of the archived samples matched the host’s independent digest of all 5,454 bytes accepted by the device. This exercises the processor, device registers and guest file operations. Physical audio and retention across power loss require separate trials. Instruction-level regression (Fantasy Engine `tests/test_aprs_firmware.py`) · [Frame bytes, sample digest and instruction counts](amateur-radio-20261205/packet-native-station-20261205/station-firmware.json)

The closing radio run `20261205-223404.810-1a5f` passed it in 10.4 seconds, peaking at 128 MiB, on Akashic `d82ece16`, MegaPad `d15bb0ac` and Fantasy Engine `3d3d5c54`. The source build used 153,968,971 instructions and the station program used 74,423,294. Selector run `20261205-162238.355-b835` had passed it on Akashic `e99c30a4`, before the mailbox reclaimed pages, with 140,348,808 and 44,101,573. To reproduce the check, select `--set outside --timeout 120 test_aprs_firmware`. Its ceilings are 1.5 billion instructions for one source build and 500 million for one program on the same core.

### Reproduction

Use a workspace with sibling Fantasy Engine, Akashic, MegaPad and LM1 checkouts. Build the matching MegaPad native simulator and LM1 chiplet using their ordinary project builds. The LM1 qualification compares the binary's embedded source digest with the workspace sources and MegaPad link header. Install Dire Wolf with its `atest` and `gen_packets` tools on the path, or set `AKASHIC_DIREWOLF_ROOT` to a package prefix containing `usr/bin` and the extracted runtime libraries. To retain measurements, set `AKASHIC_RADIO_REPORT_DIR` to an existing directory in RAM.

From the Fantasy Engine checkout, select the component and station fixtures together. The four station interoperability and exchange files belong to the outside-release set. The command includes them alongside the general library checks.

```sh
TMPDIR=/dev/shm python3 -m fantasy_engine.testing run --set all \
  test_ax25_kiss test_hdlc test_afsk1200 test_packet_station test_rate_fir \
  test_radio_channel test_packet_exchange test_packet_rate_conversion test_direwolf
```

With the external tools missing, the selector reports their files as all skipped. The guest-to-guest exchange and the independent decoder checks have separate results.

The code qualification used Akashic `35bb7165`, MegaPad `95d0c6a3` and LM1 `800cf80c`. Selector run `20261204-231051.010-3713` passed ten packet, modem, channel and interoperability units. Run `20261204-231212.489-3a86` passed ten Akashic source and architecture units. The instruction-emulator workload has its own selector, `--set outside test_packet_modem_cycles`. It times the transmitter, receiver and rate converter on 48 input samples after 768 warm-up samples. Its single-core source build permits 250 million instructions and each of the three measurement calls permits 5 million.

The cycle benchmark passed in run `20261205-063126.634-b5fe` on Akashic `6635d730`, Fantasy Engine `ac317547`, MegaPad `95d0c6a3` and LM1 `800cf80c`. The radio closing run `20261205-063330.148-baf0` passed both Dire Wolf interoperability files and reused matching passes for the other eight radio units. The source and architecture run `20261205-063356.308-bd62` passed five units and reused the other five from run `20261204-231212.489-3a86` (Akashic `39f47180` and Fantasy Engine `5c8bd668`, both with working changes, and the same MegaPad and LM1 revisions).

For the live software trials, build the optional input helper with `make -C megapad/host_audio` from the workspace root. The host needs PipeWire, `pw-cat`, `pw-link` and matching development headers. The fixtures create a private graph with a timer driver and explicitly connected virtual ports. Set `AKASHIC_RADIO_REPORT_DIR` to an existing RAM directory to keep JSON measurements and timing traces. Select `--set outside --timeout 740 test_packet_live_gap test_packet_live_loopback` for the recovery control and both clocked durations. The loopback selector fails on a corrupted, reordered or missing packet; missed 10 ms deadlines stay in its report as measurements. Select `--set outside --timeout 675 test_packet_live_diagnostics` to record socket handoffs and thread CPU time in a separate ten-minute session. The separate `--set outside test_packet_live_cycles` comparison permits 250 million instructions for one source build and 5 million for each measured block.

The sustained unit runs separately with `TMPDIR=/dev/shm python3 -m fantasy_engine.testing run --set outside --timeout 180 test_packet_receiver_timing`. Its single core uses one source build capped at 250 million instructions and a ceiling of 650 million instructions per complete replay. Giving `AKASHIC_RADIO_REPORT_DIR` an existing directory in RAM retains the results and compressed traces. The hosted station produced the reference completion samples in selector run `20261205-071836.145-459b` using blocks of 71, 480, 193 and 37 samples in rotation. Instruction-emulator run `20261205-071922.896-4798` passed the packet, sample and measurement checks on Akashic `de685f84`, MegaPad `95d0c6a3` and the Fantasy Engine timing branch based on `72ac5f03`. It took 105.9 seconds and peaked at 214 MiB. Closing run `20261205-072406.204-5344` passed the channel and two-station exchange units and reused the sustained pass from `20261205-071922.896-4798` at those revisions.

## Foundation qualification, 4 December 2026

Moved from `docs/communications/foundation.md`.

The Foundation implementation is Akashic commit `95d99ee1`. Its 44 guest cases passed. On the 48,000-frame-per-second mono fixture, adjacent integer samples 30,000 and 30,001 remained distinct under all three block schedules. The separate volume test consumed 5,760,000 bytes from the day-long generated source, then sought directly to its last frame, index 4,147,199,999. The AX.25 fixture produced the independently calculated frame-check octets `00 33` for the payload and header in the test.

The selection tool matched the committed inputs to Foundation run `20261204-221421.113-a1d7` and instruction-emulator channel run `20261204-221320.222-9ef8`. Both used Akashic `a936acbf+changes`, fantasy-engine `36780570`, LM1 `800cf80c` and MegaPad `95d0c6a3`. Run `20261204-221859.274-af7a` passed the packaging, interval-timer and multicore-profile files on the implementation commit. The multicore run included the existing audio contract.

Across the closing selections, 17 test files ran and passed. Three further files matched passes from earlier in this round. The release checks in run `20261204-222100.393-b52e` exercised the Forth language checker, dependency inventory and caller boundaries. The sandbox-structure file matched run `20261204-221214.419-9b4a` on the same pre-commit sources and toolchain as the Foundation and channel records above. The separate data-graphics series and Sound Lab waveform files passed in run `20261204-222402.679-bd06`, with the implementation commit and documentation edits present.

| Physical viewer regression | Acknowledged frames | Scripted inputs | Elapsed | Peak aggregate memory |
|---|---:|---:|---:|---:|
| Sound Lab in Desk | 6 | 5 | 33.0 s | 1.21 GiB |
| Shipping Desktop | 55 | 57 | 132.1 s | 1.29 GiB |

Both journeys used the native MegaPad simulator, token modules on the system volume, the user volume and the X11 viewer. Both supervisors reported success and both user volumes passed the filesystem check. The final Sound Lab capture shows the rendered 880 Hz waveform. The final Desktop capture shows the followed Forth source link open in Pad. The source bindings, frame manifests, supervisor and volume reports, and final capture from each run are retained in `~/.cache/fantasy-engine/notes/radio-foundation-20261204/{soundlab,desktop}/` on the qualification machine. Radio hardware and over-the-air operation have their own qualification stages in the [Amateur Radio plan](../../docs/communications/AMATEUR-RADIO-PLAN.md).

## Packet-radio guide records, 5 December 2026

Moved from `docs/communications/packet-radio.md`.

Fantasy Engine selector run `20261205-063126.634-b5fe` passed at the checked-in limits on Akashic `6635d730`, MegaPad `95d0c6a3` and Fantasy Engine `ac317547`. The unit took 2.4 seconds of host time and peaked at 218 MiB. [Guest counter readings](packet-modem-cycles-20261205.json)

Fantasy Engine commit `f10cca4` contains the receiver workload, the per-callback cycle trace and the complete results in the qualification record, kept at `dev/radio/qualification.md` until it moved into this note. Selector run `20261205-071922.896-4798` measured Akashic `de685f84` with MegaPad `95d0c6a3`.

Fantasy Engine commit `7be5413` holds the per-block host traces, packet comparisons, and guest readings.

Fantasy Engine commit `e06aa37` retains the seven timing values per block and the sampled scheduler settings.
