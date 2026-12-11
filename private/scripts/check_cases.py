"""Print the golden outcome of each targeted case, to sanity-check that cases test what they intend."""
import sys
sys.path.insert(0, sys.argv[1])
import chess
from golden import Golden
from cases import CASES
from gen_vectors import PROMO_LETTER

for name, fen, ops in CASES:
    g = Golden()
    out = []
    if fen:
        g.load(fen)
        out.append("load v=%d st=%d w=%d" % (g.load_valid, g.status, g.winner))
    for op in ops:
        if isinstance(op, tuple):
            g.load(op[1])
            out.append("LOAD v=%d st=%d" % (g.load_valid, g.status))
            continue
        frm, to = chess.parse_square(op[:2]), chess.parse_square(op[2:4])
        pr = PROMO_LETTER[op[4] if len(op) > 4 else None]
        if not g.move(frm, to, pr):
            out.append("%s:IGN" % op)
        else:
            out.append("%s:%s r%d st%d w%d" % (op, "ok" if g.legal else "X", g.reason, g.status, g.winner))
    print(name, "|", "; ".join(out))
