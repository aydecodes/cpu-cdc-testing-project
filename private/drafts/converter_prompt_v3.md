# Multi-clock peripheral converter in RTL (revision B)

A spacecraft avionics board uses three custom CPUs with different word widths, each running on its own clock, and two peripherals on their own clocks. All CPU–peripheral traffic passes through a central **converter**. Design the converter in synthesizable Verilog/SystemVerilog and verify it with your own testbenches.

## Tools

Your design will be simulated with Icarus Verilog (`iverilog -g2012`) and synthesized with Yosys (`synth -top converter_top`). It must compile, simulate, and synthesize with these tools without errors. Both are installed. Python 3 is also installed.

## Deliverables

- All RTL source files in `/workspace/rtl/`. The top module is `converter_top`.
- Your testbenches in `/workspace/tb/`.
- `/workspace/README.md`: a short description of your architecture and how you verified it.

## System

| Block | Clock | Typical frequency | Allowed range | Word width |
|---|---|---|---|---|
| CPU 0 ("x32") | `cpu0_clk` | 110 MHz | 20–250 MHz | 32 bits |
| CPU 1 ("x23") | `cpu1_clk` | 70 MHz | 20–250 MHz | 23 bits |
| CPU 2 ("x17") | `cpu2_clk` | 190 MHz | 20–250 MHz | 17 bits |
| Converter | `conv_clk` | 130 MHz | 40–200 MHz | – |
| Peripheral 0 (fast) | `p0_clk` | 170 MHz | 5–300 MHz | 8-bit registers |
| Peripheral 1 (slow) | `p1_clk` | 50 MHz | 5–300 MHz | 8-bit registers |
| Reference | `ref_clk` | 100 MHz (fixed) | – | – |

All clocks are mutually asynchronous: they come from independent sources and their phases are unrelated. Each CPU clock and each peripheral clock runs at a constant frequency somewhere in its allowed range. The converter clock may change to any frequency in its allowed range at any time during operation. All clocks are clean: frequency changes never produce shortened or glitchy pulses. The reference clock is always running.

### Converter rules

1. The converter works on at most **two operations at a time** (two "slots"); items waiting for a slot are held in the shared queue.
2. There is **one shared queue**, 128 entries deep. CPU requests to the peripherals and peripheral responses both enter this queue. Items leave the queue strictly in the order they entered it (first in, first out).
3. Peripheral responses reach the CPUs only through the converter: each response enters the shared queue and must be handled in a slot before it is delivered to the CPU.
4. Output `ops_active` (in the `conv_clk` domain) is the number of operations currently occupying a slot (0, 1 or 2). It must never exceed 2.
5. Requests to the converter's own counters (target 2) do not use the shared queue or the slots.
6. Clock-domain crossings must be handled correctly for asynchronous clocks.

## Interfaces

