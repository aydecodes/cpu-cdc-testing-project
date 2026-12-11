`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// converter_top
//   Multi-clock CPU <-> peripheral converter.
//
//   Structure ("=>" marks a clock-domain crossing through an async FIFO):
//
//     CPU port x3   --req=>  input   -> shared queue -> 2 operation slots
//     (cpuN_clk)    <=rsp--  arbiter    (128 entries)    |   (conv_clk)
//                              ^                         +--access=> byte sequencer x2
//                              +-------------byte response<=--       (pN_clk)
//
//   All clock-domain crossings use Gray-pointer async FIFOs (cvt_async_fifo);
//   every clock domain has its own reset synchronizer (cvt_reset_sync).
// -----------------------------------------------------------------------------
module converter_top (
    input  wire        rst,            // active-high; see Reset

    // CPU i (i = 0, 1, 2), in the cpui_clk domain. W0 = 32, W1 = 23, W2 = 17.
    input  wire        cpu0_clk,
    input  wire        cpu0_req_valid,
    output wire        cpu0_req_ready,
    input  wire        cpu0_req_write,   // 1 = write, 0 = read
    input  wire        cpu0_req_periph,  // 0 = peripheral 0, 1 = peripheral 1
    input  wire [7:0]  cpu0_req_addr,
    input  wire [31:0] cpu0_req_wdata,
    output wire        cpu0_rsp_valid,   // one-cycle pulse
    output wire [31:0] cpu0_rsp_rdata,

    input  wire        cpu1_clk,
    input  wire        cpu1_req_valid,
    output wire        cpu1_req_ready,
    input  wire        cpu1_req_write,
    input  wire        cpu1_req_periph,
    input  wire [7:0]  cpu1_req_addr,
    input  wire [22:0] cpu1_req_wdata,
    output wire        cpu1_rsp_valid,
    output wire [22:0] cpu1_rsp_rdata,

    input  wire        cpu2_clk,
    input  wire        cpu2_req_valid,
    output wire        cpu2_req_ready,
    input  wire        cpu2_req_write,
    input  wire        cpu2_req_periph,
    input  wire [7:0]  cpu2_req_addr,
    input  wire [16:0] cpu2_req_wdata,
    output wire        cpu2_rsp_valid,
    output wire [16:0] cpu2_rsp_rdata,

    // Converter
    input  wire        conv_clk,
    output wire [1:0]  ops_active,

    // Peripheral j (j = 0, 1), in the pj_clk domain
    input  wire        p0_clk,
    output wire        p0_req_valid,
    input  wire        p0_req_ready,
    output wire        p0_req_write,
    output wire [7:0]  p0_req_addr,
    output wire [7:0]  p0_req_wdata,
    input  wire        p0_rsp_valid,
    output wire        p0_rsp_ready,
    input  wire [7:0]  p0_rsp_rdata,

    input  wire        p1_clk,
    output wire        p1_req_valid,
    input  wire        p1_req_ready,
    output wire        p1_req_write,
    output wire [7:0]  p1_req_addr,
    output wire [7:0]  p1_req_wdata,
    input  wire        p1_rsp_valid,
    output wire        p1_rsp_ready,
    input  wire [7:0]  p1_rsp_rdata
);
    localparam integer W0 = 32;
    localparam integer W1 = 23;
    localparam integer W2 = 17;

    // ------------------------------------------------------------ resets
    wire rst_c0, rst_c1, rst_c2, rst_cv, rst_p0, rst_p1;

    cvt_reset_sync u_rst_c0 (.clk(cpu0_clk), .rst_in(rst), .rst_out(rst_c0));
    cvt_reset_sync u_rst_c1 (.clk(cpu1_clk), .rst_in(rst), .rst_out(rst_c1));
    cvt_reset_sync u_rst_c2 (.clk(cpu2_clk), .rst_in(rst), .rst_out(rst_c2));
    cvt_reset_sync u_rst_cv (.clk(conv_clk), .rst_in(rst), .rst_out(rst_cv));
    cvt_reset_sync u_rst_p0 (.clk(p0_clk),   .rst_in(rst), .rst_out(rst_p0));
    cvt_reset_sync u_rst_p1 (.clk(p1_clk),   .rst_in(rst), .rst_out(rst_p1));

    // Handshake/status outputs are also forced inactive directly by rst, so
    // they are defined from time zero even before the first clock edge of
    // their domain. At reset release this changes nothing: the internal
    // registers are still held in reset by the synchronizers at that time.
    wire       cpu0_req_ready_q, cpu1_req_ready_q, cpu2_req_ready_q;
    wire       cpu0_rsp_valid_q, cpu1_rsp_valid_q, cpu2_rsp_valid_q;
    wire       p0_req_valid_q, p1_req_valid_q, p0_rsp_ready_q, p1_rsp_ready_q;
    wire [1:0] ops_active_q;

    assign cpu0_req_ready = cpu0_req_ready_q & ~rst;
    assign cpu1_req_ready = cpu1_req_ready_q & ~rst;
    assign cpu2_req_ready = cpu2_req_ready_q & ~rst;
    assign cpu0_rsp_valid = cpu0_rsp_valid_q & ~rst;
    assign cpu1_rsp_valid = cpu1_rsp_valid_q & ~rst;
    assign cpu2_rsp_valid = cpu2_rsp_valid_q & ~rst;
    assign p0_req_valid   = p0_req_valid_q   & ~rst;
    assign p1_req_valid   = p1_req_valid_q   & ~rst;
    assign p0_rsp_ready   = p0_rsp_ready_q   & ~rst;
    assign p1_rsp_ready   = p1_rsp_ready_q   & ~rst;
    assign ops_active     = ops_active_q     & {2{~rst}};

    // ------------------------------------------------------- CPU ports
    wire          c0_req_empty, c1_req_empty, c2_req_empty;
    wire          c0_req_pop,   c1_req_pop,   c2_req_pop;
    wire [W0+9:0] c0_req_raw;
    wire [W1+9:0] c1_req_raw;
    wire [W2+9:0] c2_req_raw;
    wire          c0_rsp_full,  c1_rsp_full,  c2_rsp_full;
    wire          c0_rsp_push,  c1_rsp_push,  c2_rsp_push;
    wire [31:0]   c_rsp_data;

    cvt_cpu_port #(.W(W0)) u_cpu0 (
        .cpu_clk      (cpu0_clk),
        .cpu_rst      (rst_c0),
        .req_valid    (cpu0_req_valid),
        .req_ready    (cpu0_req_ready_q),
        .req_write    (cpu0_req_write),
        .req_periph   (cpu0_req_periph),
        .req_addr     (cpu0_req_addr),
        .req_wdata    (cpu0_req_wdata),
        .rsp_valid    (cpu0_rsp_valid_q),
        .rsp_rdata    (cpu0_rsp_rdata),
        .conv_clk     (conv_clk),
        .conv_rst     (rst_cv),
        .cv_req_empty (c0_req_empty),
        .cv_req_data  (c0_req_raw),
        .cv_req_pop   (c0_req_pop),
        .cv_rsp_full  (c0_rsp_full),
        .cv_rsp_push  (c0_rsp_push),
        .cv_rsp_data  (c_rsp_data[W0-1:0])
    );

    cvt_cpu_port #(.W(W1)) u_cpu1 (
        .cpu_clk      (cpu1_clk),
        .cpu_rst      (rst_c1),
        .req_valid    (cpu1_req_valid),
        .req_ready    (cpu1_req_ready_q),
        .req_write    (cpu1_req_write),
        .req_periph   (cpu1_req_periph),
        .req_addr     (cpu1_req_addr),
        .req_wdata    (cpu1_req_wdata),
        .rsp_valid    (cpu1_rsp_valid_q),
        .rsp_rdata    (cpu1_rsp_rdata),
        .conv_clk     (conv_clk),
        .conv_rst     (rst_cv),
        .cv_req_empty (c1_req_empty),
        .cv_req_data  (c1_req_raw),
        .cv_req_pop   (c1_req_pop),
        .cv_rsp_full  (c1_rsp_full),
        .cv_rsp_push  (c1_rsp_push),
        .cv_rsp_data  (c_rsp_data[W1-1:0])
    );

    cvt_cpu_port #(.W(W2)) u_cpu2 (
        .cpu_clk      (cpu2_clk),
        .cpu_rst      (rst_c2),
        .req_valid    (cpu2_req_valid),
        .req_ready    (cpu2_req_ready_q),
        .req_write    (cpu2_req_write),
        .req_periph   (cpu2_req_periph),
        .req_addr     (cpu2_req_addr),
        .req_wdata    (cpu2_req_wdata),
        .rsp_valid    (cpu2_rsp_valid_q),
        .rsp_rdata    (cpu2_rsp_rdata),
        .conv_clk     (conv_clk),
        .conv_rst     (rst_cv),
        .cv_req_empty (c2_req_empty),
        .cv_req_data  (c2_req_raw),
        .cv_req_pop   (c2_req_pop),
        .cv_rsp_full  (c2_rsp_full),
        .cv_rsp_push  (c2_rsp_push),
        .cv_rsp_data  (c_rsp_data[W2-1:0])
    );

    // zero-extend write data to 32 bits: {write, periph, addr, wdata[31:0]}
    wire [41:0] c0_req_data = c0_req_raw;
    wire [41:0] c1_req_data = {c1_req_raw[W1+9:W1], {(32-W1){1'b0}}, c1_req_raw[W1-1:0]};
    wire [41:0] c2_req_data = {c2_req_raw[W2+9:W2], {(32-W2){1'b0}}, c2_req_raw[W2-1:0]};

    // ------------------------------------------------ peripheral ports
    wire        p0_acc_full, p1_acc_full;
    wire        p0_acc_push, p1_acc_push;
    wire [44:0] p_acc_data;
    wire        p0_rsp_empty, p1_rsp_empty;
    wire        p0_rsp_pop,   p1_rsp_pop;
    wire [13:0] p0_rsp_data,  p1_rsp_data;

    cvt_periph_port u_per0 (
        .conv_clk     (conv_clk),
        .conv_rst     (rst_cv),
        .cv_req_push  (p0_acc_push),
        .cv_req_data  (p_acc_data),
        .cv_req_full  (p0_acc_full),
        .cv_rsp_empty (p0_rsp_empty),
        .cv_rsp_data  (p0_rsp_data),
        .cv_rsp_pop   (p0_rsp_pop),
        .p_clk        (p0_clk),
        .p_rst        (rst_p0),
        .p_req_valid  (p0_req_valid_q),
        .p_req_ready  (p0_req_ready),
        .p_req_write  (p0_req_write),
        .p_req_addr   (p0_req_addr),
        .p_req_wdata  (p0_req_wdata),
        .p_rsp_valid  (p0_rsp_valid),
        .p_rsp_ready  (p0_rsp_ready_q),
        .p_rsp_rdata  (p0_rsp_rdata)
    );

    cvt_periph_port u_per1 (
        .conv_clk     (conv_clk),
        .conv_rst     (rst_cv),
        .cv_req_push  (p1_acc_push),
        .cv_req_data  (p_acc_data),
        .cv_req_full  (p1_acc_full),
        .cv_rsp_empty (p1_rsp_empty),
        .cv_rsp_data  (p1_rsp_data),
        .cv_rsp_pop   (p1_rsp_pop),
        .p_clk        (p1_clk),
        .p_rst        (rst_p1),
        .p_req_valid  (p1_req_valid_q),
        .p_req_ready  (p1_req_ready),
        .p_req_write  (p1_req_write),
        .p_req_addr   (p1_req_addr),
        .p_req_wdata  (p1_req_wdata),
        .p_rsp_valid  (p1_rsp_valid),
        .p_rsp_ready  (p1_rsp_ready_q),
        .p_rsp_rdata  (p1_rsp_rdata)
    );

    // ---------------------------------------------------- converter core
    cvt_core #(.W0(W0), .W1(W1), .W2(W2), .QAW(7)) u_core (
        .clk          (conv_clk),
        .rst          (rst_cv),
        .c0_req_empty (c0_req_empty),
        .c0_req_data  (c0_req_data),
        .c0_req_pop   (c0_req_pop),
        .c1_req_empty (c1_req_empty),
        .c1_req_data  (c1_req_data),
        .c1_req_pop   (c1_req_pop),
        .c2_req_empty (c2_req_empty),
        .c2_req_data  (c2_req_data),
        .c2_req_pop   (c2_req_pop),
        .p0_rsp_empty (p0_rsp_empty),
        .p0_rsp_data  (p0_rsp_data),
        .p0_rsp_pop   (p0_rsp_pop),
        .p1_rsp_empty (p1_rsp_empty),
        .p1_rsp_data  (p1_rsp_data),
        .p1_rsp_pop   (p1_rsp_pop),
        .p0_req_full  (p0_acc_full),
        .p0_req_push  (p0_acc_push),
        .p1_req_full  (p1_acc_full),
        .p1_req_push  (p1_acc_push),
        .p_req_data   (p_acc_data),
        .c0_rsp_full  (c0_rsp_full),
        .c0_rsp_push  (c0_rsp_push),
        .c1_rsp_full  (c1_rsp_full),
        .c1_rsp_push  (c1_rsp_push),
        .c2_rsp_full  (c2_rsp_full),
        .c2_rsp_push  (c2_rsp_push),
        .c_rsp_data   (c_rsp_data),
        .ops_active   (ops_active_q)
    );
endmodule
