`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// cvt_periph_port
//   Peripheral-side interface of the converter for one 8-bit peripheral.
//   * Access path  : conv_clk -> p_clk async FIFO (8 entries). One entry is a
//                    complete CPU access {cpu, last_idx, write, addr, wdata}.
//                    Only 3 accesses can be outstanding in the whole system
//                    (one per CPU), so this FIFO never fills and the
//                    converter never has to wait for it.
//   * Byte sequencer (p_clk): splits the access into byte requests
//                    addr+k (mod 256), k = 0..last_idx, LSB first, issuing the
//                    next byte only after the previous response was taken.
//                    The bytes of one access are therefore contiguous at the
//                    peripheral (multi-byte accesses are atomic).
//   * Response path: every peripheral response is captured on its transfer
//                    edge and sent p_clk -> conv_clk through an async FIFO,
//                    tagged {cpu, byte index, last, write, rdata}.
// -----------------------------------------------------------------------------
module cvt_periph_port (
    // converter clock domain
    input  wire        conv_clk,
    input  wire        conv_rst,
    input  wire        cv_req_push,
    input  wire [44:0] cv_req_data,     // {cpu[1:0], last_idx[1:0], write, addr[7:0], wdata[31:0]}
    output wire        cv_req_full,
    output wire        cv_rsp_empty,
    output wire [13:0] cv_rsp_data,     // {cpu[1:0], idx[1:0], last, write, rdata[7:0]}
    input  wire        cv_rsp_pop,

    // peripheral clock domain
    input  wire        p_clk,
    input  wire        p_rst,
    output reg         p_req_valid,
    input  wire        p_req_ready,
    output reg         p_req_write,
    output reg  [7:0]  p_req_addr,
    output reg  [7:0]  p_req_wdata,
    input  wire        p_rsp_valid,
    output wire        p_rsp_ready,
    input  wire [7:0]  p_rsp_rdata
);
    localparam [1:0] S_IDLE = 2'd0,     // waiting for an access
                     S_REQ  = 2'd1,     // byte request presented, waiting for ready
                     S_RSP  = 2'd2;     // waiting for the byte response

    wire        acc_empty;
    wire [44:0] acc_data;
    wire        acc_pop;
    wire        rsp_full;
    wire        rsp_push;
    wire [13:0] rsp_data;

    reg  [1:0]  state;
    reg  [1:0]  cur_cpu;
    reg  [1:0]  cur_last;
    reg         cur_write;
    reg  [31:0] cur_wdata;
    reg  [1:0]  idx;

    cvt_async_fifo #(.DW(45), .AW(3)) u_acc_fifo (
        .wclk   (conv_clk),
        .wrst   (conv_rst),
        .winc   (cv_req_push),
        .wdata  (cv_req_data),
        .wfull  (cv_req_full),
        .rclk   (p_clk),
        .rrst   (p_rst),
        .rinc   (acc_pop),
        .rdata  (acc_data),
        .rempty (acc_empty)
    );

    cvt_async_fifo #(.DW(14), .AW(2)) u_rsp_fifo (
        .wclk   (p_clk),
        .wrst   (p_rst),
        .winc   (rsp_push),
        .wdata  (rsp_data),
        .wfull  (rsp_full),
        .rclk   (conv_clk),
        .rrst   (conv_rst),
        .rinc   (cv_rsp_pop),
        .rdata  (cv_rsp_data),
        .rempty (cv_rsp_empty)
    );

    wire       is_last = (idx == cur_last);
    wire [1:0] idx_nxt = idx + 2'd1;

    reg [7:0] next_byte;
    always @* begin
        case (idx_nxt)
            2'd0:    next_byte = cur_wdata[7:0];
            2'd1:    next_byte = cur_wdata[15:8];
            2'd2:    next_byte = cur_wdata[23:16];
            default: next_byte = cur_wdata[31:24];
        endcase
    end

    assign acc_pop     = (state == S_IDLE) & ~acc_empty;
    assign p_rsp_ready = (state == S_RSP) & ~rsp_full;
    assign rsp_push    = p_rsp_ready & p_rsp_valid;
    assign rsp_data    = {cur_cpu, idx, is_last, cur_write, p_rsp_rdata};

    always @(posedge p_clk or posedge p_rst) begin
        if (p_rst) begin
            state       <= S_IDLE;
            p_req_valid <= 1'b0;
            p_req_write <= 1'b0;
            p_req_addr  <= 8'd0;
            p_req_wdata <= 8'd0;
            cur_cpu     <= 2'd0;
            cur_last    <= 2'd0;
            cur_write   <= 1'b0;
            cur_wdata   <= 32'd0;
            idx         <= 2'd0;
        end else begin
            case (state)
                S_IDLE: begin
                    if (~acc_empty) begin
                        cur_cpu     <= acc_data[44:43];
                        cur_last    <= acc_data[42:41];
                        cur_write   <= acc_data[40];
                        cur_wdata   <= acc_data[31:0];
                        idx         <= 2'd0;
                        p_req_valid <= 1'b1;
                        p_req_write <= acc_data[40];
                        p_req_addr  <= acc_data[39:32];
                        p_req_wdata <= acc_data[7:0];
                        state       <= S_REQ;
                    end
                end
                S_REQ: begin
                    // request is held stable until it is accepted
                    if (p_req_ready) begin
                        p_req_valid <= 1'b0;
                        state       <= S_RSP;
                    end
                end
                S_RSP: begin
                    if (rsp_push) begin
                        if (is_last) begin
                            state <= S_IDLE;
                        end else begin
                            idx         <= idx_nxt;
                            p_req_valid <= 1'b1;
                            p_req_addr  <= p_req_addr + 8'd1;   // wraps mod 256
                            p_req_wdata <= next_byte;
                            state       <= S_REQ;
                        end
                    end
                end
                default: state <= S_IDLE;
            endcase
        end
    end
endmodule