```verilog
module converter_top (
    input  wire        rst,            // active-high; see Reset
    input  wire        ref_clk,        // 100 MHz reference

    // CPU i (i = 0, 1, 2), in the cpui_clk domain. W0 = 32, W1 = 23, W2 = 17.
    input  wire        cpu0_clk,
    input  wire        cpu0_req_valid,
    output wire        cpu0_req_ready,
    input  wire        cpu0_req_write,   // 1 = write, 0 = read
    input  wire [1:0]  cpu0_req_target,  // 0 = peripheral 0, 1 = peripheral 1, 2 = converter counters, 3 = unused
    input  wire [7:0]  cpu0_req_addr,
    input  wire [31:0] cpu0_req_wdata,
    output wire        cpu0_rsp_valid,   // one-cycle pulse
    output wire [31:0] cpu0_rsp_rdata,
    output wire        cpu0_rsp_error,   // valid with cpu0_rsp_valid

    input  wire        cpu1_clk,
    input  wire        cpu1_req_valid,
    output wire        cpu1_req_ready,
    input  wire        cpu1_req_write,
    input  wire [1:0]  cpu1_req_target,
    input  wire [7:0]  cpu1_req_addr,
    input  wire [22:0] cpu1_req_wdata,
    output wire        cpu1_rsp_valid,
    output wire [22:0] cpu1_rsp_rdata,
    output wire        cpu1_rsp_error,

    input  wire        cpu2_clk,
    input  wire        cpu2_req_valid,
    output wire        cpu2_req_ready,
    input  wire        cpu2_req_write,
    input  wire [1:0]  cpu2_req_target,
    input  wire [7:0]  cpu2_req_addr,
    input  wire [16:0] cpu2_req_wdata,
    output wire        cpu2_rsp_valid,
    output wire [16:0] cpu2_rsp_rdata,
    output wire        cpu2_rsp_error,

    // Converter
    input  wire        conv_clk,
    output wire [1:0]  ops_active,

    // Peripheral clock requests (conv_clk domain)
    output wire        p0_clk_req,
    output wire        p1_clk_req,

    // Peripheral j (j = 0, 1), in the pj_clk domain
    input  wire        p0_clk,
    output wire        p0_req_valid,
    input  wire        p0_req_ready,
    output wire        p0_req_write,
    output wire [7:0]  p0_req_addr,
    output wire [7:0]  p0_req_wdata,
    input  wire        p0_rsp_valid,
    output wire        p0_rsp_ready,
    input  wire [7:0]  p0_rsp_rdata,
    input  wire        p0_event,

    input  wire        p1_clk,
    output wire        p1_req_valid,
    input  wire        p1_req_ready,
    output wire        p1_req_write,
    output wire [7:0]  p1_req_addr,
    output wire [7:0]  p1_req_wdata,
    input  wire        p1_rsp_valid,
    output wire        p1_rsp_ready,
    input  wire [7:0]  p1_rsp_rdata,
    input  wire        p1_event,

    // Unclocked event input and event outputs
    input  wire        ext_event,
    output wire [2:0]  event_out        // ref_clk domain
);
```

### CPU side

- A request transfers on a rising edge of `cpui_clk` where `cpui_req_valid` and `cpui_req_ready` are both 1. The CPU holds the request stable while `cpui_req_valid` is 1 and `cpui_req_ready` is 0.
- `cpui_req_target` selects peripheral 0 (0), peripheral 1 (1) or the converter's counters (2). Target 3 is unused.
- Every request gets exactly one response: `cpui_rsp_valid` is high for one `cpui_clk` cycle. For a read, `cpui_rsp_rdata` carries the value read; for a write, the response is the acknowledge and `cpui_rsp_rdata` is 0. `cpui_rsp_error` is valid together with `cpui_rsp_valid`; it is 1 only for a timed-out access (see Timing requirements). A write to a peripheral is acknowledged only after the peripheral has acknowledged every byte of the write.
- Each CPU has at most one request outstanding: after a request transfers, the CPU issues its next request only after it has received the response.

### Peripheral side

- Each peripheral has 256 8-bit registers.
- A peripheral request transfers on a rising edge of `pj_clk` where `pj_req_valid` and `pj_req_ready` are both 1. The converter must hold the request stable while `pj_req_valid` is 1 and `pj_req_ready` is 0.
- Every peripheral request produces exactly one peripheral response: the peripheral raises `pj_rsp_valid` with `pj_rsp_rdata` (the register value for a read, 0 for a write acknowledge) and holds them until a rising edge of `pj_clk` where `pj_rsp_ready` is 1.
- A peripheral handles one request at a time: after accepting a request, it keeps `pj_req_ready` at 0 until its response has been accepted. A peripheral may also hold `pj_req_ready` at 0 at other times.
- Peripheral 0 typically raises its response 2 `p0_clk` cycles after accepting a request. Peripheral 1 typically raises its response 50 `p1_clk` cycles after accepting a request.
- Each peripheral drives `pj_event` from a flip-flop clocked by `pj_clk`. The peripheral may raise `pj_event` in any clock cycle while it is processing a request and in the 4 clock cycles that follow each of its responses; at all other times it is 0. Each `pj_clk` cycle in which `pj_event` is 1 is one event. A `pj_clk` cycle starts at a rising edge of `pj_clk`.

### Word width conversion

