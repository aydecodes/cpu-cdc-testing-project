"""Golden model for the chess_engine task, following the approved spec (task_prompt_v2).

Built on python-chess, with the task's rule variations:
- threefold repetition and fifty-move rule are automatic draws
- repetition identity per FIDE (python-chess transposition key: board, side, castling rights,
  en passant only when an en passant capture is legal)
- insufficient material = participant's exact list
- draw takes precedence over checkmate
- reason codes with the spec's priority
- load validation with the spec's exact rule list
"""
import chess

# piece codes (spec)
CODE = {
    (chess.PAWN, chess.WHITE): 1, (chess.KNIGHT, chess.WHITE): 2, (chess.BISHOP, chess.WHITE): 3,
    (chess.ROOK, chess.WHITE): 4, (chess.QUEEN, chess.WHITE): 5, (chess.KING, chess.WHITE): 6,
    (chess.PAWN, chess.BLACK): 9, (chess.KNIGHT, chess.BLACK): 10, (chess.BISHOP, chess.BLACK): 11,
    (chess.ROOK, chess.BLACK): 12, (chess.QUEEN, chess.BLACK): 13, (chess.KING, chess.BLACK): 14,
}
DECODE = {v: k for k, v in CODE.items()}
PROMO = {0: chess.QUEEN, 1: chess.ROOK, 2: chess.BISHOP, 3: chess.KNIGHT}

ST_ONGOING, ST_CHECK, ST_MATE, ST_DRAW = 0, 1, 2, 3
W_NONE, W_WHITE, W_BLACK = 0, 1, 2


def board_cells(b: chess.Board):
    cells = []
    for sq in range(64):
        p = b.piece_at(sq)
        cells.append(0 if p is None else CODE[(p.piece_type, p.color)])
    return cells


def cells_hex(cells):
    """64 hex digits, square 63 first, so that %h into [255:0] gives cell n at [4n+:4]."""
    return "".join("%x" % cells[sq] for sq in range(63, -1, -1))


def insufficient(b: chess.Board) -> bool:
    others = [(sq, p) for sq, p in b.piece_map().items() if p.piece_type != chess.KING]
    if not others:
        return True
    if len(others) == 1 and others[0][1].piece_type in (chess.BISHOP, chess.KNIGHT):
        return True
    if len(others) == 2 and all(p.piece_type == chess.BISHOP for _, p in others):
        (s1, p1), (s2, p2) = others
        if p1.color != p2.color:
            c1 = (chess.square_file(s1) + chess.square_rank(s1)) % 2
            c2 = (chess.square_file(s2) + chess.square_rank(s2)) % 2
            if c1 == c2:
                return True
    return False


def load_is_valid(b: chess.Board) -> bool:
    for color in (chess.WHITE, chess.BLACK):
        pawns = list(b.pieces(chess.PAWN, color))
        if len(pawns) > 8:
            return False
        files = [0] * 8
        for sq in pawns:
            files[chess.square_file(sq)] += 1
            if chess.square_rank(sq) in (0, 7):
                return False
        if max(files) >= 7:
            return False
        excess = (max(0, len(b.pieces(chess.QUEEN, color)) - 1)
                  + max(0, len(b.pieces(chess.ROOK, color)) - 2)
                  + max(0, len(b.pieces(chess.BISHOP, color)) - 2)
                  + max(0, len(b.pieces(chess.KNIGHT, color)) - 2))
        if excess > 8 - len(pawns):
            return False
    return True


def sign(x):
    return (x > 0) - (x < 0)


