// Hidden grading testbench for chess_engine.
// Reads vectors from the file given by +VEC=<path>, writes results to +OUT=<path>.
`timescale 1ns/1ps
module tb_grader;
    localparam integer HALF = 100;          // clock half period (ns)
    localparam integer MAXCYC = 100000;     // per move / load limit
    localparam integer IGNORE_WIN = 32;     // cycles watched for an ignored move
    localparam integer HOLD_WIN = 3;        // cycles results must stay stable

    reg clk = 0;
    always #HALF clk = ~clk;

    reg         rst = 1;
    reg         move_sel = 0;
    reg  [5:0]  from_sq = 0, to_sq = 0;
    reg  [1:0]  promo = 0;
    reg         load_en = 0;
    reg  [255:0] load_board = 0;
    reg         load_side = 0;
    reg  [3:0]  load_castle = 0;
    reg         load_ep_valid = 0;
    reg  [2:0]  load_ep_file = 0;
    reg  [6:0]  load_halfmove = 0;
    reg  [5:0]  rd_addr = 0;

    wire        busy, done, move_legal, turn, load_busy, load_valid;
    wire [3:0]  reason, rd_data;
    wire [1:0]  status, winner;

    chess_engine dut (
        .clk(clk), .rst(rst),
        .move_sel(move_sel), .from_sq(from_sq), .to_sq(to_sq), .promo(promo),
        .load_en(load_en), .load_board(load_board), .load_side(load_side),
        .load_castle(load_castle), .load_ep_valid(load_ep_valid),
        .load_ep_file(load_ep_file), .load_halfmove(load_halfmove),
        .load_busy(load_busy), .load_valid(load_valid),
        .busy(busy), .done(done), .move_legal(move_legal), .reason(reason),
        .turn(turn), .status(status), .winner(winner),
        .rd_addr(rd_addr), .rd_data(rd_data)
    );

    integer fd, fo, r, i, cyc;
    reg [8*8-1:0] op;
    reg [8*64-1:0] tname;
    integer a0, a1, a2, a3, a4, a5;
    reg [255:0] bhex;
    // expected
    integer e_done, e_legal, e_reason, e_turn, e_status, e_winner, e_lv;
    reg [255:0] e_board, g_board;
    integer test_failed, skip, opn, eof;
    integer n_tests, n_fail;

    task read_board(output [255:0] bv);
        integer k;
        begin
            for (k = 0; k < 64; k = k + 1) begin
                rd_addr = k[5:0];
                #1;
                bv[4*k +: 4] = rd_data;
            end
        end
    endtask

    task fail(input [8*200-1:0] msg);
        begin
            if (!test_failed)
                $fdisplay(fo, "FAIL %0s op=%0d %0s", tname, opn, msg);
            test_failed = 1;
            skip = 1;
        end
    endtask

    // compare all outputs and the board with expectations
    task check_outputs(input [8*16-1:0] where);
        begin
            read_board(g_board);
            if (done !== e_done[0] || move_legal !== e_legal[0] || reason !== e_reason[3:0] ||
                turn !== e_turn[0] || status !== e_status[1:0] || winner !== e_winner[1:0] ||
                load_valid !== e_lv[0] || g_board !== e_board) begin
                if (!test_failed)
                    $fdisplay(fo, "FAIL %0s op=%0d %0s exp done=%0d legal=%0d reason=%0d turn=%0d status=%0d winner=%0d load_valid=%0d board=%h got done=%b legal=%b reason=%0d turn=%b status=%0d winner=%0d load_valid=%b board=%h",
                        tname, opn, where, e_done, e_legal, e_reason, e_turn, e_status, e_winner, e_lv, e_board,
                        done, move_legal, reason, turn, status, winner, load_valid, g_board);
                test_failed = 1;
                skip = 1;
            end
        end
    endtask

    task read_expect;
        begin
            r = $fscanf(fd, " %d %d %d %d %d %d %d %h", e_done, e_legal, e_reason, e_turn, e_status, e_winner, e_lv, e_board);
        end
    endtask

    task end_test;
        begin
            if (n_tests > 0 && !test_failed) $fdisplay(fo, "PASS %0s", tname);
            if (n_tests > 0 && test_failed) n_fail = n_fail + 1;
        end
    endtask

    // wait for posedge, then settle
    task step;
        begin
            @(posedge clk); #1;
        end
    endtask

    initial begin : main
        reg [8*512-1:0] vecpath, outpath;
        if (!$value$plusargs("VEC=%s", vecpath)) begin $display("ERROR: no +VEC"); $finish; end
        if (!$value$plusargs("OUT=%s", outpath)) begin $display("ERROR: no +OUT"); $finish; end
        fd = $fopen(vecpath, "r");
        fo = $fopen(outpath, "w");
        if (fd == 0 || fo == 0) begin $display("ERROR: cannot open files"); $finish; end
        n_tests = 0; n_fail = 0; test_failed = 0; skip = 0; opn = 0;
        // drive inputs away from posedge: we always change inputs at time posedge+1
        @(posedge clk); #1;
        eof = 0;
        while (!eof) begin
            r = $fscanf(fd, " %s", op);
            if (r != 1) begin
                eof = 1;
            end else if (op == "T") begin
                end_test;
                r = $fscanf(fd, " %s", tname);
                n_tests = n_tests + 1;
                test_failed = 0; skip = 0; opn = 0;
            end else if (op == "R") begin
                opn = opn + 1;
                read_expect;
                rst = 1; move_sel = 0; load_en = 0;
                step; step;
                rst = 0;
                step;
                if (!skip) begin
                    if (busy !== 1'b0 || load_busy !== 1'b0) fail("after reset busy/load_busy not 0");
                    if (!skip) check_outputs("reset");
                end
            end else if (op == "M" || op == "I") begin
                opn = opn + 1;
                r = $fscanf(fd, " %d %d %d", a0, a1, a2);
                read_expect;
                if (!skip) begin
                    from_sq = a0[5:0]; to_sq = a1[5:0]; promo = a2[1:0];
                    move_sel = 1;
                    step;                       // accepted on this edge (if allowed)
                    move_sel = 0;
                    from_sq = $random; to_sq = $random; promo = $random;  // inputs only valid on the accept edge
                    if (op == "M") begin
                        if (busy !== 1'b1 || done !== 1'b0) fail("cycle after move_sel: expected busy=1 done=0");
                        cyc = 1;
                        while (!skip && busy === 1'b1) begin
                            if (done !== 1'b0) fail("done high while busy");
                            if (cyc >= MAXCYC) fail("move did not complete within 100000 cycles");
                            step;
                            cyc = cyc + 1;
                        end
                        if (!skip && done !== 1'b1) fail("busy fell but done did not rise in the same cycle");
                        if (!skip) check_outputs("after move");
                        for (i = 0; i < HOLD_WIN && !skip; i = i + 1) begin
                            step;
                            if (busy !== 1'b0) fail("busy rose without a new move");
                            if (!skip) check_outputs("hold");
                        end
                    end else begin
                        for (i = 0; i < IGNORE_WIN && !skip; i = i + 1) begin
                            if (busy !== 1'b0) fail("move after game end was not ignored (busy rose)");
                            step;
                        end
                        if (!skip) check_outputs("ignored move");
                    end
                end
            end else if (op == "L") begin
                opn = opn + 1;
                r = $fscanf(fd, " %h %d %d %d %d %d", bhex, a0, a1, a2, a3, a4);
                read_expect;
                if (!skip) begin
                    load_board = bhex; load_side = a0[0]; load_castle = a1[3:0];
                    load_ep_valid = a2[0]; load_ep_file = a3[2:0]; load_halfmove = a4[6:0];
                    load_en = 1;
                    step;
                    load_en = 0;
                    load_board = {8{$random}}; load_side = $random; load_castle = $random;
                    load_ep_valid = $random; load_ep_file = $random; load_halfmove = $random;
                    if (load_busy !== 1'b1) fail("cycle after load_en: expected load_busy=1");
                    cyc = 1;
                    while (!skip && load_busy === 1'b1) begin
                        if (cyc >= MAXCYC) fail("load did not complete within 100000 cycles");
                        step;
                        cyc = cyc + 1;
                    end
                    if (!skip && busy !== 1'b0) fail("busy not 0 after load");
                    if (!skip) check_outputs("after load");
                    for (i = 0; i < HOLD_WIN && !skip; i = i + 1) begin
                        step;
                        if (busy !== 1'b0 || load_busy !== 1'b0) fail("busy/load_busy rose without a new request");
                        if (!skip) check_outputs("hold");
                    end
                end
            end else begin
                $display("ERROR: bad op %0s", op);
                $fdisplay(fo, "ERROR bad vector op");
                $finish;
            end
        end
        end_test;
        $fdisplay(fo, "SUMMARY tests=%0d failed=%0d", n_tests, n_fail);
        $fclose(fo);
        $finish;
    end
endmodule
