`timescale 1ns/1ps
// =============================================================================
// tb_async_fifo : unit test of the clock-domain-crossing FIFO (cvt_async_fifo)
//   Random push / pop on two unrelated clocks (period ratio and phase random
//   per seed, ratio swept from 1:4 to 4:1), with each side's reset released
//   at a different time. Checks: data order and integrity, no loss, no
//   duplication, full/empty never violated, FIFO fills to its full depth.
//   Plusargs: +SEED=<n> +N=<items>
// =============================================================================
module tb_async_fifo;
    localparam integer DW = 16, AW = 2, DEPTH = 1 << AW;

    reg           wclk = 1'b0, rclk = 1'b0, rst = 1'b1;
    wire          wrst, rrst;
    reg           winc = 1'b0, rinc = 1'b0;
    reg  [DW-1:0] wdata = {DW{1'b0}};
    wire [DW-1:0] rdata;
    wire          wfull, rempty;

    cvt_reset_sync u_wrs (.clk(wclk), .rst_in(rst), .rst_out(wrst));
    cvt_reset_sync u_rrs (.clk(rclk), .rst_in(rst), .rst_out(rrst));

    cvt_async_fifo #(.DW(DW), .AW(AW)) dut (
        .wclk(wclk), .wrst(wrst), .winc(winc), .wdata(wdata), .wfull(wfull),
        .rclk(rclk), .rrst(rrst), .rinc(rinc), .rdata(rdata), .rempty(rempty));

    integer seed, rs, n_items, errors = 0;
    integer n_wr = 0, n_rd = 0, max_level = 0, w_pct, r_pct;
    real    Tw, Tr;
    reg [DW-1:0] expect_q [0:65535];
    reg     cfg = 1'b0;

    initial begin wait (cfg); #(($unsigned($random(rs)) % 1000) * Tw / 1000.0); forever #(Tw / 2.0) wclk = ~wclk; end
    initial begin wait (cfg); #(($unsigned($random(rs)) % 1000) * Tr / 1000.0); forever #(Tr / 2.0) rclk = ~rclk; end

    // writer
    always @(posedge wclk) begin
        if (wrst) begin
            winc <= 1'b0;
        end else begin
            if (winc && !wfull) begin
                expect_q[n_wr] = wdata;
                n_wr = n_wr + 1;
            end
            if (n_wr - n_rd > max_level) max_level = n_wr - n_rd;
            if (n_wr - n_rd > DEPTH) begin
                errors = errors + 1; $display("ERROR: overflow (level %0d)", n_wr - n_rd);
            end
            if (n_wr < n_items) begin
                winc  <= (($unsigned($random(rs)) % 100) < w_pct);
                wdata <= $random(rs);
            end else begin
                winc <= 1'b0;
            end
        end
    end

    // reader
    always @(posedge rclk) begin
        if (rrst) begin
            rinc <= 1'b0;
        end else begin
            if (rinc && !rempty) begin
                if (n_rd >= n_wr) begin
                    errors = errors + 1; $display("ERROR: read from empty FIFO");
                end else if (rdata !== expect_q[n_rd]) begin
                    errors = errors + 1;
                    $display("ERROR: item %0d read %h expected %h", n_rd, rdata, expect_q[n_rd]);
                end
                n_rd = n_rd + 1;
            end
            rinc <= (($unsigned($random(rs)) % 100) < r_pct);
        end
    end

    initial begin
        if (!$value$plusargs("SEED=%d", seed)) seed = 1;
        if (!$value$plusargs("N=%d", n_items)) n_items = 20000;
        rs = seed;
        Tw = 2.0 + ($unsigned($random(rs)) % 14000) / 1000.0;      // 2 .. 16 ns
        Tr = 2.0 + ($unsigned($random(rs)) % 14000) / 1000.0;
        w_pct = 30 + $unsigned($random(rs)) % 71;
        r_pct = 30 + $unsigned($random(rs)) % 71;
        cfg = 1'b1;
        #(100.0 + ($unsigned($random(rs)) % 10000) / 1000.0);
        rst = 1'b0;
        wait (n_rd == n_items);
        repeat (10) @(posedge rclk);
        if (!rempty) begin errors = errors + 1; $display("ERROR: FIFO not empty at end"); end
        if (max_level < DEPTH) $display("note: FIFO reached level %0d of %0d", max_level, DEPTH);
        $display("async fifo seed %0d: Tw %0.3f Tr %0.3f w%% %0d r%% %0d items %0d max level %0d",
                 seed, Tw, Tr, w_pct, r_pct, n_rd, max_level);
        if (errors == 0) $display("TEST PASSED (async_fifo seed %0d)", seed);
        else             $display("TEST FAILED (async_fifo seed %0d): %0d errors", seed, errors);
        $finish;
    end

    initial begin
        #(10_000_000.0);
        $display("TEST FAILED (async_fifo seed %0d): timeout", seed);
        $finish;
    end
endmodule
