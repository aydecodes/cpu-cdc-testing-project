`timescale 1ns/1ps
// =============================================================================
// Bus-functional models used by tb_converter.sv
//   tb_periph_model : peripheral with 256 x 8-bit registers, fixed response
//                     latency, random req_ready stalls, protocol checks and a
//                     log of every byte access (used by the scoreboard).
//   tb_cpu_model    : CPU master with one outstanding request, protocol
//                     monitor and directed / random access tasks.
// =============================================================================

// -----------------------------------------------------------------------------
module tb_periph_model #(
    parameter integer ID  = 0,
    parameter integer LAT = 2          // response raised LAT cycles after accept
) (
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
    input  wire [1:0] tag               // CPU served (white-box, for attribution only)
);
    localparam integer LOGN = 1 << 16;
    localparam integer S_IDLE = 0, S_WAIT = 1, S_RSP = 2;

    reg  [7:0] mem [0:255];
    integer    stall_pct;              // % of idle cycles with req_ready = 0
    integer    lat;                    // response latency (default LAT)
    integer    rs;                     // random state
    integer    errors;

    // byte access log
    reg        log_wr    [0:LOGN-1];
    reg  [7:0] log_addr  [0:LOGN-1];
    reg  [7:0] log_data  [0:LOGN-1];   // wdata (write) or returned data (read)
    real       log_treq  [0:LOGN-1];   // request transfer time
    real       log_trsp  [0:LOGN-1];   // response transfer time (0 = pending)
    reg        log_claim [0:LOGN-1];   // matched to a CPU access by scoreboard
    reg  [1:0] log_tag   [0:LOGN-1];   // CPU the converter was serving
    integer    nlog;                   // accepted requests
    integer    ndone;                  // transferred responses

    integer    state;
    integer    cnt;
    reg  [7:0] rd;
    reg        pv, pr, pw;             // previous-edge request snapshot
    reg  [7:0] pa, pd;

    initial begin
        stall_pct = 0; lat = LAT; rs = 7 + 13 * ID; errors = 0; nlog = 0; ndone = 0;
        state = S_IDLE; cnt = 0; rd = 0;
        req_ready = 1'b0; rsp_valid = 1'b0; rsp_rdata = 8'h00;
        pv = 1'b0; pr = 1'b0; pw = 1'b0; pa = 8'h00; pd = 8'h00;
    end

    task automatic perr(input [8*80-1:0] msg);
        begin
            errors = errors + 1;
            $display("[%0t] ERROR periph%0d: %0s", $time, ID, msg);
        end
    endtask

    always @(posedge clk) begin
        if (rst) begin
            req_ready <= 1'b0;
            rsp_valid <= 1'b0;
            state = S_IDLE;
            pv = 1'b0;
            if (req_valid === 1'b1) perr("req_valid asserted during reset");
        end else begin
            // --- converter-side protocol checks -----------------------------
            if (req_valid !== 1'b0 && req_valid !== 1'b1) perr("req_valid is X/Z");
            if (pv && !pr) begin
                if (req_valid !== 1'b1)
                    perr("request withdrawn before it was accepted");
                else if (req_write !== pw || req_addr !== pa || req_wdata !== pd)
                    perr("request changed while valid and not ready");
            end
            if (state == S_RSP && rsp_ready !== 1'b0 && rsp_ready !== 1'b1)
                perr("rsp_ready is X/Z");
            pv = (req_valid === 1'b1); pr = req_ready;
            pw = req_write; pa = req_addr; pd = req_wdata;

            // --- peripheral behaviour ----------------------------------------
            case (state)
                S_IDLE: begin
                    if (req_valid === 1'b1 && req_ready) begin
                        if (nlog >= LOGN) begin
                            perr("log overflow"); $finish;
                        end
                        log_wr[nlog]    = req_write;
                        log_addr[nlog]  = req_addr;
                        log_treq[nlog]  = $realtime;
                        log_trsp[nlog]  = 0.0;
                        log_claim[nlog] = 1'b0;
                        log_tag[nlog]   = tag;
                        if (req_write) begin
                            mem[req_addr]  = req_wdata;
                            rd             = 8'h00;
                            log_data[nlog] = req_wdata;
                        end else begin
                            rd             = mem[req_addr];
                            log_data[nlog] = rd;
                        end
                        nlog      = nlog + 1;
                        req_ready <= 1'b0;          // busy until response taken
                        cnt       = 1;
                        state     = S_WAIT;
                    end else begin
                        req_ready <= (($unsigned($random(rs)) % 100) >= stall_pct);
                    end
                end
                S_WAIT: begin
                    if (cnt >= lat) begin
                        rsp_valid <= 1'b1;
                        rsp_rdata <= rd;
                        state     = S_RSP;
                    end else begin
                        cnt = cnt + 1;
                    end
                end
                S_RSP: begin
                    if (rsp_ready === 1'b1) begin   // response transfers now
                        log_trsp[ndone] = $realtime;
                        ndone     = ndone + 1;
                        rsp_valid <= 1'b0;
                        rsp_rdata <= 8'h00;
                        req_ready <= (($unsigned($random(rs)) % 100) >= stall_pct);
                        state     = S_IDLE;
                    end
                end
                default: state = S_IDLE;
            endcase
        end
    end
endmodule

// -----------------------------------------------------------------------------
module tb_cpu_model #(
    parameter integer ID = 0,
    parameter integer W  = 32
) (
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
    integer rs;                 // random state
    integer errors;
    integer n_req, n_rsp;       // transfers seen by the monitor
    integer n_acc;              // accesses completed by the access task
    reg     rv_q;
    integer timeout_cycles;
    // random traffic configuration
    integer p1_pct;             // % of accesses that go to peripheral 1
    integer wr_pct;             // % of writes
    integer gap_max;            // max idle cycles between accesses
    integer addr_mode;          // 0 any, 1 private region, 2 hot spot (overlap)
    reg     aligned;            // caller guarantees: called right after a posedge
    integer n_b2b;              // requests driven in the edge of the previous response

    initial begin
        req_valid = 1'b0; req_write = 1'b0; req_periph = 1'b0;
        req_addr = 8'h00; req_wdata = {W{1'b0}};
        rs = 101 + 17 * ID; errors = 0; n_req = 0; n_rsp = 0; n_acc = 0;
        rv_q = 1'b0; timeout_cycles = 400000; aligned = 1'b0; n_b2b = 0;
        p1_pct = 30; wr_pct = 50; gap_max = 6; addr_mode = 0;
    end

    task automatic cerr(input [8*80-1:0] msg);
        begin
            errors = errors + 1;
            $display("[%0t] ERROR cpu%0d: %0s", $time, ID, msg);
        end
    endtask

    // ---------------------------------------------------- protocol monitor
    always @(posedge clk) begin
        if (rst) begin
            rv_q <= 1'b0;
            if (rsp_valid === 1'b1) cerr("rsp_valid asserted during reset");
        end else begin
            if (rsp_valid !== 1'b0 && rsp_valid !== 1'b1) cerr("rsp_valid is X/Z");
            if (req_valid === 1'b1 && req_ready !== 1'b0 && req_ready !== 1'b1)
                cerr("req_ready is X/Z");
            if (req_valid === 1'b1 && req_ready === 1'b1) n_req = n_req + 1;
            if (rsp_valid === 1'b1) begin
                n_rsp = n_rsp + 1;
                if (rv_q)          cerr("rsp_valid high for more than one cycle");
                if (n_rsp > n_req) cerr("response without outstanding request");
            end
            rv_q <= (rsp_valid === 1'b1);
        end
    end

    // ------------------------------------------------------ one access
    // Presents the request, waits for the transfer, then for the response,
    // and hands everything to the scoreboard in the top level.
    task automatic access(input integer w, input integer p, input [7:0] a,
                          input [W-1:0] d, output [W-1:0] r);
        real    t_req, t_rsp;
        integer guard;
        reg [W-1:0] rdat;
        begin
            // Unless the caller is already aligned to a clock edge, synchronize
            // first, so the request is always driven (with NBAs) right after a
            // clock edge. Driving at an arbitrary time could coincide with an
            // edge and create a zero-width valid pulse.
            if (!aligned) @(posedge clk);
            aligned = 1'b0;
            req_write  <= w[0];
            req_periph <= p[0];
            req_addr   <= a;
            req_wdata  <= d;
            req_valid  <= 1'b1;
            guard = 0;
            @(posedge clk);
            while (req_ready !== 1'b1) begin
                guard = guard + 1;
                if (guard > timeout_cycles) begin
                    cerr("request never accepted (timeout)");
                    tb_converter.fatal_end("cpu request timeout");
                end
                @(posedge clk);
            end
            t_req = $realtime;
            // request transferred at this edge; payload becomes don't-care
            req_valid  <= 1'b0;
            req_write  <= $random(rs);
            req_periph <= $random(rs);
            req_addr   <= $random(rs);
            req_wdata  <= $random(rs);
            guard = 0;
            @(posedge clk);
            while (rsp_valid !== 1'b1) begin
                guard = guard + 1;
                if (guard > timeout_cycles) begin
                    cerr("no response (timeout)");
                    tb_converter.fatal_end("cpu response timeout");
                end
                @(posedge clk);
            end
            t_rsp = $realtime;          // response received at this edge
            rdat  = rsp_rdata;
            r     = rdat;
            n_acc = n_acc + 1;
            tb_converter.sb_check(ID, w, p, a, d, rdat, t_req, t_rsp);
        end
    endtask

    function automatic [7:0] pick_addr(input integer mode);
        integer v;
        begin
            v = $unsigned($random(rs));
            case (mode)
                1: begin   // private regions, no overlap between CPUs
                    case (ID)
                        0:       pick_addr = 8'h04 + (v % 77);           // 0x04..0x53
                        1:       pick_addr = 8'h54 + (v % 78);           // 0x54..0xA3
                        default: pick_addr = (8'hA4 + (v % 94)) & 8'hFF; // 0xA4..0x03 (wraps)
                    endcase
                end
                2: begin   // hot spot around the wrap point, heavy overlap
                    case (v % 6)
                        0: pick_addr = 8'hFC; 1: pick_addr = 8'hFD; 2: pick_addr = 8'hFE;
                        3: pick_addr = 8'hFF; 4: pick_addr = 8'h00; default: pick_addr = 8'h01;
                    endcase
                end
                default: pick_addr = v[7:0];
            endcase
        end
    endfunction

    // --------------------------------------------- random access stream
    task automatic run_random(input integer n);
        integer k, gap, w, p;
        reg [7:0]   a;
        reg [W-1:0] d, r;
        begin
            $display("[%0t] cpu%0d: %0d random accesses, p1 %0d%%, writes %0d%%, gap 0..%0d, address mode %0d",
                     $time, ID, n, p1_pct, wr_pct, gap_max, addr_mode);
            for (k = 0; k < n; k = k + 1) begin
                gap = (gap_max > 0) ? ($unsigned($random(rs)) % (gap_max + 1)) : 0;
                repeat (gap) @(posedge clk);
                // after the previous access (returns right at the edge where the
                // response was received) or after a gap we are edge aligned; with
                // gap 0 the next request is driven in the response cycle's edge
                aligned = (k > 0) || (gap > 0);
                if (k > 0 && gap == 0) n_b2b = n_b2b + 1;
                w = (($unsigned($random(rs)) % 100) < wr_pct);
                p = (($unsigned($random(rs)) % 100) < p1_pct);
                a = pick_addr(addr_mode);
                d = $random(rs);
                if (($unsigned($random(rs)) % 8) == 0) d = {W{1'b1}};
                access(w, p, a, d, r);
            end
        end
    endtask
endmodule
