"""Targeted hidden test cases (grading only; never solver-visible).

Each case: (name, start_fen_or_None, ops). ops items:
  'e2e4' / 'a7a8n'  : submit a move (promotion letter -> promo input; default queen)
  ('load', fen)     : load a position
Legality/expected outputs come from the golden model; moves after game end become 'ignored' ops.
"""

S = None  # start position

CASES = [
    # ---------- A. movement / capture / reasons ----------
    ("open_basic", S, ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "f8c5", "c4f7", "e8f7"]),
    ("reasons_start", S, ["e3e4", "e7e5", "e2e2", "a1a3", "e1e3", "b1b3", "c1e3", "d1d3",
                          "e2e5", "e2d3", "e2e4", "e5e4", "e7e6", "d7d5", "e4d5", "d8d5"]),
    ("pawn_blocked_forward", "4k3/8/8/8/4p3/4P3/8/4K3 w - - 0 1", ["e3e4", "e3d4", "e3f4", "e1d2"]),
    ("pawn_double_blocked_mid", "4k3/8/8/8/8/4n3/4P3/4K3 w - - 0 1", ["e2e4", "e2e3", "e2f3", "e1f1"]),
    ("pawn_double_blocked_target", "4k3/8/8/8/4n3/8/4P3/4K3 w - - 0 1", ["e2e4", "e2e3"]),
    ("pawn_double_not_start", "4k3/8/8/8/8/4P3/8/4K3 w - - 0 1", ["e3e5", "e3e2", "e3e4"]),
    ("knight_jump", "4k3/8/8/8/8/8/PPPPPPPP/RN2K3 w Q - 0 1", ["b1c3", "e8d8", "c3d5", "d8e8", "d5d5", "d5d7"]),
    ("slider_paths", "4k3/8/8/2p5/8/8/8/Q3K2R w K - 0 1", ["a1h8", "a1c3", "e8d7", "a1a8", "d7e6", "h1h8", "e6f5", "h1e1", "a8c6", "f5e5", "a8b7"]),
    ("black_reasons", "r3k3/8/8/8/8/8/8/4K3 b q - 0 1", ["e1e2", "a8a1", "a8b7", "e8e8", "a8e8", "a8a2"]),

    # ---------- B. castling ----------
    ("castle_both_ok", "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1", ["e1g1", "e8c8"]),
    ("castle_queenside_ok_kingside_through_check", "r3k2r/8/8/8/8/8/5r2/R3K2R w KQkq - 0 1", ["e1g1", "e1c1"]),
    ("castle_in_check", "4k3/8/8/8/8/8/4r3/R3K2R w KQ - 0 1", ["e1g1", "e1c1", "e1e2"]),
    ("castle_ends_in_check", "4k1r1/8/8/8/8/8/8/R3K2R w KQ - 0 1", ["e1g1", "e1c1"]),
    ("castle_b1_attacked_ok", "1r2k3/8/8/8/8/8/8/R3K2R w KQ - 0 1", ["e1c1"]),
    ("castle_b1_occupied", "4k3/8/8/8/8/8/8/RN2K2R w KQ - 0 1", ["e1c1", "e1g1"]),
    ("castle_rook_attacked_ok", "4k2r/8/8/8/8/8/8/4K2R w Kk - 0 1", ["e1g1"]),
    ("castle_no_right", "4k3/8/8/8/8/8/8/R3K2R w K - 0 1", ["e1c1", "e1g1"]),
    ("castle_rights_rook_moved_back", "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1",
     ["h1h2", "a8a7", "h2h1", "a7a8", "e1g1", "e1c1", "e8c8", "e8g8"]),
    ("castle_rights_king_moved_back", "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1",
     ["e1f1", "e8d8", "f1e1", "d8e8", "e1g1", "e1c1", "a1b1", "e8g8"]),
    ("castle_rook_captured", "r3k2r/8/8/8/8/8/1b6/R3K2R b KQkq - 0 1", ["b2a1", "e1c1", "e1g1"]),
    ("king_onto_own_rook", "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1", ["e1h1", "e1a1", "e1g1", "e8a8", "e8c8"]),
    ("castle_king_two_squares_not_home", "4k3/8/8/8/8/8/8/R4K1R w - - 0 1", ["f1h1", "f1d1"]),

    # ---------- C. en passant ----------
    ("ep_basic", S, ["e2e4", "a7a6", "e4e5", "d7d5", "e5d6", "c7d6"]),
    ("ep_delayed", S, ["e2e4", "a7a6", "e4e5", "d7d5", "a2a3", "a6a5", "e5d6", "e5e6"]),
    ("ep_horizontal_pin", "8/8/8/K2pP2r/8/8/8/4k3 w - d6 0 1", ["e5d6", "e5e6"]),
    ("ep_resolves_check", "8/8/8/2k5/3Pp3/8/8/4K3 b - d3 0 1", ["e4d3"]),
    ("ep_black_basic", "4k3/8/8/8/1p6/8/P7/4K3 w - - 0 1", ["a2a4", "b4a3", "e1d1", "a3a2"]),
    ("ep_wrong_target", S, ["e2e4", "d7d5", "e4d5", "c7c5", "d5c6", "b7c6"]),

    # ---------- D. promotion ----------
    ("promo_queen", "8/P7/8/8/8/8/8/k6K w - - 0 1", ["a7a8q"]),
    ("promo_rook", "8/P7/8/8/8/8/8/k6K w - - 0 1", ["a7a8r"]),
    ("promo_bishop", "8/P7/8/8/8/8/8/k6K w - - 0 1", ["a7a8b", "a1b2"]),
    ("promo_knight", "8/P7/8/8/8/8/8/k6K w - - 0 1", ["a7a8n", "a1b2"]),
    ("promo_capture_knight", "1r6/2P1k3/8/8/8/8/8/6K1 w - - 0 1", ["c7b8n", "e7d7"]),
    ("promo_knight_check", "1r6/2P1k3/8/8/8/8/8/6K1 w - - 0 1", ["c7c8n", "e7d7", "e7f6"]),
    ("promo_black", "6k1/8/8/8/8/8/p7/6K1 b - - 0 1", ["a2a1r", "g1h2", "a1a2"]),
    ("promo_input_ignored", S, ["e2e4n", "e7e5b"]),

    # ---------- E. check, pins, discovered, double check ----------
    ("discovered_check", "4k3/8/8/8/8/8/4N3/4R1K1 w - - 0 1", ["e2c3", "d7d6", "e8d7"]),
    ("double_check", "4k3/r7/8/8/8/8/4B3/4R1K1 w - - 0 1", ["e2b5", "a7d7", "a7e7", "a7a5", "e8f8"]),
    ("pinned_rook", "4k3/4r3/8/8/8/8/4R3/4K3 b - - 0 1", ["e7a7", "e7e5", "e7e2"]),
    ("king_xray_along_line", "R3k3/8/8/8/8/8/8/4K3 b - - 0 1", ["e8f8", "e8d8", "e8e7"]),
    ("king_capture_protected", "4k3/8/8/8/8/8/3qr3/4K3 w - - 0 1", ["e1e2", "e1d2", "e1f1"]),
    ("kings_adjacent", "8/8/8/3k4/8/3K4/8/R7 w - - 0 1", ["d3d4", "d3c4", "d3e3"]),
    ("pinned_pawn_diagonal", "4k3/8/8/8/1b6/2P5/3K4/8 w - - 0 1", ["c3c4", "c3b4"]),

    # ---------- F. checkmate / stalemate ----------
    ("fools_mate_then_ignored", S, ["f2f3", "e7e5", "g2g4", "d8h4", "e2e4", "a2a3"]),
    ("scholars_mate", S, ["e2e4", "e7e5", "d1h5", "b8c6", "f1c4", "g8f6", "h5f7"]),
    ("back_rank_mate", "6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1", ["a1a8"]),
    ("smothered_mate", "6rk/6pp/8/6N1/8/8/8/6K1 w - - 0 1", ["g5f7"]),
    ("stalemate_by_move", "7k/5Q2/6K1/8/8/8/8/8 w - - 0 1", ["g6h6"]),
    ("loaded_checkmate", "R5k1/5ppp/8/8/8/8/8/6K1 b - - 0 1", ["g8h8"]),
    ("loaded_stalemate", "7k/5Q2/7K/8/8/8/8/8 b - - 0 1", ["h8g8"]),
    ("mate_by_promotion", "k7/2P5/1K6/8/8/8/8/8 w - - 0 1", ["c7c8q"]),
    ("underpromotion_avoids_stalemate", "k7/2P5/1K6/8/8/8/8/8 w - - 0 1", ["c7c8r"]),

    # ---------- G. draws ----------
    ("threefold_start", S, ["g1f3", "g8f6", "f3g1", "f6g8", "g1f3", "g8f6", "f3g1", "f6g8", "e2e4"]),
    ("threefold_castling_rights_identity", "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1",
     ["e1f1", "e8f8", "f1e1", "f8e8", "e1f1", "e8f8", "f1e1", "f8e8", "e1f1", "e8f8", "f1e1", "f8e8", "a1a2"]),
    ("threefold_ep_not_legal_same", S,
     ["e2e4", "g8f6", "g1f3", "f6g8", "f3g1", "g8f6", "g1f3", "f6g8", "f3g1", "a7a6"]),
    ("threefold_ep_legal_differs", "4k3/8/8/8/3p4/8/4P3/4K3 w - - 0 1",
     ["e2e4", "e8d8", "e1d1", "d8e8", "d1e1", "e8d8", "e1d1", "d8e8", "d1e1", "e8d8", "e1d1", "d8e8", "d1e1", "e8d8"]),
    ("threefold_side_to_move", "4k3/8/8/8/8/8/8/R3K3 w - - 0 1",
     ["a1a2", "e8d8", "a2a1", "d8e8", "a1a2", "e8d8", "a2a1", "d8e8"]),
    ("fifty_move_exact", "4k3/8/8/8/8/8/8/R3K3 w - - 98 1", ["a1a2", "e8d8", "a2a3"]),
    ("fifty_move_reset_by_capture", "4k3/8/8/8/8/8/r7/R3K3 w - - 99 1", ["a1a2", "e8d8", "a2a3"]),
    ("fifty_move_reset_by_pawn", "4k3/8/8/8/8/8/P7/4K3 w - - 99 1", ["a2a3", "e8d8"]),
    ("fifty_move_beats_mate", "6k1/5ppp/8/8/8/8/8/R5K1 w - - 99 1", ["a1a8"]),
    ("mate_at_98", "6k1/5ppp/8/8/8/8/8/R5K1 w - - 98 1", ["a1a8"]),
    ("insuff_KvK", "8/8/8/8/2k5/4q3/4K3/8 w - - 0 1", ["e2e3"]),
    ("insuff_KBvK", "8/8/8/8/2k5/4r3/4K3/5B2 w - - 0 1", ["e2e3"]),
    ("insuff_KNvK", "8/8/8/8/2k5/4r3/4K3/6N1 w - - 0 1", ["e2e3"]),
    ("insuff_KBvKB_same", "8/8/8/8/2k5/4r2b/4K3/5B2 w - - 0 1", ["e2e3"]),
    ("suff_KBvKB_opposite", "8/8/8/8/2k5/4r3/4K2b/5B2 w - - 0 1", ["e2e3", "c4c5"]),
    ("suff_KNNvK", "8/8/8/8/2k5/4r3/4K3/1N4N1 w - - 0 1", ["e2e3", "c4c5"]),
    ("suff_KBvKN", "8/8/8/8/2k5/4r3/4K3/2n2B2 w - - 0 1", ["e2e3", "c4c5"]),
    ("suff_KBBsame_vK", "8/8/8/8/2k1B3/4r3/4K3/5B2 w - - 0 1", ["e2e3", "c4c5"]),
    ("suff_KPvK", "8/8/8/8/2k5/4r3/P3K3/8 w - - 0 1", ["e2e3", "c4c5"]),
    ("loaded_insufficient", "8/8/8/3k4/8/8/2B5/4K3 w - - 0 1", ["e1e2"]),

    # ---------- H. load validation ----------
    ("load_9_pawns", S, ["e2e4", ("load", "4k3/8/8/8/P7/8/PPPPPPPP/4K3 w - - 0 1"), "e7e5"]),
    ("load_pawn_rank8", S, [("load", "P3k3/8/8/8/8/8/8/4K3 w - - 0 1"), "e2e4"]),
    ("load_pawn_rank1", S, [("load", "4k3/8/8/8/8/8/8/p3K3 w - - 0 1"), "e2e4"]),
    ("load_black_pawn_rank8", S, [("load", "p3k3/8/8/8/8/8/8/4K3 w - - 0 1")]),
    ("load_two_queens_8_pawns", S, [("load", "4k3/8/8/8/8/8/PPPPPPPP/QQ2K3 w - - 0 1")]),
    ("load_two_queens_7_pawns", S, [("load", "4k3/8/8/8/8/8/1PPPPPPP/QQ2K3 w - - 0 1"), "a1a8"]),
    ("load_excess_mixed", S, [("load", "4k3/8/8/8/8/8/1PPPPPPP/QQNNN1K1 w - - 0 1")]),
    ("load_excess_mixed_ok", S, [("load", "4k3/8/8/8/8/8/2PPPPPP/QQNNN1K1 w - - 0 1")]),
    ("load_black_three_rooks", S, [("load", "rrr1k3/pppppppp/8/8/8/8/8/4K3 w - - 0 1")]),
    ("load_black_three_rooks_ok", S, [("load", "rrr1k3/ppppppp1/8/8/8/8/8/4K3 w - - 0 1")]),
    ("load_three_bishops_ok", S, [("load", "4k3/8/8/8/8/8/PPPPPPP1/BBB1K3 w - - 0 1")]),
    ("load_six_pawns_one_file", S, [("load", "4k3/P7/P7/P7/P7/P7/P7/4K3 w - - 0 1"), "e1e2"]),
    ("load_seven_pawns_one_file", S, [("load", "P3k3/P7/P7/P7/P7/P7/P7/4K3 w - - 0 1")]),
    ("load_invalid_after_mate", S, ["f2f3", "e7e5", "g2g4", "d8h4",
                                    ("load", "4k3/8/8/8/8/8/PPPPPPPP/QQ2K3 w - - 0 1"), "e2e4"]),
    ("load_valid_after_mate", S, ["f2f3", "e7e5", "g2g4", "d8h4",
                                  ("load", "4k3/8/8/8/8/8/8/R3K3 w Q - 0 1"), "e1c1", "e8d8"]),
    ("load_resets_repetition", S, ["g1f3", "g8f6", "f3g1", "f6g8", ("load", "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"),
                                   "g1f3", "g8f6", "f3g1", "f6g8", "g1f3", "g8f6", "f3g1", "f6g8"]),
    ("load_ep_then_capture", S, [("load", "4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1"), "e5d6"]),
    ("load_ep_not_given", S, [("load", "4k3/8/8/3pP3/8/8/8/4K3 w - - 0 1"), "e5d6"]),
    ("load_castle_rights_given", S, [("load", "r3k2r/8/8/8/8/8/8/R3K2R b kq - 0 1"), "e8g8", "e1g1"]),
]
