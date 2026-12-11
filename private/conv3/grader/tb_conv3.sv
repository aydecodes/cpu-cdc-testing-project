// Hidden grader testbench for converter_top, revision B (Icarus Verilog -g2012).
// Plusargs: +SEED=<int> +TEST=<latency|traffic|b2b|conc|events|postevt|timeout|random>
// Prints "RESULT PASS|FAIL <test> seed=<n> errors=<n>" at the end.
`timescale 1ns/1ps

// ===========================================================================
// Peripheral clock controller: starts the clock 0..500 ns after clk_req
// rises (full clean pulses), stops it immediately (no further rising edge)
// after ANY fall of clk_req, never shortening a pulse. Runs during reset.
// ===========================================================================
module grader_clkctl #(parameter ID = 0) (
    input  wire rst,
    input  wire req,
    output reg  clk
);
    real    T;           // period (ns), set by the testbench at time 0
    integer sd;
    reg     fell;
    real    t_rise, t_lastfall, t_start, d;
    integer n_starts;

    function automatic integer rnd(input integer m);
        integer x;
        begin
            x = $random(sd);
            if (x < 0) x = -x;
            if (x < 0) x = 0;
            rnd = x % m;
        end
    endfunction

    initial begin
        clk = 1'b0; fell = 1'b0; t_rise = 0.0; t_lastfall = -1000.0; n_starts = 0; T = 10.0; sd = 1;
    end

    always @(negedge req) fell = 1'b1;
    always @(posedge req) t_rise = $realtime;

    initial begin
        #(0.05);
        forever begin
            // ---- stopped (clk = 0) ----
            while (!(rst === 1'b1 || req === 1'b1)) @(posedge req or posedge rst);
            if (rst !== 1'b1) begin
                // start within 500 ns after the rise, keep the low phase >= T/2
                case (rnd(4))
                0:       d = 0.0;
                1:       d = 500.0 - rnd(5000) / 1000.0;
                default: d = rnd(500000) / 1000.0;
                endcase
                t_start = t_rise + d;
                if (t_start < t_lastfall + T / 2.0) t_start = t_lastfall + T / 2.0;
                if (t_start > $realtime) #(t_start - $realtime);
                if (req !== 1'b1 && rst !== 1'b1) continue;   // fell again before start
            end else begin
                if ($realtime < t_lastfall + T / 2.0) #(t_lastfall + T / 2.0 - $realtime);
            end
            fell = 1'b0;
            n_starts = n_starts + 1;
            // ---- running ----
            while (rst === 1'b1 || (req === 1'b1 && !fell)) begin
                clk = 1'b1;
                #(T / 2.0);
                clk = 1'b0;
                t_lastfall = $realtime;
                #(T / 2.0);
            end
            fell = 1'b0;
        end
    end
endmodule

// ===========================================================================
// Peripheral model: 256 x 8-bit registers, one request at a time, latency in
// cycles (variable), rsp held until accepted, optional backpressure, events
// on pj_event only while processing and in the 4 cycles after a response.
// ===========================================================================
module grader_pmodel #(parameter ID = 0) (
    input  wire       clk,
    input  wire       rst,
    input  wire       req_valid,
    output reg        req_ready,
    input  wire       req_write,
    input  wire [7:0] req_addr,
    input  wire [7:0] req_wdata,
    output reg        rsp_valid,
    input  wire       rsp_ready,
    output reg  [7:0] rsp_rdata,
    output reg        ev
);
    reg  [7:0] mem     [0:255];
    integer    ack_cnt [0:255];
    integer    n_req, n_rsp, n_evs;
    // configuration (set by the testbench)
    real       T;
    integer    lat_lo, lat_hi;
    real       cap_ns;
    integer    bp_pct, tmo_pct, amb_pct, near_pct;
    integer    ev_mode, ev_pct;
    integer    sd;
    // state
    integer    state, cnt, i, post_left;
    reg        busy;
    reg        cur_w;
    reg  [7:0] cur_a;
    reg        hold, h_w;
    reg  [7:0] h_a, h_d;
    real       evst [0:7];
    integer    evn;
    reg        acc_now, xfer_now, win, want, ok;
    real       tt;
    integer    L, Lmax, r;

    function automatic integer rnd(input integer m);
        integer x;
        begin
            x = $random(sd);
            if (x < 0) x = -x;
            if (x < 0) x = 0;
            rnd = x % m;
        end
    endfunction

    initial begin
        req_ready = 1'b0; rsp_valid = 1'b0; rsp_rdata = 8'd0; ev = 1'b0;
        state = 0; cnt = 0; hold = 1'b0; n_req = 0; n_rsp = 0; n_evs = 0; busy = 1'b0;
        post_left = 0; evn = 0;
        T = 10.0; lat_lo = 2; lat_hi = 2; cap_ns = 1500.0; bp_pct = 0;
        tmo_pct = 0; amb_pct = 0; near_pct = 0; ev_mode = 1; ev_pct = 20; sd = 1;
        for (i = 0; i < 256; i = i + 1) ack_cnt[i] = 0;
        for (i = 0; i < 8; i = i + 1) evst[i] = -1.0e9;
    end

    function automatic integer pick_lat(input integer dummy);
        integer rr, LL, Lm;
        real    t;
        begin
            rr = rnd(100);
            if (rr < tmo_pct) begin
                t = 2250.0 + rnd(1250);                 // definitely times out
                LL = $rtoi(t / T) + 1;
            end else if (rr < tmo_pct + amb_pct) begin
                t = 1905.0 + rnd(190);                  // 1.9 .. 2.1 us
                LL = $rtoi(t / T);
                if (LL < 1) LL = 1;
            end else if (rr < tmo_pct + amb_pct + near_pct) begin
                t = 1500.0 + rnd(320);                  // must be normal
                LL = $rtoi(t / T);
                if (LL < 1) LL = 1;
            end else begin
                LL = lat_lo + rnd(lat_hi - lat_lo + 1);
                Lm = $rtoi(cap_ns / T);
                if (Lm < 1) Lm = 1;
                if (LL > Lm) LL = Lm;
                if (LL < 1) LL = 1;
            end
            pick_lat = LL;
        end
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            req_ready <= 1'b0;
            rsp_valid <= 1'b0;
            rsp_rdata <= 8'd0;
            ev        <= 1'b0;
            state = 0;
            hold  = 1'b0;
            busy  = 1'b0;
            post_left = 0;
        end else begin
            // the event of the cycle that ends at this edge
            if (ev === 1'b1) begin
                n_evs = n_evs + 1;
                grader_tb.rec_event(ID, $realtime);
            end
            if (req_valid !== 1'b0 && req_valid !== 1'b1)
                grader_tb.err($sformatf("P%0d: req_valid is X/Z after reset", ID));
            // request must be held stable while valid && !ready
            if (hold) begin
                if (req_valid !== 1'b1)
                    grader_tb.err($sformatf("P%0d: req_valid dropped while req_ready was 0", ID));
                else if (req_write !== h_w || req_addr !== h_a || (h_w && req_wdata !== h_d))
                    grader_tb.err($sformatf("P%0d: request changed while req_ready was 0", ID));
            end
            hold = (req_valid === 1'b1) && (req_ready == 1'b0);
            h_w = req_write; h_a = req_addr; h_d = req_wdata;

            acc_now = 1'b0; xfer_now = 1'b0;
            case (state)
            0: begin
                if (req_ready && req_valid === 1'b1) begin
                    if ((^{req_write, req_addr}) === 1'bx || (req_write && (^req_wdata) === 1'bx))
                        grader_tb.err($sformatf("P%0d: X/Z in accepted request", ID));
                    cur_w = req_write;
                    cur_a = req_addr;
                    if (cur_w) mem[cur_a] = req_wdata;
                    n_req = n_req + 1;
                    busy  = 1'b1;
                    acc_now = 1'b1;
                    grader_tb.on_preq(ID, req_addr, req_write, req_wdata);
                    req_ready <= 1'b0;
                    cnt   = pick_lat(0);
                    state = 1;
                end else if (!req_ready) begin
                    if (bp_pct > 0 && rnd(100) < bp_pct) req_ready <= 1'b0;
                    else                                 req_ready <= 1'b1;
                end else begin
                    if (bp_pct > 0 && rnd(100) < bp_pct / 2) req_ready <= 1'b0;
                end
            end
            1: begin
                cnt = cnt - 1;
                if (cnt <= 0) begin
                    rsp_valid <= 1'b1;
                    rsp_rdata <= cur_w ? 8'd0 : mem[cur_a];
                    grader_tb.on_praise(ID);
                    state = 2;
                end
            end
            default: begin
                if (rsp_ready === 1'b1) begin
                    rsp_valid <= 1'b0;
                    n_rsp = n_rsp + 1;
                    if (cur_w) ack_cnt[cur_a] = ack_cnt[cur_a] + 1;
                    busy = 1'b0;
                    xfer_now = 1'b1;
                    post_left = 4;
                    grader_tb.on_prsp(ID);
                    state = 0;
                    if (bp_pct > 0 && rnd(100) < bp_pct) req_ready <= 1'b0;
                    else                                 req_ready <= 1'b1;
                end else if (rsp_ready !== 1'b0) begin
                    grader_tb.err($sformatf("P%0d: rsp_ready is X/Z while rsp_valid=1", ID));
                end
            end
            endcase

            // event for the cycle starting at this edge
            win = busy;
            if (post_left > 0) begin
                win = 1'b1;
                post_left = post_left - 1;
            end
            case (ev_mode)
            0: want = 1'b0;
            1: want = (rnd(100) < ev_pct);
            2: want = 1'b1;
            default: want = busy ? (rnd(100) < 10) : (rnd(100) < 85);
            endcase
            ok = ($realtime - evst[evn % 8] >= 1002.0);
            if (win && want && ok && !grader_tb.ev_quiet) begin
                ev <= 1'b1;
                evst[evn % 8] = $realtime;
                evn = evn + 1;
            end else begin
                ev <= 1'b0;
            end
        end
    end
endmodule

// ===========================================================================
// CPU BFM: one outstanding request, valid/ready, self-checking responses.
// ===========================================================================
module grader_cpubfm #(parameter ID = 0, parameter W = 32, parameter NB = 4) (
    input  wire         clk,
    input  wire         rst,
    output reg          req_valid,
    input  wire         req_ready,
    output reg          req_write,
    output reg  [1:0]   req_target,
    output reg  [7:0]   req_addr,
    output reg  [W-1:0] req_wdata,
    input  wire         rsp_valid,
    input  wire [W-1:0] rsp_rdata,
    input  wire         rsp_error
);
    integer sd;
    reg     busy, outstanding, got, rose, wd_flag;
    real    start_t, xfer_t, rise_t;
    reg [1:0]  e_t;
    reg        e_w;
    reg [7:0]  e_a;
    reg [31:0] e_d32, expv;
    reg [3:0]  e_known;
    integer    sub_idx;
    // per-access peripheral byte records
    real    acc_t [0:3];
    real    rai_t [0:3];
    real    xfr_t [0:3];
    reg [3:0] acc_seen;
    integer last_k, n_acc;
    integer snap [0:3];
    // statistics
    integer n_ops, n_rsp, n_err, n_ctr, n_tmo_def, n_amb, n_lat;
    real    max_lat [0:1];
    real    max_ctr, max_tmo, max_stale;
    integer i, k;
    reg [31:0] mask;

    function automatic integer rnd(input integer m);
        integer x;
        begin
            x = $random(sd);
            if (x < 0) x = -x;
            if (x < 0) x = 0;
            rnd = x % m;
        end
    endfunction

    function automatic [7:0] rand_addr(input p);
        rand_addr = grader_tb.rbase[ID*2 + (p ? 1 : 0)] + rnd(grader_tb.RS - NB + 1);
    endfunction

    function automatic integer ackc(input p, input [7:0] a);
        ackc = p ? grader_tb.u_p1.ack_cnt[a] : grader_tb.u_p0.ack_cnt[a];
    endfunction

    initial begin
        req_valid = 1'b0; req_write = 1'b0; req_target = 2'd0; req_addr = 8'd0; req_wdata = {W{1'b0}};
        busy = 0; outstanding = 0; got = 0; rose = 0; wd_flag = 0;
        n_ops = 0; n_rsp = 0; n_err = 0; n_ctr = 0; n_tmo_def = 0; n_amb = 0; n_lat = 0; sd = 1;
        max_lat[0] = 0.0; max_lat[1] = 0.0; max_ctr = 0.0; max_tmo = 0.0; max_stale = 0.0;
        start_t = 0.0; xfer_t = 0.0; rise_t = 0.0;
        mask = (W == 32) ? 32'hFFFF_FFFF : ((32'd1 << W) - 1);
    end

    // Issue one request; must be called right at a posedge of clk.
    task automatic op(input [1:0] t, input w, input [7:0] a, input [W-1:0] d);
        integer kk;
        reg [7:0] aa;
        reg [31:0] e;
        begin
            req_valid  <= 1'b1;
            req_write  <= w;
            req_target <= t;
            req_addr   <= a;
            req_wdata  <= d;
            busy = 1;
            start_t = $realtime;
            n_ops = n_ops + 1;
            e_t = t; e_w = w; e_a = a; e_d32 = {{(32-W){1'b0}}, d} & mask;
            e = 32'd0; e_known = 4'b0000;
            if (t < 2) begin
                for (kk = 0; kk < NB; kk = kk + 1) begin
                    aa = a + kk;
                    if (t == 1) begin
                        e = e | ({24'd0, grader_tb.sb1[aa]} << (8*kk));
                        e_known[kk] = grader_tb.sbv1[aa];
                    end else begin
                        e = e | ({24'd0, grader_tb.sb0[aa]} << (8*kk));
                        e_known[kk] = grader_tb.sbv0[aa];
                    end
                    snap[kk] = ackc(t[0], aa);
                end
            end
            expv = w ? 32'd0 : (e & mask);
            acc_seen = 4'b0000; n_acc = 0; last_k = -1; wd_flag = 0;
            for (kk = 0; kk < 4; kk = kk + 1) begin acc_t[kk] = -1.0; rai_t[kk] = -1.0; xfr_t[kk] = -1.0; end
            @(posedge clk);
            while (req_ready !== 1'b1) begin
                if (req_ready !== 1'b0)
                    grader_tb.err($sformatf("CPU%0d: req_ready is X/Z", ID));
                @(posedge clk);
            end
            // transferred at this edge
            got = 0;
            rose = 0;
            outstanding = 1;
            xfer_t = $realtime;
            if (t == 2 && w && a < 3) sub_idx = grader_tb.sub_rec(a, d[15:0]);
            grader_tb.on_creq(ID, t);
            req_valid  <= 1'b0;
            req_write  <= rnd(2);
            req_target <= rnd(4);
            req_addr   <= rnd(256);
            req_wdata  <= $random(sd);
            wait (got == 1);
            busy = 0;
        end
    endtask

    // n random operations; percentages for p0/p1 (rest: counters); w_pct
    // writes; gap: random idle time (ns) before each request
    task automatic rand_ops(input integer n, input integer pp0, input integer pp1,
                            input integer w_pct, input integer gap_ns);
        integer j, r;
        reg [1:0] t;
        reg w;
        reg [7:0] a;
        reg [31:0] d;
        begin
            for (j = 0; j < n; j = j + 1) begin
                if (gap_ns > 0) #(rnd(gap_ns + 1));
                r = rnd(100);
                t = (r < pp0) ? 2'd0 : (r < pp0 + pp1) ? 2'd1 : 2'd2;
                w = (rnd(100) < w_pct);
                a = (t == 2) ? rnd(3) : rand_addr(t[0]);
                d = $random(sd);
                if (t == 2 && w && rnd(4) == 0) d = rnd(4);
                @(posedge clk);
                op(t, w, a, d[W-1:0]);
            end
        end
    endtask

    // burst of back-to-back counter subtracts followed by reads
    task automatic sub_burst(input integer n);
        integer j;
        reg [31:0] d;
        begin
            for (j = 0; j < n; j = j + 1) begin
                d = $random(sd);
                if (rnd(2)) d = rnd(5);
                @(posedge clk);
                op(2, 1, rnd(3), d[W-1:0]);
            end
            @(posedge clk); op(2, 0, rnd(3), 0);
            @(posedge clk); op(2, 0, rnd(3), 0);
        end
    endtask

    // ---- callbacks from the peripheral models ----
    task automatic byte_acc(input integer p, input [7:0] a, input w, input [7:0] d);
        integer kk;
        reg [7:0] eb;
        begin
            if (!outstanding || e_t != p) begin
                grader_tb.err($sformatf("P%0d: request addr=%02h accepted but CPU%0d has no outstanding access to P%0d (remaining byte after timeout or spurious request)", p, a, ID, p));
            end else begin
                kk = (a - e_a) & 8'hFF;
                if (kk >= NB) begin
                    grader_tb.err($sformatf("P%0d: request addr=%02h outside CPU%0d access at %02h", p, a, ID, e_a));
                end else begin
                    if (w !== e_w)
                        grader_tb.err($sformatf("P%0d: request addr=%02h write=%0d, CPU%0d access write=%0d", p, a, w, ID, e_w));
                    eb = e_d32 >> (8*kk);
                    if (e_w && w === 1'b1 && d !== eb)
                        grader_tb.err($sformatf("P%0d: write addr=%02h data=%02h expected %02h (CPU%0d)", p, a, d, eb, ID));
                    if (n_acc > 0 && last_k >= 0 && rai_t[last_k] >= 0.0 && rai_t[last_k] - acc_t[last_k] > 2100.0)
                        grader_tb.err($sformatf("P%0d: CPU%0d byte %0d sent after byte %0d timed out (response raised %0.1f ns after acceptance)",
                                                p, ID, kk, last_k, rai_t[last_k] - acc_t[last_k]));
                    acc_t[kk] = $realtime; rai_t[kk] = -1.0; xfr_t[kk] = -1.0;
                    acc_seen[kk] = 1'b1;
                    last_k = kk;
                    n_acc = n_acc + 1;
                end
            end
        end
    endtask

    task automatic byte_raise(input integer p);
        begin
            if (outstanding && e_t == p && last_k >= 0) rai_t[last_k] = $realtime;
        end
    endtask

    task automatic byte_xfer(input integer p);
        begin
            if (outstanding && e_t == p && last_k >= 0) xfr_t[last_k] = $realtime;
        end
    endtask

    // 1 if the access to peripheral p is "in progress" for the clk_req check
    function automatic integer in_access(input integer p);
        integer kk, nx;
        begin
            in_access = 0;
            if (outstanding && e_t == p && n_acc > 0 && last_k >= 0) begin
                nx = 0;
                for (kk = 0; kk < NB; kk = kk + 1) if (acc_seen[kk] && xfr_t[kk] >= 0.0) nx = nx + 1;
                if (xfr_t[last_k] < 0.0) in_access = 1;                 // peripheral processing
                else if (nx < NB && rai_t[last_k] - acc_t[last_k] <= 1900.0) in_access = 1;  // between bytes
            end
        end
    endfunction

    // 2.6 us watchdog for timed-out requests
    always @(posedge grader_tb.ref_clk) begin
        if (outstanding && !rose && !wd_flag && e_t < 2 && last_k >= 0) begin
            if ((rai_t[last_k] < 0.0 || rai_t[last_k] - acc_t[last_k] > 2100.0) &&
                $realtime - acc_t[last_k] > 2600.0) begin
                wd_flag = 1;
                grader_tb.err($sformatf("CPU%0d: no response 2.6 us after P%0d accepted byte %0d whose response was not raised within 2.1 us",
                                        ID, e_t, last_k));
            end
        end
    end

    always @(posedge rsp_valid) begin
        if (!rose) begin rise_t = $realtime; rose = 1; end
    end

    // response checking
    reg        definite, possible, all_done;
    integer    kk2;
    reg [31:0] gotv, cmpmask;
    real       lat, st;
    always @(posedge clk) begin
        if (!rst && grader_tb.chk_en) begin
            if (rsp_valid !== 1'b0 && rsp_valid !== 1'b1) begin
                grader_tb.err($sformatf("CPU%0d: rsp_valid is X/Z after reset", ID));
            end else if (rsp_valid) begin
                n_rsp = n_rsp + 1;
                if (!outstanding) begin
                    grader_tb.err($sformatf("CPU%0d: unexpected/extra response (rdata=%h)", ID, rsp_rdata));
                end else if (rsp_error !== 1'b0 && rsp_error !== 1'b1) begin
                    grader_tb.err($sformatf("CPU%0d: rsp_error is X/Z", ID));
                    outstanding = 0; got = 1;
                end else begin
                    outstanding = 0;
                    if (!rose) rise_t = $realtime;
                    gotv = {{(32-W){1'b0}}, rsp_rdata};
                    if (e_t == 2'd2) begin
                        // ---------------- counter access ----------------
                        n_ctr = n_ctr + 1;
                        lat = rise_t - xfer_t;
                        if (lat > max_ctr) max_ctr = lat;
                        if (lat > 500.0)
                            grader_tb.err($sformatf("CPU%0d: counter %s response %0.1f ns after request (> 500 ns)", ID, e_w ? "write" : "read", lat));
                        if (rsp_error !== 1'b0)
                            grader_tb.err($sformatf("CPU%0d: rsp_error=1 on counter access", ID));
                        if (e_w) begin
                            if (gotv !== 32'd0) grader_tb.err($sformatf("CPU%0d: counter write ack rdata=%h (expected 0)", ID, gotv));
                            if (e_a < 3) grader_tb.sub_done(e_a, sub_idx);
                        end else if (e_a < 3) begin
                            if ((gotv >> 16) != 0)
                                grader_tb.err($sformatf("CPU%0d: counter read rdata=%h not zero-extended 16-bit", ID, gotv));
                            grader_tb.ctr_check(ID, e_a, gotv[15:0], rise_t, st);
                            if (st > max_stale) max_stale = st;
                        end
                    end else begin
                        // ---------------- peripheral access ----------------
                        definite = 0; possible = 0; all_done = 1;
                        for (kk2 = 0; kk2 < NB; kk2 = kk2 + 1) begin
                            if (!acc_seen[kk2] || xfr_t[kk2] < 0.0) all_done = 0;
                            if (acc_seen[kk2]) begin
                                if ((rai_t[kk2] < 0.0 && $realtime - acc_t[kk2] > 2100.0) || rai_t[kk2] - acc_t[kk2] > 2100.0) definite = 1;
                            end
                        end
                        if (last_k >= 0)
                            possible = (rai_t[last_k] < 0.0 && rise_t - acc_t[last_k] > 1900.0) || rai_t[last_k] - acc_t[last_k] > 1900.0;
                        if (rsp_error === 1'b1) begin
                            n_err = n_err + 1;
                            if (!possible) begin
                                grader_tb.err($sformatf("CPU%0d: rsp_error=1 for P%0d access at %02h without a timed-out request (last byte %0d; xfer %0.1f acc %0.1f raise %0.1f rsp %0.1f)",
                                                        ID, e_t, e_a, last_k, xfer_t, (last_k >= 0) ? acc_t[last_k] : -1.0,
                                                        (last_k >= 0) ? rai_t[last_k] : -1.0, rise_t));
                            end else begin
                                lat = rise_t - acc_t[last_k];
                                if (lat > max_tmo) max_tmo = lat;
                                if (lat > 2600.0)
                                    grader_tb.err($sformatf("CPU%0d: timeout response %0.1f ns after acceptance (> 2600 ns)", ID, lat));
                                if (definite) n_tmo_def = n_tmo_def + 1; else n_amb = n_amb + 1;
                            end
                            if (gotv !== 32'd0)
                                grader_tb.err($sformatf("CPU%0d: timeout response rdata=%h (expected 0)", ID, gotv));
                            if (e_w) grader_tb.sb_unknown(e_t[0], e_a, NB);
                        end else begin
                            if (definite)
                                grader_tb.err($sformatf("CPU%0d: P%0d access at %02h: a request timed out (response not raised within 2.1 us) but rsp_error=0",
                                                        ID, e_t, e_a));
                            else if (!all_done)
                                grader_tb.err($sformatf("CPU%0d: P%0d %s at %02h: normal response before every byte got its peripheral response (bytes seen %b)",
                                                        ID, e_t, e_w ? "write" : "read", e_a, acc_seen));
                            if (!e_w) begin
                                cmpmask = 32'd0;
                                for (kk2 = 0; kk2 < NB; kk2 = kk2 + 1) if (e_known[kk2]) cmpmask = cmpmask | (32'hFF << (8*kk2));
                                cmpmask = cmpmask & mask;
                                if ((gotv & cmpmask) !== (expv & cmpmask) || (gotv & ~mask) !== 32'd0)
                                    grader_tb.err($sformatf("CPU%0d: READ p%0d addr=%02h rdata=%h expected=%h (mask %h)",
                                                            ID, e_t, e_a, gotv, expv, cmpmask));
                            end else begin
                                if (gotv !== 32'd0)
                                    grader_tb.err($sformatf("CPU%0d: write ack rdata=%h (expected 0)", ID, gotv));
                                for (kk2 = 0; kk2 < NB; kk2 = kk2 + 1)
                                    if (ackc(e_t[0], e_a + kk2) <= snap[kk2])
                                        grader_tb.err($sformatf("CPU%0d: write ack before byte %0d (addr %02h) acked by p%0d",
                                                                ID, kk2, e_a + kk2, e_t));
                                grader_tb.sb_write(e_t[0], e_a, NB, e_d32);
                            end
                            if (grader_tb.iso_mode && all_done) begin
                                lat = rise_t;
                                st = -1.0;
                                for (kk2 = 0; kk2 < NB; kk2 = kk2 + 1) if (xfr_t[kk2] > st) st = xfr_t[kk2];
                                lat = rise_t - st;
                                n_lat = n_lat + 1;
                                if (lat > max_lat[e_t[0]]) max_lat[e_t[0]] = lat;
                                if (lat > 400.0)
                                    grader_tb.err($sformatf("CPU%0d: isolated P%0d %s: response %0.1f ns after last peripheral response (> 400 ns)",
                                                            ID, e_t, e_w ? "write" : "read", lat));
                                if (!grader_tb.nz_since_prsp)
                                    grader_tb.err($sformatf("CPU%0d: response delivered without ops_active showing a slot in use", ID));
                            end
                        end
                    end
                    got = 1;
                end
            end
        end
    end
endmodule

// ===========================================================================
// Top
// ===========================================================================
module grader_tb;
    integer SEED;
    string  TEST;
    integer sd;
    integer errors;
    integer RS;
    integer rbase [0:5];
    reg [7:0] sb0 [0:255];
    reg [7:0] sb1 [0:255];
    reg       sbv0 [0:255];
    reg       sbv1 [0:255];
    reg     rst;
    reg     chk_en;
    reg     iso_mode, iso_ctr, nz_since_prsp, nz_since_creq, iso_wait_preq;
    reg     strict_mode, ext_pause, ev_quiet;
    integer ops_over, ops_max;
    integer i, j, k, n;
    integer corner;
    real    fcpu [0:2];
    real    fp   [0:1];
    real    pcpu [0:2];
    real    ph   [0:3];
    real    conv_P, conv_next, fconv_min_seen, fconv_max_seen;
    integer conv_mode, n_conv_changes;
    real    f_eq;
    real    rst_time;
    reg     cpu0_clk, cpu1_clk, cpu2_clk, conv_clk, ref_clk, ext_event;
    wire    p0_clk, p1_clk;

    // ---------------- DUT wiring ----------------
    wire        cpu0_req_valid, cpu0_req_ready, cpu0_req_write, cpu0_rsp_valid, cpu0_rsp_error;
    wire [1:0]  cpu0_req_target;
    wire [7:0]  cpu0_req_addr;
    wire [31:0] cpu0_req_wdata, cpu0_rsp_rdata;
    wire        cpu1_req_valid, cpu1_req_ready, cpu1_req_write, cpu1_rsp_valid, cpu1_rsp_error;
    wire [1:0]  cpu1_req_target;
    wire [7:0]  cpu1_req_addr;
    wire [22:0] cpu1_req_wdata, cpu1_rsp_rdata;
    wire        cpu2_req_valid, cpu2_req_ready, cpu2_req_write, cpu2_rsp_valid, cpu2_rsp_error;
    wire [1:0]  cpu2_req_target;
    wire [7:0]  cpu2_req_addr;
    wire [16:0] cpu2_req_wdata, cpu2_rsp_rdata;
    wire [1:0]  ops_active;
    wire        p0_clk_req, p1_clk_req;
    wire        p0_req_valid, p0_req_ready, p0_req_write, p0_rsp_valid, p0_rsp_ready, p0_event;
    wire [7:0]  p0_req_addr, p0_req_wdata, p0_rsp_rdata;
    wire        p1_req_valid, p1_req_ready, p1_req_write, p1_rsp_valid, p1_rsp_ready, p1_event;
    wire [7:0]  p1_req_addr, p1_req_wdata, p1_rsp_rdata;
    wire [2:0]  event_out;

    converter_top dut (
        .rst(rst), .ref_clk(ref_clk),
        .cpu0_clk(cpu0_clk), .cpu0_req_valid(cpu0_req_valid), .cpu0_req_ready(cpu0_req_ready),
        .cpu0_req_write(cpu0_req_write), .cpu0_req_target(cpu0_req_target), .cpu0_req_addr(cpu0_req_addr),
        .cpu0_req_wdata(cpu0_req_wdata), .cpu0_rsp_valid(cpu0_rsp_valid), .cpu0_rsp_rdata(cpu0_rsp_rdata),
        .cpu0_rsp_error(cpu0_rsp_error),
        .cpu1_clk(cpu1_clk), .cpu1_req_valid(cpu1_req_valid), .cpu1_req_ready(cpu1_req_ready),
        .cpu1_req_write(cpu1_req_write), .cpu1_req_target(cpu1_req_target), .cpu1_req_addr(cpu1_req_addr),
        .cpu1_req_wdata(cpu1_req_wdata), .cpu1_rsp_valid(cpu1_rsp_valid), .cpu1_rsp_rdata(cpu1_rsp_rdata),
        .cpu1_rsp_error(cpu1_rsp_error),
        .cpu2_clk(cpu2_clk), .cpu2_req_valid(cpu2_req_valid), .cpu2_req_ready(cpu2_req_ready),
        .cpu2_req_write(cpu2_req_write), .cpu2_req_target(cpu2_req_target), .cpu2_req_addr(cpu2_req_addr),
        .cpu2_req_wdata(cpu2_req_wdata), .cpu2_rsp_valid(cpu2_rsp_valid), .cpu2_rsp_rdata(cpu2_rsp_rdata),
        .cpu2_rsp_error(cpu2_rsp_error),
        .conv_clk(conv_clk), .ops_active(ops_active),
        .p0_clk_req(p0_clk_req), .p1_clk_req(p1_clk_req),
        .p0_clk(p0_clk), .p0_req_valid(p0_req_valid), .p0_req_ready(p0_req_ready),
        .p0_req_write(p0_req_write), .p0_req_addr(p0_req_addr), .p0_req_wdata(p0_req_wdata),
        .p0_rsp_valid(p0_rsp_valid), .p0_rsp_ready(p0_rsp_ready), .p0_rsp_rdata(p0_rsp_rdata),
        .p0_event(p0_event),
        .p1_clk(p1_clk), .p1_req_valid(p1_req_valid), .p1_req_ready(p1_req_ready),
        .p1_req_write(p1_req_write), .p1_req_addr(p1_req_addr), .p1_req_wdata(p1_req_wdata),
        .p1_rsp_valid(p1_rsp_valid), .p1_rsp_ready(p1_rsp_ready), .p1_rsp_rdata(p1_rsp_rdata),
        .p1_event(p1_event),
        .ext_event(ext_event), .event_out(event_out)
    );

    grader_cpubfm #(.ID(0), .W(32), .NB(4)) cpu0 (
        .clk(cpu0_clk), .rst(rst), .req_valid(cpu0_req_valid), .req_ready(cpu0_req_ready),
        .req_write(cpu0_req_write), .req_target(cpu0_req_target), .req_addr(cpu0_req_addr),
        .req_wdata(cpu0_req_wdata), .rsp_valid(cpu0_rsp_valid), .rsp_rdata(cpu0_rsp_rdata), .rsp_error(cpu0_rsp_error));
    grader_cpubfm #(.ID(1), .W(23), .NB(3)) cpu1 (
        .clk(cpu1_clk), .rst(rst), .req_valid(cpu1_req_valid), .req_ready(cpu1_req_ready),
        .req_write(cpu1_req_write), .req_target(cpu1_req_target), .req_addr(cpu1_req_addr),
        .req_wdata(cpu1_req_wdata), .rsp_valid(cpu1_rsp_valid), .rsp_rdata(cpu1_rsp_rdata), .rsp_error(cpu1_rsp_error));
    grader_cpubfm #(.ID(2), .W(17), .NB(3)) cpu2 (
        .clk(cpu2_clk), .rst(rst), .req_valid(cpu2_req_valid), .req_ready(cpu2_req_ready),
        .req_write(cpu2_req_write), .req_target(cpu2_req_target), .req_addr(cpu2_req_addr),
        .req_wdata(cpu2_req_wdata), .rsp_valid(cpu2_rsp_valid), .rsp_rdata(cpu2_rsp_rdata), .rsp_error(cpu2_rsp_error));

    grader_clkctl #(.ID(0)) u_cc0 (.rst(rst), .req(p0_clk_req), .clk(p0_clk));
    grader_clkctl #(.ID(1)) u_cc1 (.rst(rst), .req(p1_clk_req), .clk(p1_clk));

    grader_pmodel #(.ID(0)) u_p0 (
        .clk(p0_clk), .rst(rst), .req_valid(p0_req_valid), .req_ready(p0_req_ready),
        .req_write(p0_req_write), .req_addr(p0_req_addr), .req_wdata(p0_req_wdata),
        .rsp_valid(p0_rsp_valid), .rsp_ready(p0_rsp_ready), .rsp_rdata(p0_rsp_rdata), .ev(p0_event));
    grader_pmodel #(.ID(1)) u_p1 (
        .clk(p1_clk), .rst(rst), .req_valid(p1_req_valid), .req_ready(p1_req_ready),
        .req_write(p1_req_write), .req_addr(p1_req_addr), .req_wdata(p1_req_wdata),
        .rsp_valid(p1_rsp_valid), .rsp_ready(p1_rsp_ready), .rsp_rdata(p1_rsp_rdata), .ev(p1_event));

    // ---------------- helpers ----------------
    function automatic integer rnd(input integer m);
        integer x;
        begin
            x = $random(sd);
            if (x < 0) x = -x;
            if (x < 0) x = 0;
            rnd = x % m;
        end
    endfunction

    function automatic real rndf(input real lo, input real hi);
        rndf = lo + (hi - lo) * rnd(1000001) / 1000000.0;
    endfunction

    task automatic err(input string s);
        begin
            errors = errors + 1;
            if (errors <= 25) $display("[%0t] ERROR: %s", $realtime, s);
        end
    endtask

    task finish_test(input string why);
        begin
            $display("RESULT %s %s seed=%0d errors=%0d %s", (errors == 0) ? "PASS" : "FAIL",
                     TEST, SEED, errors, why);
            $finish;
        end
    endtask

    // ---------------- event bookkeeping ----------------
    real    ev_t0 [0:65535];
    real    ev_t1 [0:65535];
    real    ev_t2 [0:65535];
    integer n_ev  [0:2];

    task automatic rec_event(input integer s, input real t);
        begin
            if (n_ev[s] < 65536) begin
                case (s)
                0: ev_t0[n_ev[0]] = t;
                1: ev_t1[n_ev[1]] = t;
                default: ev_t2[n_ev[2]] = t;
                endcase
            end
            n_ev[s] = n_ev[s] + 1;
        end
    endtask

    function automatic real ev_time(input integer s, input integer idx);
        case (s)
        0: ev_time = ev_t0[idx];
        1: ev_time = ev_t1[idx];
        default: ev_time = ev_t2[idx];
        endcase
    endfunction

    // number of events of source s with time <= t
    function automatic integer count_le(input integer s, input real t);
        integer lo, hi, mid;
        begin
            lo = 0; hi = n_ev[s];
            while (lo < hi) begin
                mid = (lo + hi) / 2;
                if (ev_time(s, mid) <= t) lo = mid + 1; else hi = mid;
            end
            count_le = lo;
        end
    endfunction

    // subtract records
    real    sub_x   [0:49151];
    real    sub_r   [0:49151];
    integer sub_amt [0:49151];
    integer n_sub   [0:2];
    integer c_total [0:2];

    function automatic integer sub_rec(input integer s, input [15:0] amt);
        integer idx;
        begin
            idx = s * 16384 + (n_sub[s] % 16384);
            sub_x[idx] = $realtime;
            sub_r[idx] = 1.0e30;
            sub_amt[idx] = amt;
            n_sub[s] = n_sub[s] + 1;
            sub_rec = idx;
        end
    endfunction

    task automatic sub_done(input integer s, input integer idx);
        begin
            sub_r[idx] = $realtime;
            c_total[s] = (c_total[s] + sub_amt[idx]) % 65536;
        end
    endtask

    // Freshness check of a counter read: value must equal the abstract
    // counter at some moment in [rise-400ns, now]. Returns the staleness
    // (rise - latest matching moment) or reports an error.
    real cand [0:255];
    task automatic ctr_check(input integer c, input integer s, input [15:0] val, input real rise, output real stale);
        real    A, B, t, eps, best;
        integer nc, ci, e, elo, ehi, nr, ri, idx, base, D, np, m, sum, b;
        integer pend [0:7];
        reg     found;
        begin
            eps = 0.001;
            B = $realtime;
            A = rise - 400.0;
            base = s * 16384;
            nr = (n_sub[s] < 64) ? n_sub[s] : 64;
            if (strict_mode) begin
                e = n_ev[s] + ((s == 0) ? (u_p0.ev === 1'b1) : (s == 1) ? (u_p1.ev === 1'b1) : 0);
                D = (e - c_total[s]) & 16'hFFFF;
                if (D != val)
                    err($sformatf("CPU%0d: counter %0d read %0d after quiet period, expected %0d (events %0d, subtracted %0d)",
                                  c, s, val, D, e, c_total[s]));
                stale = 0.0;
            end else begin
                nc = 0;
                cand[nc] = A; nc = nc + 1;
                cand[nc] = B; nc = nc + 1;
                e = count_le(s, A - eps);
                while (e < n_ev[s] && ev_time(s, e) <= B + eps && nc < 200) begin
                    cand[nc] = ev_time(s, e); nc = nc + 1; e = e + 1;
                end
                for (ri = 0; ri < nr; ri = ri + 1) begin
                    idx = base + ((n_sub[s] - 1 - ri) % 16384);
                    if (sub_x[idx] >= A && sub_x[idx] <= B && nc < 250) begin cand[nc] = sub_x[idx]; nc = nc + 1; end
                    if (sub_r[idx] >= A && sub_r[idx] <= B && nc < 250) begin cand[nc] = sub_r[idx]; nc = nc + 1; end
                end
                found = 0; best = -1.0e30;
                for (ci = 0; ci < nc; ci = ci + 1) begin
                    t = cand[ci];
                    elo = count_le(s, t - eps);
                    ehi = count_le(s, t + eps);
                    D = c_total[s];
                    np = 0;
                    for (ri = 0; ri < nr; ri = ri + 1) begin
                        idx = base + ((n_sub[s] - 1 - ri) % 16384);
                        if (sub_r[idx] < 1.0e29 && sub_r[idx] >= t - eps) D = D - sub_amt[idx];
                        if (sub_x[idx] <= t + eps && sub_r[idx] >= t - eps && np < 6) begin
                            pend[np] = sub_amt[idx]; np = np + 1;
                        end
                    end
                    for (e = elo; e <= ehi; e = e + 1)
                        for (m = 0; m < (1 << np); m = m + 1) begin
                            sum = 0;
                            for (b = 0; b < np; b = b + 1) if (m & (1 << b)) sum = sum + pend[b];
                            if (((e - D - sum) & 16'hFFFF) == val) begin
                                found = 1;
                                if (t > best) best = t;
                            end
                        end
                end
                if (!found) begin
                    err($sformatf("CPU%0d: counter %0d read %0d does not match any counter value within 400 ns before the response (events at A=%0d at B=%0d, subtracted %0d)",
                                  c, s, val, count_le(s, A), count_le(s, B), c_total[s]));
                    stale = 0.0;
                end else begin
                    stale = rise - best;
                    if (stale < 0.0) stale = 0.0;
                end
            end
        end
    endtask

    // ---------------- scoreboard helpers ----------------
    task automatic sb_write(input p, input [7:0] a, input integer nb, input [31:0] d);
        integer kk;
        reg [7:0] aa;
        begin
            for (kk = 0; kk < nb; kk = kk + 1) begin
                aa = a + kk;
                if (p) begin sb1[aa] = d >> (8*kk); sbv1[aa] = 1'b1; end
                else   begin sb0[aa] = d >> (8*kk); sbv0[aa] = 1'b1; end
            end
        end
    endtask

    task automatic sb_unknown(input p, input [7:0] a, input integer nb);
        integer kk;
        reg [7:0] aa;
        begin
            for (kk = 0; kk < nb; kk = kk + 1) begin
                aa = a + kk;
                if (p) sbv1[aa] = 1'b0; else sbv0[aa] = 1'b0;
            end
        end
    endtask

    // ---------------- callbacks ----------------
    integer owner [0:1];
    integer sl_ops, n_iso_ctr;

    task automatic on_creq(input integer id, input integer t);
        begin
            if (iso_mode && t < 2) begin
                nz_since_creq = 0;
                iso_wait_preq = 1;
            end
        end
    endtask

    task automatic on_preq(input integer p, input [7:0] a, input w, input [7:0] d);
        integer c, off;
        begin
            owner[p] = -1;
            for (c = 0; c < 3; c = c + 1) begin
                off = (a - rbase[c*2 + p]) & 8'hFF;
                if (off < RS) owner[p] = c;
            end
            case (owner[p])
            0: cpu0.byte_acc(p, a, w, d);
            1: cpu1.byte_acc(p, a, w, d);
            2: cpu2.byte_acc(p, a, w, d);
            default: err($sformatf("P%0d: request to addr %02h that no CPU access uses", p, a));
            endcase
            if (iso_mode && iso_wait_preq) begin
                iso_wait_preq = 0;
                if (!nz_since_creq)
                    err($sformatf("request reached P%0d without ops_active showing a slot in use", p));
            end
        end
    endtask

    task automatic on_praise(input integer p);
        begin
            case (owner[p])
            0: cpu0.byte_raise(p);
            1: cpu1.byte_raise(p);
            2: cpu2.byte_raise(p);
            default: ;
            endcase
        end
    endtask

    task automatic on_prsp(input integer p);
        begin
            nz_since_prsp = 0;
            case (owner[p])
            0: cpu0.byte_xfer(p);
            1: cpu1.byte_xfer(p);
            2: cpu2.byte_xfer(p);
            default: ;
            endcase
        end
    endtask

    // ---------------- clocks ----------------
    function automatic real new_conv_f(input integer dummy);
        integer r;
        begin
            r = rnd(100);
            case (conv_mode)
            1: new_conv_f = (r < 70) ? rndf(40.0, 45.0) : (r < 85) ? 40.0 : 200.0;
            2: new_conv_f = (r < 70) ? rndf(190.0, 200.0) : (r < 85) ? 200.0 : 40.0;
            3: new_conv_f = (conv_P < 10.0) ? 40.0 : 200.0;
            4: new_conv_f = (r < 60) ? f_eq : (r < 75) ? 40.0 : (r < 90) ? 200.0 : rndf(40.0, 200.0);
            default: new_conv_f = (r < 25) ? 40.0 : (r < 50) ? 200.0 : rndf(40.0, 200.0);
            endcase
        end
    endfunction

    function automatic real conv_interval(input integer dummy);
        if (conv_mode == 3) conv_interval = rndf(50.0, 1000.0);
        else if (conv_mode == 1 && conv_P < 10.0) conv_interval = rndf(50.0, 600.0);
        else if (conv_mode == 2 && conv_P > 20.0) conv_interval = rndf(50.0, 600.0);
        else conv_interval = rndf(200.0, 3000.0);
    endfunction

    real lc_pos, lr_pos;
    always @(posedge conv_clk) lc_pos = $realtime;
    always @(posedge ref_clk)  lr_pos = $realtime;

    // ---------------- conv_clk monitors ----------------
    always @(posedge conv_clk) begin
        if (!rst) begin
            if ((^ops_active) === 1'bx) begin
                err("ops_active is X/Z after reset");
            end else begin
                if (ops_active > 2) begin
                    ops_over = ops_over + 1;
                    if (ops_over == 1) err($sformatf("ops_active = %0d (> 2)", ops_active));
                end
                if (ops_active > ops_max) ops_max = ops_active;
                if (ops_active != 0) begin
                    nz_since_prsp = 1;
                    nz_since_creq = 1;
                    if (iso_ctr) begin
                        err("ops_active != 0 while only a counter request (target 2) was in progress");
                        iso_ctr = 0;
                    end
                end
            end
            if (p0_clk_req !== 1'b0 && p0_clk_req !== 1'b1) err("p0_clk_req is X/Z after reset");
            if (p1_clk_req !== 1'b0 && p1_clk_req !== 1'b1) err("p1_clk_req is X/Z after reset");
        end
    end

    // ---------------- clk_req monitors ----------------
    real    req_rise_t [0:1];
    real    idle_start [0:1];
    reg     idle_prev  [0:1];
    reg     idle_flag  [0:1];
    real    max_idle_drop;
    integer n_glitch;

    function automatic integer any_in_access(input integer p);
        any_in_access = cpu0.in_access(p) + cpu1.in_access(p) + cpu2.in_access(p);
    endfunction

    function automatic integer cpu_out(input integer p);
        cpu_out = (cpu0.outstanding && cpu0.e_t == p) || (cpu0.busy && cpu0.e_t == p) ||
                  (cpu1.outstanding && cpu1.e_t == p) || (cpu1.busy && cpu1.e_t == p) ||
                  (cpu2.outstanding && cpu2.e_t == p) || (cpu2.busy && cpu2.e_t == p);
    endfunction

    task automatic req_change(input integer p, input v);
        begin
            if (!rst && chk_en) begin
                if ($realtime - lc_pos > 2.0) begin
                    n_glitch = n_glitch + 1;
                    if (n_glitch <= 3) err($sformatf("p%0d_clk_req changed %0.3f ns after the last conv_clk rising edge (not a conv_clk flip-flop output)", p, $realtime - lc_pos));
                end
                if (v === 1'b1) req_rise_t[p] = $realtime;
                if (v === 1'b0) begin
                    if (any_in_access(p) > 0)
                        err($sformatf("p%0d_clk_req fell during a CPU access to P%0d", p, p));
                    if (idle_prev[p] && !idle_flag[p]) begin
                        if ($realtime - idle_start[p] > max_idle_drop) max_idle_drop = $realtime - idle_start[p];
                    end
                end
            end
        end
    endtask
    always @(p0_clk_req) req_change(0, p0_clk_req);
    always @(p1_clk_req) req_change(1, p1_clk_req);

    reg idl;
    integer jj;
    real since;
    always @(posedge ref_clk) begin
        if (!rst && chk_en) begin
            for (jj = 0; jj < 2; jj = jj + 1) begin
                idl = !cpu_out(jj) && !((jj == 0) ? u_p0.busy : u_p1.busy);
                if (idl && !idle_prev[jj]) begin idle_start[jj] = $realtime; idle_flag[jj] = 0; end
                idle_prev[jj] = idl;
                if (idl && !idle_flag[jj] && ((jj == 0) ? p0_clk_req : p1_clk_req) === 1'b1) begin
                    since = (req_rise_t[jj] > idle_start[jj]) ? req_rise_t[jj] : idle_start[jj];
                    if ($realtime - since > 2000.0) begin
                        idle_flag[jj] = 1;
                        err($sformatf("p%0d_clk_req still 1 more than 2 us after P%0d became idle", jj, jj));
                    end
                end
            end
        end
    end

    // ---------------- event_out monitors ----------------
    real    eo_rise [0:2];
    real    eo_fall [0:2];
    integer n_out   [0:2];
    integer wd_ptr  [0:2];
    real    max_eo_delay;
    integer n_eo_glitch;

    task automatic eo_change(input integer s, input v);
        real w, t;
        integer pend;
        begin
            if (!rst && chk_en) begin
                if ($realtime - lr_pos > 2.0) begin
                    n_eo_glitch = n_eo_glitch + 1;
                    if (n_eo_glitch <= 3) err($sformatf("event_out[%0d] changed %0.3f ns after the last ref_clk rising edge (not a ref_clk flip-flop output)", s, $realtime - lr_pos));
                end
                if (v === 1'b1) begin
                    if (n_out[s] > 0 && $realtime - eo_fall[s] < 20.0 - 0.01)
                        err($sformatf("event_out[%0d] low for only %0.3f ns between pulses (< 20 ns)", s, $realtime - eo_fall[s]));
                    eo_rise[s] = $realtime;
                    pend = (s == 0) ? (u_p0.ev === 1'b1) : (s == 1) ? (u_p1.ev === 1'b1) : 0;
                    if (n_out[s] >= n_ev[s] + pend) begin
                        err($sformatf("event_out[%0d]: pulse %0d without a corresponding event (events so far %0d)", s, n_out[s] + 1, n_ev[s]));
                    end else if (n_out[s] < n_ev[s]) begin
                        t = $realtime - ev_time(s, n_out[s]);
                        if (t > max_eo_delay) max_eo_delay = t;
                    end
                    n_out[s] = n_out[s] + 1;
                end else if (v === 1'b0) begin
                    w = $realtime - eo_rise[s];
                    eo_fall[s] = $realtime;
                    if (w < 20.0 - 0.01 || w > 60.0 + 0.01)
                        err($sformatf("event_out[%0d] pulse high for %0.3f ns (allowed 20..60 ns)", s, w));
                end else begin
                    err($sformatf("event_out[%0d] is X/Z after reset", s));
                end
            end
        end
    endtask
    always @(event_out[0]) eo_change(0, event_out[0]);
    always @(event_out[1]) eo_change(1, event_out[1]);
    always @(event_out[2]) eo_change(2, event_out[2]);

    integer s_;
    always @(posedge ref_clk) begin
        if (!rst && chk_en) begin
            for (s_ = 0; s_ < 3; s_ = s_ + 1) begin
                while (wd_ptr[s_] < n_ev[s_] && ev_time(s_, wd_ptr[s_]) < $realtime - 2000.0) begin
                    if (n_out[s_] <= wd_ptr[s_])
                        err($sformatf("event_out[%0d]: no pulse started within 2 us after event %0d (t=%0.1f)", s_, wd_ptr[s_] + 1, ev_time(s_, wd_ptr[s_])));
                    wd_ptr[s_] = wd_ptr[s_] + 1;
                end
            end
        end
    end

    // ---------------- hang monitor ----------------
    always begin
        #1000.0;
        if (!rst) begin
            if (cpu0.busy && $realtime - cpu0.start_t > 1.0e6) hang(0);
            if (cpu1.busy && $realtime - cpu1.start_t > 1.0e6) hang(1);
            if (cpu2.busy && $realtime - cpu2.start_t > 1.0e6) hang(2);
        end
    end

    initial begin
        if ($test$plusargs("HB")) forever begin
            #(20000.0);
            $display("HB t=%0.1f busy=%0d%0d%0d out=%0d%0d%0d ops=%0d/%0d/%0d req=%b%b p0busy=%0d p1busy=%0d ops_active=%0d ev=%0d/%0d/%0d",
                     $realtime, cpu0.busy, cpu1.busy, cpu2.busy, cpu0.outstanding, cpu1.outstanding, cpu2.outstanding,
                     cpu0.n_ops, cpu1.n_ops, cpu2.n_ops, p0_clk_req, p1_clk_req, u_p0.busy, u_p1.busy, ops_active,
                     n_ev[0], n_ev[1], n_ev[2]);
        end
    end

    task hang(input integer c);
        begin
            err($sformatf("HANG: CPU%0d request outstanding for > 1 ms", c));
            finish_test("hang");
        end
    endtask

    // ---------------- ext_event generator ----------------
    integer ext_mode;
    real    ext_hist [0:7];
    integer ext_n;
    real    ewait, eoff;
    integer nb, bi, clksel;

    task automatic ext_budget_wait;
        real tmin;
        begin
            tmin = ext_hist[ext_n % 8] + 1002.0;
            if ($realtime < tmin) #(tmin - $realtime);
        end
    endtask

    task automatic ext_pulse(input real hi, input real lo);
        begin
            ext_event = 1'b1;
            rec_event(2, $realtime);
            ext_hist[ext_n % 8] = $realtime;
            ext_n = ext_n + 1;
            #(hi);
            ext_event = 1'b0;
            #(lo);
        end
    endtask

    initial begin
        ext_event = 1'b0; ext_n = 0;
        for (bi = 0; bi < 8; bi = bi + 1) ext_hist[bi] = -1.0e9;
        wait (chk_en === 1'b1);
        forever begin
            if (ext_mode == 0 || ext_pause) begin
                #(100.0);
            end else begin
                if (ext_mode == 1 || (ext_mode == 3 && rnd(3) != 0)) begin
                    // sparse pulses
                    #(rndf(20.0, 2000.0));
                    if (!ext_pause) begin
                        ext_budget_wait;
                        if (!ext_pause) ext_pulse(rndf(2.0, 40.0), 2.0);
                    end
                end else begin
                    // burst of up to 8 pulses, 2 ns high / 2 ns low, placed
                    // relative to a clock edge
                    #(rndf(50.0, 1500.0));
                    ext_budget_wait;
                    if (!ext_pause) begin
                        // wait until 8 pulses fit into the budget
                        if (ext_hist[(ext_n + 7) % 8] + 1002.0 > $realtime) #(ext_hist[(ext_n + 7) % 8] + 1002.0 - $realtime);
                        clksel = rnd(5);
                        case (clksel)
                        0: @(posedge conv_clk);
                        1: @(posedge ref_clk);
                        2: @(posedge cpu0_clk);
                        3: @(negedge conv_clk);
                        default: @(posedge cpu2_clk);
                        endcase
                        eoff = rnd(9) * 0.25;           // 0 .. 2 ns after the edge
                        if (rnd(3) == 0) eoff = rndf(0.0, 10.0);
                        if (eoff > 0.0) #(eoff);
                        nb = (rnd(3) == 0) ? 1 + rnd(8) : 8;
                        for (bi = 0; bi < nb; bi = bi + 1) ext_pulse(2.0, 2.0);
                    end
                end
            end
        end
    end

    // ---------------- test utilities ----------------
    task automatic cpu_op(input integer c, input [1:0] t, input w, input [7:0] a, input [31:0] d);
        begin
            case (c)
            0: begin @(posedge cpu0_clk); cpu0.op(t, w, a, d); end
            1: begin @(posedge cpu1_clk); cpu1.op(t, w, a, d[22:0]); end
            default: begin @(posedge cpu2_clk); cpu2.op(t, w, a, d[16:0]); end
            endcase
        end
    endtask

    function automatic [7:0] raddr(input integer c, input integer p);
        integer nbb;
        begin
            nbb = (c == 0) ? 4 : 3;
            raddr = rbase[c*2 + p] + rnd(RS - nbb + 1);
        end
    endfunction

    task automatic one_op(input integer c, input w, input integer p);
        begin
            cpu_op(c, p, w, raddr(c, p), $random(sd));
        end
    endtask

    task automatic raw_pair(input integer c, input integer p);
        reg [7:0] a;
        begin
            a = raddr(c, p);
            cpu_op(c, p, 1, a, $random(sd));
            cpu_op(c, p, 0, a, 0);
        end
    endtask

    task automatic wrap_ops(input integer c);
        integer s, nbb, off, p;
        begin
            nbb = (c == 0) ? 4 : 3;
            for (p = 0; p < 2; p = p + 1)
                for (s = 256 - (nbb - 1); s < 256; s = s + 1) begin
                    off = (s - rbase[c*2+p] + 256) % 256;
                    if (off <= RS - nbb) begin
                        cpu_op(c, p, 1, s[7:0], $random(sd));
                        cpu_op(c, p, 0, s[7:0], 0);
                    end
                end
        end
    endtask

    task automatic wait_ns(input real t);
        begin
            #(t);
        end
    endtask

    function automatic integer all_idle(input integer dummy);
        all_idle = !cpu0.busy && !cpu1.busy && !cpu2.busy;
    endfunction

    // quiet period then exact counter check through CPU c
    task automatic strict_check(input integer c);
        integer s;
        begin
            ext_pause = 1;
            while (!all_idle(0)) #(50.0);
            #(3500.0);
            strict_mode = 1;
            for (s = 0; s < 3; s = s + 1) cpu_op(c, 2, 0, s, 0);
            strict_mode = 0;
            ext_pause = 0;
        end
    endtask

    task end_checks;
        integer a, mism, s, pend;
        begin
            while (!all_idle(0)) #(50.0);
            strict_check(rnd(3));
            ext_pause = 1;
            #(3000.0);
            if (cpu0.busy || cpu1.busy || cpu2.busy) err("CPU request still pending at end of test");
            if (ops_active !== 2'd0) err($sformatf("ops_active = %b (not 0) when idle at end of test", ops_active));
            if (p0_req_valid !== 1'b0 || p1_req_valid !== 1'b0) err("peripheral req_valid not 0 when idle at end of test");
            if (u_p0.busy || u_p1.busy) err("a peripheral response was never accepted (rsp_valid still pending at end of test)");
            if (cpu0.n_rsp != cpu0.n_ops || cpu1.n_rsp != cpu1.n_ops || cpu2.n_rsp != cpu2.n_ops)
                err($sformatf("response count mismatch: ops %0d/%0d/%0d rsps %0d/%0d/%0d",
                    cpu0.n_ops, cpu1.n_ops, cpu2.n_ops, cpu0.n_rsp, cpu1.n_rsp, cpu2.n_rsp));
            for (s = 0; s < 3; s = s + 1) begin
                pend = (s == 0) ? (u_p0.ev === 1'b1) : (s == 1) ? (u_p1.ev === 1'b1) : 0;
                if (n_out[s] != n_ev[s] && n_out[s] != n_ev[s] + pend)
                    err($sformatf("event_out[%0d]: %0d pulses for %0d events", s, n_out[s], n_ev[s] + pend));
            end
            mism = 0;
            for (a = 0; a < 256; a = a + 1) begin
                if (sbv0[a] && u_p0.mem[a] !== sb0[a]) begin
                    mism = mism + 1;
                    if (mism <= 5) err($sformatf("P0 reg %02h = %h, expected %h", a, u_p0.mem[a], sb0[a]));
                end
                if (sbv1[a] && u_p1.mem[a] !== sb1[a]) begin
                    mism = mism + 1;
                    if (mism <= 5) err($sformatf("P1 reg %02h = %h, expected %h", a, u_p1.mem[a], sb1[a]));
                end
            end
            $display("INFO ops cpu=%0d/%0d/%0d ctr=%0d/%0d/%0d err=%0d/%0d/%0d (definite %0d amb %0d) bytes p0=%0d p1=%0d events=%0d/%0d/%0d subs=%0d/%0d/%0d ops_active max=%0d conv f %0.1f..%0.1f changes=%0d",
                     cpu0.n_ops, cpu1.n_ops, cpu2.n_ops, cpu0.n_ctr, cpu1.n_ctr, cpu2.n_ctr,
                     cpu0.n_err, cpu1.n_err, cpu2.n_err,
                     cpu0.n_tmo_def + cpu1.n_tmo_def + cpu2.n_tmo_def, cpu0.n_amb + cpu1.n_amb + cpu2.n_amb,
                     u_p0.n_rsp, u_p1.n_rsp, n_ev[0], n_ev[1], n_ev[2], n_sub[0], n_sub[1], n_sub[2], ops_max,
                     fconv_min_seen, fconv_max_seen, n_conv_changes);
            $display("MARGIN iso_lat_p0=%0.1f iso_lat_p1=%0.1f ctr_lat=%0.1f tmo_rsp=%0.1f idle_drop=%0.1f eo_delay=%0.1f stale=%0.1f",
                     max3(cpu0.max_lat[0], cpu1.max_lat[0], cpu2.max_lat[0]),
                     max3(cpu0.max_lat[1], cpu1.max_lat[1], cpu2.max_lat[1]),
                     max3(cpu0.max_ctr, cpu1.max_ctr, cpu2.max_ctr),
                     max3(cpu0.max_tmo, cpu1.max_tmo, cpu2.max_tmo),
                     max_idle_drop, max_eo_delay,
                     max3(cpu0.max_stale, cpu1.max_stale, cpu2.max_stale));
        end
    endtask

    function automatic real max3(input real a, input real b, input real c);
        begin
            max3 = a;
            if (b > max3) max3 = b;
            if (c > max3) max3 = c;
        end
    endfunction

    task automatic set_models(input integer evm, input integer evp, input integer bp);
        begin
            u_p0.ev_mode = evm; u_p1.ev_mode = evm;
            u_p0.ev_pct = evp; u_p1.ev_pct = evp;
            u_p0.bp_pct = bp; u_p1.bp_pct = bp;
        end
    endtask

    task automatic set_tmo(input integer t, input integer a, input integer nr);
        begin
            u_p0.tmo_pct = t; u_p0.amb_pct = a; u_p0.near_pct = nr;
            u_p1.tmo_pct = t; u_p1.amb_pct = a; u_p1.near_pct = nr;
        end
    endtask

    // ---------------- main ----------------
    real maxper;
    initial begin
        errors = 0; RS = 80; ops_over = 0; ops_max = 0;
        rst = 1'b1; chk_en = 1'b0;
        iso_mode = 0; iso_ctr = 0; nz_since_prsp = 0; nz_since_creq = 0; iso_wait_preq = 0;
        strict_mode = 0; ext_pause = 0; ev_quiet = 0; ext_mode = 0;
        n_glitch = 0; n_eo_glitch = 0; max_idle_drop = 0.0; max_eo_delay = 0.0;
        n_conv_changes = 0;
        for (i = 0; i < 3; i = i + 1) begin
            n_ev[i] = 0; n_sub[i] = 0; c_total[i] = 0; n_out[i] = 0; wd_ptr[i] = 0;
            eo_rise[i] = 0.0; eo_fall[i] = -100.0;
        end
        for (i = 0; i < 2; i = i + 1) begin
            req_rise_t[i] = 0.0; idle_start[i] = 0.0; idle_prev[i] = 0; idle_flag[i] = 0; owner[i] = -1;
        end
        cpu0_clk = 0; cpu1_clk = 0; cpu2_clk = 0; conv_clk = 0; ref_clk = 0;
        if (!$value$plusargs("SEED=%d", SEED)) SEED = 1;
        if (!$value$plusargs("TEST=%s", TEST)) TEST = "traffic";
        sd = SEED * 7919 + 17;
        for (i = 0; i < (TEST.len()); i = i + 1) sd = sd + TEST.getc(i) * (i + 3) * 131;

        // ---------------- clock configuration ----------------
        corner = SEED % 10;
        for (i = 0; i < 3; i = i + 1) fcpu[i] = rndf(20.0, 250.0);
        for (i = 0; i < 2; i = i + 1) fp[i] = rndf(5.0, 300.0);
        conv_mode = 0; f_eq = rndf(40.0, 200.0);
        case (corner)
        1: begin fcpu[0] = 20.0; fcpu[1] = 20.0; fcpu[2] = 20.0; fp[0] = 5.0; fp[1] = 5.0; conv_mode = 1; end
        2: begin fcpu[0] = 250.0; fcpu[1] = 250.0; fcpu[2] = 250.0; fp[0] = 300.0; fp[1] = 300.0; conv_mode = 2; end
        3: begin fcpu[0] = 250.0; fcpu[1] = 250.0; fcpu[2] = 250.0; fp[0] = 5.0; fp[1] = 5.0; conv_mode = 1; end
        4: begin fcpu[0] = 20.0; fcpu[1] = 20.0; fcpu[2] = 20.0; fp[0] = 300.0; fp[1] = 300.0; conv_mode = 1; end
        5: begin for (i = 0; i < 3; i = i + 1) fcpu[i] = f_eq; fp[0] = f_eq; fp[1] = f_eq; conv_mode = 4; end
        6: begin fcpu[0] = 20.0; fcpu[1] = 250.0; fcpu[2] = rndf(20.0, 250.0); fp[0] = 300.0; fp[1] = 5.0; conv_mode = 3; end
        7: begin fp[0] = 5.0; fp[1] = 300.0; conv_mode = 0; end
        8: begin fcpu[0] = 250.0; fcpu[1] = 20.0; fcpu[2] = 250.0; fp[0] = 5.0; fp[1] = 300.0; conv_mode = 3; end
        9: begin fcpu[rnd(3)] = (rnd(2)) ? 20.0 : 250.0; fp[rnd(2)] = (rnd(2)) ? 5.0 : 300.0; conv_mode = rnd(5); end
        default: begin conv_mode = rnd(5); end
        endcase
        // test-specific clock overrides
        if (TEST == "events" && (SEED % 2) == 1) begin fp[0] = 300.0; fp[1] = rndf(200.0, 300.0); conv_mode = 1; end
        if (TEST == "postevt") begin fp[0] = 5.0; fp[1] = rndf(5.0, 12.0); end
        for (i = 0; i < 3; i = i + 1) pcpu[i] = 1000.0 / fcpu[i];
        u_cc0.T = 1000.0 / fp[0]; u_cc1.T = 1000.0 / fp[1];
        u_p0.T = u_cc0.T; u_p1.T = u_cc1.T;
        u_cc0.sd = SEED * 53 + 606; u_cc1.sd = SEED * 59 + 707;
        conv_P = 1000.0 / new_conv_f(0);
        if (corner == 5) conv_P = 1000.0 / f_eq;
        fconv_min_seen = 1000.0 / conv_P; fconv_max_seen = fconv_min_seen;
        conv_next = conv_interval(0);
        for (i = 0; i < 4; i = i + 1) ph[i] = rndf(0.0, 50.0);
        if (corner == 5 && rnd(2)) ph[1] = ph[0];
        $display("INFO test=%s seed=%0d corner=%0d cpu MHz %0.2f/%0.2f/%0.2f p MHz %0.2f/%0.2f conv mode %0d start %0.2f MHz",
                 TEST, SEED, corner, fcpu[0], fcpu[1], fcpu[2], fp[0], fp[1], conv_mode, 1000.0 / conv_P);

        // peripheral latencies around the typical values, capped in time
        u_p0.lat_lo = 1;  u_p0.lat_hi = 4;  u_p0.cap_ns = 1500.0;
        u_p1.lat_lo = 30; u_p1.lat_hi = 70; u_p1.cap_ns = 1500.0;

        cpu0.sd = SEED * 31 + 101; cpu1.sd = SEED * 37 + 202; cpu2.sd = SEED * 41 + 303;
        u_p0.sd = SEED * 43 + 404; u_p1.sd = SEED * 47 + 505;

        for (i = 0; i < 256; i = i + 1) begin
            u_p0.mem[i] = rnd(256); sb0[i] = u_p0.mem[i]; sbv0[i] = 1'b1;
            u_p1.mem[i] = rnd(256); sb1[i] = u_p1.mem[i]; sbv1[i] = 1'b1;
        end
        for (j = 0; j < 2; j = j + 1) begin
            k = (256 - 40 - (SEED % 3) * 84 + 512) % 256;
            for (i = 0; i < 3; i = i + 1) rbase[i*2+j] = (k + i * 84) % 256;
        end

        fork
            begin #(ph[0]); forever begin #(pcpu[0] / 2.0) cpu0_clk = ~cpu0_clk; end end
            begin #(ph[1]); forever begin #(pcpu[1] / 2.0) cpu1_clk = ~cpu1_clk; end end
            begin #(ph[2]); forever begin #(pcpu[2] / 2.0) cpu2_clk = ~cpu2_clk; end end
            begin #(ph[3]); forever begin #5.0 ref_clk = ~ref_clk; end end
            begin
                #(rndf(0.0, 20.0));
                forever begin
                    conv_clk = 1'b1; #(conv_P / 2.0);
                    conv_clk = 1'b0; #(conv_P / 2.0);
                    if ($realtime >= conv_next) begin
                        conv_P = 1000.0 / new_conv_f(0);
                        if (1000.0 / conv_P < fconv_min_seen) fconv_min_seen = 1000.0 / conv_P;
                        if (1000.0 / conv_P > fconv_max_seen) fconv_max_seen = 1000.0 / conv_P;
                        n_conv_changes = n_conv_changes + 1;
                        conv_next = $realtime + conv_interval(0);
                    end
                end
            end
            begin #(300_000_000.0); err("global simulation timeout"); finish_test("timeout"); end
        join_none

        // reset: >= 20 cycles of the slowest clock, asynchronous release
        maxper = 25.0;
        for (i = 0; i < 3; i = i + 1) if (pcpu[i] > maxper) maxper = pcpu[i];
        if (u_cc0.T > maxper) maxper = u_cc0.T;
        if (u_cc1.T > maxper) maxper = u_cc1.T;
        rst_time = 21.0 * maxper + rndf(0.0, 300.0);
        #(rst_time);
        rst = 1'b0;
        chk_en = 1'b1;
        #(rndf(200.0, 1000.0));

        set_models(1, 20, 0);
        set_tmo(0, 0, 0);

        if (TEST == "latency") begin
            iso_mode = 1; ext_mode = 1;
            for (k = 0; k < 2; k = k + 1)
                for (i = 0; i < 3; i = i + 1)
                    for (j = 0; j < 6; j = j + 1) begin
                        #(rndf(3000.0, 3500.0));
                        if (j < 4) one_op(i, j % 2, j / 2);
                        else begin
                            iso_ctr = 1;
                            cpu_op(i, 2, j - 4, rnd(3), $random(sd));
                            iso_ctr = 0;
                        end
                    end
            iso_mode = 0;
        end else if (TEST == "traffic") begin
            set_models(1, 25, 30); ext_mode = 3;
            fork
                cpu0.rand_ops(100, 35, 30, 50, 1000);
                cpu1.rand_ops(100, 35, 30, 50, 1000);
                cpu2.rand_ops(100, 35, 30, 50, 1000);
            join
        end else if (TEST == "b2b") begin
            set_models(1, 15, 0); ext_mode = 1;
            fork
                cpu0.rand_ops(120, 100, 0, 50, 0);
                cpu1.rand_ops(120, 100, 0, 50, 0);
                cpu2.rand_ops(120, 100, 0, 50, 0);
            join
            fork
                begin raw_pair(0, 0); raw_pair(0, 1); raw_pair(0, 0); end
                begin raw_pair(1, 0); raw_pair(1, 1); raw_pair(1, 0); end
                begin raw_pair(2, 0); raw_pair(2, 1); raw_pair(2, 0); end
            join
            wrap_ops(SEED % 3);
            fork
                cpu0.rand_ops(30, 40, 40, 50, 0);
                cpu1.rand_ops(30, 40, 40, 50, 0);
                cpu2.rand_ops(30, 40, 40, 50, 0);
            join
        end else if (TEST == "conc") begin
            set_models(1, 15, 0); ext_mode = 1;
            for (k = 0; k < 4; k = k + 1) begin
                fork
                    one_op(0, 0, 1);
                    begin #(rnd(20)); one_op(1, 0, 1); end
                join
                fork
                    one_op(0, 0, 1);
                    begin #(rnd(20)); one_op(2, 0, 1); end
                join
                fork
                    one_op(1, 0, 1);
                    begin #(rnd(20)); one_op(2, 0, 1); end
                join
                fork
                    one_op(0, 0, 1);
                    one_op(1, 0, 1);
                    one_op(2, 0, 1);
                join
                fork
                    one_op(0, 1, 1);
                    begin #(rnd(20)); one_op(1, 0, 1); end
                    begin #(rnd(20)); one_op(2, rnd(2), 0); end
                join
            end
            fork
                cpu0.rand_ops(20, 0, 100, 50, 0);
                cpu1.rand_ops(20, 0, 100, 50, 0);
                cpu2.rand_ops(20, 0, 100, 50, 0);
            join
        end else if (TEST == "events") begin
            set_models(2, 100, 20); ext_mode = 2;
            fork
                cpu0.rand_ops(60, 50, 50, 50, 0);
                begin for (n = 0; n < 15; n = n + 1) begin cpu1.sub_burst(4 + rnd(5)); #(rndf(0.0, 500.0)); end end
                cpu2.rand_ops(100, 15, 15, 50, 300);
            join
            set_models(1, 50, 0);
            fork
                begin for (n = 0; n < 10; n = n + 1) begin cpu0.sub_burst(3 + rnd(6)); #(rndf(0.0, 300.0)); end end
                begin for (n = 0; n < 10; n = n + 1) begin cpu1.sub_burst(3 + rnd(6)); #(rndf(0.0, 300.0)); end end
                cpu2.rand_ops(60, 40, 40, 50, 0);
            join
        end else if (TEST == "postevt") begin
            set_models(3, 0, 0); ext_mode = 0;
            for (n = 0; n < 12; n = n + 1) begin
                i = rnd(3); j = n % 2;
                if (rnd(2)) one_op(i, rnd(2), j);
                else fork
                    one_op(i, rnd(2), j);
                    begin #(rnd(200)); one_op((i + 1) % 3, rnd(2), j); end
                join
                strict_check(rnd(3));
            end
        end else if (TEST == "timeout") begin
            set_models(1, 20, 10); ext_mode = 1;
            set_tmo(25, 10, 15);
            fork
                cpu0.rand_ops(30, 60, 40, 50, 300);
                cpu1.rand_ops(30, 40, 60, 50, 300);
                cpu2.rand_ops(80, 30, 30, 50, 0);
            join
            set_tmo(0, 0, 0);
            fork
                cpu0.rand_ops(10, 50, 50, 50, 0);
                cpu1.rand_ops(10, 50, 50, 50, 0);
                cpu2.rand_ops(10, 50, 50, 50, 0);
            join
        end else if (TEST == "random") begin
            set_models(rnd(4), 5 + rnd(60), rnd(50)); ext_mode = rnd(4);
            set_tmo(rnd(8), rnd(5), rnd(10));
            i = 40 + rnd(80); j = rnd(60); k = rnd(60);
            $display("INFO random: ops/cpu=%0d p0=%0d p1=%0d ev_mode=%0d ext_mode=%0d tmo=%0d", i, j, (100 - j) * k / 100, u_p0.ev_mode, ext_mode, u_p0.tmo_pct);
            fork
                cpu0.rand_ops(i, j, (100 - j) * k / 100, 30 + rnd(40), rnd(1500));
                cpu1.rand_ops(i, j, (100 - j) * k / 100, 30 + rnd(40), rnd(1500));
                cpu2.rand_ops(i, j, (100 - j) * k / 100, 30 + rnd(40), rnd(1500));
            join
            set_tmo(0, 0, 0);
            wrap_ops(SEED % 3);
        end else begin
            err($sformatf("unknown TEST '%s'", TEST));
        end

        end_checks;
        finish_test("done");
    end
endmodule
