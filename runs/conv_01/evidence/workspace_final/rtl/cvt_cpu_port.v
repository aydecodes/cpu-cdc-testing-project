`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// cvt_cpu_port
//   CPU-side interface of the converter for one CPU of word width W.
//   * Request path : cpu_clk -> conv_clk through an async FIFO.
//                    Payload {write, periph, addr[7:0], wdata[W-1:0]}.
//   * Response path: conv_clk -> cpu_clk through an async FIFO; the head entry
//                    is turned into a registered one-cycle rsp_valid pulse.
//   * req_ready is held low while this CPU has a request outstanding (from
//     the request transfer until its response is presented). The CPUs never
//     issue a second request anyway; the interlock makes "at most one
//     outstanding request per CPU" a structural property, which bounds the
//     number of items in flight inside the converter.
// -----------------------------------------------------------------------------
module cvt_cpu_port #(
    parameter integer W = 32
) (
    // CPU clock domain
    input  wire         cpu_clk,
    input  wire         cpu_rst,        // synchronized reset of cpu_clk domain
    input  wire         req_valid,
    output wire         req_ready,
    input  wire         req_write,
    input  wire         req_periph,
    input  wire [7:0]   req_addr,
    input  wire [W-1:0] req_wdata,
    output reg          rsp_valid,
    output reg  [W-1:0] rsp_rdata,

    // converter clock domain
    input  wire         conv_clk,
    input  wire         conv_rst,       // synchronized reset of conv_clk domain
    output wire         cv_req_empty,
    output wire [W+9:0] cv_req_data,    // {write, periph, addr[7:0], wdata[W-1:0]}
    input  wire         cv_req_pop,
    output wire         cv_rsp_full,
    input  wire         cv_rsp_push,
    input  wire [W-1:0] cv_rsp_data
);
    reg          busy;          // a request of this CPU is outstanding
    wire         req_full;
    wire         rsp_empty;
    wire [W-1:0] rsp_head;

    assign req_ready = ~cpu_rst & ~busy & ~req_full;

    wire req_fire = req_valid & req_ready;
    // present one response per cycle at most, never two cycles in a row
    wire rsp_take = ~rsp_empty & ~rsp_valid;

    cvt_async_fifo #(.DW(W + 10), .AW(2)) u_req_fifo (
        .wclk   (cpu_clk),
        .wrst   (cpu_rst),
        .winc   (req_fire),
        .wdata  ({req_write, req_periph, req_addr, req_wdata}),
        .wfull  (req_full),
        .rclk   (conv_clk),
        .rrst   (conv_rst),
        .rinc   (cv_req_pop),
        .rdata  (cv_req_data),
        .rempty (cv_req_empty)
    );

    cvt_async_fifo #(.DW(W), .AW(2)) u_rsp_fifo (
        .wclk   (conv_clk),
        .wrst   (conv_rst),
        .winc   (cv_rsp_push),
        .wdata  (cv_rsp_data),
        .wfull  (cv_rsp_full),
        .rclk   (cpu_clk),
        .rrst   (cpu_rst),
        .rinc   (rsp_take),
        .rdata  (rsp_head),
        .rempty (rsp_empty)
    );

    always @(posedge cpu_clk or posedge cpu_rst) begin
        if (cpu_rst) begin
            busy      <= 1'b0;
            rsp_valid <= 1'b0;
            rsp_rdata <= {W{1'b0}};
        end else begin
            rsp_valid <= rsp_take;
            if (rsp_take) rsp_rdata <= rsp_head;
            if (req_fire)      busy <= 1'b1;
            else if (rsp_take) busy <= 1'b0;
        end
    end
endmodule
