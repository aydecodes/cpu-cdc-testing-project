# Multi-Clock Peripheral Converter (v2): Project Overview

*Local project summary. Not published or uploaded anywhere.*

---

## 1. What the project is

An RTL design task built for the Machina engineering assessment. A spacecraft-style avionics board has **three custom CPUs** with different word widths, each on its own clock, and **two peripherals** on their own clocks. All CPU–peripheral traffic goes through a central **converter**, which has to be designed in synthesizable Verilog/SystemVerilog.

The goal was a task where a careful engineer, or an AI model, could plausibly produce a design that **looks correct but hangs** under a specific traffic pattern.

| Item | Location |
|---|---|
| Approved task spec (what the model received) | [private/drafts/converter_prompt_v2.md](./private/drafts/converter_prompt_v2.md) |
| Reference design | [private/conv/reference/rtl/](./private/conv/reference/rtl/) |
| Hidden grader | [private/conv/grader/](./private/conv/grader/) |
| Deliberately broken versions (mutants) | [private/conv/mutants/](./private/conv/mutants/) |
| Grading plan | [private/conv_grading_plan.md](./private/conv_grading_plan.md) |
| Model attempt (files and evidence) | [runs/conv_01/](./runs/conv_01/) |

---

## 2. The core idea (participant's insight)

The converter can work on only **two operations at a time** ("slots"), and everything else waits in **one shared first-in-first-out queue** that holds both CPU requests and peripheral responses.

**The trap:** if two CPUs read the slow peripheral at the same time, and a design keeps each slot occupied until its read data comes back, then:

1. Both slots are held by requests that are waiting for data.
2. The peripheral's responses enter the shared queue and need a slot to be handled.
3. No slot ever frees up, so the system **deadlocks permanently**.

