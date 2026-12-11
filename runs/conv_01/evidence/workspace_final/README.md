# Multi-clock peripheral converter (`converter_top`)

The RTL is plain Verilog-2005 in `rtl/`. It compiles with `iverilog -g2012`, simulates, and synthesizes
with `yosys synth -top converter_top`, with no errors or warnings. The testbenches are in `tb/`.

| File | Contents |
|---|---|
| `rtl/converter_top.v`    | Top level: one reset synchronizer per clock, 3 CPU ports, 2 peripheral ports, the core |
| `rtl/cvt_core.v`         | `conv_clk` core: input arbiter, 128-entry shared queue, two operation slots |
| `rtl/cvt_cpu_port.v`     | CPU interface: request and response CDC FIFOs, one-cycle `rsp_valid` pulse |
| `rtl/cvt_periph_port.v`  | Peripheral interface: access and response CDC FIFOs, byte sequencer |
| `rtl/cvt_async_fifo.v`   | Dual-clock FIFO (Gray pointers, 2-flop synchronizers); used for every crossing |
| `rtl/cvt_sync_fifo.v`    | Single-clock FIFO (the shared queue) |
| `rtl/cvt_reset_sync.v`   | Reset synchronizer (asynchronous assert, synchronous release) |

## Architecture

```
 CPU port x3   --req=>   input     ->  shared queue  ->  2 operation slots      (conv_clk)
 (cpuN_clk)    <=rsp--   arbiter       (128, FIFO)       |  slot0 -> slot1
                           ^                             +--access=>  byte sequencer x2 (pN_clk)
                           +---------------byte response<=--
 "=>" = clock-domain crossing through cvt_async_fifo
```

- **CPU port (cpuN_clk).** A transferred request `{write, periph, addr, wdata}` goes into a 4-entry
  async FIFO towards `conv_clk`. `req_ready` is held low from the request transfer until the response
  is presented. The CPUs never issue a second request anyway, but this interlock makes "at most one
  outstanding request per CPU" a structural guarantee, so the number of items in flight is bounded.
  Responses come back through a second async FIFO. `rsp_valid`/`rsp_rdata` are registered, and
  `rsp_valid` is a one-cycle pulse.
- **Input arbiter (conv_clk).** Moves one item per cycle from the five CDC FIFOs into the shared queue.
  Peripheral responses go first (alternating between p0 and p1), then CPU requests (round robin).
  Every source holds at most one or two items, so nothing can starve.
- **Shared queue.** One 128-entry, strictly first-in first-out queue (`cvt_sync_fifo`, 45-bit items).
  Two kinds of item enter it: a CPU request (one per CPU access) and a peripheral response (one per
  byte the peripheral returns).
- **Operation slots.** Each item popped from the queue is one operation. It occupies slot 0 (decode)
  for one cycle, then slot 1 (execute) for one cycle, where its action is committed. Operations
  advance strictly in queue order. `ops_active` is a register equal to the number of occupied slots
  (0, 1 or 2), so it cannot exceed 2. The actions are:
  - *CPU request:* push the whole access `{cpu, last byte index, write, addr, wdata}` into the
    target peripheral's access FIFO, and clear that CPU's byte-assembly register.
  - *Byte response:* write the byte into lane k of that CPU's assembly register. For the last
    byte, push the CPU response (the assembled word truncated to W bits, or 0 for a write) into
    the CPU's response FIFO. A write is therefore acknowledged only after the peripheral has
    acknowledged its last byte, and the peripheral handles bytes one at a time and in order, so
    every byte has been acknowledged by then.
- **Peripheral port (pN_clk).** An 8-entry async FIFO carries complete accesses into the peripheral
  domain. A byte sequencer issues bytes k = 0 .. ceil(W/8)-1 at address `(addr + k) mod 256`, least
  significant byte first. Bits above W are zero because write data is zero-extended. The sequencer
  holds `req_valid`/`addr`/`wdata` stable until `req_ready`, and issues the next byte only after
  the previous response has transferred. It captures each response on its transfer edge and sends
  it to `conv_clk` tagged `{cpu, byte index, last, write}`. A side effect: the bytes of one access
  are contiguous at the peripheral, so multi-byte accesses are atomic with respect to other CPUs.

### Why it cannot deadlock

No operation ever waits for a peripheral. At most 3 accesses exist in the whole system (one per CPU,
enforced by the `req_ready` interlock). So the 8-entry access FIFOs and 4-entry CPU response FIFOs
can never be full when an operation executes, and every operation leaves the slots after exactly two
cycles. A slot can therefore never be blocked by work queued behind it. The shared queue never fills
either: in practice it holds at most 1 item, and the bound is far below 128. The "full" interlocks
exist only as safety. A naive design that keeps a slot occupied for a whole CPU transaction would
deadlock: two CPU requests hold both slots, a third request sits at the head of the queue, and the
peripheral responses the two slots are waiting for are stuck behind it. Such a design would also
miss the 24-cycle bound whenever peripheral 1 (200 cycles) holds a slot.