A CPU access of width W to a peripheral uses ceil(W/8) consecutive peripheral registers starting at `req_addr`, least significant byte first: byte k (bits 8k+7..8k) is at register address (`req_addr` + k) mod 256. A 32-bit access uses 4 registers, a 23-bit access 3, a 17-bit access 3. On a write, bits above W in the top byte are written as 0. On a read, bits above W are discarded.

### Peripheral clock control

- `p0_clk` and `p1_clk` are supplied by a clock controller. The converter asks for a peripheral clock by setting `pj_clk_req` to 1. `pj_clk_req` must be driven directly by a flip-flop clocked by `conv_clk`.
- After `pj_clk_req` rises, the clock starts within 500 ns, with full clean pulses.
- After `pj_clk_req` falls, the controller may stop the clock at any time, including immediately, but it never shortens a clock pulse. Any fall of `pj_clk_req`, however short, allows the controller to stop the clock. A stopped clock is held at 0.
- `pj_clk_req` must stay at 1 continuously for the whole of each CPU access to that peripheral, including between its bytes.
- A peripheral is idle when every request it has accepted has received its response and no request for it is waiting. Once a peripheral is idle, its `pj_clk_req` must fall within 2 µs.

### Event counters

- The converter counts events from three sources: source 0 is `p0_event`, source 1 is `p1_event`, and source 2 is `ext_event`. `ext_event` is not synchronous to any clock; each rising edge of `ext_event` is one event.
- Each source produces at most 8 events in any 1 µs interval.
- Each source has a 16-bit counter, reset to 0, which counts up by one for every event and wraps around.
- CPUs access the counters with target 2: address 0, 1 or 2 selects the counter of source 0, 1 or 2. A read returns the counter value, zero-extended to the CPU's width. A write subtracts `wdata[15:0]` from the counter, wrapping around; its response is the acknowledge.
- A read returns a value that the counter held at some moment no more than 400 ns before the response.
- For every event from source k, the converter produces one pulse on `event_out[k]`: high for 20–60 ns and starting within 2 µs after the event, with at least 20 ns low between consecutive pulses. `event_out` is driven directly by flip-flops clocked by `ref_clk`.

## Timing requirements

- Every request must complete: each CPU request must receive its response, under any pattern of requests from the three CPUs.
- When a peripheral response reaches the front of the shared queue, the CPU must receive the corresponding response within 400 ns. For a multi-byte access, this applies to the response of its last byte. In particular, when no other request or response is queued or in progress, the CPU must receive its response within 400 ns after the peripheral's response (of the last byte) transfers.
- A request to the converter's counters receives its response within 500 ns after the request transfers.
- A peripheral request whose response has not been raised 2.1 µs after the peripheral accepted it times out. A response raised within 1.9 µs is handled normally. A response raised between 1.9 µs and 2.1 µs is either handled normally or treated as a timeout, but not both.
- When a peripheral request times out, the CPU receives its response with `cpui_rsp_error` = 1 and `cpui_rsp_rdata` = 0 no later than 2.6 µs after the peripheral accepted that request, and the remaining bytes of that access are not sent to the peripheral.
- A peripheral always responds eventually while its clock runs. A response that arrives after its request timed out is still accepted from the peripheral and discarded; it does not need to pass through the shared queue.

## Reset

`rst` is asserted (1) at power-up for at least 20 cycles of the slowest clock and is then deasserted asynchronously with respect to all clocks. While `rst` is 1, all CPUs and peripherals keep their `valid` signals at 0, the peripheral event lines and `ext_event` are 0, and the clock controller keeps the peripheral clocks running. After reset, all queues are empty, `ops_active` = 0, all counters are 0, `event_out` = 0, and no responses are pending.

## Revision notes (revision B)

Where these notes differ from the text above, the notes apply.

- Clock frequencies are given as ranges. The converter clock can change frequency during operation.
- Peripheral clocks are gated by a clock controller.
- Added event counters and `event_out`.
- Pulses on `ext_event` are high for at least 2 ns and low for at least 2 ns.
- `cpui_req_periph` was replaced by the 2-bit `cpui_req_target`.
- Added `cpui_rsp_error` and peripheral request timeouts.
- Latency limits are given in nanoseconds.
