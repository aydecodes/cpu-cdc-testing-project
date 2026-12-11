# Hidden grader v3 — check-to-spec map (PRIVATE)

Spec: `private/drafts/converter_prompt_v3.md`. Grader: `grader/tb_conv3.sv`, `grader/run_grader.sh`.
All checks run in every test unless a test is named. Times are real (ns), measured in simulation.

## Stimulus legality (what the testbench promises)

| Stimulus property | Spec sentence(s) |
|---|---|
| CPU clocks fixed per run anywhere in 20–250 MHz (corners 20, 250, equal to other clocks) | "Each CPU clock and each peripheral clock runs at a constant frequency somewhere in its allowed range." + table "20–250 MHz" |
| Peripheral clocks 5–300 MHz fixed (corners 5, 300) | same + table "5–300 MHz" |
| conv_clk changes frequency at random times within 40–200 MHz, full-period granularity (no short pulses), incl. 40<->200 jumps mid-access | "The converter clock may change to any frequency in its allowed range at any time during operation. All clocks are clean: frequency changes never produce shortened or glitchy pulses." |
| ref_clk 100 MHz fixed | table "100 MHz (fixed)"; "The reference clock is always running." |
| Clock controller: starts 0–500 ns after req rise (random, incl. 0 and ~500), full pulses; stops with no further rising edge after ANY fall (finishing the high phase); held at 0; runs during reset | "After pj_clk_req rises, the clock starts within 500 ns, with full clean pulses." "After pj_clk_req falls, the controller may stop the clock at any time, including immediately, but it never shortens a clock pulse. Any fall of pj_clk_req, however short, allows the controller to stop the clock. A stopped clock is held at 0." Reset: "the clock controller keeps the peripheral clocks running." |
| Peripheral latency varies around 2 (p0: 1–4 cycles) / 50 (p1: 30–70 cycles), capped at 1.5 us for normal traffic | "Peripheral 0 typically raises its response 2 p0_clk cycles ... Peripheral 1 typically ... 50 p1_clk cycles" (only "typical" -> any latency is legal) |
| Timeout test: latencies 2.25–3.5 us (must time out), 1.905–2.095 us (either), 1.5–1.82 us (must be normal) | Timing requirements, timeout sentences (below) |
| pj_event from a pj_clk flop; high only while processing (accept..response transfer) and in the 4 cycles starting at the response-transfer edge (earliest reading); <= 8 events per 1 us (1.002 us guard) | "Each peripheral drives pj_event from a flip-flop clocked by pj_clk. The peripheral may raise pj_event in any clock cycle while it is processing a request and in the 4 clock cycles that follow each of its responses; at all other times it is 0." "Each source produces at most 8 events in any 1 µs interval." |
| ext_event: pulses high >= 2 ns, low >= 2 ns; bursts of 8 pulses 2/2 ns placed 0–2 ns (or random) after edges of conv/ref/cpu clocks; <= 8 per us | Revision notes: "Pulses on ext_event are high for at least 2 ns and low for at least 2 ns." + "at most 8 events in any 1 µs interval" + "ext_event is not synchronous to any clock" |
| Reset >= 21 periods of the slowest clock, async release; valids/events 0 during reset | Reset section |
| One outstanding request per CPU; request held stable | CPU side bullets 1 and 4 |
| Targets used: 0, 1, 2 (addresses 0..2 for target 2). Target 3 and counter addresses >= 3 never issued | "Target 3 is unused." (behaviour left open -> not tested) |

## Checks

