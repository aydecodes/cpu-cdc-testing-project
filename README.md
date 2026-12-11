# Multi-Clock Peripheral Converter (v2): Project Overview

*Local project summary. Not published or uploaded anywhere.*

---

## 1. What the project is

An RTL design task involving a spacecraft-style avionics board with **three custom CPUs** operating at different word widths, each on its own clock, and **two peripherals** operating on their own clocks. All CPU–peripheral traffic passes through a central **converter**, implemented in synthesizable Verilog/SystemVerilog.

The objective was to create an engineering problem where a design could appear functionally correct but fail under a specific traffic pattern due to a subtle architectural flaw.

| Item | Location |
|---|---|
| Approved task spec | `private/drafts/converter_prompt_v2.md` |
| Reference design | `private/conv/reference/rtl/` |
| Hidden grader | `private/conv/grader/` |
| Deliberately broken versions (mutants) | `private/conv/mutants/` |
| Grading plan | `private/conv_grading_plan.md` |
| Claude's attempt (files and evidence) | `runs/conv_01/` |

---

## 2. The core idea (participant's insight)

The converter can process only **two operations at a time** ("slots"), while everything else waits in **one shared first-in-first-out queue** containing both CPU requests and peripheral responses.

**The architectural trap:** If two CPUs read the slow peripheral simultaneously, and a design keeps each slot occupied until its read data returns:

1. Both slots are held by requests waiting for data.
2. The peripheral responses enter the shared queue and need a slot to be processed.
3. No slot ever becomes available, resulting in permanent deadlock.

**The solution:** Split transactions. A request releases its slot as soon as it has been forwarded to the peripheral. Each returning response is subsequently processed as a new, short operation.

The specification defines the rules and required outcomes ("every request must complete") without explicitly describing slot lifetime, deadlock, or the architectural solution.

---

## 3. System specification (summary)

| Block | Clock | Width |
|---|---|---|
| CPU 0 ("x32") | 110 MHz | 32-bit |
| CPU 1 ("x23") | 70 MHz | 23-bit |
| CPU 2 ("x17") | 190 MHz | 17-bit |
| Converter | 130 MHz | – |
| Peripheral 0 (fast) | 170 MHz, ~2-cycle latency | 8-bit registers |
| Peripheral 1 (slow) | 50 MHz, ~200-cycle latency | 8-bit registers |

- CPU clocks follow the participant's **11 : 7 : 19** ratio. All six clocks are unrelated, with ±1% frequency tolerance and random phase.
- **Converter rules:** At most 2 operations simultaneously; one shared 128-deep FIFO queue for requests and responses; responses must pass through the queue and be handled in a slot; `ops_active` output (0–2).
- **Interfaces:** Valid/ready handshakes on every side. Each CPU has one outstanding request at a time and receives a one-cycle response pulse. Peripherals handle one request at a time.
- **Word conversion:** A W-bit access becomes ceil(W/8) byte accesses at consecutive registers, lowest byte first (32→4, 23→3, 17→3 bytes).
- **Timing:** Every request must complete. The CPU receives its response within **24 converter cycles** once the response reaches the front of the queue (measured with nothing else queued).
- Clock-domain crossings must be correct for unrelated clocks.

---

## 4. Reference design (independently implemented and verified)

- **Clock crossings:** Each CPU and peripheral connects through asynchronous FIFOs (Gray-code pointers, 2-flop synchronizers). Each clock domain has its own reset synchronizer.
- **Peripheral side:** A byte engine per peripheral processes access bytes in order, lowest byte first, with address wrap.
- **Shared queue:** Round-robin arbitration into a single 128-entry FIFO holding requests and byte responses.
- **Two slots with split transactions:**
  - A request in a slot sends its command to the peripheral, establishes the CPU context, and **frees the slot immediately**.
  - A byte response in a slot merges its byte; the last byte triggers the CPU response.
  - No slot waits on anything that depends on the queue, preventing the resource deadlock.
- **`ops_active`** is the sum of the two slot-busy flops.
- **Results:** Passed **150/150 verification runs** (6 tests × 25 seeds). Worst latency: **10 converter cycles** (limit: 24). Synthesizes in Yosys (~24k cells).

---

## 5. Hidden grader

A self-checking Icarus Verilog testbench with CPU models, peripheral models, and a scoreboard.

