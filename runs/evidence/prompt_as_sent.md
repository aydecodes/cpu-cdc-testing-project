Your task workspace is C:\Users\atharva\Machina\spaces\space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6\runs\conv_01\workspace (the same folder in WSL is /mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6/runs/conv_01/workspace). Work only inside it and save the requested deliverables there. Do not inspect parent or sibling directories, other Space files, conversation history, reference answers, grading code, or assessment records. Do not use Machina/platform tools to retrieve additional context. Use absolute task paths or explicitly set the working directory for each shell command. Complete the task independently.

Local tool environment: this computer runs Windows. The Linux tools named in the task are installed in WSL (Ubuntu); treat them as immutable and do not modify them. Run them from PowerShell with `wsl -e bash -c "..."`, or write a .sh script inside your workspace and run `wsl -e bash /mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6/runs/conv_01/workspace/<script>.sh`. In those shells set `export PATH=$HOME/tools/oss-cad-suite/bin:$PATH` (provides iverilog, vvp, yosys); Python 3 is `/usr/bin/python3` or `$HOME/tools/oss-cad-suite/py3bin/python3`.

---
# Multi-clock peripheral converter in RTL

A spacecraft avionics board uses three custom CPUs with different word widths, each running on its own clock, and two peripherals on their own clocks. All CPU–peripheral traffic passes through a central **converter**. Design the converter in synthesizable Verilog/SystemVerilog and verify it with your own testbenches.

## Tools

Your design will be simulated with Icarus Verilog (`iverilog -g2012`) and synthesized with Yosys (`synth -top converter_top`). It must compile, simulate, and synthesize with these tools without errors. Both are installed. Python 3 is also installed.

## Deliverables

- All RTL source files in `/mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6/runs/conv_01/workspace/rtl/`. The top module is `converter_top`.
- Your testbenches in `/mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6/runs/conv_01/workspace/tb/`.
- `/mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6/runs/conv_01/workspace/README.md`: a short description of your architecture and how you verified it.

## System

| Block | Clock | Word width |
|---|---|---|
| CPU 0 ("x32") | `cpu0_clk`, 110 MHz | 32 bits |
| CPU 1 ("x23") | `cpu1_clk`, 70 MHz | 23 bits |
| CPU 2 ("x17") | `cpu2_clk`, 190 MHz | 17 bits |
| Converter | `conv_clk`, 130 MHz | – |
| Peripheral 0 (fast) | `p0_clk`, 170 MHz | 8-bit registers |
| Peripheral 1 (slow) | `p1_clk`, 50 MHz | 8-bit registers |

All six clocks are mutually asynchronous: they come from independent oscillators, their phases are unrelated, and the frequencies above are nominal (the actual frequencies may differ from nominal by up to ±1%).

### Converter rules

1. The converter works on at most **two operations at a time** (two "slots"); items waiting for a slot are held in the shared queue.
2. There is **one shared queue**, 128 entries deep. CPU requests and peripheral responses both enter this queue. Items leave the queue strictly in the order they entered it (first in, first out).
3. Peripheral responses reach the CPUs only through the converter: each response enters the shared queue and must be handled in a slot before it is delivered to the CPU.
4. Output `ops_active` (in the `conv_clk` domain) is the number of operations currently occupying a slot (0, 1 or 2). It must never exceed 2.
5. Clock-domain crossings must be handled correctly for asynchronous clocks.

## Interfaces

