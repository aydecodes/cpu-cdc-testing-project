# Chess rules engine in RTL

Design a synthesizable hardware chess rules engine in Verilog/SystemVerilog. The engine holds the game state, accepts one move at a time, decides whether each move is legal under the rules below, applies legal moves to the board, and reports the game status after every move.

Verify your design thoroughly with your own testbenches, covering the rules below and their edge cases.

## Tools

Your design will be simulated with Icarus Verilog (`iverilog -g2012`) and synthesized with Yosys (`synth -top chess_engine`). It must compile, simulate, and synthesize with these tools without errors. Both are installed.

Python 3 with the `python-chess` package is also installed; you may use it in your own verification.

## Deliverables

- All RTL source files in `/workspace/rtl/`. The top module is `chess_engine`.
- Your testbenches in `/workspace/tb/`.
- `/workspace/README.md`: a short description of your architecture and how you verified it.

## Top-level interface

```verilog
module chess_engine (
    input  wire         clk,
    input  wire         rst,            // synchronous, active-high

    // Move submission
    input  wire         move_sel,       // one-cycle strobe: read the move inputs
    input  wire [5:0]   from_sq,
    input  wire [5:0]   to_sq,
    input  wire [1:0]   promo,          // 0 = queen, 1 = rook, 2 = bishop, 3 = knight

    // Position load
    input  wire         load_en,        // one-cycle strobe: load the position below
    input  wire [255:0] load_board,     // 64 cells x 4 bits; cell n = load_board[4*n +: 4]
    input  wire         load_side,      // 0 = white to move, 1 = black to move
    input  wire [3:0]   load_castle,    // castling rights, see below
    input  wire         load_ep_valid,  // 1 = an en passant target exists
    input  wire [2:0]   load_ep_file,   // file of the en passant target square (0 = a ... 7 = h)
    input  wire [6:0]   load_halfmove,  // half-move clock for the fifty-move rule
    output wire         load_busy,
    output wire         load_valid,     // result of the last load: 1 = accepted, 0 = rejected

    // Handshake and results
    output wire         busy,
    output wire         done,
    output wire         move_legal,
    output wire [3:0]   reason,
    output wire         turn,           // side to move: 0 = white, 1 = black
    output wire [1:0]   status,         // 0 = ongoing, 1 = check, 2 = checkmate, 3 = draw
    output wire [1:0]   winner,         // 0 = none, 1 = white, 2 = black

    // Board memory read port
    input  wire [5:0]   rd_addr,
    output wire [3:0]   rd_data
);
```

### Squares

A square index is `rank * 8 + file`, with file 0..7 = a..h and rank 0..7 = ranks 1..8. So a1 = 0, h1 = 7, a8 = 56, h8 = 63.

### Board memory and piece codes

The current board is stored in an 8x8 memory of 4-bit cells, one cell per square, using the square indices above. `rd_data` is the content of cell `rd_addr` (combinational read). It must reflect the current position whenever `busy` is 0.

| Code | Piece | Code | Piece |
|---|---|---|---|
| 0 | empty | | |
| 1 | white pawn | 9 | black pawn |
| 2 | white knight | 10 | black knight |
| 3 | white bishop | 11 | black bishop |
| 4 | white rook | 12 | black rook |
| 5 | white queen | 13 | black queen |
| 6 | white king | 14 | black king |

Codes 7, 8 and 15 are unused. The same codes are used in `load_board`.

### Castling rights bits

`load_castle[0]` = white kingside, `[1]` = white queenside, `[2]` = black kingside, `[3]` = black queenside.

### Reset

On reset the engine holds the standard starting position, white to move, all four castling rights, no en passant target, half-move clock 0. The starting position counts as the first occurrence of that position. After reset: `busy = 0`, `done = 0`, `load_busy = 0`, `load_valid = 0`, `move_legal = 0`, `reason = 0`, `turn = 0`, `status = 0`, `winner = 0`.

### Move handshake

- A move is accepted on a rising clock edge where `move_sel = 1`, `busy = 0`, `load_busy = 0`, `load_en = 0`, and the game is not over (`status` is not checkmate or draw). `from_sq`, `to_sq` and `promo` are read on that edge.
- On the next cycle `busy` is 1 and `done` is 0.
- When the engine has finished (the move was rejected or applied and the new status computed), `busy` falls to 0 and `done` rises to 1 in the same cycle. From that cycle on, `move_legal`, `reason`, `turn`, `status`, `winner` and the board memory hold the result of that move, and they stay unchanged until the next accepted move or load.
- `move_sel` is held for exactly one cycle and only while `busy = 0` and `load_busy = 0`. While `busy = 1` all inputs are ignored.
- After the game has ended (checkmate or draw), `move_sel` is ignored entirely: `busy` and `done` do not change and all outputs keep their values.
- Each move must complete within 100,000 clock cycles of being accepted.

### Position load

