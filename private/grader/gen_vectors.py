"""Generate hidden test vectors for tb_grader.sv.

Usage: python gen_vectors.py OUT_FILE [--random N] [--seed S] [--maxply P]
"""
import random
import sys
import argparse
import chess

from golden import Golden, load_fields, cells_hex
from cases import CASES

PROMO_LETTER = {None: 0, "q": 0, "r": 1, "b": 2, "n": 3}
BAD_FLAGS = (chess.STATUS_MISSING_KING | chess.STATUS_TOO_MANY_KINGS | chess.STATUS_EMPTY_BOARD
             | chess.STATUS_OPPOSITE_CHECK | chess.STATUS_INVALID_CASTLING_RIGHTS
             | chess.STATUS_INVALID_EP_SQUARE)


VIOLATIONS = []


def check_guarantees(fen):
    b = chess.Board(fen)
    st = b.status()
    if (st & BAD_FLAGS) or b.halfmove_clock > 99:
        VIOLATIONS.append("%s -> %r" % (fen, chess.Status(st & BAD_FLAGS)))


class Writer:
    def __init__(self, f):
        self.f = f
        self.g = Golden()

    def exp(self):
        o = self.g.outputs()
        return "%d %d %d %d %d %d %d %s" % (o["done"], o["legal"], o["reason"], o["turn"], o["status"],
                                            o["winner"], o["load_valid"], cells_hex(o["board"]))

    def test(self, name):
        self.f.write("T %s\n" % name)
        self.g.reset()
        self.f.write("R %s\n" % self.exp())

    def load(self, fen):
        check_guarantees(fen)
        fields = load_fields(fen)
        self.g.load(fen)
        self.f.write("L %s %d %d %d %d %d %s\n" % (fields + (self.exp(),)))

    def move(self, frm, to, promo):
        if self.g.game_over:
            self.f.write("I %d %d %d %s\n" % (frm, to, promo, self.exp()))
            return None
        self.g.move(frm, to, promo)
        self.f.write("M %d %d %d %s\n" % (frm, to, promo, self.exp()))
        return self.g.legal

    def uci(self, s):
        frm = chess.parse_square(s[0:2])
        to = chess.parse_square(s[2:4])
        promo = PROMO_LETTER[s[4] if len(s) > 4 else None]
        return self.move(frm, to, promo)


def random_illegal(rng, g):
    """Pick a random move attempt that is likely illegal (various reason codes)."""
    b = g.b
    kind = rng.random()
    own = [sq for sq, p in b.piece_map().items() if p.color == b.turn]
    if kind < 0.1:
        empties = [sq for sq in range(64) if b.piece_at(sq) is None]
        return rng.choice(empties), rng.randrange(64), rng.randrange(4)
    if kind < 0.2:
        opp = [sq for sq, p in b.piece_map().items() if p.color != b.turn]
        return rng.choice(opp), rng.randrange(64), rng.randrange(4)
    if kind < 0.6:
        # pseudo-legal but illegal (leaves king in check), if any
        cands = [m for m in b.pseudo_legal_moves if not b.is_legal(m)]
        if cands:
            m = rng.choice(cands)
            return m.from_square, m.to_square, rng.randrange(4)
    frm = rng.choice(own)
    return frm, rng.randrange(64), rng.randrange(4)


def random_game(w, rng, name, start_fen, maxply):
    w.test(name)
    if start_fen:
        w.load(start_fen)
    ply = 0
    while ply < maxply and not w.g.game_over:
        if rng.random() < 0.35:
            w.move(*random_illegal(rng, w.g))
            continue
        b = w.g.b
        moves = list(b.legal_moves)
        weights = []
        for m in moves:
            wt = 1.0
            if b.is_capture(m):
                wt += 4
            if b.gives_check(m):
                wt += 2
            if b.is_castling(m) or b.is_en_passant(m) or m.promotion:
                wt += 6
            weights.append(wt)
        m = rng.choices(moves, weights)[0]
        promo = {None: rng.randrange(4), chess.QUEEN: 0, chess.ROOK: 1, chess.BISHOP: 2, chess.KNIGHT: 3}[m.promotion]
        w.move(m.from_square, m.to_square, promo)
        ply += 1
    # after game end: an ignored move, then sometimes a load
    if w.g.game_over:
        w.move(*random_illegal(rng, w.g))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("--random", type=int, default=40)
    ap.add_argument("--seed", type=int, default=12345)
    ap.add_argument("--maxply", type=int, default=300)
    ap.add_argument("--no-cases", action="store_true")
    a = ap.parse_args()
    rng = random.Random(a.seed)
    with open(a.out, "w") as f:
        w = Writer(f)
        if not a.no_cases:
            for name, fen, ops in CASES:
                w.test(name)
                if fen:
                    w.load(fen)
                for op in ops:
                    if isinstance(op, tuple):
                        w.load(op[1])
                    else:
                        w.uci(op)
        starts = [None, None, None,
                  "r3k2r/pppq1ppp/2npbn2/2b1p3/2B1P3/2NPBN2/PPPQ1PPP/R3K2R w KQkq - 0 1",
                  "4k3/pppppppp/8/8/8/8/PPPPPPPP/4K3 w - - 0 1",
                  "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1",
                  "4k3/1P6/8/8/8/8/6p1/4K3 w - - 0 1"]
        for i in range(a.random):
            random_game(w, rng, "random_%03d" % i, starts[i % len(starts)], a.maxply)
    if VIOLATIONS:
        print("GUARANTEE VIOLATIONS:")
        for v in VIOLATIONS:
            print("  " + v)
        sys.exit(1)


if __name__ == "__main__":
    main()
