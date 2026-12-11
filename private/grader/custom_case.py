"""Run one custom case: writes a vector file and prints the golden outcome per op.

Usage: custom_case.py OUT_VEC NAME [--fen FEN] OPS...
OPS: uci moves like e2e4 / a7a8n, or load:<FEN with _ instead of spaces>
"""
import sys
import argparse
import chess
from gen_vectors import Writer, PROMO_LETTER

ap = argparse.ArgumentParser()
ap.add_argument("out")
ap.add_argument("name")
ap.add_argument("--fen")
ap.add_argument("ops", nargs="*")
a = ap.parse_intermixed_args()

with open(a.out, "w") as f:
    w = Writer(f)
    w.test(a.name)
    g = w.g
    if a.fen:
        a.fen = a.fen.replace("_", " ")
        w.load(a.fen)
        print("load %s -> valid=%d status=%d winner=%d turn=%d" % (a.fen, g.load_valid, g.status, g.winner, g.turn))
    for op in a.ops:
        if op.startswith("load:"):
            fen = op[5:].replace("_", " ")
            w.load(fen)
            print("load %s -> valid=%d status=%d winner=%d turn=%d" % (fen, g.load_valid, g.status, g.winner, g.turn))
            continue
        over = g.game_over
        w.uci(op)
        if over:
            print("%-6s ignored (game over)" % op)
        else:
            print("%-6s legal=%d reason=%d status=%d winner=%d turn=%d" % (op, g.legal, g.reason, g.status, g.winner, g.turn))
    print("final FEN (golden): %s" % g.b.fen())
