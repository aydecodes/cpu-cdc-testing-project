import sys
sys.path.insert(0, "/mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6/private/grader")
import chess
from golden import Golden
b = chess.Board("1nb2kn1/3pp3/rp6/2p2p2/8/BP2PN1P/P2P1P2/R2NK2R w KQ - 0 15")
m = chess.Move(chess.E1, chess.H1)
print("is_legal(e1h1) =", b.is_legal(m), "is_castling =", b.is_castling(m))
g = Golden(); g.b = b
print("golden reason_for =", g.reason_for(4, 7, 2))
