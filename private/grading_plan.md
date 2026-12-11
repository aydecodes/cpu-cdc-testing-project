# Grading plan (draft v1, pending participant agreement)

Hidden testbench + Python driver. Expected values come from a golden model: python-chess, adjusted to the task's rules (automatic threefold per FIDE position identity, automatic 50-move at half-move clock 100, the participant's exact insufficient-material list, draw beats checkmate). Everything is compared against the spec as approved; nothing is graded that the spec doesn't state.

## Requirements → evidence → check → outcome

| # | Requirement (spec section) | Evidence | Check | Severity |
|---|---|---|---|---|
| R0 | Builds: compiles with `iverilog -g2012`, synthesizes with Yosys `synth -top chess_engine` | tool exit codes/logs | no errors | Essential |
| R1 | Reset state (Reset) | outputs and all 64 board cells after reset | exact match | Essential |
| R2 | Handshake (Move handshake) | per-cycle busy/done | cycle after accept: busy=1, done=0; busy falls and done rises in the same cycle; results stable while waiting; done within 100,000 cycles | Essential |
| R3 | Legality (Rules A–C) | move_legal per submitted move | equals golden | Essential |
| R4 | Board update (Board memory, castling rook move, en passant capture, promotion choice) | all 64 cells via rd_addr after each done | equals golden | Essential |
| R5 | turn / status / winner (Outputs after a move, Rules C–D, draw-over-mate) | outputs after each done | equal golden | Essential |
| R6 | Game end (handshake) | busy/done/outputs after move_sel on a finished game | no change for a fixed window | Essential |
| R7 | Position load | outputs + board after load_en | exact match; following moves graded as R3–R5 | Essential |
| R8 | Reason code (Outputs after a move) | reason per illegal move | equals golden priority | Minor, but counts as FAILURE (participant decision) |
| R9 | Load validation (Position load, pending v2 approval) | load_busy timing, load_valid, state unchanged on reject, status/winner after accepted load | equals golden per the spec's exact rule list | Essential |

## Test content
1. Reset + handshake checks.
2. Full games from the start position: golden-chosen random legal moves interleaved with random illegal attempts (each kind of reason), played to the game's end (mate, stalemate, repetition, 50-move, insufficient material) or a move cap. Multiple fixed seeds.
3. Targeted loaded positions per rule in the spec (castling rights/attack cases, en passant timing and legality, promotions of each piece, pins, discovered and double check, mate/stalemate, repetition identity, 50-move boundary, each insufficient-material case and near-misses, draw-over-mate). Edge-case list to be reviewed/extended by the participant.
4. Moves after game end; load after game end.

## Outcome rule
PASS only if R0 succeeds and every check (R1–R9) passes in every test. The report lists each mismatch (test, move number, expected vs got), labelling reason-code-only mismatches as minor; they still fail the attempt (participant decision). Verifier/infrastructure errors are reported as errors, not as a grade.

## Acceptable variation
Any internal architecture, latency (≤100k cycles), encoding of internal state, file organization. Output values during busy are not checked except busy/done. rd_data only checked while busy = 0.
