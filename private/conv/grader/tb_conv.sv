// Hidden grader testbench for converter_top (Icarus Verilog, -g2012).
// Plusargs: +SEED=<int>  +TEST=<latency|conc_p1_read|hammer_p1|mixed|b2b|random>
// Prints one line "RESULT PASS|FAIL <test> seed=<n> errors=<n>" at the end.
`timescale 1ns/1ps

// ===========================================================================
// Peripheral model: 256 x 8-bit registers, one request at a time, fixed
// latency LAT cycles from request acceptance to rsp_valid, rsp held until
// accepted. Optional random backpressure on req_ready while idle.
// ===========================================================================
module grader_pmodel #(parameter ID = 0, parameter LAT = 2) (
    input  wire       clk,
    input  wire       rst,
    input  wire       req_valid,
    output reg        req_ready,
    input  wire       req_write,
    input  wire [7:0] req_addr,
    input  wire [7:0] req_wdata,
    output reg        rsp_valid,
    input  wire       rsp_ready,
    output reg  [7:0] rsp_rdata
);
    reg  [7:0] mem     [0:255];
    integer    ack_cnt [0:255];
    integer    n_req, n_rsp;
    integer    last_rsp_cnt, last_req_cnt;
    integer    bp_pct;
    integer    sd;
    integer    state, cnt, i, r;
    reg        cur_w;
    reg  [7:0] cur_a;
    reg        hold, h_w;
    reg  [7:0] h_a, h_d;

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
        req_ready = 1'b0; rsp_valid = 1'b0; rsp_rdata = 8'd0;
        state = 0; cnt = 0; hold = 1'b0; n_req = 0; n_rsp = 0; bp_pct = 0;
        last_rsp_cnt = 0; last_req_cnt = 0; sd = 1;
        for (i = 0; i < 256; i = i + 1) ack_cnt[i] = 0;
    end

    always @(posedge clk) begin
        if (rst) begin
            req_ready <= 1'b0;
            rsp_valid <= 1'b0;
            rsp_rdata <= 8'd0;
            state = 0;
            hold  = 1'b0;
        end else begin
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

            case (state)
            0: begin
                if (req_ready && req_valid === 1'b1) begin
                    if ((^{req_write, req_addr}) === 1'bx || (req_write && (^req_wdata) === 1'bx))
                        grader_tb.err($sformatf("P%0d: X/Z in accepted request", ID));
                    cur_w = req_write;
                    cur_a = req_addr;
                    if (cur_w) mem[cur_a] = req_wdata;
                    n_req = n_req + 1;
                    last_req_cnt = grader_tb.conv_cnt;
                    grader_tb.on_preq(ID);
                    req_ready <= 1'b0;
                    cnt   = LAT;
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
                if (cnt == 0) begin
                    rsp_valid <= 1'b1;
                    rsp_rdata <= cur_w ? 8'd0 : mem[cur_a];
                    state = 2;
                end
            end
            default: begin
                if (rsp_ready === 1'b1) begin
                    rsp_valid <= 1'b0;
                    n_rsp = n_rsp + 1;
                    last_rsp_cnt = grader_tb.conv_cnt;
                    if (cur_w) ack_cnt[cur_a] = ack_cnt[cur_a] + 1;
                    grader_tb.on_prsp(ID);
                    state = 0;
                    if (bp_pct > 0 && rnd(100) < bp_pct) req_ready <= 1'b0;
                    else                                 req_ready <= 1'b1;
                end else if (rsp_ready !== 1'b0) begin
                    grader_tb.err($sformatf("P%0d: rsp_ready is X/Z while rsp_valid=1", ID));
                end
            end
            endcase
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
    output reg          req_periph,
    output reg  [7:0]   req_addr,
    output reg  [W-1:0] req_wdata,
    input  wire         rsp_valid,
    input  wire [W-1:0] rsp_rdata
);
    integer sd;
    reg     busy, outstanding, got;
    integer start_cnt, xfer_cnt, rise_cnt;
    reg [W-1:0] expv;
    reg     exp_w, exp_p;
    reg [7:0] exp_a;
    integer snap [0:3];
    integer n_ops, n_rsp;
    integer maxlat [0:3];
    integer minlat [0:3];
    integer nlat   [0:3];
    integer i, lat;

    function automatic integer rnd(input integer m);
        integer x;
        begin
            x = $random(sd);
            if (x < 0) x = -x;
            if (x < 0) x = 0;
            rnd = x % m;
        end
    endfunction

    function automatic [7:0] sbr(input p, input [7:0] a);
        sbr = p ? grader_tb.sb1[a] : grader_tb.sb0[a];
    endfunction

    function automatic integer ackc(input p, input [7:0] a);
        ackc = p ? grader_tb.u_p1.ack_cnt[a] : grader_tb.u_p0.ack_cnt[a];
    endfunction

    function automatic [7:0] rand_addr(input p);
        rand_addr = grader_tb.rbase[ID*2 + (p ? 1 : 0)] + rnd(grader_tb.RS - NB + 1);
    endfunction

    initial begin
        req_valid = 1'b0; req_write = 1'b0; req_periph = 1'b0; req_addr = 8'd0; req_wdata = {W{1'b0}};
        busy = 0; outstanding = 0; got = 0; n_ops = 0; n_rsp = 0; sd = 1;
        start_cnt = 0; xfer_cnt = 0; rise_cnt = 0;
        for (i = 0; i < 4; i = i + 1) begin maxlat[i] = -1; minlat[i] = 1000000; nlat[i] = 0; end
    end

    // Issue one request; must be called right at a posedge of clk.
    task automatic op(input w, input p, input [7:0] a, input [W-1:0] d);
        integer k;
        reg [7:0] aa;
        reg [31:0] e, d32;
        begin
            req_valid  <= 1'b1;
            req_write  <= w;
            req_periph <= p;
            req_addr   <= a;
            req_wdata  <= d;
            busy = 1;
            start_cnt = grader_tb.conv_cnt;
            n_ops = n_ops + 1;
            exp_w = w; exp_p = p; exp_a = a;
            e = 32'd0;
            d32 = d;
            for (k = 0; k < NB; k = k + 1) begin
                aa = a + k;
                if (w) begin
                    if (p) grader_tb.sb1[aa] = d32[8*k +: 8];
                    else   grader_tb.sb0[aa] = d32[8*k +: 8];
                    snap[k] = ackc(p, aa);
                end else begin
                    e = e | ({24'd0, sbr(p, aa)} << (8*k));
                end
            end
            expv = w ? {W{1'b0}} : e[W-1:0];
            @(posedge clk);
            while (req_ready !== 1'b1) begin
                if (req_ready !== 1'b0)
                    grader_tb.err($sformatf("CPU%0d: req_ready is X/Z", ID));
                @(posedge clk);
            end
            // transferred at this edge
            got = 0;
            outstanding = 1;
            xfer_cnt = grader_tb.conv_cnt;
            grader_tb.on_creq(ID);
            req_valid  <= 1'b0;
            req_write  <= rnd(2);
            req_periph <= rnd(2);
            req_addr   <= rnd(256);
            req_wdata  <= $random(sd);
            wait (got == 1);
            busy = 0;
        end
    endtask

    // n random operations. p1_pct: % to peripheral 1; w_pct: % writes;
    // max_gap: idle cycles between response and next request (0 = back-to-back)
    task automatic rand_ops(input integer n, input integer p1_pct, input integer w_pct, input integer max_gap);
        integer j, g;
        reg w, p;
        begin
            @(posedge clk);
            for (j = 0; j < n; j = j + 1) begin
                g = (max_gap > 0) ? rnd(max_gap + 1) : 0;
                repeat (g) @(posedge clk);
                p = (rnd(100) < p1_pct);
                w = (rnd(100) < w_pct);
                op(w, p, rand_addr(p), $random(sd));
            end
        end
    endtask

    always @(posedge rsp_valid) rise_cnt = grader_tb.conv_cnt;

    always @(posedge clk) begin
        if (!rst && grader_tb.chk_en) begin
            if (rsp_valid !== 1'b0 && rsp_valid !== 1'b1) begin
                grader_tb.err($sformatf("CPU%0d: rsp_valid is X/Z after reset", ID));
            end else if (rsp_valid) begin
                n_rsp = n_rsp + 1;
                if (!outstanding) begin
                    grader_tb.err($sformatf("CPU%0d: unexpected/extra response (rdata=%h)", ID, rsp_rdata));
                end else begin
                    outstanding = 0;
                    if (rsp_rdata !== expv)
                        grader_tb.err($sformatf("CPU%0d: %s p%0d addr=%02h rdata=%h expected=%h",
                                         ID, exp_w ? "WRITE" : "READ", exp_p, exp_a, rsp_rdata, expv));
                    if (exp_w) begin
                        for (i = 0; i < NB; i = i + 1)
                            if (ackc(exp_p, exp_a + i) <= snap[i])
                                grader_tb.err($sformatf("CPU%0d: write ack before byte %0d (addr %02h) acked by p%0d",
                                                 ID, i, exp_a + i, exp_p));
                    end
                    if (grader_tb.iso_mode) begin
                        lat = rise_cnt - (exp_p ? grader_tb.u_p1.last_rsp_cnt : grader_tb.u_p0.last_rsp_cnt);
                        i = exp_p * 2 + exp_w;
                        if (lat > maxlat[i]) maxlat[i] = lat;
                        if (lat < minlat[i]) minlat[i] = lat;
                        nlat[i] = nlat[i] + 1;
                        if (lat > 24)
                            grader_tb.err($sformatf("CPU%0d: latency %0d conv_clk cycles (> 24) p%0d %s",
                                             ID, lat, exp_p, exp_w ? "write" : "read"));
                        if (!grader_tb.nz_since_prsp)
                            grader_tb.err($sformatf("CPU%0d: response delivered without ops_active showing a slot in use", ID));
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
    integer conv_cnt;
    integer RS;
    integer rbase [0:5];
    reg [7:0] sb0 [0:255];
    reg [7:0] sb1 [0:255];
    reg     rst;
    reg     chk_en;
    reg     iso_mode, nz_since_prsp, nz_since_creq, iso_wait_preq;
    integer ops_over, ops_max;
    integer i, j, k;
    real    nom [0:5];
    real    per [0:5];
    real    ph  [0:5];
    real    rst_time;
    reg     cpu0_clk, cpu1_clk, cpu2_clk, conv_clk, p0_clk, p1_clk;

    // ---------------- DUT wiring ----------------
    wire        cpu0_req_valid, cpu0_req_ready, cpu0_req_write, cpu0_req_periph, cpu0_rsp_valid;
    wire [7:0]  cpu0_req_addr;
    wire [31:0] cpu0_req_wdata, cpu0_rsp_rdata;
    wire        cpu1_req_valid, cpu1_req_ready, cpu1_req_write, cpu1_req_periph, cpu1_rsp_valid;
    wire [7:0]  cpu1_req_addr;
    wire [22:0] cpu1_req_wdata, cpu1_rsp_rdata;
    wire        cpu2_req_valid, cpu2_req_ready, cpu2_req_write, cpu2_req_periph, cpu2_rsp_valid;
    wire [7:0]  cpu2_req_addr;
    wire [16:0] cpu2_req_wdata, cpu2_rsp_rdata;
    wire [1:0]  ops_active;
    wire        p0_req_valid, p0_req_ready, p0_req_write, p0_rsp_valid, p0_rsp_ready;
    wire [7:0]  p0_req_addr, p0_req_wdata, p0_rsp_rdata;
    wire        p1_req_valid, p1_req_ready, p1_req_write, p1_rsp_valid, p1_rsp_ready;
    wire [7:0]  p1_req_addr, p1_req_wdata, p1_rsp_rdata;

    converter_top dut (
        .rst(rst),
        .cpu0_clk(cpu0_clk), .cpu0_req_valid(cpu0_req_valid), .cpu0_req_ready(cpu0_req_ready),
        .cpu0_req_write(cpu0_req_write), .cpu0_req_periph(cpu0_req_periph), .cpu0_req_addr(cpu0_req_addr),
        .cpu0_req_wdata(cpu0_req_wdata), .cpu0_rsp_valid(cpu0_rsp_valid), .cpu0_rsp_rdata(cpu0_rsp_rdata),
        .cpu1_clk(cpu1_clk), .cpu1_req_valid(cpu1_req_valid), .cpu1_req_ready(cpu1_req_ready),
        .cpu1_req_write(cpu1_req_write), .cpu1_req_periph(cpu1_req_periph), .cpu1_req_addr(cpu1_req_addr),
        .cpu1_req_wdata(cpu1_req_wdata), .cpu1_rsp_valid(cpu1_rsp_valid), .cpu1_rsp_rdata(cpu1_rsp_rdata),
        .cpu2_clk(cpu2_clk), .cpu2_req_valid(cpu2_req_valid), .cpu2_req_ready(cpu2_req_ready),
        .cpu2_req_write(cpu2_req_write), .cpu2_req_periph(cpu2_req_periph), .cpu2_req_addr(cpu2_req_addr),
        .cpu2_req_wdata(cpu2_req_wdata), .cpu2_rsp_valid(cpu2_rsp_valid), .cpu2_rsp_rdata(cpu2_rsp_rdata),
        .conv_clk(conv_clk), .ops_active(ops_active),
        .p0_clk(p0_clk), .p0_req_valid(p0_req_valid), .p0_req_ready(p0_req_ready),
        .p0_req_write(p0_req_write), .p0_req_addr(p0_req_addr), .p0_req_wdata(p0_req_wdata),
        .p0_rsp_valid(p0_rsp_valid), .p0_rsp_ready(p0_rsp_ready), .p0_rsp_rdata(p0_rsp_rdata),
        .p1_clk(p1_clk), .p1_req_valid(p1_req_valid), .p1_req_ready(p1_req_ready),
        .p1_req_write(p1_req_write), .p1_req_addr(p1_req_addr), .p1_req_wdata(p1_req_wdata),
        .p1_rsp_valid(p1_rsp_valid), .p1_rsp_ready(p1_rsp_ready), .p1_rsp_rdata(p1_rsp_rdata)
    );

    grader_cpubfm #(.ID(0), .W(32), .NB(4)) cpu0 (
        .clk(cpu0_clk), .rst(rst), .req_valid(cpu0_req_valid), .req_ready(cpu0_req_ready),
        .req_write(cpu0_req_write), .req_periph(cpu0_req_periph), .req_addr(cpu0_req_addr),
        .req_wdata(cpu0_req_wdata), .rsp_valid(cpu0_rsp_valid), .rsp_rdata(cpu0_rsp_rdata));
    grader_cpubfm #(.ID(1), .W(23), .NB(3)) cpu1 (
        .clk(cpu1_clk), .rst(rst), .req_valid(cpu1_req_valid), .req_ready(cpu1_req_ready),
        .req_write(cpu1_req_write), .req_periph(cpu1_req_periph), .req_addr(cpu1_req_addr),
        .req_wdata(cpu1_req_wdata), .rsp_valid(cpu1_rsp_valid), .rsp_rdata(cpu1_rsp_rdata));
    grader_cpubfm #(.ID(2), .W(17), .NB(3)) cpu2 (
        .clk(cpu2_clk), .rst(rst), .req_valid(cpu2_req_valid), .req_ready(cpu2_req_ready),
        .req_write(cpu2_req_write), .req_periph(cpu2_req_periph), .req_addr(cpu2_req_addr),
        .req_wdata(cpu2_req_wdata), .rsp_valid(cpu2_rsp_valid), .rsp_rdata(cpu2_rsp_rdata));

    grader_pmodel #(.ID(0), .LAT(2)) u_p0 (
        .clk(p0_clk), .rst(rst), .req_valid(p0_req_valid), .req_ready(p0_req_ready),
        .req_write(p0_req_write), .req_addr(p0_req_addr), .req_wdata(p0_req_wdata),
        .rsp_valid(p0_rsp_valid), .rsp_ready(p0_rsp_ready), .rsp_rdata(p0_rsp_rdata));
    grader_pmodel #(.ID(1), .LAT(200)) u_p1 (
        .clk(p1_clk), .rst(rst), .req_valid(p1_req_valid), .req_ready(p1_req_ready),
        .req_write(p1_req_write), .req_addr(p1_req_addr), .req_wdata(p1_req_wdata),
        .rsp_valid(p1_rsp_valid), .rsp_ready(p1_rsp_ready), .rsp_rdata(p1_rsp_rdata));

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

    task automatic err(input string s);
        begin
            errors = errors + 1;
            if (errors <= 25) $display("[%0t] ERROR: %s", $realtime, s);
        end
    endtask

    task on_creq(input integer id);
        begin
            if (iso_mode) begin
                nz_since_creq = 0;
                iso_wait_preq = 1;
            end
        end
    endtask

    task on_preq(input integer id);
        begin
            if (iso_mode && iso_wait_preq) begin
                iso_wait_preq = 0;
                if (!nz_since_creq)
                    err($sformatf("request reached P%0d without ops_active showing a slot in use", id));
            end
        end
    endtask

    task on_prsp(input integer id);
        begin
            nz_since_prsp = 0;
        end
    endtask

    task finish_test(input string why);
        begin
            $display("RESULT %s %s seed=%0d errors=%0d %s", (errors == 0) ? "PASS" : "FAIL",
                     TEST, SEED, errors, why);
            $finish;
        end
    endtask

    // ---------------- conv_clk monitors ----------------
    always @(posedge conv_clk) begin
        conv_cnt = conv_cnt + 1;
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
                end
            end
            if (cpu0.busy && conv_cnt - cpu0.start_cnt > 100000) hang(0);
            if (cpu1.busy && conv_cnt - cpu1.start_cnt > 100000) hang(1);
            if (cpu2.busy && conv_cnt - cpu2.start_cnt > 100000) hang(2);
        end
    end

    task hang(input integer c);
        begin
            err($sformatf("HANG: CPU%0d request outstanding for > 100000 conv_clk cycles", c));
            finish_test("hang");
        end
    endtask

    // ---------------- test utilities ----------------
    task automatic one_op(input integer c, input w, input p);
        begin
            case (c)
            0: begin @(posedge cpu0_clk); cpu0.op(w, p, cpu0.rand_addr(p), $random(sd)); end
            1: begin @(posedge cpu1_clk); cpu1.op(w, p, cpu1.rand_addr(p), $random(sd)); end
            default: begin @(posedge cpu2_clk); cpu2.op(w, p, cpu2.rand_addr(p), $random(sd)); end
            endcase
        end
    endtask

    task automatic op_at(input integer c, input w, input p, input [7:0] a);
        begin
            case (c)
            0: begin @(posedge cpu0_clk); cpu0.op(w, p, a, $random(sd)); end
            1: begin @(posedge cpu1_clk); cpu1.op(w, p, a, $random(sd)); end
            default: begin @(posedge cpu2_clk); cpu2.op(w, p, a, $random(sd)); end
            endcase
        end
    endtask

    // back-to-back: write then immediately read the same address
    task automatic raw_pair(input integer c, input p);
        reg [7:0] a;
        begin
            case (c)
            0: begin a = cpu0.rand_addr(p); @(posedge cpu0_clk); cpu0.op(1, p, a, $random(sd)); cpu0.op(0, p, a, 0); end
            1: begin a = cpu1.rand_addr(p); @(posedge cpu1_clk); cpu1.op(1, p, a, $random(sd)); cpu1.op(0, p, a, 0); end
            default: begin a = cpu2.rand_addr(p); @(posedge cpu2_clk); cpu2.op(1, p, a, $random(sd)); cpu2.op(0, p, a, 0); end
            endcase
        end
    endtask

    task automatic idle_conv(input integer n);
        begin
            repeat (n) @(posedge conv_clk);
        end
    endtask

    // directed accesses that wrap around address 0xFF -> 0x00 for the CPU
    // whose region spans the wrap point (both peripherals)
    task automatic wrap_ops(input integer c);
        integer s, nb, off, p;
        begin
            nb = (c == 0) ? 4 : 3;
            for (p = 0; p < 2; p = p + 1)
                for (s = 256 - (nb - 1); s < 256; s = s + 1) begin
                    off = (s - rbase[c*2+p] + 256) % 256;
                    if (off <= RS - nb) begin
                        op_at(c, 1, p, s[7:0]);
                        op_at(c, 0, p, s[7:0]);
                    end
                end
        end
    endtask

    task end_checks;
        integer a, mism;
        begin
            idle_conv(3000);
            if (cpu0.busy || cpu1.busy || cpu2.busy) err("CPU request still pending at end of test");
            if (ops_active !== 2'd0) err($sformatf("ops_active = %b (not 0) when idle at end of test", ops_active));
            if (p0_req_valid !== 1'b0 || p1_req_valid !== 1'b0) err("peripheral req_valid not 0 when idle at end of test");
            if (cpu0.n_rsp != cpu0.n_ops || cpu1.n_rsp != cpu1.n_ops || cpu2.n_rsp != cpu2.n_ops)
                err($sformatf("response count mismatch: ops %0d/%0d/%0d rsps %0d/%0d/%0d",
                    cpu0.n_ops, cpu1.n_ops, cpu2.n_ops, cpu0.n_rsp, cpu1.n_rsp, cpu2.n_rsp));
            mism = 0;
            for (a = 0; a < 256; a = a + 1) begin
                if (u_p0.mem[a] !== sb0[a]) begin
                    mism = mism + 1;
                    if (mism <= 5) err($sformatf("P0 reg %02h = %h, expected %h", a, u_p0.mem[a], sb0[a]));
                end
                if (u_p1.mem[a] !== sb1[a]) begin
                    mism = mism + 1;
                    if (mism <= 5) err($sformatf("P1 reg %02h = %h, expected %h", a, u_p1.mem[a], sb1[a]));
                end
            end
            $display("INFO ops cpu0=%0d cpu1=%0d cpu2=%0d  p0 bytes=%0d p1 bytes=%0d  ops_active max=%0d",
                     cpu0.n_ops, cpu1.n_ops, cpu2.n_ops, u_p0.n_rsp, u_p1.n_rsp, ops_max);
        end
    endtask

    task print_lat;
        integer p, w;
        begin
            for (p = 0; p < 2; p = p + 1)
                for (w = 0; w < 2; w = w + 1) begin
                    $display("LAT cpu0 p%0d %s max=%0d min=%0d n=%0d", p, w ? "write" : "read ",
                             cpu0.maxlat[p*2+w], cpu0.minlat[p*2+w], cpu0.nlat[p*2+w]);
                    $display("LAT cpu1 p%0d %s max=%0d min=%0d n=%0d", p, w ? "write" : "read ",
                             cpu1.maxlat[p*2+w], cpu1.minlat[p*2+w], cpu1.nlat[p*2+w]);
                    $display("LAT cpu2 p%0d %s max=%0d min=%0d n=%0d", p, w ? "write" : "read ",
                             cpu2.maxlat[p*2+w], cpu2.minlat[p*2+w], cpu2.nlat[p*2+w]);
                end
        end
    endtask

    // ---------------- main ----------------
    initial begin
        errors = 0; conv_cnt = 0; RS = 80; ops_over = 0; ops_max = 0;
        rst = 1'b1; chk_en = 1'b0;
        iso_mode = 0; nz_since_prsp = 0; nz_since_creq = 0; iso_wait_preq = 0;
        cpu0_clk = 0; cpu1_clk = 0; cpu2_clk = 0; conv_clk = 0; p0_clk = 0; p1_clk = 0;
        if (!$value$plusargs("SEED=%d", SEED)) SEED = 1;
        if (!$value$plusargs("TEST=%s", TEST)) TEST = "mixed";
        sd = SEED * 7919 + 17;

        // nominal periods (ns): cpu0 110 MHz, cpu1 70, cpu2 190, conv 130, p0 170, p1 50
        nom[0] = 1000.0 / 110.0; nom[1] = 1000.0 / 70.0; nom[2] = 1000.0 / 190.0;
        nom[3] = 1000.0 / 130.0; nom[4] = 1000.0 / 170.0; nom[5] = 1000.0 / 50.0;
        for (i = 0; i < 6; i = i + 1) begin
            per[i] = nom[i] * (1.0 + (rnd(20001) - 10000) * 1.0e-6);   // +-1 %
            ph[i]  = per[i] * rnd(10000) / 10000.0;
            $display("INFO clk%0d period=%0.4f ns phase=%0.4f ns", i, per[i], ph[i]);
        end

        // seeds of the sub-models
        cpu0.sd = SEED * 31 + 101; cpu1.sd = SEED * 37 + 202; cpu2.sd = SEED * 41 + 303;
        u_p0.sd = SEED * 43 + 404; u_p1.sd = SEED * 47 + 505;

        // random initial peripheral contents (known to the scoreboard)
        for (i = 0; i < 256; i = i + 1) begin
            u_p0.mem[i] = rnd(256); sb0[i] = u_p0.mem[i];
            u_p1.mem[i] = rnd(256); sb1[i] = u_p1.mem[i];
        end

        // disjoint per-CPU regions (RS registers each) per peripheral; the
        // region of CPU (SEED % 3) spans the 0xFF -> 0x00 wrap point.
        for (j = 0; j < 2; j = j + 1) begin
            k = (256 - 40 - (SEED % 3) * 84 + j * 0 + 512) % 256;
            for (i = 0; i < 3; i = i + 1) rbase[i*2+j] = (k + i * 84) % 256;
        end

        fork
            begin #(ph[0]); forever #(per[0] / 2.0) cpu0_clk = ~cpu0_clk; end
            begin #(ph[1]); forever #(per[1] / 2.0) cpu1_clk = ~cpu1_clk; end
            begin #(ph[2]); forever #(per[2] / 2.0) cpu2_clk = ~cpu2_clk; end
            begin #(ph[3]); forever #(per[3] / 2.0) conv_clk = ~conv_clk; end
            begin #(ph[4]); forever #(per[4] / 2.0) p0_clk   = ~p0_clk;   end
            begin #(ph[5]); forever #(per[5] / 2.0) p1_clk   = ~p1_clk;   end
            begin #(60_000_000.0); err("global simulation timeout"); finish_test("timeout"); end
        join_none

        // reset: >= 20 cycles of the slowest clock (p1 @ -1 % = 20.2 ns), random release
        rst_time = 420.0 + rnd(300000) / 1000.0;
        #(rst_time);
        rst = 1'b0;
        chk_en = 1'b1;
        idle_conv(10 + rnd(20));

        if (TEST == "latency") begin
            iso_mode = 1;
            for (k = 0; k < 4; k = k + 1)          // repetitions
                for (i = 0; i < 3; i = i + 1)      // cpu
                    for (j = 0; j < 4; j = j + 1) begin  // {periph, write}
                        idle_conv(150 + rnd(50));
                        one_op(i, j[0], j[1]);
                    end
            iso_mode = 0;
            print_lat;
        end else if (TEST == "conc_p1_read") begin
            // two (and three) CPUs read peripheral 1 at the same time
            for (k = 0; k < 6; k = k + 1) begin
                fork
                    one_op(0, 0, 1);
                    begin idle_conv(rnd(3)); one_op(1, 0, 1); end
                join
                fork
                    one_op(0, 0, 1);
                    begin idle_conv(rnd(3)); one_op(2, 0, 1); end
                join
                fork
                    one_op(1, 0, 1);
                    begin idle_conv(rnd(3)); one_op(2, 0, 1); end
                join
                fork
                    one_op(0, 0, 1);
                    one_op(1, 0, 1);
                    one_op(2, 0, 1);
                join
                fork   // mixed read/write, both peripherals
                    one_op(0, 1, 1);
                    begin idle_conv(rnd(3)); one_op(1, 0, 1); end
                    begin idle_conv(rnd(3)); one_op(2, rnd(2), 0); end
                join
            end
        end else if (TEST == "hammer_p1") begin
            fork
                cpu0.rand_ops(25, 100, 50, 0);
                cpu1.rand_ops(25, 100, 50, 0);
                cpu2.rand_ops(25, 100, 50, 0);
            join
        end else if (TEST == "mixed") begin
            u_p0.bp_pct = 30; u_p1.bp_pct = 30;
            fork
                cpu0.rand_ops(150, 20, 50, 30);
                cpu1.rand_ops(150, 20, 50, 30);
                cpu2.rand_ops(150, 20, 50, 30);
            join
        end else if (TEST == "b2b") begin
            fork
                cpu0.rand_ops(300, 0, 50, 0);
                cpu1.rand_ops(300, 0, 50, 0);
                cpu2.rand_ops(300, 0, 50, 0);
            join
            fork
                begin raw_pair(0, 0); raw_pair(0, 1); raw_pair(0, 0); end
                begin raw_pair(1, 0); raw_pair(1, 1); raw_pair(1, 0); end
                begin raw_pair(2, 0); raw_pair(2, 1); raw_pair(2, 0); end
            join
            wrap_ops(SEED % 3);
            fork
                cpu0.rand_ops(20, 50, 50, 0);
                cpu1.rand_ops(20, 50, 50, 0);
                cpu2.rand_ops(20, 50, 50, 0);
            join
        end else if (TEST == "random") begin
            u_p0.bp_pct = rnd(50); u_p1.bp_pct = rnd(50);
            i = 80 + rnd(160);
            j = rnd(35);
            k = rnd(60);
            $display("INFO random: ops/cpu=%0d p1_pct=%0d max_gap=%0d bp=%0d/%0d", i, j, k, u_p0.bp_pct, u_p1.bp_pct);
            fork
                cpu0.rand_ops(i, j, 30 + rnd(40), k);
                cpu1.rand_ops(i, j, 30 + rnd(40), k);
                cpu2.rand_ops(i, j, 30 + rnd(40), k);
            join
            wrap_ops(SEED % 3);
        end else begin
            err($sformatf("unknown TEST '%s'", TEST));
        end

        end_checks;
        finish_test("done");
    end
endmodule