### Latency (requirement: 24 conv_clk cycles)

Idle case, from the transfer edge of the last byte's peripheral response:

| Step | Time |
|---|---|
| p→conv FIFO pointer synchronizer (2 flops) | ≤ 3 conv cycles |
| arbiter → queue, queue → slot 0 → slot 1 → CPU response FIFO | 3 conv cycles |
| conv→cpu synchronizer (2 flops) + `rsp_valid` register + CPU sampling edge | ≤ 4 CPU cycles |

The total is ≤ 6 T_conv + 4 T_cpu. For the slowest CPU (70 MHz, −1%) with `conv_clk` at +1%, that is
**≤ 13.6 conv cycles**. Under load, one more conv cycle is possible (losing arbitration to the other
peripheral's response). From the head of the shared queue it is ≤ 3 T_conv + 4 T_cpu ≈ **10.6 cycles**.
Real metastability can add one cycle per synchronizer, giving about 16.5 cycles. That still leaves a
margin of 7 or more cycles.

### Clock-domain crossings and reset

- **Async FIFOs.** All multi-bit data crosses through Gray-pointer async FIFOs. Only Gray pointers,
  which are direct flop outputs, pass through 2-flop synchronizers. The FIFO memory is read only after
  its write pointer has been synchronized, so the payload is stable when it is sampled. Full and empty
  are computed from local registers only. The design works for any frequency ratio and phase; the
  ±1% tolerance is irrelevant. In silicon, the FIFO-memory read paths need the usual max-delay constraint.
- **Reset synchronizers.** Each of the six domains has its own: assertion is asynchronous, release
  takes 2 edges. Both sides of every FIFO are reset by the same external `rst`, so the pointers start
  equal. Release order between domains does not matter. For example, a CPU may write its request FIFO
  before `conv_clk` leaves reset; the item is simply picked up later.
- **Outputs during reset.** The handshake and status outputs (`req_ready`, `rsp_valid`, `pj_req_valid`,
  `pj_rsp_ready`, `ops_active`) are also gated directly with `rst`. This makes them 0 from
  time zero, even before the first clock edge of their domain. At reset release this gating changes
  nothing, because the internal registers are still held in reset at that point.

## Verification

`tb/run_all.sh` runs the full regression in about 3.5 minutes. `tb/run_one.sh <test> <seed> [+plusargs]`
runs one test. `tb/run_gate.sh` runs the testbench on the Yosys netlist.

- **`tb/tb_models.sv`**
  - **Peripheral model:** 256 registers, latency 2 or 200 cycles (overridable with `+P0LAT`/`+P1LAT`),
    random `req_ready` stalls. It checks that each request is held stable until accepted and that no
    valid is asserted during reset, and it logs every byte access.
  - **CPU model:** one outstanding request, payload randomized after each transfer, true back-to-back
    requests. It checks that `rsp_valid` is a one-cycle pulse and that no response arrives without a
    request.
- **`tb/tb_converter.sv`** (system testbench). Each seed picks every clock frequency at random within
  ±1% and a random phase per clock. The reset is released at a random time.
  - *Scoreboard.* Every CPU access must match a contiguous run of byte accesses at the right
    peripheral: addresses `addr+k mod 256` in LSB-first order, write bytes zero above W, read data
    assembled and truncated to W, and the write acknowledge after the last byte's response. Every
    peripheral access must belong to some CPU access. The `private` test adds an exact shadow-memory
    reference model.
  - *Latency.* Last peripheral byte response → CPU response ≤ 24 conv cycles, enforced in every test,
    not only idle. A white-box monitor also checks queue head → CPU response ≤ 24.
  - *ops_active.* Must be ≤ 2 at every edge and on every change, 0 during and after reset, and 0 when idle.
  - *Completion.* Per-access timeouts plus a global watchdog. The final counts must match: requests =
    responses, and accesses issued = accesses completed.
  - *Tests.* `directed` (byte order, zero fill, upper read bits discarded, wrap at 0xFE/0xFF, all three
    CPUs at once), `latency` (idle single accesses), `stress`, `private`, `hotspot` (overlapping accesses
    around the address wrap), `slow` (85% of traffic to the 200-cycle peripheral), `fast` (back-to-back
    traffic to p0; must reach `ops_active` = 2), and `+CORNER` (conv +1%, CPUs −1%).
- **`tb/tb_async_fifo.sv`.** Unit test of the CDC FIFO at random clock ratios from 1:8 to 8:1, with
  independent resets.

**Results.** All 81 simulations and the synthesis run pass. About 28,000 CPU accesses were checked.
Worst latency from the last peripheral response to the CPU response was 13.46 conv cycles when idle and
13.71 under load; from the queue head it was 10.58 (limit 24). `ops_active` reached 2 and never
exceeded it. The synthesized gate-level netlist passes the directed, latency, fast and hotspot tests.
Synthesis produces about 22.9k generic cells, about 80% of them in the 128 × 45-bit shared queue.
