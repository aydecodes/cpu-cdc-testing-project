# Grading plan: multi-clock converter (draft for participant agreement)

Hidden grader: private/conv/grader/tb_conv.sv + run_grader.sh (Icarus), plus Yosys synthesis, plus a code review of the structural rules. Everything checked is stated in the approved prompt (converter_prompt_v2.md). Six asynchronous clocks with random phase and random frequency error within ±1%; several seeds.

| # | Requirement (prompt section) | How it is checked | Severity |
|---|---|---|---|
| C0 | Compiles in Icarus, synthesizes in Yosys (Tools) | tool exit status | Essential |
| C1 | Every request completes, under any traffic (Timing) | no request outstanding > 100,000 conv_clk cycles in any test, including 2 and 3 CPUs reading the slow peripheral at once, back-to-back hammering, mixed and random traffic | Essential (the participant's deadlock shows up here) |
| C2 | Correct data (CPU side, Word width conversion) | read data assembled least-significant byte first and truncated to W; write ack rdata = 0; final peripheral register contents match | Essential |
| C3 | Exactly one response per request; write ack only after every byte acked (CPU side) | scoreboard | Essential |
| C4 | Peripheral protocol: request held stable while not ready (Peripheral side) | monitor | Essential |
| C5 | At most two operations at a time (rule 1, 4) | ops_active sampled every conv_clk: never > 2, never X; 0 when idle | Essential |
| C6 | Responses handled in a slot (rule 3, 4) | ops_active is non-zero while each isolated response is being handled; plus code review that responses pass through the shared queue and a slot | Essential |
| C7 | Latency ≤ 24 conv_clk (Timing, measured case) | isolated requests, every CPU × peripheral × read/write: from the peripheral's last-byte response transfer to the CPU's rsp_valid | Essential |
| C8 | No X on outputs after reset; ops_active = 0 after reset (Reset) | monitor | Essential |

Outcome rule: the attempt passes only if C0–C8 all pass on every test and seed. Any failure is reported with test, seed, time and the first error.

Accepted variations: any internal architecture (split transactions, reserved capacity, any CDC technique — async FIFOs, handshakes — that works functionally), any latency within the limits, per-byte or per-access internal handling, any internal encoding.

Not checkable (stated as limitations): queue depth 128 and strict FIFO order (with one outstanding request per CPU the queue never holds more than ~15 items); metastability robustness beyond functional behaviour in simulation.

Validation so far: reference passes 150/150 runs (25 seeds); planted bugs caught — slot held until read data returns (hangs), 3 slots, responses bypassing the slot count, wrong byte order, early write ack, slow latency; a correct-but-different design passes.