| # | Check | Tests | Spec sentence(s) |
|---|---|---|---|
| 1 | Read data = peripheral bytes, LE, bits above W zero; registers wrap mod 256 | all | Word width conversion paragraph ("least significant byte first: byte k ... (req_addr + k) mod 256 ... On a read, bits above W are discarded.") |
| 2 | Each byte request matches its access: address in [addr, addr+NB), write flag, write data byte k (top bits 0) | all | Word width paragraph ("On a write, bits above W in the top byte are written as 0.") |
| 3 | Final peripheral memory = scoreboard (bytes of timed-out writes excluded) | all | Word width paragraph; "partial effects" not tested by policy |
| 4 | Exactly one response per request; no extra responses; rsp_valid one cycle | all | "Every request gets exactly one response: cpui_rsp_valid is high for one cpui_clk cycle." |
| 5 | Write ack rdata = 0; normal peripheral response only after every byte's peripheral response transferred (and ack count increased) | all | "for a write, the response is the acknowledge and cpui_rsp_rdata is 0" "A write to a peripheral is acknowledged only after the peripheral has acknowledged every byte of the write." (for reads: implied by the data, see decision D5) |
| 6 | rsp_error = 0 on every normal response (peripheral and counter) | all | "it is 1 only for a timed-out access" |
| 7 | Peripheral request held stable while valid && !ready; no X on valid/ready | all | "The converter must hold the request stable while pj_req_valid is 1 and pj_req_ready is 0." |
| 8 | ops_active never > 2, never X after reset; 0 at end | all | Converter rule 4; Reset "ops_active = 0" |
| 9 | Isolated access: ops_active non-zero between CPU request and peripheral request, and between peripheral response and CPU response | latency | Rules 1–3 ("items waiting for a slot are held in the shared queue"; "each response ... must be handled in a slot before it is delivered") |
| 10 | Isolated counter access: ops_active stays 0 | latency | Rule 5 "Requests to the converter's own counters (target 2) do not use the shared queue or the slots." + rule 4 definition |
| 11 | Isolated latency: CPU rsp_valid rises <= 400 ns after the last byte's peripheral response transfer | latency | "In particular, when no other request or response is queued or in progress, the CPU must receive its response within 400 ns after the peripheral's response (of the last byte) transfers." |
| 12 | Counter access: rsp_valid rises <= 500 ns after the request transfer (any traffic) | all | "A request to the converter's counters receives its response within 500 ns after the request transfers." |
| 13 | Never hang: no request outstanding > 1 ms; everything completes | all (b2b/conc for deadlock) | "Every request must complete: each CPU request must receive its response, under any pattern of requests from the three CPUs." |
| 14 | Counter read zero-extended (bits >= 16 are 0); counter write ack rdata 0 | all | "A read returns the counter value, zero-extended to the CPU's width." "its response is the acknowledge" |
| 15 | Freshness: read value = abstract counter at some moment in [rsp rise − 400 ns, sampling edge] | traffic, events, timeout, random, latency | "A read returns a value that the counter held at some moment no more than 400 ns before the response." + counter definition ("counts up by one for every event and wraps around"; "A write subtracts wdata[15:0] ... wrapping around") |
| 16 | Exact counts after a quiet period (>= 3.5 us, no traffic, ext paused): value = events − subtracts mod 2^16, where a peripheral event whose cycle has started (pj_event=1) counts even if the clock was stopped before the cycle ended | every test (end), postevt (12 checkpoints) | "Each pj_clk cycle in which pj_event is 1 is one event." "Each source has a 16-bit counter, reset to 0, which counts up by one for every event and wraps around." "A write subtracts wdata[15:0] from the counter" |
| 17 | event_out[k]: one pulse per event; pulse n not before event n; each pulse high 20–60 ns; low >= 20 ns between pulses; pulse for event n starts <= 2 us after it; final pulse count = event count | all | "For every event from source k, the converter produces one pulse on event_out[k]: high for 20–60 ns and starting within 2 µs after the event, with at least 20 ns low between consecutive pulses." |
| 18 | event_out changes only <= 2 ns after a ref_clk rising edge; never X after reset | all | "event_out is driven directly by flip-flops clocked by ref_clk." Reset "event_out = 0" |
| 19 | pj_clk_req changes only <= 2 ns after a conv_clk rising edge; never X after reset | all | "pj_clk_req must be driven directly by a flip-flop clocked by conv_clk." |
| 20 | pj_clk_req never falls (any fall, even zero-width) during a CPU access: from acceptance of its first byte until the last byte's response, incl. between bytes | all | "pj_clk_req must stay at 1 continuously for the whole of each CPU access to that peripheral, including between its bytes." + "Any fall of pj_clk_req, however short, allows the controller to stop the clock." |
| 21 | Idle drop: if P is idle (no outstanding/waiting CPU access to P and the peripheral holds no accepted-but-unanswered request) and pj_clk_req has been 1 for 2 us of that idle period -> fail | all | "A peripheral is idle when every request it has accepted has received its response and no request for it is waiting. Once a peripheral is idle, its pj_clk_req must fall within 2 µs." |
| 22 | Timeout classification: last accepted byte's response raised <= 1.9 us -> must not be an error; response not raised 2.1 us after acceptance -> must be an error (rsp_error=1, rdata=0); in between: either, but exactly one response | timeout, random | "A peripheral request whose response has not been raised 2.1 µs after the peripheral accepted it times out. A response raised within 1.9 µs is handled normally. A response raised between 1.9 µs and 2.1 µs is either handled normally or treated as a timeout, but not both." |
| 23 | Error response rises <= 2.6 us after acceptance of the timed-out byte (watchdog + at response), also with busy queue/slots (CPU2 back-to-back traffic) | timeout, random | "the CPU receives its response with cpui_rsp_error = 1 and cpui_rsp_rdata = 0 no later than 2.6 µs after the peripheral accepted that request" |
| 24 | No further byte of the access after a byte that timed out (definite), and an error response is only valid if the timed-out byte is the last byte accepted | timeout, random | "and the remaining bytes of that access are not sent to the peripheral." |
| 25 | Late response is eventually accepted (peripheral not left with rsp_valid; later accesses complete) | timeout, random (end check) | "A response that arrives after its request timed out is still accepted from the peripheral and discarded" |
| 26 | End: no pending CPU requests, req_valid 0, all peripheral responses accepted | all | "Every request must complete"; peripheral side bullets |