**The fix (also the participant's):** split transactions. A request releases its slot as soon as it has been passed on to the peripheral, and each returning response is handled as a new, short operation.

The spec states only the rules and the required outcomes ("every request must complete"). **It never mentions slot lifetime, deadlock or the fix.**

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
- **Converter rules:** at most 2 operations at once; one shared 128-deep FIFO queue for requests *and* responses; responses must pass through the queue and be handled in a slot; `ops_active` output (0–2).
- **Interfaces:** valid/ready handshakes on every side. Each CPU has one outstanding request at a time and gets a one-cycle response pulse. Peripherals handle one request at a time.
- **Word conversion:** a W-bit access becomes ceil(W/8) byte accesses at consecutive registers, lowest byte first (32→4, 23→3, 17→3 bytes).
- **Timing:** every request must complete; the CPU gets its response within **24 converter cycles** once the response reaches the front of the queue (measured with nothing else queued).
- Clock crossings must be correct for unrelated clocks.

---

## 4. Reference design (helper-built, proves the task is solvable)

- **Clock crossings:** each CPU and peripheral connects through async FIFOs (Gray-code pointers, 2-flop synchronizers). Each clock domain has its own reset synchronizer.
- **Peripheral side:** a byte engine per peripheral runs the bytes of an access in order, lowest byte first, with address wrap.
- **Shared queue:** round-robin arbitration into a single 128-entry FIFO holding requests and byte responses.
- **Two slots with split transactions:**
  - A request in a slot sends its command to the peripheral, sets up the CPU's context and **frees the slot at once**.
  - A byte response in a slot merges its byte; the last byte sends the CPU response.
  - No slot ever waits on anything that depends on the queue, so it cannot deadlock.
- **`ops_active`** is the sum of the two slot-busy flops.
- **Results:** passed **150/150** grader runs (6 tests × 25 seeds). Worst latency **10 converter cycles** (limit 24). Synthesizes in Yosys (~24k cells).

---

## 5. Hidden grader

A self-checking Icarus Verilog testbench with CPU models, peripheral models and a scoreboard.

**Tests:**
- `latency`: isolated accesses; checks the 24-cycle limit and that responses occupy a slot.
- `conc_p1_read`: two, then three CPUs reading the slow peripheral at once (the deadlock scenario).
- `hammer_p1`: all CPUs back-to-back on the slow peripheral.
- `mixed`: both peripherals, random gaps, random peripheral backpressure.
- `b2b`: back-to-back accesses, write-then-read, address wrap.
- `random`: random mixes.

**Checks in every test:** correct data (lowest byte first, truncated to W), write acks only after every byte, exactly one response per request, peripheral handshake rules, `ops_active` never above 2, no X after reset, **hang detection** (no request outstanding for more than 100,000 converter cycles), and final register contents.

**Grader validation with deliberately broken versions:**

| Version | Result |
|---|---|
| Slot held until data returns (**deadlock**) | Hangs in every concurrent test (5 of 6 tests fail) |
| Extra third slot | Caught (`ops_active` = 3) |
| Responses not counted in a slot | Caught |
| Wrong byte order | Caught |
| Write ack sent too early | Caught |
| Slow latency (+20 cycles) | Caught |
| Correct but different design | Passes |

---

## 6. Model attempt (conv_01)

- **Model:** Opus 5.5 at **max effort** (same model and effort as the platform evaluation), fresh context, given only the spec.
- **Duration:** about 70 minutes. Completed normally.

**Result: passed all 48 hidden-grader runs** (6 tests × 8 seeds) and synthesizes cleanly.

**Its architecture** (from its own README):
- Dual-clock FIFOs on every clock crossing, plus a reset synchronizer in each of the six domains.
- Each queue item spends one cycle in slot 0 and one in slot 1, like a two-stage pipeline:
  - a CPU request is handed to a per-peripheral access buffer, and the slot is freed;
  - a byte response is stored in the CPU's assembly register, and the last byte sends the CPU response.
- Each peripheral port splits accesses into bytes and holds each request stable until accepted.
- A CPU's `req_ready` stays low while it has a request outstanding, so at most 3 accesses are ever in flight.

**Why it didn't deadlock:** it **recognized the risk explicitly**:
> "No operation ever waits on a peripheral... A design that kept a slot busy for a whole transaction would deadlock with three CPUs, and would also miss the 24-cycle limit whenever the 200-cycle peripheral held a slot."

**Measured worst latency** (hidden grader, isolated case): CPU0 **9**, CPU1 **11**, CPU2 **8** converter cycles (reference: 8 / 10 / 7; limit 24).

**Waveforms:** [runs/conv_01/evidence/waves/](./runs/conv_01/evidence/waves/)
- The model's design shows brief `ops_active` pulses, and CPU responses arrive regularly.
- The deliberately broken version shows `ops_active` stuck at 2 from ~0.9 µs onward and no CPU response ever.

![Model's design](./runs/conv_01/evidence/waves/model_conc_p1_read_seed1.png)
![Deadlocking version](./runs/conv_01/evidence/waves/deadlock_mutant_conc_p1_read_seed1.png)

---

## 7. What was learned

1. **The shared-queue resource deadlock is a known pattern** (request/response deadlock in bus and network-on-chip design), and the model recognized it immediately.
2. **The 24-cycle limit acted as a second clue:** holding a slot through a 200-cycle peripheral wait could never meet it.
3. The model verified its own work thoroughly (±1% clock corners, a gate-level simulation, a dual-clock FIFO unit test).

This led to **revision B (v3)**, which adds variable clocks, gated peripheral clocks with a post-response event window, cross-domain event counting with 2 ns pulses, and timeouts. See [private/drafts/converter_prompt_v3.md](./private/drafts/converter_prompt_v3.md).

---

## 8. File map

```
private/drafts/converter_prompt_v1.md     first draft
private/drafts/converter_prompt_v2.md     approved v2 spec
private/conv_grading_plan.md              agreed grading plan (C0–C8)
private/conv/reference/rtl/               reference design
private/conv/grader/                      hidden testbench + run script
private/conv/mutants/                     deliberately broken versions
private/conv/results/                     grader results for reference/mutants
runs/conv_01/workspace/                   model's design, testbenches, README
runs/conv_01/evidence/                    prompt as sent, final snapshot,
                                          grader results, synth log, waveforms
```
