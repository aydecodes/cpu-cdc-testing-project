`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// cvt_core  (conv_clk domain)
//
//   Input arbiter -> shared queue (128 entries, FIFO) -> two operation slots.
//
//   Queue items
//     * CPU request          : one per CPU access.
//     * Peripheral response  : one per byte transferred by a peripheral.
//
//   Slots
//     Every item popped from the queue is one operation. It occupies slot 0
//     (decode) for one cycle and then slot 1 (execute), where its action is
//     committed; operations advance strictly in queue order. ops_active is
//     the number of occupied slots (0..2).
//       CPU request   -> pushes the complete access into the target
//                        peripheral's access FIFO and clears the CPU's
//                        byte-assembly register.
//       byte response -> writes the byte into the CPU's assembly register;
//                        for the last byte the CPU response (read data, or 0
//                        for a write acknowledge) is pushed to the CPU.
//     No operation ever waits for the peripheral: the destination FIFOs are
//     deeper than the number of accesses that can be outstanding (one per
//     CPU), so an operation always leaves the execute slot after one cycle.
//     Hence the slots can never be blocked by work that is queued behind
//     them (no deadlock), and a response at the head of the queue reaches
//     the CPU response FIFO within 3 conv_clk cycles.
// -----------------------------------------------------------------------------
module cvt_core #(
    parameter integer W0  = 32,
    parameter integer W1  = 23,
    parameter integer W2  = 17,
    parameter integer QAW = 7           // shared queue depth = 2**QAW = 128
) (
    input  wire        clk,
    input  wire        rst,

    // CPU requests (read side of the CPU request FIFOs)
    // payload {write, periph, addr[7:0], wdata[31:0]} (wdata zero-extended)
    input  wire        c0_req_empty,
    input  wire [41:0] c0_req_data,
    output wire        c0_req_pop,
    input  wire        c1_req_empty,
    input  wire [41:0] c1_req_data,
    output wire        c1_req_pop,
    input  wire        c2_req_empty,
    input  wire [41:0] c2_req_data,
    output wire        c2_req_pop,

    // peripheral byte responses (read side of the response FIFOs)
    // payload {cpu[1:0], idx[1:0], last, write, rdata[7:0]}
    input  wire        p0_rsp_empty,
    input  wire [13:0] p0_rsp_data,
    output wire        p0_rsp_pop,
    input  wire        p1_rsp_empty,
    input  wire [13:0] p1_rsp_data,
    output wire        p1_rsp_pop,

    // peripheral accesses (write side of the access FIFOs)
    // payload {cpu[1:0], last_idx[1:0], write, addr[7:0], wdata[31:0]}
    input  wire        p0_req_full,
    output wire        p0_req_push,
    input  wire        p1_req_full,
    output wire        p1_req_push,
    output wire [44:0] p_req_data,

    // CPU responses (write side of the CPU response FIFOs)
    input  wire        c0_rsp_full,
    output wire        c0_rsp_push,
    input  wire        c1_rsp_full,
    output wire        c1_rsp_push,
    input  wire        c2_rsp_full,
    output wire        c2_rsp_push,
    output wire [31:0] c_rsp_data,

    output reg  [1:0]  ops_active
);
    // ------------------------------------------------------------------
    // Queue item format (QW = 45 bits)
    //   [44]    kind   : 0 = CPU request, 1 = peripheral byte response
    //   [43:42] cpu
    //   [41]    write
    //   [40]    periph
    //   request : [39:32] addr, [31:0] wdata
    //   response: [39:38] byte index, [37] last byte, [7:0] rdata
    // ------------------------------------------------------------------
    localparam integer QW = 45;

    localparam integer NB0 = (W0 + 7) / 8;      // bytes per access
    localparam integer NB1 = (W1 + 7) / 8;
    localparam integer NB2 = (W2 + 7) / 8;
    localparam [1:0] LAST0 = NB0 - 1;
    localparam [1:0] LAST1 = NB1 - 1;
    localparam [1:0] LAST2 = NB2 - 1;

    // ================================================================
    // Input arbiter: one item per cycle into the shared queue.
    // Peripheral responses first (alternating p0/p1), then CPU requests
    // (round robin). Every source holds at most a few items, so no source
    // can starve.
    // ================================================================
    wire          q_full, q_empty;
    wire [QW-1:0] q_head;
    wire [QAW:0]  q_count;
    wire          q_pop;

    wire v_c0 = ~c0_req_empty;
    wire v_c1 = ~c1_req_empty;
    wire v_c2 = ~c2_req_empty;
    wire v_p0 = ~p0_rsp_empty;
    wire v_p1 = ~p1_rsp_empty;

    reg       rsp_last;     // last granted response source (1 = p1)
    reg [1:0] req_last;     // last granted CPU request source
    reg       g_c0, g_c1, g_c2, g_p0, g_p1;

    always @* begin
        g_c0 = 1'b0; g_c1 = 1'b0; g_c2 = 1'b0; g_p0 = 1'b0; g_p1 = 1'b0;
        if (!q_full) begin
            if (v_p0 && (!v_p1 || rsp_last)) begin
                g_p0 = 1'b1;
            end else if (v_p1) begin
                g_p1 = 1'b1;
            end else begin
                case (req_last)
                    2'd0:    if (v_c1) g_c1 = 1'b1; else if (v_c2) g_c2 = 1'b1; else if (v_c0) g_c0 = 1'b1;
                    2'd1:    if (v_c2) g_c2 = 1'b1; else if (v_c0) g_c0 = 1'b1; else if (v_c1) g_c1 = 1'b1;
                    default: if (v_c0) g_c0 = 1'b1; else if (v_c1) g_c1 = 1'b1; else if (v_c2) g_c2 = 1'b1;
                endcase
            end
        end
    end

    assign c0_req_pop = g_c0;
    assign c1_req_pop = g_c1;
    assign c2_req_pop = g_c2;
    assign p0_rsp_pop = g_p0;
    assign p1_rsp_pop = g_p1;

    wire        q_push = g_c0 | g_c1 | g_c2 | g_p0 | g_p1;
    wire [13:0] rsp_in = g_p1 ? p1_rsp_data : p0_rsp_data;

    reg [QW-1:0] q_din;
    always @* begin
        if (g_p0 | g_p1)
            q_din = {1'b1, rsp_in[13:12], rsp_in[8], g_p1, rsp_in[11:10], rsp_in[9],
                     5'd0, 24'd0, rsp_in[7:0]};
        else if (g_c1)
            q_din = {1'b0, 2'd1, c1_req_data};
        else if (g_c2)
            q_din = {1'b0, 2'd2, c2_req_data};
        else
            q_din = {1'b0, 2'd0, c0_req_data};
    end

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            rsp_last <= 1'b0;
            req_last <= 2'd2;
        end else begin
            if (g_p0) rsp_last <= 1'b0;
            if (g_p1) rsp_last <= 1'b1;
            if (g_c0) req_last <= 2'd0;
            if (g_c1) req_last <= 2'd1;
            if (g_c2) req_last <= 2'd2;
        end
    end

    // ================================================================
    // Shared queue: 128 entries, strictly first in, first out.
    // ================================================================
    cvt_sync_fifo #(.DW(QW), .AW(QAW)) u_queue (
        .clk   (clk),
        .rst   (rst),
        .push  (q_push),
        .din   (q_din),
        .full  (q_full),
        .pop   (q_pop),
        .dout  (q_head),
        .empty (q_empty),
        .count (q_count)
    );

    // ================================================================
    // Operation slots
    // ================================================================
    reg          s0_v, s1_v;
    reg [QW-1:0] s0_item, s1_item;

    // execute slot fields
    wire        x_rsp    = s1_item[44];
    wire [1:0]  x_cpu    = s1_item[43:42];
    wire        x_write  = s1_item[41];
    wire        x_periph = s1_item[40];
    wire [7:0]  x_addr   = s1_item[39:32];
    wire [31:0] x_wdata  = s1_item[31:0];
    wire [1:0]  x_idx    = s1_item[39:38];
    wire        x_last   = s1_item[37];
    wire [7:0]  x_rdata  = s1_item[7:0];

    // destination of the executing operation can accept it (always true by
    // construction; kept as a safety interlock)
    reg x_ready;
    always @* begin
        if (!x_rsp)
            x_ready = x_periph ? ~p1_req_full : ~p0_req_full;
        else if (x_last)
            case (x_cpu)
                2'd0:    x_ready = ~c0_rsp_full;
                2'd1:    x_ready = ~c1_rsp_full;
                default: x_ready = ~c2_rsp_full;
            endcase
        else
            x_ready = 1'b1;
    end

    wire x_done   = s1_v & x_ready;          // operation completes this cycle
    wire s1_free  = ~s1_v | x_done;
    wire s0_move  = s0_v & s1_free;
    wire s0_free  = ~s0_v | s0_move;
    assign q_pop  = ~q_empty & s0_free;

    wire s0_v_nxt = q_pop | (s0_v & ~s0_move);
    wire s1_v_nxt = s0_move | (s1_v & ~x_done);

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            s0_v       <= 1'b0;
            s1_v       <= 1'b0;
            s0_item    <= {QW{1'b0}};
            s1_item    <= {QW{1'b0}};
            ops_active <= 2'd0;
        end else begin
            s0_v       <= s0_v_nxt;
            s1_v       <= s1_v_nxt;
            if (q_pop)   s0_item <= q_head;
            if (s0_move) s1_item <= s0_item;
            ops_active <= {1'b0, s0_v_nxt} + {1'b0, s1_v_nxt};
        end
    end

    // ================================================================
    // Execute actions
    // ================================================================
    // per-CPU byte assembly registers
    reg [31:0] asm0, asm1, asm2;
    reg [31:0] x_asm;
    always @* begin
        case (x_cpu)
            2'd0:    x_asm = asm0;
            2'd1:    x_asm = asm1;
            default: x_asm = asm2;
        endcase
    end

    wire [31:0] lane_mask = 32'h0000_00FF << {x_idx, 3'b000};
    wire [31:0] lane_data = {24'd0, x_rdata} << {x_idx, 3'b000};
    wire [31:0] merged    = (x_asm & ~lane_mask) | lane_data;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            asm0 <= 32'd0;
            asm1 <= 32'd0;
            asm2 <= 32'd0;
        end else if (x_done) begin
            case (x_cpu)
                2'd0:    asm0 <= x_rsp ? merged : 32'd0;
                2'd1:    asm1 <= x_rsp ? merged : 32'd0;
                default: asm2 <= x_rsp ? merged : 32'd0;
            endcase
        end
    end

    // CPU responses: read data of the completed access, 0 for a write ack
    wire x_deliver = x_done & x_rsp & x_last;
    assign c_rsp_data  = x_write ? 32'd0 : merged;
    assign c0_rsp_push = x_deliver & (x_cpu == 2'd0);
    assign c1_rsp_push = x_deliver & (x_cpu == 2'd1);
    assign c2_rsp_push = x_deliver & x_cpu[1];

    // peripheral accesses
    reg [1:0] x_last_idx;
    always @* begin
        case (x_cpu)
            2'd0:    x_last_idx = LAST0;
            2'd1:    x_last_idx = LAST1;
            default: x_last_idx = LAST2;
        endcase
    end

    wire x_issue = x_done & ~x_rsp;
    assign p0_req_push = x_issue & ~x_periph;
    assign p1_req_push = x_issue &  x_periph;
    // (write data is irrelevant for reads; drive zeros to the peripheral)
    assign p_req_data  = {x_cpu, x_last_idx, x_write, x_addr, x_write ? x_wdata : 32'd0};
endmodule
