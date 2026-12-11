// CPU-side and peripheral-side ports of converter_top.

// ---------------------------------------------------------------------------
// CPU port: request async FIFO (cpu -> conv), response async FIFO (conv -> cpu)
// Request word : {write, target[1:0], addr[7:0], wdata[31:0]} = 43 bits
// Response word: {error, rdata[31:0]} = 33 bits
// ---------------------------------------------------------------------------
module conv_cpu_port #(
    parameter W = 32
) (
    input  wire         rst,          // raw asynchronous reset
    input  wire         cpu_clk,
    input  wire         req_valid,
    output wire         req_ready,
    input  wire         req_write,
    input  wire [1:0]   req_target,
    input  wire [7:0]   req_addr,
    input  wire [W-1:0] req_wdata,
    output reg          rsp_valid,
    output reg  [W-1:0] rsp_rdata,
    output reg          rsp_error,

    input  wire         conv_clk,
    input  wire         conv_rst,
    output wire         creq_nempty,
    output wire [42:0]  creq_data,
    input  wire         creq_pop,
    input  wire         crsp_push,
    input  wire [32:0]  crsp_data,
    output wire         crsp_full
);
    wire cpu_rst;
    conv_rst_sync u_rs (.clk(cpu_clk), .rst_in(rst), .rst_out(cpu_rst));

    wire        req_full;
    wire [31:0] wd32 = req_wdata;   // zero-extended to 32 bits

    assign req_ready = ~req_full & ~cpu_rst;

    wire creq_empty;
    conv_afifo #(.W(43), .A(2)) u_req (
        .wclk(cpu_clk), .wrst(cpu_rst),
        .wen(req_valid & req_ready),
        .wdata({req_write, req_target, req_addr, wd32}),
        .wfull(req_full),
        .rclk(conv_clk), .rrst(conv_rst),
        .ren(creq_pop), .rdata(creq_data), .rempty(creq_empty)
    );
    assign creq_nempty = ~creq_empty;

    wire        rsp_empty;
    wire [32:0] rsp_d;
    conv_afifo #(.W(33), .A(2)) u_rsp (
        .wclk(conv_clk), .wrst(conv_rst),
        .wen(crsp_push), .wdata(crsp_data), .wfull(crsp_full),
        .rclk(cpu_clk), .rrst(cpu_rst),
        .ren(1'b1), .rdata(rsp_d), .rempty(rsp_empty)
    );

    always @(posedge cpu_clk or posedge cpu_rst) begin
        if (cpu_rst) begin
            rsp_valid <= 1'b0;
            rsp_rdata <= {W{1'b0}};
            rsp_error <= 1'b0;
        end else begin
            rsp_valid <= ~rsp_empty;
            if (~rsp_empty) begin
                rsp_rdata <= rsp_d[W-1:0];
                rsp_error <= rsp_d[32];
            end
        end
    end
endmodule

// ---------------------------------------------------------------------------
// Peripheral port (pj_clk domain side of one peripheral).
//   * command async FIFO (conv -> periph): one entry per CPU access
//     {cpu[1:0], write, addr[7:0], wdata[31:0]} = 43 bits
//   * byte-response async FIFO (periph -> conv): one entry per byte handled
//     normally {cpu[1:0], k[1:0], rdata[7:0]} = 12 bits
//   * timeout handshake with the ref_clk-domain timer (conv_tmo):
//       acc_tgl toggles when the peripheral accepts a byte request; the
//       timer answers with dec_tgl/dec_to (normal or timed out).  The byte
//       response is only accepted after the decision is known, so the
//       decision is made in exactly one place (no double outcome).
//   * done_gray counts completed accesses; it advances one cycle after
//     hold_r has risen.  hold_r stays 1 for HOLD p_clk cycles after every
//     peripheral response so the clock keeps running through the
//     post-response event window.
//   * ev_gray: Gray-coded count of p_event cycles.
// ---------------------------------------------------------------------------
module conv_periph_port #(
    parameter HOLD = 5  // VARIANT: shorter post-response hold (still covers the 4-cycle window)
) (
    input  wire        rst,           // raw asynchronous reset
    input  wire        p_clk,
    output reg         p_req_valid,
    input  wire        p_req_ready,
    output reg         p_req_write,
    output reg  [7:0]  p_req_addr,
    output reg  [7:0]  p_req_wdata,
    input  wire        p_rsp_valid,
    output wire        p_rsp_ready,
    input  wire [7:0]  p_rsp_rdata,
    input  wire        p_event,

    input  wire        conv_clk,
    input  wire        conv_rst,
    input  wire        pcmd_push,
    input  wire [42:0] pcmd_data,
    output wire        pcmd_full,
    output wire        prsp_nempty,
    output wire [11:0] prsp_data,
    input  wire        prsp_pop,

    // ref_clk-domain timer handshake
    output reg         acc_tgl,
    output wire [1:0]  acc_cpu,
    input  wire        dec_tgl,
    input  wire        dec_to,

    // status towards conv_clk / ref_clk domains
    output reg  [3:0]  done_gray,
    output reg         hold_r,
    output reg  [15:0] ev_gray
);
    wire p_rst;
    conv_rst_sync u_rs (.clk(p_clk), .rst_in(rst), .rst_out(p_rst));

    wire        cmd_empty;
    wire [42:0] cmd_d;
    wire        cmd_pop;
    conv_afifo #(.W(43), .A(2)) u_cmd (
        .wclk(conv_clk), .wrst(conv_rst),
        .wen(pcmd_push), .wdata(pcmd_data), .wfull(pcmd_full),
        .rclk(p_clk), .rrst(p_rst),
        .ren(cmd_pop), .rdata(cmd_d), .rempty(cmd_empty)
    );

    wire        rsp_full;
    wire        rsp_push;
    reg  [1:0]  cur_cpu;
    reg  [1:0]  k;
    wire        prsp_empty;
    conv_afifo #(.W(12), .A(2)) u_rsp (
        .wclk(p_clk), .wrst(p_rst),
        .wen(rsp_push), .wdata({cur_cpu, k, p_rsp_rdata}), .wfull(rsp_full),
        .rclk(conv_clk), .rrst(conv_rst),
        .ren(prsp_pop), .rdata(prsp_data), .rempty(prsp_empty)
    );
    assign prsp_nempty = ~prsp_empty;
    assign acc_cpu     = cur_cpu;

    wire dec_s;
    conv_sync #(.W(1)) u_dsync (.clk(p_clk), .rst(p_rst), .d(dec_tgl), .q(dec_s));

    localparam S_IDLE = 3'd0, S_REQ = 3'd1, S_DEC = 3'd2, S_RSP = 3'd3,
               S_DISC = 3'd4, S_DONE = 3'd5;
    reg [2:0]  state;
    reg [7:0]  base;
    reg [31:0] wd;
    reg [1:0]  last_k;
    reg        dec_seen;
    reg [3:0]  done_bin;
    reg [15:0] ev_bin;
    reg [3:0]  hold_cnt;

    assign p_rsp_ready = ((state == S_RSP) & ~rsp_full) | (state == S_DISC);
    assign rsp_push    = p_rsp_valid & (state == S_RSP) & ~rsp_full;
    wire   rsp_xfer    = p_rsp_valid & p_rsp_ready;
    assign cmd_pop     = (state == S_IDLE) & ~cmd_empty;

    wire [3:0]  done_bin_n = done_bin + 4'd1;
    wire [15:0] ev_bin_n   = ev_bin + 16'd1;

    always @(posedge p_clk or posedge p_rst) begin
        if (p_rst) begin
            state       <= S_IDLE;
            p_req_valid <= 1'b0;
            p_req_write <= 1'b0;
            p_req_addr  <= 8'd0;
            p_req_wdata <= 8'd0;
            base        <= 8'd0;
            wd          <= 32'd0;
            cur_cpu     <= 2'd0;
            k           <= 2'd0;
            last_k      <= 2'd0;
            acc_tgl     <= 1'b0;
            dec_seen    <= 1'b0;
            done_bin    <= 4'd0;
            done_gray   <= 4'd0;
            hold_cnt    <= 4'd0;
            hold_r      <= 1'b0;
            ev_bin      <= 16'd0;
            ev_gray     <= 16'd0;
        end else begin
            // event counter
            if (p_event) begin
                ev_bin  <= ev_bin_n;
                ev_gray <= (ev_bin_n >> 1) ^ ev_bin_n;
            end

            // post-response clock hold
            if (rsp_xfer) begin
                hold_cnt <= HOLD;
                hold_r   <= 1'b1;
            end else if (hold_cnt != 4'd0) begin
                hold_cnt <= hold_cnt - 4'd1;
                hold_r   <= (hold_cnt != 4'd1);
            end

            case (state)
            S_IDLE: if (~cmd_empty) begin
                cur_cpu     <= cmd_d[42:41];
                p_req_write <= cmd_d[40];
                base        <= cmd_d[39:32];
                wd          <= cmd_d[31:0];
                last_k      <= (cmd_d[42:41] == 2'd0) ? 2'd3 : 2'd2;
                k           <= 2'd0;
                p_req_addr  <= cmd_d[39:32];
                p_req_wdata <= cmd_d[7:0];
                p_req_valid <= 1'b1;
                state       <= S_REQ;
            end
            S_REQ: if (p_req_ready) begin
                p_req_valid <= 1'b0;
                acc_tgl     <= ~acc_tgl;
                state       <= S_DEC;
            end
            S_DEC: if (dec_s != dec_seen) begin
                dec_seen <= dec_s;
                state    <= dec_to ? S_DISC : S_RSP;
            end
            S_RSP: if (rsp_push) begin
                if (k == last_k) begin
                    state <= S_DONE;
                end else begin
                    k           <= k + 2'd1;
                    p_req_addr  <= base + {6'd0, k} + 8'd1;
                    p_req_wdata <= (k == 2'd0) ? wd[15:8] :
                                   (k == 2'd1) ? wd[23:16] : wd[31:24];
                    p_req_valid <= 1'b1;
                    state       <= S_REQ;
                end
            end
            S_DISC: if (p_rsp_valid) begin
                state <= S_DONE;     // late response discarded, access aborted
            end
            S_DONE: begin
                done_bin  <= done_bin_n;
                done_gray <= (done_bin_n >> 1) ^ done_bin_n;
                state     <= S_IDLE;
            end
            default: state <= S_IDLE;
            endcase
        end
    end
endmodule