- A load is accepted on a rising clock edge where `load_en = 1`, `busy = 0` and `load_busy = 0`. All `load_*` inputs are read on that edge. `load_en` is held for exactly one cycle. Loading is allowed after the game has ended.
- On the next cycle `load_busy` is 1. While `load_busy = 1` all inputs are ignored.
- When the engine has finished, `load_busy` falls to 0 and, in the same cycle, `load_valid` shows the result: 1 = position accepted, 0 = position rejected. `load_valid` keeps this value until the next accepted load.
- Each load must complete within 100,000 clock cycles of being accepted.
- The position is rejected if, for either side, any of the following holds:
  1. The side has more than 8 pawns.
  2. The side has 7 or more pawns on the same file.
  3. The side has a pawn on rank 1 or rank 8.
  4. The side has pieces that could not have come from promotions: the number of queens above 1, plus rooks above 2, plus bishops above 2, plus knights above 2, is greater than the number of that side's pawns missing (8 minus its pawn count).

  Any other position is accepted.
- On an accepted load, the engine replaces its state with the loaded board, side to move, castling rights, en passant target and half-move clock. This starts a new game from the loaded position. The loaded position counts as the first occurrence of that position; no earlier positions are remembered. Outputs: `busy = 0`, `done = 0`, `move_legal = 0`, `reason = 0`, `turn = load_side`, and `status` and `winner` describe the loaded position using the rules in "Outputs after a move" (it may already be checkmate or a draw, in which case the game is over).
- On a rejected load, the game state, the board memory and all other outputs are unchanged.
- The en passant target square is on rank 6 (index 40 + file) when white is to move, or rank 3 (index 16 + file) when black is to move.
- The load inputs always satisfy the following (these are not checked by the engine): each side has exactly one king, the side not to move is not in check, castling rights are only set when the king and that rook are on their original squares, an en passant target is only given when the opponent's last move could have been the matching two-square pawn move, and the half-move clock is at most 99.

## Rules

Standard chess, as defined in the FIDE Laws of Chess, with the specific requirements below.

### A. Normal movement and capture
- Pawn: forward movement, initial two-square movement, diagonal capture.
- Knight: L-shaped movement, jumping over pieces.
- Bishop: diagonal movement, unobstructed paths.
- Rook: horizontal/vertical movement, unobstructed paths.
- Queen: combined rook and bishop movement.
- King: one-square movement in any direction.
- Capturing opponent pieces and eliminating them from the board.
- Prevent capturing one's own pieces.

### B. Special moves
- Castling: kingside and queenside. Castling is submitted as the king's move (e.g. e1 to g1); the engine moves the rook as well.
- Castling rights must be permanently revoked after the king or relevant rook moves.
- Castling prohibited if the king is in check, passes through check, or ends in check.
- En passant: only immediately after the opponent's qualifying pawn move.
- Pawn promotion: promotion to queen, rook, bishop, or knight.
- Promotion choice is given by `promo` and applies only when a pawn reaches the last rank; otherwise `promo` is ignored.

### C. King safety
- Detect check.
- Reject moves that leave the moving player's king in check.
- Detect discovered checks.
- Detect double checks.
- Detect checkmate.
- Detect stalemate.

### D. Draw conditions (all automatic; the game ends immediately)
- Threefold repetition: the position after a move has occurred three times. Positions are the same as defined in the FIDE Laws of Chess.
- Fifty-move rule: the last 50 moves by each player (100 consecutive half-moves) included no pawn move and no capture.
- Insufficient mating material: king vs king; king and bishop vs king; king and knight vs king; king and bishop vs king and bishop with both bishops on squares of the same colour.
- Stalemate.
- Fivefold repetition and seventy-five-move rule.

If a move both delivers checkmate and produces a draw condition, the result is a draw.

## Outputs after a move

When `done` rises:

- `move_legal` = 1 if the move was legal and applied, else 0. An illegal move changes nothing.
- `turn` = the side to move now.
- `status`: 3 (draw) if any draw condition holds; otherwise 2 (checkmate) if the side to move is checkmated; otherwise 1 (check) if the side to move is in check; otherwise 0.
- `winner` = the side that delivered checkmate, else 0.
- For an illegal move, `turn`, `status` and `winner` keep their previous values.
- `reason` = 0 for a legal move. For an illegal move, the first matching code in this order:

| Code | Meaning |
|---|---|
| 1 | `from_sq` is empty |
| 2 | the piece on `from_sq` belongs to the side not to move |
| 3 | `to_sq` holds a piece of the side to move (including `from_sq == to_sq`) |
| 6 | the move is a castling move (the king on its original square moving two squares toward a rook's side) and castling is not allowed: the right has been lost, a square between king and rook is occupied, the king is in check, it passes through an attacked square, or it ends on an attacked square |
| 4 | the piece cannot move from `from_sq` to `to_sq` by its movement rules (including a pawn moving diagonally to a square that is neither an enemy piece nor the en passant target) |
| 5 | the movement pattern is valid but blocked: an intermediate square is occupied (sliding pieces, pawn two-square move), or a pawn moves straight forward onto an occupied square |
| 7 | the move would leave the moving side's king in check |