class Golden:
    """Tracks expected DUT outputs."""

    def __init__(self):
        self.reset()

    def reset(self):
        self.b = chess.Board()
        self.done = 0
        self.legal = 0
        self.reason = 0
        self.status = ST_ONGOING
        self.winner = W_NONE
        self.load_valid = 0

    @property
    def turn(self):
        return 0 if self.b.turn == chess.WHITE else 1

    @property
    def game_over(self):
        return self.status in (ST_MATE, ST_DRAW)

    def outputs(self):
        return dict(done=self.done, legal=self.legal, reason=self.reason, turn=self.turn,
                    status=self.status, winner=self.winner, load_valid=self.load_valid,
                    board=board_cells(self.b))

    # ---- status ----
    def _status(self, mover_color=None):
        b = self.b
        draw = (b.is_stalemate() or b.halfmove_clock >= 100 or insufficient(b)
                or b.is_repetition(3))
        if draw:
            return ST_DRAW, W_NONE
        if b.is_checkmate():
            return ST_MATE, (W_WHITE if b.turn == chess.BLACK else W_BLACK)
        if b.is_check():
            return ST_CHECK, W_NONE
        return ST_ONGOING, W_NONE

    # ---- reason code ----
    def reason_for(self, frm, to, promo):
        b = self.b
        p = b.piece_at(frm)
        if p is None:
            return 1
        if p.color != b.turn:
            return 2
        q = b.piece_at(to)
        if q is not None and q.color == b.turn:
            return 3
        move = self.make_move(frm, to, promo)
        legal = b.is_legal(move)
        fr, ff = chess.square_rank(frm), chess.square_file(frm)
        tr, tf = chess.square_rank(to), chess.square_file(to)
        dr, df = tr - fr, tf - ff
        home = chess.E1 if b.turn == chess.WHITE else chess.E8
        if p.piece_type == chess.KING and frm == home and dr == 0 and abs(df) == 2:
            return 0 if legal else 6
        # movement pattern
        pt = p.piece_type
        blocked = False
        if pt == chess.PAWN:
            fwd = 1 if b.turn == chess.WHITE else -1
            start_rank = 1 if b.turn == chess.WHITE else 6
            if df == 0 and dr == fwd:
                blocked = q is not None
            elif df == 0 and dr == 2 * fwd and fr == start_rank:
                mid = chess.square(ff, fr + fwd)
                blocked = b.piece_at(mid) is not None or q is not None
            elif abs(df) == 1 and dr == fwd:
                if not (q is not None or (b.ep_square is not None and to == b.ep_square)):
                    return 4
            else:
                return 4
        elif pt == chess.KNIGHT:
            if sorted((abs(dr), abs(df))) != [1, 2]:
                return 4
        elif pt == chess.KING:
            if max(abs(dr), abs(df)) != 1:
                return 4
        else:
            diag = abs(dr) == abs(df) and dr != 0
            orth = (dr == 0) != (df == 0)
            ok = ((pt == chess.BISHOP and diag) or (pt == chess.ROOK and orth)
                  or (pt == chess.QUEEN and (diag or orth)))
            if not ok:
                return 4
            sr, sf = sign(dr), sign(df)
            r, f = fr + sr, ff + sf
            while (r, f) != (tr, tf):
                if b.piece_at(chess.square(f, r)) is not None:
                    blocked = True
                    break
                r += sr
                f += sf
        if blocked:
            assert not legal
            return 5
        return 0 if legal else 7

    def make_move(self, frm, to, promo):
        p = self.b.piece_at(frm)
        promotion = None
        if p is not None and p.piece_type == chess.PAWN and chess.square_rank(to) in (0, 7):
            promotion = PROMO[promo]
        return chess.Move(frm, to, promotion=promotion)

    # ---- operations ----
    def move(self, frm, to, promo):
        """Returns False if the move is ignored (game over)."""
        if self.game_over:
            return False
        r = self.reason_for(frm, to, promo)
        # python-chess reads "king takes own rook" (e.g. e1h1) as castling; under the spec
        # a move onto an own piece is always illegal (reason 3).
        tgt = self.b.piece_at(to)
        own_target = tgt is not None and tgt.color == self.b.turn
        legal_pc = (not own_target) and self.b.is_legal(self.make_move(frm, to, promo))
        assert (r == 0) == legal_pc, (self.b.fen(), frm, to, promo, r, legal_pc)
        self.done = 1
        self.reason = r
        if r == 0:
            self.legal = 1
            self.b.push(self.make_move(frm, to, promo))
            self.status, self.winner = self._status()
        else:
            self.legal = 0
        return True

    def load(self, fen):
        nb = chess.Board(fen)
        if not load_is_valid(nb):
            self.load_valid = 0
            return False
        self.b = nb
        self.load_valid = 1
        self.done = 0
        self.legal = 0
        self.reason = 0
        self.status, self.winner = self._status()
        return True


def load_fields(fen):
    """Load-port fields from a FEN: (board_hex, side, castle, ep_valid, ep_file, halfmove)."""
    b = chess.Board(fen)
    castle = ((1 if b.castling_rights & chess.BB_H1 else 0)
              | (2 if b.castling_rights & chess.BB_A1 else 0)
              | (4 if b.castling_rights & chess.BB_H8 else 0)
              | (8 if b.castling_rights & chess.BB_A8 else 0))
    epv = 1 if b.ep_square is not None else 0
    epf = chess.square_file(b.ep_square) if b.ep_square is not None else 0
    return cells_hex(board_cells(b)), (0 if b.turn else 1), castle, epv, epf, b.halfmove_clock