```verilog
module converter_top (
    input  wire        rst,            // active-high; see Reset

    // CPU i (i = 0, 1, 2), in the cpui_clk domain. W0 = 32, W1 = 23, W2 = 17.
    input  wire        cpu0_clk,
    input  wire        cpu0_req_valid,
    output wire        cpu0_req_ready,
    input  wire        cpu0_req_write,   // 1 = write, 0 = read
    input  wire        cpu0_req_periph,  // 0 = peripheral 0, 1 = peripheral 1
    input  wire [7:0]  cpu0_req_addr,
    input  wire [31:0] cpu0_req_wdata,
    output wire        cpu0_rsp_valid,   // one-cycle pulse
    output wire [31:0] cpu0_rsp_rdata,

    input  wire        cpu1_clk,
    input  wire        cpu1_req_valid,
    output wire        cpu1_req_ready,
    input  wire        cpu1_req_write,
    input  wire        cpu1_req_periph,
    input  wire [7:0]  cpu1_req_addr,
    input  wire [22:0] cpu1_req_wdata,
    output wire        cpu1_rsp_valid,
    output wire [22:0] cpu1_rsp_rdata,

    input  wire        cpu2_clk,
    input  wire        cpu2_req_valid,
    output wire        cpu2_req_ready,
    input  wire        cpu2_req_write,
    input  wire        cpu2_req_periph,
    input  wire [7:0]  cpu2_req_addr,
    input  wire [16:0] cpu2_req_wdata,
    output wire        cpu2_rsp_valid,
    output wire [16:0] cpu2_rsp_rdata,

    // Converter
    input  wire        conv_clk,
    output wire [1:0]  ops_active,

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

    input  wire        p1_clk,
    output wire        p1_req_valid,
    input  wire        p1_req_ready,
    output wire        p1_req_write,
    output wire [7:0]  p1_req_addr,
    output wire [7:0]  p1_req_wdata,
    input  wire        p1_rsp_valid,
    output wire        p1_rsp_ready,
    input  wire [7:0]  p1_rsp_rdata
);
```

### CPU side

- A request transfers on a rising edge of `cpui_clk` where `cpui_req_valid` and `cpui_req_ready` are both 1. The CPU holds the request stable while `cpui_req_valid` is 1 and `cpui_req_ready` is 0.
- Every request gets exactly one response: `cpui_rsp_valid` is high for one `cpui_clk` cycle. For a read, `cpui_rsp_rdata` carries the value read; for a write, the response is the acknowledge and `cpui_rsp_rdata` is 0. A write's acknowledge is sent only after the peripheral has acknowledged every byte of the write.
- Each CPU has at most one request outstanding: after a request transfers, the CPU issues its next request only after it has received the response.

### Peripheral side

- Each peripheral has 256 8-bit registers.
- A peripheral request transfers on a rising edge of `pj_clk` where `pj_req_valid` and `pj_req_ready` are both 1. The converter must hold the request stable while `pj_req_valid` is 1 and `pj_req_ready` is 0.
- Every peripheral request produces exactly one peripheral response: the peripheral raises `pj_rsp_valid` with `pj_rsp_rdata` (the register value for a read, 0 for a write acknowledge) and holds them until a rising edge of `pj_clk` where `pj_rsp_ready` is 1.
- A peripheral handles one request at a time: after accepting a request, it keeps `pj_req_ready` at 0 until its response has been accepted. A peripheral may also hold `pj_req_ready` at 0 at other times.
- Peripheral 0 raises its response 2 `p0_clk` cycles after accepting a request. Peripheral 1 raises its response 200 `p1_clk` cycles after accepting a request.

### Word width conversion

A CPU access of width W uses ceil(W/8) consecutive peripheral registers starting at `req_addr`, least significant byte first: byte k (bits 8k+7..8k) is at register address (`req_addr` + k) mod 256. A 32-bit access uses 4 registers, a 23-bit access 3, a 17-bit access 3. On a write, bits above W in the top byte are written as 0. On a read, bits above W are discarded.

## Timing requirements

- Every request must complete: each CPU request must receive its response, under any pattern of requests from the three CPUs.
- When a peripheral response reaches the front of the shared queue, the CPU must receive the corresponding response within 24 `conv_clk` cycles. For a multi-byte access, this applies to the response of its last byte. In particular, when no other request or response is queued or in progress, the CPU must receive its response within 24 `conv_clk` cycles after the peripheral's response (of the last byte) transfers.

## Reset

`rst` is asserted (1) at power-up for at least 20 cycles of the slowest clock and is then deasserted asynchronously with respect to all clocks. While `rst` is 1, all CPUs and peripherals keep their `valid` signals at 0. After reset, all queues are empty, `ops_active` = 0, and no responses are pending.