**Tests:**
- `latency`: Isolated accesses; checks the 24-cycle limit and that responses occupy a slot.
- `conc_p1_read`: Two, then three CPUs reading the slow peripheral simultaneously (the deadlock scenario).
- `hammer_p1`: All CPUs issue back-to-back requests to the slow peripheral.
- `mixed`: Both peripherals, random gaps, and random peripheral backpressure.
- `b2b`: Back-to-back accesses, write-then-read, and address wrap.
- `random`: Random traffic mixes.

**Checks in every test:** Correct data (lowest byte first, truncated to W), write acknowledgements only after every byte, exactly one response per request, peripheral handshake rules, `ops_active` never above 2, no X after reset, hang detection (no request outstanding for more than 100,000 converter cycles), and final register contents.

**Grader validation with deliberately broken versions:**

| Version | Result |
|---|---|
| Slot held until data returns (deadlock) | Hangs in every concurrent test (5 of 6 tests fail) |
| Extra third slot | Caught (`ops_active` = 3) |
| Responses not counted in a slot | Caught |
| Wrong byte order | Caught |
| Write acknowledgement sent too early | Caught |
| Slow latency (+20 cycles) | Caught |
| Correct but different design | Passes |

---

## 6. Claude's attempt (`conv_01`)

- **Model:** Claude Opus 5.5 at **max effort**, fresh context, given only the specification.
- **Duration:** Approximately 70 minutes. Completed normally.

**Result: Passed all 48 hidden-grader runs** (6 tests × 8 seeds) and synthesized cleanly.

**Architecture** (from Claude's own README):
- Dual-clock FIFOs on every clock crossing, plus a reset synchronizer in each of the six domains.
- Each queue item spends one cycle in slot 0 and one in slot 1, functioning as a two-stage pipeline:
  - A CPU request is handed to a per-peripheral access buffer, and the slot is freed.
  - A byte response is stored in the CPU's assembly register, and the last byte triggers the CPU response.
- Each peripheral port splits accesses into bytes and holds each request stable until accepted.
- A CPU's `req_ready` stays low while it has a request outstanding, so at most three accesses are ever in flight.

**Why Claude's implementation avoided deadlock:** It explicitly recognized the risk:

> "No operation ever waits on a peripheral... A design that kept a slot busy for a whole transaction would deadlock with three CPUs, and would also miss the 24-cycle limit whenever the 200-cycle peripheral held a slot."

**Measured worst latency** (hidden grader, isolated case):

| CPU | Claude's design | Reference design | Limit |
|---|---:|---:|---:|
| CPU 0 | 9 cycles | 8 cycles | 24 |
| CPU 1 | 11 cycles | 10 cycles | 24 |
| CPU 2 | 8 cycles | 7 cycles | 24 |

**Waveforms:** `runs/conv_01/evidence/waves/`

- Claude's design shows brief `ops_active` pulses, and CPU responses arrive regularly.
- The deliberately broken version shows `ops_active` stuck at 2 from ~0.9 µs onward, with no CPU response.

![Claude's design](runs/conv_01/evidence/waves/model_conc_p1_read_seed1.png)

![Deadlocking version](runs/conv_01/evidence/waves/deadlock_mutant_conc_p1_read_seed1.png)

---

## 7. What was learned

1. The shared-queue resource deadlock is a known pattern in bus and network-on-chip design.
2. The 24-cycle limit provided a second architectural clue: holding a slot through a 200-cycle peripheral wait would violate the timing requirement.
3. Claude recognized the deadlock risk, selected an appropriate transaction architecture, and verified its implementation thoroughly, including ±1% clock corners, gate-level simulation, and a dual-clock FIFO unit test.

This motivated **revision B (v3)**, which introduces variable clocks, gated peripheral clocks with a post-response event window, cross-domain event counting with 2 ns pulses, and timeouts. See `private/drafts/converter_prompt_v3.md`.

---

## 8. File map

```text
private/drafts/converter_prompt_v1.md     first draft
private/drafts/converter_prompt_v2.md     approved v2 spec
private/conv_grading_plan.md              agreed grading plan (C0–C8)
private/conv/reference/rtl/               reference design
private/conv/grader/                      hidden testbench + run script
private/conv/mutants/                     deliberately broken versions
private/conv/results/                     grader results for reference/mutants
runs/conv_01/workspace/                   Claude's design, testbenches, README
runs/conv_01/evidence/                    prompt as sent, final snapshot,
                                           grader results, synth log, waveforms
```
