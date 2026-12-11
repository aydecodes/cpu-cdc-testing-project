// converter_top (revision B): 3 CPUs (32/23/17 bit) <-> 2 byte-wide
// peripherals with gated clocks, event counters and request timeouts.
//   conv_ports.v : CPU ports, peripheral ports (async FIFOs, byte engines)
//   conv_core.v  : shared 128-entry queue + 2 slots (split transactions)
//   conv_ctl.v   : request split, event counters, timeout responses,
//                  response arbitration, peripheral clock requests
//   conv_ref.v   : ref_clk timers (timeouts, event_out) and ext_event counter
//   conv_cdc.v   : CDC primitives
module converter_top (
    input  wire        rst,
    input  wire        ref_clk,

    input  wire        cpu0_clk,
    input  wire        cpu0_req_valid,
    output wire        cpu0_req_ready,
    input  wire        cpu0_req_write,
    input  wire [1:0]  cpu0_req_target,
    input  wire [7:0]  cpu0_req_addr,
    input  wire [31:0] cpu0_req_wdata,
    output wire        cpu0_rsp_valid,
    output wire [31:0] cpu0_rsp_rdata,
    output wire        cpu0_rsp_error,

    input  wire        cpu1_clk,
    input  wire        cpu1_req_valid,
    output wire        cpu1_req_ready,
    input  wire        cpu1_req_write,
    input  wire [1:0]  cpu1_req_target,
    input  wire [7:0]  cpu1_req_addr,
    input  wire [22:0] cpu1_req_wdata,
    output wire        cpu1_rsp_valid,
    output wire [22:0] cpu1_rsp_rdata,
    output wire        cpu1_rsp_error,

    input  wire        cpu2_clk,
    input  wire        cpu2_req_valid,
    output wire        cpu2_req_ready,
    input  wire        cpu2_req_write,
    input  wire [1:0]  cpu2_req_target,
    input  wire [7:0]  cpu2_req_addr,
    input  wire [16:0] cpu2_req_wdata,
    output wire        cpu2_rsp_valid,
    output wire [16:0] cpu2_rsp_rdata,
    output wire        cpu2_rsp_error,

    input  wire        conv_clk,
    output wire [1:0]  ops_active,

    output wire        p0_clk_req,
    output wire        p1_clk_req,

    input  wire        p0_clk,
    output wire        p0_req_valid,
    input  wire        p0_req_ready,
    output wire        p0_req_write,
    output wire [7:0]  p0_req_addr,
    output wire [7:0]  p0_req_wdata,
    input  wire        p0_rsp_valid,
    output wire        p0_rsp_ready,
    input  wire [7:0]  p0_rsp_rdata,
    input  wire        p0_event,

    input  wire        p1_clk,
    output wire        p1_req_valid,
    input  wire        p1_req_ready,
    output wire        p1_req_write,
    output wire [7:0]  p1_req_addr,
    output wire [7:0]  p1_req_wdata,
    input  wire        p1_rsp_valid,
    output wire        p1_rsp_ready,
    input  wire [7:0]  p1_rsp_rdata,
    input  wire        p1_event,

    input  wire        ext_event,
    output wire [2:0]  event_out
);
    wire conv_rst, ref_rst;
    conv_rst_sync u_rs_conv (.clk(conv_clk), .rst_in(rst), .rst_out(conv_rst));
    conv_rst_sync u_rs_ref  (.clk(ref_clk),  .rst_in(rst), .rst_out(ref_rst));

    wire [2:0]   creq_nempty, creq_pop;
    wire [128:0] creq_data;
    wire [2:0]   crsp_push, crsp_full;
    wire [98:0]  crsp_data;

    wire [2:0]   core_nempty, core_pop, core_push, core_full;
    wire [125:0] core_data;
    wire [95:0]  core_rdata;

    wire [1:0]   prsp_nempty, prsp_pop;
    wire [23:0]  prsp_data;
    wire [1:0]   pcmd_push, pcmd_full;
    wire [85:0]  pcmd_data;

    wire [1:0]   acc_tgl, dec_tgl, dec_to, to_tgl, hold_r;
    wire [3:0]   acc_cpu, to_cpu;
    wire [7:0]   done_gray;
    wire [47:0]  ev_gray;

    conv_cpu_port #(.W(32)) u_cpu0 (
        .rst(rst), .cpu_clk(cpu0_clk),
        .req_valid(cpu0_req_valid), .req_ready(cpu0_req_ready),
        .req_write(cpu0_req_write), .req_target(cpu0_req_target),
        .req_addr(cpu0_req_addr), .req_wdata(cpu0_req_wdata),
        .rsp_valid(cpu0_rsp_valid), .rsp_rdata(cpu0_rsp_rdata), .rsp_error(cpu0_rsp_error),
        .conv_clk(conv_clk), .conv_rst(conv_rst),
        .creq_nempty(creq_nempty[0]), .creq_data(creq_data[42:0]), .creq_pop(creq_pop[0]),
        .crsp_push(crsp_push[0]), .crsp_data(crsp_data[32:0]), .crsp_full(crsp_full[0])
    );

    conv_cpu_port #(.W(23)) u_cpu1 (
        .rst(rst), .cpu_clk(cpu1_clk),
        .req_valid(cpu1_req_valid), .req_ready(cpu1_req_ready),
        .req_write(cpu1_req_write), .req_target(cpu1_req_target),
        .req_addr(cpu1_req_addr), .req_wdata(cpu1_req_wdata),
        .rsp_valid(cpu1_rsp_valid), .rsp_rdata(cpu1_rsp_rdata), .rsp_error(cpu1_rsp_error),
        .conv_clk(conv_clk), .conv_rst(conv_rst),
        .creq_nempty(creq_nempty[1]), .creq_data(creq_data[85:43]), .creq_pop(creq_pop[1]),
        .crsp_push(crsp_push[1]), .crsp_data(crsp_data[65:33]), .crsp_full(crsp_full[1])
    );

    conv_cpu_port #(.W(17)) u_cpu2 (
        .rst(rst), .cpu_clk(cpu2_clk),
        .req_valid(cpu2_req_valid), .req_ready(cpu2_req_ready),
        .req_write(cpu2_req_write), .req_target(cpu2_req_target),
        .req_addr(cpu2_req_addr), .req_wdata(cpu2_req_wdata),
        .rsp_valid(cpu2_rsp_valid), .rsp_rdata(cpu2_rsp_rdata), .rsp_error(cpu2_rsp_error),
        .conv_clk(conv_clk), .conv_rst(conv_rst),
        .creq_nempty(creq_nempty[2]), .creq_data(creq_data[128:86]), .creq_pop(creq_pop[2]),
        .crsp_push(crsp_push[2]), .crsp_data(crsp_data[98:66]), .crsp_full(crsp_full[2])
    );

    conv_periph_port u_p0 (
        .rst(rst), .p_clk(p0_clk),
        .p_req_valid(p0_req_valid), .p_req_ready(p0_req_ready),
        .p_req_write(p0_req_write), .p_req_addr(p0_req_addr), .p_req_wdata(p0_req_wdata),
        .p_rsp_valid(p0_rsp_valid), .p_rsp_ready(p0_rsp_ready), .p_rsp_rdata(p0_rsp_rdata),
        .p_event(p0_event),
        .conv_clk(conv_clk), .conv_rst(conv_rst),
        .pcmd_push(pcmd_push[0]), .pcmd_data(pcmd_data[42:0]), .pcmd_full(pcmd_full[0]),
        .prsp_nempty(prsp_nempty[0]), .prsp_data(prsp_data[11:0]), .prsp_pop(prsp_pop[0]),
        .acc_tgl(acc_tgl[0]), .acc_cpu(acc_cpu[1:0]), .dec_tgl(dec_tgl[0]), .dec_to(dec_to[0]),
        .done_gray(done_gray[3:0]), .hold_r(hold_r[0]), .ev_gray(ev_gray[15:0])
    );

    conv_periph_port u_p1 (
        .rst(rst), .p_clk(p1_clk),
        .p_req_valid(p1_req_valid), .p_req_ready(p1_req_ready),
        .p_req_write(p1_req_write), .p_req_addr(p1_req_addr), .p_req_wdata(p1_req_wdata),
        .p_rsp_valid(p1_rsp_valid), .p_rsp_ready(p1_rsp_ready), .p_rsp_rdata(p1_rsp_rdata),
        .p_event(p1_event),
        .conv_clk(conv_clk), .conv_rst(conv_rst),
        .pcmd_push(pcmd_push[1]), .pcmd_data(pcmd_data[85:43]), .pcmd_full(pcmd_full[1]),
        .prsp_nempty(prsp_nempty[1]), .prsp_data(prsp_data[23:12]), .prsp_pop(prsp_pop[1]),
        .acc_tgl(acc_tgl[1]), .acc_cpu(acc_cpu[3:2]), .dec_tgl(dec_tgl[1]), .dec_to(dec_to[1]),
        .done_gray(done_gray[7:4]), .hold_r(hold_r[1]), .ev_gray(ev_gray[31:16])
    );

    conv_extcnt u_ext (.ext_event(ext_event), .rst(rst), .ev_gray(ev_gray[47:32]));

    conv_tmo #(.TH(260)) u_tmo0 (   // MUTANT: timeout counted in conv_clk cycles (2 us @ 130 MHz)
        .ref_clk(conv_clk), .ref_rst(conv_rst),
        .acc_tgl(acc_tgl[0]), .acc_cpu(acc_cpu[1:0]), .p_rsp_valid(p0_rsp_valid),
        .dec_tgl(dec_tgl[0]), .dec_to(dec_to[0]), .to_tgl(to_tgl[0]), .to_cpu(to_cpu[1:0])
    );
    conv_tmo #(.TH(260)) u_tmo1 (
        .ref_clk(conv_clk), .ref_rst(conv_rst),
        .acc_tgl(acc_tgl[1]), .acc_cpu(acc_cpu[3:2]), .p_rsp_valid(p1_rsp_valid),
        .dec_tgl(dec_tgl[1]), .dec_to(dec_to[1]), .to_tgl(to_tgl[1]), .to_cpu(to_cpu[3:2])
    );

    conv_evout u_eo0 (.ref_clk(ref_clk), .ref_rst(ref_rst), .cclk(conv_clk), .crst(conv_rst), .ev_gray(ev_gray[15:0]),  .pulse(event_out[0]));
    conv_evout u_eo1 (.ref_clk(ref_clk), .ref_rst(ref_rst), .cclk(conv_clk), .crst(conv_rst), .ev_gray(ev_gray[31:16]), .pulse(event_out[1]));
    conv_evout u_eo2 (.ref_clk(ref_clk), .ref_rst(ref_rst), .cclk(conv_clk), .crst(conv_rst), .ev_gray(ev_gray[47:32]), .pulse(event_out[2]));

    conv_ctl u_ctl (
        .clk(conv_clk), .rst(conv_rst),
        .creq_nempty(creq_nempty), .creq_data(creq_data), .creq_pop(creq_pop),
        .core_nempty(core_nempty), .core_data(core_data), .core_pop(core_pop),
        .core_push(core_push), .core_rdata(core_rdata), .core_full(core_full),
        .pcmd_push(pcmd_push),
        .crsp_push(crsp_push), .crsp_data(crsp_data), .crsp_full(crsp_full),
        .done_gray(done_gray), .hold_r(hold_r), .ev_gray(ev_gray),
        .to_tgl(to_tgl), .to_cpu(to_cpu),
        .p_clk_req({p1_clk_req, p0_clk_req})
    );

    conv_core u_core (
        .clk(conv_clk), .rst(conv_rst),
        .creq_nempty(core_nempty), .creq_data(core_data), .creq_pop(core_pop),
        .prsp_nempty(prsp_nempty), .prsp_data(prsp_data), .prsp_pop(prsp_pop),
        .pcmd_push(pcmd_push), .pcmd_data(pcmd_data), .pcmd_full(pcmd_full),
        .crsp_push(core_push), .crsp_data(core_rdata), .crsp_full(core_full),
        .ops_active(ops_active)
    );
endmodule
