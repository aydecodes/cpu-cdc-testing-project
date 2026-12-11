// Chess rules engine (reference solution).
// Plain Verilog-2005, FSM sequenced. See private/reference/README for the architecture.
module chess_engine (
    input  wire         clk,
    input  wire         rst,
    input  wire         move_sel,
    input  wire [5:0]   from_sq,
    input  wire [5:0]   to_sq,
    input  wire [1:0]   promo,
    input  wire         load_en,
    input  wire [255:0] load_board,
    input  wire         load_side,
    input  wire [3:0]   load_castle,
    input  wire         load_ep_valid,
    input  wire [2:0]   load_ep_file,
    input  wire [6:0]   load_halfmove,
    output wire         load_busy,
    output wire         load_valid,
    output wire         busy,
    output wire         done,
    output wire         move_legal,
    output wire [3:0]   reason,
    output wire         turn,
    output wire [1:0]   status,
    output wire [1:0]   winner,
    input  wire [5:0]   rd_addr,
    output wire [3:0]   rd_data
);

    localparam [255:0] START =
        256'hcabedbac_99999999_00000000_00000000_00000000_00000000_11111111_42365324;

    localparam [4:0] S_IDLE = 5'd0,  S_L1 = 5'd1,    S_V0 = 5'd2,    S_VRAY = 5'd3,
                     S_VTRY = 5'd4,  S_C2 = 5'd5,    S_C3 = 5'd6,    S_C4 = 5'd7,
                     S_APPLY = 5'd8, S_TB = 5'd9,    S_AFIX = 5'd10, S_ARAY = 5'd11,
                     S_EP0 = 5'd12,  S_EP1 = 5'd13,  S_ST0 = 5'd14,  S_REP = 5'd15,
                     S_CHK0 = 5'd16, S_CHK1 = 5'd17, S_GSCAN = 5'd18, S_GPIECE = 5'd19,
                     S_GRET = 5'd20, S_FIN = 5'd21;

    // ------------------------------------------------------------------ helpers
    function [3:0] cl;                      // read cell s of board b
        input [255:0] b; input [5:0] s;
        cl = b[{s, 2'b00} +: 4];
    endfunction

    function [6:0] offs;                    // {valid, square} of s + (dr, df), dr/df in -2..2
        input [5:0] s; input [2:0] dr; input [2:0] df;
        reg [4:0] nr, nf;
        begin
            nr = {2'b00, s[5:3]} + {{2{dr[2]}}, dr};
            nf = {2'b00, s[2:0]} + {{2{df[2]}}, df};
            offs = {(nr[4:3] == 2'b00) && (nf[4:3] == 2'b00), nr[2:0], nf[2:0]};
        end
    endfunction

    // directions: 0 N, 1 S, 2 E, 3 W (orthogonal), 4 NE, 5 NW, 6 SE, 7 SW (diagonal)
    function [5:0] dirv;
        input [2:0] d;
        case (d)
            3'd0: dirv = {3'b001, 3'b000};
            3'd1: dirv = {3'b111, 3'b000};
            3'd2: dirv = {3'b000, 3'b001};
            3'd3: dirv = {3'b000, 3'b111};
            3'd4: dirv = {3'b001, 3'b001};
            3'd5: dirv = {3'b001, 3'b111};
            3'd6: dirv = {3'b111, 3'b001};
            default: dirv = {3'b111, 3'b111};
        endcase
    endfunction

    function [5:0] knv;
        input [2:0] k;
        case (k)
            3'd0: knv = {3'b010, 3'b001};
            3'd1: knv = {3'b010, 3'b111};
            3'd2: knv = {3'b110, 3'b001};
            3'd3: knv = {3'b110, 3'b111};
            3'd4: knv = {3'b001, 3'b010};
            3'd5: knv = {3'b001, 3'b110};
            3'd6: knv = {3'b111, 3'b010};
            default: knv = {3'b111, 3'b110};
        endcase
    endfunction

    function [6:0] offs_d;
        input [5:0] s; input [2:0] d;
        reg [5:0] v;
        begin v = dirv(d); offs_d = offs(s, v[5:3], v[2:0]); end
    endfunction

    function [6:0] offs_kn;
        input [5:0] s; input [2:0] k;
        reg [5:0] v;
        begin v = knv(k); offs_kn = offs(s, v[5:3], v[2:0]); end
    endfunction

    // castling-rights bits cleared when a move touches square s
    function [3:0] cmask;
        input [5:0] s;
        case (s)
            6'd4:  cmask = 4'b0011;
            6'd7:  cmask = 4'b0001;
            6'd0:  cmask = 4'b0010;
            6'd60: cmask = 4'b1100;
            6'd63: cmask = 4'b0100;
            6'd56: cmask = 4'b1000;
            default: cmask = 4'b0000;
        endcase
    endfunction

    // knight, king and pawn attacks of side `by` on square s
    function fixed_att;
        input [255:0] b; input [5:0] s; input by;
        integer i;
        reg [6:0] o;
        reg r;
        begin
            r = 1'b0;
            for (i = 0; i < 8; i = i + 1) begin
                o = offs_kn(s, i[2:0]);
                if (o[6] && cl(b, o[5:0]) == {by, 3'd2}) r = 1'b1;
                o = offs_d(s, i[2:0]);
                if (o[6] && cl(b, o[5:0]) == {by, 3'd6}) r = 1'b1;
            end
            // a white pawn attacking s stands one rank below, a black pawn one rank above
            o = offs(s, by ? 3'b001 : 3'b111, 3'b001);
            if (o[6] && cl(b, o[5:0]) == {by, 3'd1}) r = 1'b1;
            o = offs(s, by ? 3'b001 : 3'b111, 3'b111);
            if (o[6] && cl(b, o[5:0]) == {by, 3'd1}) r = 1'b1;
            fixed_att = r;
        end
    endfunction

    // insufficient material, exact list of the spec
    function insuff;
        input [255:0] b;
        integer i;
        reg [3:0] c;
        reg [6:0] n, nminor;
        reg [6:0] wb, bb;
        reg wc, bc;
        begin
            n = 0; nminor = 0; wb = 0; bb = 0; wc = 0; bc = 0;
            for (i = 0; i < 64; i = i + 1) begin
                c = b[4*i +: 4];
                if (c != 4'd0 && c[2:0] != 3'd6) begin
                    n = n + 1;
                    if (c[2:0] == 3'd2 || c[2:0] == 3'd3) nminor = nminor + 1;
                    if (c == 4'd3)  begin wb = wb + 1; wc = i[3] ^ i[0]; end
                    if (c == 4'd11) begin bb = bb + 1; bc = i[3] ^ i[0]; end
                end
            end
            insuff = (n == 0) || (n == 1 && nminor == 1) ||
                     (n == 2 && wb == 1 && bb == 1 && wc == bc);
        end
    endfunction

    // load validation, exact list of the spec
    function load_ok;
        input [255:0] b;
        integer s, f, r;
        reg [3:0] c;
        reg [6:0] np, nq, nr, nb, nn, fc, ex;
        reg bad;
        begin
            bad = 1'b0;
            for (s = 0; s < 2; s = s + 1) begin
                np = 0; nq = 0; nr = 0; nb = 0; nn = 0;
                for (f = 0; f < 8; f = f + 1) begin
                    fc = 0;
                    for (r = 0; r < 8; r = r + 1) begin
                        c = b[4*(8*r+f) +: 4];
                        if (c == {s[0], 3'd1}) begin
                            np = np + 1; fc = fc + 1;
                            if (r == 0 || r == 7) bad = 1'b1;
                        end
                        if (c == {s[0], 3'd5}) nq = nq + 1;
                        if (c == {s[0], 3'd4}) nr = nr + 1;
                        if (c == {s[0], 3'd3}) nb = nb + 1;
                        if (c == {s[0], 3'd2}) nn = nn + 1;
                    end
                    if (fc >= 7) bad = 1'b1;
                end
                ex = (nq > 1 ? nq - 7'd1 : 7'd0) + (nr > 2 ? nr - 7'd2 : 7'd0) +
                     (nb > 2 ? nb - 7'd2 : 7'd0) + (nn > 2 ? nn - 7'd2 : 7'd0);
                if (np > 8) bad = 1'b1;
                else if (ex > 7'd8 - np) bad = 1'b1;
            end
            load_ok = !bad;
        end
    endfunction

    function [5:0] findk;
        input [255:0] b; input sd;
        integer i;
        begin
            findk = 6'd0;
            for (i = 0; i < 64; i = i + 1)
                if (b[4*i +: 4] == {sd, 3'd6}) findk = i[5:0];
        end
    endfunction

    // ------------------------------------------------------------------ state
    reg [4:0]   state;
    reg [255:0] brd;            // current position (working copy)
    reg [255:0] obrd;           // position visible on the read port
    reg [255:0] scr;            // scratch board
    reg         side;
    reg [3:0]   castle;
    reg         epv;
    reg [2:0]   epf;
    reg [6:0]   hm;
    reg [5:0]   ksq_w, ksq_b;
    // history of reversible moves since the last irreversible one (from,to)
    reg [11:0]  hist [0:127];
    reg [6:0]   hist_n;
    reg         p0_ep;          // oldest history position had a legal en passant capture

    // outputs
    reg busy_r, done_r, legal_r, lbusy_r, lvalid_r, turn_r;
    reg [3:0] reason_r;
    reg [1:0] status_r, winner_r;

    // operation registers
    reg         is_load;
    reg [5:0]   mf, mt;
    reg [1:0]   mp;
    reg         mep, mcas, mks;
    reg [5:0]   vpos, vstep;
    reg         ld_side, ld_epv;
    reg [3:0]   ld_castle;
    reg [2:0]   ld_epf;
    reg [6:0]   ld_hm;
    reg [5:0]   att_sq, att_pos;
    reg         att_by, attacked;
    reg [2:0]   att_dir;
    reg [4:0]   aret;
    reg [5:0]   try_from, try_to;
    reg         try_ep;
    reg [5:0]   gfrom, gpos;
    reg [2:0]   gk;
    reg         gcap, incheck;
    reg [6:0]   rk, diff;
    reg         rcnt;
    reg [1:0]   res_status, res_winner;

    // combinational temporaries (blocking, used inside the clocked block)
    reg [3:0]   p, q, c, c2;
    reg [4:0]   dr, df, adr, adf, fwd, fwd2;
    reg [5:0]   home, epsq, nx, cto, o1, o2, hf, ht;
    reg [6:0]   o, k7;
    reg [7:0]   dnew;
    reg [255:0] tmp;
    reg [3:0]   ncastle;
    reg         ok, diag, orth, cv, cep, ispawn, iscap, dbl;
    reg [2:0]   maxd;
    reg [11:0]  he;

    assign busy       = busy_r;
    assign done       = done_r;
    assign move_legal = legal_r;
    assign reason     = reason_r;
    assign turn       = turn_r;
    assign status     = status_r;
    assign winner     = winner_r;
    assign load_busy  = lbusy_r;
    assign load_valid = lvalid_r;
    assign rd_data    = obrd[{rd_addr, 2'b00} +: 4];

    task reject;
        input [3:0] code;
        begin
            reason_r <= code; legal_r <= 1'b0; done_r <= 1'b1; busy_r <= 1'b0;
            state <= S_IDLE;
        end
    endtask

    task no_legal;
        begin
            res_status <= incheck ? 2'd2 : 2'd3;
            res_winner <= incheck ? (side ? 2'd1 : 2'd2) : 2'd0;
            state <= S_FIN;
        end
    endtask

    task next_from;
        begin
            if (gfrom == 6'd63) no_legal;
            else begin gfrom <= gfrom + 6'd1; state <= S_GSCAN; end
        end
    endtask

    // advance candidate index of a non-sliding piece, or the direction of a slider
    task adv;
        input [2:0] mx;
        begin
            if (gk == mx) next_from;
            else begin gk <= gk + 3'd1; gpos <= gfrom; state <= S_GPIECE; end
        end
    endtask

    always @(posedge clk) begin
        if (rst) begin
            brd <= START; obrd <= START; side <= 1'b0; castle <= 4'hF; epv <= 1'b0;
            epf <= 3'd0; hm <= 7'd0; ksq_w <= 6'd4; ksq_b <= 6'd60; hist_n <= 7'd0;
            p0_ep <= 1'b0;
            busy_r <= 1'b0; done_r <= 1'b0; legal_r <= 1'b0; reason_r <= 4'd0;
            turn_r <= 1'b0; status_r <= 2'd0; winner_r <= 2'd0;
            lbusy_r <= 1'b0; lvalid_r <= 1'b0; is_load <= 1'b0;
            state <= S_IDLE;
        end else begin
            case (state)
            // ---------------------------------------------------------- idle
            S_IDLE: begin
                if (load_en) begin
                    scr <= load_board; ld_side <= load_side; ld_castle <= load_castle;
                    ld_epv <= load_ep_valid; ld_epf <= load_ep_file; ld_hm <= load_halfmove;
                    lbusy_r <= 1'b1; is_load <= 1'b1; state <= S_L1;
                end else if (move_sel && !status_r[1]) begin
                    mf <= from_sq; mt <= to_sq; mp <= promo;
                    busy_r <= 1'b1; done_r <= 1'b0; is_load <= 1'b0; state <= S_V0;
                end
            end
            // ---------------------------------------------------------- load
            S_L1: begin
                if (!load_ok(scr)) begin
                    lbusy_r <= 1'b0; lvalid_r <= 1'b0; state <= S_IDLE;
                end else begin
                    brd <= scr; side <= ld_side; castle <= ld_castle; epv <= ld_epv;
                    epf <= ld_epf; hm <= ld_hm;
                    ksq_w <= findk(scr, 1'b0); ksq_b <= findk(scr, 1'b1);
                    hist_n <= 7'd0; p0_ep <= 1'b0; gk <= 3'd0;
                    state <= ld_epv ? S_EP0 : S_ST0;
                end
            end
            // ---------------------------------------------------------- move validation
            S_V0: begin
                p = cl(brd, mf); q = cl(brd, mt);
                dr = {2'b00, mt[5:3]} - {2'b00, mf[5:3]};
                df = {2'b00, mt[2:0]} - {2'b00, mf[2:0]};
                adr = dr[4] ? 5'd0 - dr : dr;
                adf = df[4] ? 5'd0 - df : df;
                home = side ? 6'd60 : 6'd4;
                fwd  = side ? 5'b11111 : 5'b00001;
                fwd2 = side ? 5'b11110 : 5'b00010;
                epsq = side ? {3'd2, epf} : {3'd5, epf};
                mep <= 1'b0; mcas <= 1'b0; mks <= ~df[4];
                try_from <= mf; try_to <= mt; try_ep <= 1'b0; aret <= S_VTRY;
                if (p == 4'd0) reject(4'd1);
                else if (p[3] != side) reject(4'd2);
                else if (q != 4'd0 && q[3] == side) reject(4'd3);
                else if (p[2:0] == 3'd6 && mf == home && dr == 5'd0 && adf == 5'd2) begin
                    if (!df[4])
                        ok = castle[{side, 1'b0}] && cl(brd, home + 6'd1) == 4'd0 &&
                             cl(brd, home + 6'd2) == 4'd0;
                    else
                        ok = castle[{side, 1'b1}] && cl(brd, home - 6'd1) == 4'd0 &&
                             cl(brd, home - 6'd2) == 4'd0 && cl(brd, home - 6'd3) == 4'd0;
                    if (!ok) reject(4'd6);
                    else begin
                        mcas <= 1'b1; scr <= brd; att_sq <= home; att_by <= ~side;
                        aret <= S_C2; state <= S_AFIX;
                    end
                end else begin
                    case (p[2:0])
                    3'd1: begin
                        if (df == 5'd0 && dr == fwd) begin
                            if (q != 4'd0) reject(4'd5); else state <= S_TB;
                        end else if (df == 5'd0 && dr == fwd2 && mf[5:3] == (side ? 3'd6 : 3'd1)) begin
                            if (cl(brd, side ? mf - 6'd8 : mf + 6'd8) != 4'd0 || q != 4'd0) reject(4'd5);
                            else state <= S_TB;
                        end else if (adf == 5'd1 && dr == fwd) begin
                            if (q != 4'd0) state <= S_TB;
                            else if (epv && mt == epsq) begin
                                mep <= 1'b1; try_ep <= 1'b1; state <= S_TB;
                            end else reject(4'd4);
                        end else reject(4'd4);
                    end
                    3'd2: begin
                        if ((adr == 5'd1 && adf == 5'd2) || (adr == 5'd2 && adf == 5'd1)) state <= S_TB;
                        else reject(4'd4);
                    end
                    3'd6: begin
                        if (adr <= 5'd1 && adf <= 5'd1) state <= S_TB;
                        else reject(4'd4);
                    end
                    default: begin
                        diag = (adr == adf) && (adr != 5'd0);
                        orth = (dr == 5'd0) != (df == 5'd0);
                        if ((p[2:0] == 3'd3 && diag) || (p[2:0] == 3'd4 && orth) ||
                            (p[2:0] == 3'd5 && (diag || orth))) begin
                            vstep <= (dr == 5'd0 ? 6'd0 : (dr[4] ? 6'd56 : 6'd8)) +
                                     (df == 5'd0 ? 6'd0 : (df[4] ? 6'd63 : 6'd1));
                            vpos <= mf; state <= S_VRAY;
                        end else reject(4'd4);
                    end
                    endcase
                end
            end
            S_VRAY: begin
                nx = vpos + vstep;
                if (nx == mt) state <= S_TB;
                else if (cl(brd, nx) != 4'd0) reject(4'd5);
                else vpos <= nx;
            end
            S_VTRY: begin
                if (attacked) reject(4'd7); else state <= S_APPLY;
            end
            S_C2: begin
                if (attacked) reject(4'd6);
                else begin
                    att_sq <= mks ? mf + 6'd1 : mf - 6'd1; aret <= S_C3; state <= S_AFIX;
                end
            end
            S_C3: begin
                if (attacked) reject(4'd6);
                else begin
                    att_sq <= mks ? mf + 6'd2 : mf - 6'd2; aret <= S_C4; state <= S_AFIX;
                end
            end
            S_C4: begin
                if (attacked) reject(4'd6); else state <= S_APPLY;
            end
            // ---------------------------------------------------------- try: make move on scratch, test own king
            S_TB: begin
                c = cl(brd, try_from);
                tmp = brd;
                tmp[{try_to, 2'b00} +: 4] = c;
                tmp[{try_from, 2'b00} +: 4] = 4'd0;
                if (try_ep) tmp[{try_from[5:3], try_to[2:0], 2'b00} +: 4] = 4'd0;
                scr <= tmp;
                att_sq <= (c[2:0] == 3'd6) ? try_to : (side ? ksq_b : ksq_w);
                att_by <= ~side;
                state <= S_AFIX;
            end
            // ---------------------------------------------------------- attack test on scr
            S_AFIX: begin
                if (fixed_att(scr, att_sq, att_by)) begin
                    attacked <= 1'b1; state <= aret;
                end else begin
                    att_dir <= 3'd0; att_pos <= att_sq; state <= S_ARAY;
                end
            end
            S_ARAY: begin
                o = offs_d(att_pos, att_dir);
                c = cl(scr, o[5:0]);
                if (o[6] && c == 4'd0) att_pos <= o[5:0];
                else if (o[6] && c[3] == att_by && (c[2:0] == 3'd5 ||
                         (c[2:0] == 3'd4 && !att_dir[2]) || (c[2:0] == 3'd3 && att_dir[2]))) begin
                    attacked <= 1'b1; state <= aret;
                end else if (att_dir == 3'd7) begin
                    attacked <= 1'b0; state <= aret;
                end else begin
                    att_dir <= att_dir + 3'd1; att_pos <= att_sq;
                end
            end
            // ---------------------------------------------------------- apply a legal move
            S_APPLY: begin
                p = cl(brd, mf); q = cl(brd, mt);
                home = side ? 6'd60 : 6'd4;
                ispawn = (p[2:0] == 3'd1);
                iscap = (q != 4'd0) || mep;
                tmp = brd;
                if (ispawn && (mt[5:3] == 3'd7 || mt[5:3] == 3'd0))
                    tmp[{mt, 2'b00} +: 4] = {side, 3'd5 - {1'b0, mp}};
                else
                    tmp[{mt, 2'b00} +: 4] = p;
                tmp[{mf, 2'b00} +: 4] = 4'd0;
                if (mep) tmp[{mf[5:3], mt[2:0], 2'b00} +: 4] = 4'd0;
                if (mcas) begin
                    if (mks) begin
                        tmp[{home + 6'd3, 2'b00} +: 4] = 4'd0;
                        tmp[{home + 6'd1, 2'b00} +: 4] = {side, 3'd4};
                    end else begin
                        tmp[{home - 6'd4, 2'b00} +: 4] = 4'd0;
                        tmp[{home - 6'd1, 2'b00} +: 4] = {side, 3'd4};
                    end
                end
                brd <= tmp;
                if (p[2:0] == 3'd6) begin
                    if (side) ksq_b <= mt; else ksq_w <= mt;
                end
                ncastle = castle & ~cmask(mf) & ~cmask(mt);
                castle <= ncastle;
                dbl = ispawn && ((mf[5:3] == 3'd1 && mt[5:3] == 3'd3) ||
                                 (mf[5:3] == 3'd6 && mt[5:3] == 3'd4));
                epv <= dbl; epf <= mf[2:0];
                hm <= (ispawn || iscap) ? 7'd0 : hm + 7'd1;
                side <= ~side;
                gk <= 3'd0;
                if (ispawn || iscap || ncastle != castle) begin
                    hist_n <= 7'd0; p0_ep <= 1'b0;
                    state <= dbl ? S_EP0 : S_ST0;
                end else begin
                    hist[hist_n] <= {mf, mt};
                    hist_n <= hist_n + 7'd1;
                    state <= S_ST0;
                end
            end
            // ---------------------------------------------------------- is an en passant capture legal (for p0_ep)
            S_EP0: begin
                epsq = side ? {3'd2, epf} : {3'd5, epf};
                cto = side ? {3'd3, epf} : {3'd4, epf};      // square of the pawn to be captured
                ok = gk[0] ? (epf != 3'd7) : (epf != 3'd0);
                nx = gk[0] ? cto + 6'd1 : cto - 6'd1;           // capturer square
                if (ok && cl(brd, nx) == {side, 3'd1}) begin
                    try_from <= nx; try_to <= epsq; try_ep <= 1'b1; aret <= S_EP1;
                    state <= S_TB;
                end else if (gk[0]) state <= S_ST0;
                else gk <= 3'd1;
            end
            S_EP1: begin
                if (!attacked) begin p0_ep <= 1'b1; state <= S_ST0; end
                else if (gk[0]) state <= S_ST0;
                else begin gk <= 3'd1; state <= S_EP0; end
            end
            // ---------------------------------------------------------- status
            S_ST0: begin
                if (hm >= 7'd100 || insuff(brd)) begin
                    res_status <= 2'd3; res_winner <= 2'd0; state <= S_FIN;
                end else if (hist_n >= 7'd4) begin
                    scr <= brd; rk <= hist_n; diff <= 7'd0; rcnt <= 1'b0; state <= S_REP;
                end else state <= S_CHK0;
            end
            // undo one reversible move on scr per cycle, tracking the number of squares
            // that differ from the current position
            S_REP: begin
                he = hist[rk - 7'd1];
                hf = he[11:6]; ht = he[5:0];
                c = cl(scr, ht);
                dnew = {1'b0, diff}
                     + {7'd0, c != cl(brd, hf)} + {7'd0, cl(brd, ht) != 4'd0}
                     - {7'd0, cl(scr, hf) != cl(brd, hf)} - {7'd0, c != cl(brd, ht)};
                tmp = scr;
                tmp[{hf, 2'b00} +: 4] = c;
                tmp[{ht, 2'b00} +: 4] = 4'd0;
                scr <= tmp;
                diff <= dnew[6:0];
                k7 = rk - 7'd1;
                rk <= k7;
                if (dnew == 8'd0 && hist_n[0] == k7[0] && !(k7 == 7'd0 && p0_ep)) begin
                    if (rcnt) begin
                        res_status <= 2'd3; res_winner <= 2'd0; state <= S_FIN;
                    end else begin
                        rcnt <= 1'b1;
                        if (k7 == 7'd0) state <= S_CHK0;
                    end
                end else if (k7 == 7'd0) state <= S_CHK0;
            end
            S_CHK0: begin
                scr <= brd; att_sq <= side ? ksq_b : ksq_w; att_by <= ~side;
                aret <= S_CHK1; state <= S_AFIX;
            end
            S_CHK1: begin
                incheck <= attacked; gfrom <= 6'd0; state <= S_GSCAN;
            end
            // ---------------------------------------------------------- legal move search
            S_GSCAN: begin
                c = cl(brd, gfrom);
                if (c != 4'd0 && c[3] == side) begin
                    gk <= (c[2:0] == 3'd3) ? 3'd4 : 3'd0; gpos <= gfrom; state <= S_GPIECE;
                end else next_from;
            end
            S_GPIECE: begin
                c = cl(brd, gfrom);
                try_from <= gfrom; try_ep <= 1'b0; aret <= S_GRET;
                case (c[2:0])
                3'd1: begin
                    cv = 1'b0; cto = 6'd0; cep = 1'b0;
                    epsq = side ? {3'd2, epf} : {3'd5, epf};
                    case (gk[1:0])
                    2'd0: begin
                        o = offs(gfrom, side ? 3'b111 : 3'b001, 3'b000);
                        if (o[6] && cl(brd, o[5:0]) == 4'd0) begin cv = 1'b1; cto = o[5:0]; end
                    end
                    2'd1: begin
                        o1 = side ? gfrom - 6'd8 : gfrom + 6'd8;
                        o2 = side ? gfrom - 6'd16 : gfrom + 6'd16;
                        if (gfrom[5:3] == (side ? 3'd6 : 3'd1) && cl(brd, o1) == 4'd0 &&
                            cl(brd, o2) == 4'd0) begin cv = 1'b1; cto = o2; end
                    end
                    default: begin
                        o = offs(gfrom, side ? 3'b111 : 3'b001, gk[0] ? 3'b111 : 3'b001);
                        c2 = cl(brd, o[5:0]);
                        if (o[6]) begin
                            if (c2 != 4'd0 && c2[3] != side) begin cv = 1'b1; cto = o[5:0]; end
                            else if (c2 == 4'd0 && epv && o[5:0] == epsq) begin
                                cv = 1'b1; cto = o[5:0]; cep = 1'b1;
                            end
                        end
                    end
                    endcase
                    if (cv) begin try_to <= cto; try_ep <= cep; state <= S_TB; end
                    else adv(3'd3);
                end
                3'd2, 3'd6: begin
                    o = (c[2:0] == 3'd2) ? offs_kn(gfrom, gk) : offs_d(gfrom, gk);
                    c2 = cl(brd, o[5:0]);
                    if (o[6] && (c2 == 4'd0 || c2[3] != side)) begin
                        try_to <= o[5:0]; state <= S_TB;
                    end else adv(3'd7);
                end
                default: begin
                    maxd = (c[2:0] == 3'd4) ? 3'd3 : 3'd7;
                    o = offs_d(gpos, gk);
                    c2 = cl(brd, o[5:0]);
                    if (o[6] && (c2 == 4'd0 || c2[3] != side)) begin
                        try_to <= o[5:0]; gpos <= o[5:0]; gcap <= (c2 != 4'd0); state <= S_TB;
                    end else adv(maxd);
                end
                endcase
            end
            S_GRET: begin
                if (!attacked) begin
                    res_status <= incheck ? 2'd1 : 2'd0; res_winner <= 2'd0; state <= S_FIN;
                end else begin
                    c = cl(brd, gfrom);
                    case (c[2:0])
                    3'd1: adv(3'd3);
                    3'd2, 3'd6: adv(3'd7);
                    default: begin
                        if (gcap) adv((c[2:0] == 3'd4) ? 3'd3 : 3'd7);
                        else state <= S_GPIECE;
                    end
                    endcase
                end
            end
            // ---------------------------------------------------------- finish
            S_FIN: begin
                obrd <= brd; turn_r <= side; status_r <= res_status; winner_r <= res_winner;
                legal_r <= ~is_load; reason_r <= 4'd0; done_r <= ~is_load;
                if (is_load) begin lbusy_r <= 1'b0; lvalid_r <= 1'b1; end
                else busy_r <= 1'b0;
                state <= S_IDLE;
            end
            default: state <= S_IDLE;
            endcase
        end
    end
endmodule
