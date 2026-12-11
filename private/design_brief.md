# CURRENT Design brief: multi-clock peripheral converter (2026-12-10)

## Why the change
Chess task (below) was solved by an exploratory Opus 5.5 max-effort attempt (interrupted, but its RTL passed the full hidden suite on 8 seeds). Participant's reasoning: a well-documented system with a precise spec is translatable; they moved to a mechanism-level problem.

## Objective
Solver designs `converter_top`: mediator between 3 CPUs (32/23/17-bit; own async clocks 110/70/190 MHz from participant's 11:7:19 ratio) and 2 peripherals (fast 2-cycle, slow 200-cycle; 8-bit regs), with a converter clock (130 MHz). Converter works on at most 2 operations at a time; one shared strict-FIFO queue (128 deep) for CPU requests AND peripheral responses; responses must go through the queue and be handled in a slot before delivery; ops_active output; CDC handled; every request completes; 24-cycle latency (measured with nothing else queued).

## Participant decisions (all theirs unless noted)
- Mechanism and difficulty hypothesis: with 2 slots, if a design keeps a slot occupied while waiting for a slow peripheral's read data, two concurrent CPU reads deadlock because the responses are stuck behind in the FIFO and need a slot. Fix: split transactions (slot freed once the request is sent; response handled as a new task). Alternatives (reserved capacity etc.) valid.
- Responses must pass through the shared FIFO (rule a); slot lifetime left to the designer; FIFO 128; CPU widths; 1 fast + 1 slow peripheral; separate clocks; 11:7:19 CPU ratio; 24-cycle latency measured after reaching the front of queue (proxy accepted); never-hang rule; prompt wording that gives away less; no mention of slot handling or deadlock in the prompt.
- Helper-proposed and approved: interfaces, frequencies for converter/peripherals, one outstanding request per CPU, peripheral one-at-a-time with fixed latencies, LE multi-byte mapping, write ack after all bytes, reset scheme, 100k-cycle hang threshold, ops_active semantics.

## Starting files
None beyond the prompt. Tools: Icarus Verilog, Yosys, Python 3.

## Draft prompt
private/drafts/converter_prompt_v2.md (approved; SHA256 0F3BD9BC...F3718A).

## Initial success criteria
Builds (iverilog, yosys); every CPU response correct (LE assembly/truncation; write acks after all bytes); exactly one response per request; peripheral protocol respected; ops_active never > 2; no request outstanding > 100k conv cycles under any tested traffic (incl. two/three CPUs reading the slow peripheral concurrently); isolated-request latency ≤ 24 conv cycles. Structural rules (responses via the shared queue, handled in a slot) checked by code review in addition to functional tests.

## Unresolved / risks
- Difficulty untested (split transactions are documented in bus/NoC literature); quick exploratory attempt planned.
- Rules "responses go through the shared queue / handled in a slot" are internal; functional tests detect the deadlock but not every rule bypass — code review needed.
- CDC correctness beyond functional behaviour (metastability) is not provable in RTL simulation.

---

# (Superseded) Design brief: chess rules engine in RTL

## Objective
The solver designs a synthesizable Verilog/SystemVerilog chess rules engine (`chess_engine`) to a precise interface spec: it validates moves, applies them to an 8x8 board memory, and reports check/checkmate/draw status, with a busy/done handshake and a position-load port. It must also verify the design with its own testbenches.

## Participant decisions that shape the task
- Domain and problem: RTL FSM design; the participant's experience is that clocked (posedge) logic acts on the previous state's values, so transition/condition detection is easily off by a cycle in an FSM (from their own falling/landing game FSM bug). Hypothesis: in a large integrated RTL design with many interacting rules, such details are overlooked.
- Chose chess as the system: all movement/capture rules, castling (rights revocation, check constraints), en passant (immediate only), promotion with choice input, check/discovered/double check, checkmate, stalemate, threefold, fifty-move, insufficient material (explicit list), fivefold/75-move kept listed.
- Draw rules automatic; repetition identity per FIDE Laws; dead-position rule dropped (ungradable); draw beats checkmate (deliberate departure from FIDE precedence).
- Handshake: select strobe starts evaluation; busy rises, done falls; busy falls and done rises together; both low at reset; moves ignored after game end.
- Testbench can load any position. Board stored as 8x8 memory with 4-bit cells.
- Speed limit 100k cycles/move accepted (simulation only).

## Starting files
None beyond the prompt (empty /workspace with the spec in the prompt). Tools in the image: Icarus Verilog, Yosys, Python 3 (no chess libraries).

## Draft prompt
private/drafts/task_prompt_v1.md

## Expected deliverable
/workspace/rtl/*.v|.sv with top `chess_engine`; /workspace/tb/ testbenches; README.md.

## Plausible solution path
Board register file + FSM micro-sequencer: decode/validate the move (ownership, geometry, path scan), castling checks via square-attack routine, make the move on a scratch copy, test king safety via attack scan, update rights/ep/halfmove, then compute status by searching for any legal reply (iterate pieces x pseudo-legal targets with the same legality routine), repetition via a stored history of positions (or hashes) since the last irreversible move, insufficient-material count. Reference to be built by the helper to prove feasibility.

## Assessable challenge (hypothesis, untested)
Many interacting rules realized as multi-cycle hardware; correctness of each against a golden software model on targeted and random sequences. Specific expected mistakes are recorded only in private grading notes, not here, and not in the prompt.

## Initial success criteria (to be refined in the grading plan)
1. Compiles with `iverilog -g2012`; synthesizes with Yosys `synth -top chess_engine` without errors.
2. Reset state and handshake behave exactly as specified (cycle-level).
3. For every move in a hidden suite (full games from the start, plus loaded edge-case positions): move_legal, board contents, turn, status, winner match a golden model (python-chess-generated expected values with the spec's rule variations applied).
4. Reason codes match the specified priority for illegal moves.
5. Moves after game end are ignored; each move completes within 100k cycles.

## Unresolved
- Which failures are essential versus minor (e.g. a wrong reason code alone).
- Whether the solver should have Python chess libraries (currently: no).
- FIDE Laws referenced, not supplied; assumes standard domain knowledge.
- Difficulty is unproven; plan an early exploratory attempt.
