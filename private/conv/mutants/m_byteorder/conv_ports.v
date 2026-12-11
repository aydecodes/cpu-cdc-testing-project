// CPU-side and peripheral-side ports of converter_top.

// ---------------------------------------------------------------------------
// CPU port: request async FIFO (cpu -> conv), response async FIFO (conv -> cpu)
// Request word to the core: {write, periph, addr[7:0], wdata[31:0]} = 42 bits
// ---------------------------------------------------------------------------
module conv_cpu_port #(
    parameter W = 32
) (
    input  wire         rst,          // raw asynchronous reset
    input  wire         cpu_clk,
    input  wire         req_valid,
    output wire         req_ready,
    input  wire         req_write,
    input  wire         req_periph,
    input  wire [7:0]   req_addr,
    input  wire [W-1:0] req_wdata,
    output reg          rsp_valid,
    output reg  [W-1:0] rsp_rdata,

    input  wire         conv_clk,
    input  wire         conv_rst,
    output wire         creq_nempty,
    output wire [41:0]  creq_data,
    input  wire         creq_pop,
    input  wire         crsp_push,
    input  wire [31:0]  crsp_data,
    output wire         crsp_full
);
    wire cpu_rst;
    conv_rst_sync u_rs (.clk(cpu_clk), .rst_in(rst), .rst_out(cpu_rst));

    wire        req_full;
    wire [31:0] wd32 = req_wdata;   // zero-extended to 32 bits

    assign req_ready = ~req_full & ~cpu_rst;

    wire creq_empty;
    conv_afifo #(.W(42), .A(2)) u_req (
        .wclk(cpu_clk), .wrst(cpu_rst),
        .wen(req_valid & req_ready),
        .wdata({req_write, req_periph, req_addr, wd32}),
        .wfull(req_full),
        .rclk(conv_clk), .rrst(conv_rst),
        .ren(creq_pop), .rdata(creq_data), .rempty(creq_empty)
    );
    assign creq_nempty = ~creq_empty;

    wire        rsp_empty;
    wire [31:0] rsp_d;
    conv_afifo #(.W(32), .A(2)) u_rsp (
        .wclk(conv_clk), .wrst(conv_rst),
        .wen(crsp_push), .wdata(crsp_data), .wfull(crsp_full),
        .rclk(cpu_clk), .rrst(cpu_rst),
        .ren(1'b1), .rdata(rsp_d), .rempty(rsp_empty)
    );

    always @(posedge cpu_clk or posedge cpu_rst) begin
        if (cpu_rst) begin
            rsp_valid <= 1'b0;
            rsp_rdata <= {W{1'b0}};
        end else begin
            rsp_valid <= ~rsp_empty;
            if (~rsp_empty) rsp_rdata <= rsp_d[W-1:0];
        end
    end
endmodule

// ---------------------------------------------------------------------------
// Peripheral port: command async FIFO (conv -> periph), byte engine in the
// peripheral domain, byte-response async FIFO (periph -> conv).
// Command word: {cpu[1:0], write, addr[7:0], wdata[31:0]} = 43 bits
// Response word: {cpu[1:0], k[1:0], rdata[7:0]} = 12 bits (one per byte)
// ---------------------------------------------------------------------------
module conv_periph_port (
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

    input  wire        conv_clk,
    input  wire        conv_rst,
    input  wire        pcmd_push,
    input  wire [42:0] pcmd_data,
    output wire        pcmd_full,
    output wire        prsp_nempty,
    output wire [11:0] prsp_data,
    input  wire        prsp_pop
);
    wire p_rst;
    conv_rst_sync u_rs (.clk(p_clk), .rst_in(rst), .rst_out(p_rst));

    wire        cmd_empty;
    wire [42:0] cmd_d;
    reg         cmd_pop;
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

    localparam S_IDLE = 2'd0, S_REQ = 2'd1, S_RSP = 2'd2;
    reg [1:0]  state;
    reg [7:0]  base;
    reg [31:0] wd;
    reg [1:0]  last_k;

    assign p_rsp_ready = (state == S_RSP) & ~rsp_full;
    assign rsp_push    = p_rsp_valid & p_rsp_ready;

    always @(*) cmd_pop = (state == S_IDLE) & ~cmd_empty;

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
        end else begin
            case (state)
            S_IDLE: if (~cmd_empty) begin
                cur_cpu     <= cmd_d[42:41];
                p_req_write <= cmd_d[40];
                base        <= cmd_d[39:32];
                wd          <= cmd_d[31:0];
                last_k      <= (cmd_d[42:41] == 2'd0) ? 2'd3 : 2'd2;
                k           <= 2'd0;
                p_req_addr  <= cmd_d[39:32] + ((cmd_d[42:41] == 2'd0) ? 8'd3 : 8'd2); // MUTANT: MSB-first addressing
                p_req_wdata <= cmd_d[7:0];
                p_req_valid <= 1'b1;
                state       <= S_REQ;
            end
            S_REQ: if (p_req_ready) begin
                p_req_valid <= 1'b0;
                state       <= S_RSP;
            end
            S_RSP: if (rsp_push) begin
                if (k == last_k) begin
                    state <= S_IDLE;
                end else begin
                    k           <= k + 2'd1;
                    p_req_addr  <= base + {6'd0, last_k} - {6'd0, k} - 8'd1; // MUTANT
                    p_req_wdata <= (k == 2'd0) ? wd[15:8] :
                                   (k == 2'd1) ? wd[23:16] : wd[31:24];
                    p_req_valid <= 1'b1;
                    state       <= S_REQ;
                end
            end
            default: state <= S_IDLE;
            endcase
        end
    end
endmodule
