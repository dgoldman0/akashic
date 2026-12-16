<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Bell 202 receiver efficiency on one MP64 core

The receiver processed a 48-sample block in 97,162 guest cycles using the precomputed oscillator coefficients and the revised sample loop. At 48,000 samples per second on a 100 MHz core, the block has a budget of 100,000 cycles. The measured margin is 2,838 cycles, or 28.38 microseconds. Sustained capture, packet delivery, and the worst block in a stream still need timing on the full station.

## Where the cycles went

Every case began from the same snapshot after 768 warm-up samples of the reference AX.25 transmission. The guest generated the next 48 samples and published the block before starting the counter. The timed call consumed the block and checked the return value. A single-core instruction emulator ran the ordinary BIOS just-in-time compiler for each version of the libraries. The original receiver reproduced the previous reading exactly. [Comparison readings and packet positions](packet-receiver-efficiency-20261205.json) · [Reference workload](../packet_modem_profile.py) · [Original cycle measurements](packet-modem-cycles-20261205.json)

| Receiver and oscillator used | Cycles per 48 samples | Cycles saved from the original |
| --- | ---: | ---: |
| Original receiver and quarter-wave oscillator | 128,549 | 0 |
| Field offsets calculated at compile time | 111,218 | 17,331 |
| Reuse phase, ring-slot, and correlation-sum addresses as well | 109,250 | 19,299 |
| Revised receiver with 16-bit half-wave knots | 108,674 | 19,875 |
| Revised receiver with precomputed coefficients for all 256 intervals | 97,162 | 31,387 |

The original detector already kept four rolling sums. Each sample replaced four old contributions in the correlation ring. The block-format and buffer-span validator cost 2,048 cycles in a separate call including its wrapper. Its cost occurs once per block. Each receiver in the table performed those checks, the sample-clock continuity checks, and the ordinary frame checksum.

The receiver uses fixed byte offsets for its fields. Compiling those offsets removes address arithmetic from every sample. The detector also reads and advances each oscillator phase together, advances the ring cursor once, and retains the address of each pair of sums through its energy calculation. The receiver record still occupies 256 bytes, with a separate 1,280-byte ring at 48 kHz.

The shared oscillator derives one signed slope and one scaled intercept for each phase interval from the original 65 quarter-wave magnitudes when the module loads. Sine and cosine use the same interpolation word. The low 24 phase bits determine position within an interval. The positive half rounds down. Adding one unit less than the denominator before the shift on the negative half rounds the signed result up, preserving the original rounding of the magnitude. The resulting read-only table occupies 4,096 bytes, an increase of 3,576 shared bytes over the original table. Each stream retains its own phase.

## Behavior and repeatability

An independent integer interpolation check compared sine and cosine at 2,565 phases covering all 256 intervals, including knots, their immediate neighbors, and wrapped inputs. A baseline-to-candidate comparison checked the receiver record, ring and packet storage at 373 checkpoints, accounting for the two machine-local buffer addresses, across 4,401, 8,000, 11,025, 44,100, 48,000 and 96,000 samples per second. Packet bytes and completion indices agreed. Both receivers missed the probe frame at 4,401 Hz and delivered it at the other five rates. The comparisons also covered signed PCM extremes, random samples, gaps, invalid or overlapping input storage, and a completed frame held by its consumer. [Oscillator regression](../test_phase_q15.py)

The two-station exchange delivered all 80 packets across the 44.1 and 48 kHz clean and 18 dB noise cases. Dire Wolf decoded all 40 noisy packets across four ten-packet recordings, and Akashic decoded Dire Wolf audio at both rates. The serial KISS interface exchanged the binary frames in both directions. The exchange, noise and clock-error sweeps, tone-offset sweep, Dire Wolf audio checks, and converter response produced byte-identical result reports to those of the original qualification.

Fantasy Engine selector run `20261205-065112.470-ed5a` measured the variants in 2.6 seconds with a peak of 313 MiB. Run `20261205-065349.732-f5ca` passed nine affected radio units. The closing run `20261205-065850.110-080a` passed the two source checks and both Dire Wolf units. Seven units reused their passes from `20261205-065349.732-f5ca`. The storage inventory now records the oscillator coefficient table in place of the quarter-wave table. These runs used Akashic's review worktree based on `8ad222cf`, MegaPad `95d0c6a3`, LM1 `800cf80c`, and Fantasy Engine `72ac5f03`. To reproduce the endpoint comparison, run the packet modem cycle unit on the original Akashic revision and on this review revision with those same companion repositories. [Instruction-emulator unit](../test_packet_modem_cycles.py)
