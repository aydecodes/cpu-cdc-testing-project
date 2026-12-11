import chess
print([n for n in dir(chess) if n.startswith("STATUS")])
print(list(chess.Status.__members__))