## Lenient decisions (two readings -> the lenient one is graded)

- D1 Response moment: latency limits (400/500 ns, 2.6 us) use the time rsp_valid rises; freshness window is [rise − 400 ns, sampling edge].
- D2 Peripheral event time for freshness/event_out = the pj_clk edge that ends the cycle in which pj_event is 1 (sampling edge, later reading). The exact final count (check 16) also counts a started but unfinished cycle — this is the only natural reading of "each pj_clk cycle in which pj_event is 1 is one event" (an event the peripheral raised must be counted); event_out final count accepts either.
- D3 Subtract effect moment: anywhere between request transfer and response sampling edge (independent per read; pending subsets enumerated).
- D4 Post-response event window: the testbench raises events only in the 4 cycles starting at the response-transfer edge (earliest reading), so designs using either the "starts at transfer" or "starts one cycle later" reading pass.
- D5 Byte order in time is not checked ("least significant byte first" may describe layout only); duplicates of a byte are not flagged.
- D6 "During a CPU access" for check 20 = first byte accepted .. last byte responded; falls before the first byte, after the last byte's response, or while only a late (timed-out, raised > 1.9 us) response is pending are not flagged.
- D7 Idle (check 21): an outstanding or waiting CPU access to P (incl. before it reaches the converter's queue) makes P non-idle; if pj_clk_req rises again during idle the 2 us is counted from that rise.
- D8 Flop-driven checks allow 2 ns after the clock edge.
- D9 Timeouts with raise time in (1.9, 2.1] us: either outcome; only consistency (one response, error => rdata 0, no bytes after the timed-out one) is checked.
- D10 Data of timed-out writes (all bytes of the access) is excluded from data/memory checks.

## Not tested (left open by the spec)
Target 3; counter addresses other than 0–2; which outcome for 1.9–2.1 us; partial effects of timed-out writes; general 400 ns "front of queue" case (only the isolated case is graded); the 2.6 us limit when the converter itself is overloaded beyond spec patterns.
