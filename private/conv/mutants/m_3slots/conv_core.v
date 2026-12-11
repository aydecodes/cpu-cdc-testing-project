// Converter core (conv_clk domain): shared 128-entry FIFO queue + 2 slots.
//
// Queue item (45 bits):
//   [44]    type   : 0 = CPU request, 1 = peripheral (byte) response
//   [43:42] cpu
//   [41]    write  (request only)
//   [40]    periph (request only)
//   [39:32] addr   (request) / {6'b0, k} byte index (response)
//   [31:0]  wdata  (request) / {24'b0, rdata} (response)
//
// Split-transaction slot handling:
//   * CPU request in a slot: pushes one command (all bytes) to the
//     peripheral port's command FIFO, initialises the CPU's context, and
//     frees the slot.  The slot is NOT held while the peripheral works.
//   * Byte response in a slot: merges the byte into the CPU context; when the
//     last byte has been handled, pushes the CPU response.  Frees the slot.
// Every slot action needs only resources that are never blocked by the
// queue, so responses can always obtain a slot (no resource deadlock).
module conv_core (
    input  wire          clk,
    input  wire          rst,

    input  wire [2:0]    creq_nempty,
    input  wire [125:0]  creq_data,     // 3 x 42
    output reg  [2:0]    creq_pop,

    input  wire [1:0]    prsp_nempty,
    input  wire [23:0]   prsp_data,     // 2 x 12
    output reg  [1:0]    prsp_pop,

    output reg  [1:0]    pcmd_push,
    output reg  [85:0]   pcmd_data,     // 2 x 43
    input  wire [1:0]    pcmd_full,

    output reg  [2:0]    crsp_push,
    output reg  [95:0]   crsp_data,     // 3 x 32
    input  wire [2:0]    crsp_full,

    output wire [1:0]    ops_active
);
    // ------------------------------------------------------------------
    // Source arbitration into the shared queue (round robin, 1 push/cycle)
    // sources 0..2 = CPU requests, 3..4 = peripheral responses
    // ------------------------------------------------------------------
    reg  [2:0]  rr;
    reg  [2:0]  sel;
    reg         sel_v;
    reg  [44:0] sel_item;
    reg  [4:0]  src_v;
    integer     i, idx;

    reg  [7:0]  qcount;
    reg  [6:0]  qwp, qrp;
    reg  [44:0] qmem [0:127];
    wire        q_full  = qcount[7];
    wire        q_nempty = (qcount != 8'd0);
    wire [44:0] q_head  = qmem[qrp];

    always @(*) begin
        src_v = {prsp_nempty, creq_nempty};
        sel_v = 1'b0;
        sel   = 3'd0;
        for (i = 0; i < 5; i = i + 1) begin
            idx = rr + i;
            if (idx >= 5) idx = idx - 5;
            if (!sel_v && src_v[idx]) begin
                sel_v = 1'b1;
                sel   = idx;
            end
        end
        case (sel)
        3'd0: sel_item = {1'b0, 2'd0, creq_data[41:0]};
        3'd1: sel_item = {1'b0, 2'd1, creq_data[83:42]};
        3'd2: sel_item = {1'b0, 2'd2, creq_data[125:84]};
        3'd3: sel_item = {1'b1, prsp_data[11:10], 2'b00, 6'd0, prsp_data[9:8], 24'd0, prsp_data[7:0]};
        default: sel_item = {1'b1, prsp_data[23:22], 2'b00, 6'd0, prsp_data[21:20], 24'd0, prsp_data[19:12]};
        endcase
    end

    wire q_push = sel_v & ~q_full;

    always @(*) begin
        creq_pop = 3'b000;
        prsp_pop = 2'b00;
        if (q_push) begin
            case (sel)
            3'd0: creq_pop[0] = 1'b1;
            3'd1: creq_pop[1] = 1'b1;
            3'd2: creq_pop[2] = 1'b1;
            3'd3: prsp_pop[0] = 1'b1;
            default: prsp_pop[1] = 1'b1;
            endcase
        end
    end

    // ------------------------------------------------------------------
    // Slots
    // ------------------------------------------------------------------
    reg         sv0, sv1;
    reg  [44:0] si0, si1;
    reg         older;           // index of the older slot (when both valid)

    // per-CPU context
    reg  [2:0]  ctx_cnt0, ctx_cnt1, ctx_cnt2;
    reg  [31:0] ctx_dat0, ctx_dat1, ctx_dat2;
    reg  [2:0]  ctx_wr;

    function [2:0] nbytes;
        input [1:0] c;
        nbytes = (c == 2'd0) ? 3'd4 : 3'd3;
    endfunction

    function [31:0] wmask;
        input [1:0] c;
        wmask = (c == 2'd0) ? 32'hFFFF_FFFF :
                (c == 2'd1) ? 32'h007F_FFFF : 32'h0001_FFFF;
    endfunction

    function [2:0] cnt_of;
        input [1:0] c;
        input [2:0] a, b, d;
        cnt_of = (c == 2'd0) ? a : (c == 2'd1) ? b : d;
    endfunction

    function [31:0] dat_of;
        input [1:0]  c;
        input [31:0] a, b, d;
        dat_of = (c == 2'd0) ? a : (c == 2'd1) ? b : d;
    endfunction

    function [31:0] merge;
        input [31:0] old;
        input [1:0]  k;
        input [7:0]  b;
        begin
            merge = old;
            case (k)
            2'd0: merge[7:0]   = b;
            2'd1: merge[15:8]  = b;
            2'd2: merge[23:16] = b;
            default: merge[31:24] = b;
            endcase
        end
    endfunction

    // decode slot items
    wire        t0 = si0[44], t1 = si1[44];
    wire [1:0]  c0 = si0[43:42], c1 = si1[43:42];
    wire        p0 = si0[40], p1 = si1[40];

    wire [2:0]  cnt0 = cnt_of(c0, ctx_cnt0, ctx_cnt1, ctx_cnt2);
    wire [2:0]  cnt1 = cnt_of(c1, ctx_cnt0, ctx_cnt1, ctx_cnt2);
    wire        last0 = (cnt0 + 3'd1 == nbytes(c0));
    wire        last1 = (cnt1 + 3'd1 == nbytes(c1));
    wire [31:0] mrg0 = merge(dat_of(c0, ctx_dat0, ctx_dat1, ctx_dat2), si0[33:32], si0[7:0]);
    wire [31:0] mrg1 = merge(dat_of(c1, ctx_dat0, ctx_dat1, ctx_dat2), si1[33:32], si1[7:0]);
    wire        wr0  = ctx_wr[c0];
    wire        wr1  = ctx_wr[c1];

    // resource availability
    wire res0 = t0 ? (~last0 | ~crsp_full[c0]) : ~pcmd_full[p0];
    wire res1 = t1 ? (~last1 | ~crsp_full[c1]) : ~pcmd_full[p1];

    // conflicts between the two slots: older slot wins
    wire clash = sv0 & sv1 & ((c0 == c1) | (~t0 & ~t1 & (p0 == p1)));
    // SANITY VARIANT (should still pass): each slot holds its item for
    // 8 extra cycles, so that both slots and the clash logic get exercised.
    reg  [3:0] d0, d1;
    wire go0 = sv0 & (d0 == 4'd0) & res0 & ~(clash & (older == 1'b1));
    wire go1 = sv1 & (d1 == 4'd0) & res1 & ~(clash & (older == 1'b0));

    // MUTANT (3 slots): a third slot reserved for peripheral responses is
    // used when both regular slots are busy, so ops_active can reach 3.
    reg         sv2;
    reg  [44:0] si2;
    wire [1:0]  c2s   = si2[43:42];
    wire [2:0]  cnt2s = cnt_of(c2s, ctx_cnt0, ctx_cnt1, ctx_cnt2);
    wire        last2s = (cnt2s + 3'd1 == nbytes(c2s));
    wire [31:0] mrg2s = merge(dat_of(c2s, ctx_dat0, ctx_dat1, ctx_dat2), si2[33:32], si2[7:0]);
    wire        wr2s  = ctx_wr[c2s];
    wire go2 = sv2 & (~last2s | ~crsp_full[c2s])
             & ~(sv0 & t0 & (c0 == c2s)) & ~(sv1 & t1 & (c1 == c2s));
    wire done2 = go2 & last2s;
    wire free0 = ~sv0 | go0;
    wire free1 = ~sv1 | go1;
    wire free2 = ~sv2 | go2;
    wire use2  = ~free0 & ~free1 & q_head[44] & free2;
    wire q_pop = q_nempty & (free0 | free1 | use2);
    wire tgt   = free0 ? 1'b0 : 1'b1;
    always @(posedge clk or posedge rst) begin
        if (rst) begin d0 <= 4'd0; d1 <= 4'd0; end
        else begin
            if (q_pop && !use2 && tgt == 1'b0) d0 <= 4'd8; else if (d0 != 4'd0) d0 <= d0 - 4'd1;
            if (q_pop && !use2 && tgt == 1'b1) d1 <= 4'd8; else if (d1 != 4'd0) d1 <= d1 - 4'd1;
        end
    end

    assign ops_active = {1'b0, sv0} + {1'b0, sv1} + {1'b0, sv2};

    // outputs to peripheral command FIFOs and CPU response FIFOs
    always @(*) begin
        pcmd_push = 2'b00;
        pcmd_data = 86'd0;
        crsp_push = 3'b000;
        crsp_data = 96'd0;
        if (go0) begin
            if (!t0) begin
                pcmd_push[p0] = 1'b1;
                if (p0) pcmd_data[85:43] = {c0, si0[41], si0[39:32], si0[31:0] & wmask(c0)};
                else    pcmd_data[42:0]  = {c0, si0[41], si0[39:32], si0[31:0] & wmask(c0)};
            end else if (last0) begin
                crsp_push[c0] = 1'b1;
                case (c0)
                2'd0:    crsp_data[31:0]  = wr0 ? 32'd0 : (mrg0 & wmask(c0));
                2'd1:    crsp_data[63:32] = wr0 ? 32'd0 : (mrg0 & wmask(c0));
                default: crsp_data[95:64] = wr0 ? 32'd0 : (mrg0 & wmask(c0));
                endcase
            end
        end
        if (go1) begin
            if (!t1) begin
                pcmd_push[p1] = 1'b1;
                if (p1) pcmd_data[85:43] = {c1, si1[41], si1[39:32], si1[31:0] & wmask(c1)};
                else    pcmd_data[42:0]  = {c1, si1[41], si1[39:32], si1[31:0] & wmask(c1)};
            end else if (last1) begin
                crsp_push[c1] = 1'b1;
                case (c1)
                2'd0:    crsp_data[31:0]  = wr1 ? 32'd0 : (mrg1 & wmask(c1));
                2'd1:    crsp_data[63:32] = wr1 ? 32'd0 : (mrg1 & wmask(c1));
                default: crsp_data[95:64] = wr1 ? 32'd0 : (mrg1 & wmask(c1));
                endcase
            end
        end
        if (done2) begin
            crsp_push[c2s] = 1'b1;
            case (c2s)
            2'd0:    crsp_data[31:0]  = wr2s ? 32'd0 : (mrg2s & wmask(c2s));
            2'd1:    crsp_data[63:32] = wr2s ? 32'd0 : (mrg2s & wmask(c2s));
            default: crsp_data[95:64] = wr2s ? 32'd0 : (mrg2s & wmask(c2s));
            endcase
        end
    end

    // queue storage (no reset needed for the data array)
    always @(posedge clk) begin
        if (q_push) qmem[qwp] <= sel_item;
    end

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            rr       <= 3'd0;
            qcount   <= 8'd0;
            qwp      <= 7'd0;
            qrp      <= 7'd0;
            sv0      <= 1'b0;
            sv1      <= 1'b0;
            sv2      <= 1'b0;
            si2      <= 45'd0;
            si0      <= 45'd0;
            si1      <= 45'd0;
            older    <= 1'b0;
            ctx_cnt0 <= 3'd0; ctx_cnt1 <= 3'd0; ctx_cnt2 <= 3'd0;
            ctx_dat0 <= 32'd0; ctx_dat1 <= 32'd0; ctx_dat2 <= 32'd0;
            ctx_wr   <= 3'd0;
        end else begin
            // queue pointers
            if (q_push) begin
                qwp <= qwp + 7'd1;
                rr  <= (sel == 3'd4) ? 3'd0 : sel + 3'd1;
            end
            if (q_pop) qrp <= qrp + 7'd1;
            qcount <= qcount + {7'd0, q_push} - {7'd0, q_pop};

            // slot occupancy
            if (q_pop && !use2 && tgt == 1'b0) begin sv0 <= 1'b1; si0 <= q_head; end
            else if (go0)              sv0 <= 1'b0;
            if (q_pop && !use2 && tgt == 1'b1) begin sv1 <= 1'b1; si1 <= q_head; end
            else if (go1)              sv1 <= 1'b0;
            if (q_pop && !use2) older <= ~tgt;
            if (q_pop && use2) begin sv2 <= 1'b1; si2 <= q_head; end
            else if (go2) sv2 <= 1'b0;
            if (go2) begin
                case (c2s)
                2'd0: begin ctx_cnt0 <= last2s ? 3'd0 : cnt2s + 3'd1; ctx_dat0 <= mrg2s; end
                2'd1: begin ctx_cnt1 <= last2s ? 3'd0 : cnt2s + 3'd1; ctx_dat1 <= mrg2s; end
                default: begin ctx_cnt2 <= last2s ? 3'd0 : cnt2s + 3'd1; ctx_dat2 <= mrg2s; end
                endcase
            end

            // context updates (go0/go1 never target the same CPU in one cycle)
            if (go0) begin
                if (!t0) begin
                    case (c0)
                    2'd0: begin ctx_cnt0 <= 3'd0; ctx_dat0 <= 32'd0; end
                    2'd1: begin ctx_cnt1 <= 3'd0; ctx_dat1 <= 32'd0; end
                    default: begin ctx_cnt2 <= 3'd0; ctx_dat2 <= 32'd0; end
                    endcase
                    ctx_wr[c0] <= si0[41];
                end else begin
                    case (c0)
                    2'd0: begin ctx_cnt0 <= last0 ? 3'd0 : cnt0 + 3'd1; ctx_dat0 <= mrg0; end
                    2'd1: begin ctx_cnt1 <= last0 ? 3'd0 : cnt0 + 3'd1; ctx_dat1 <= mrg0; end
                    default: begin ctx_cnt2 <= last0 ? 3'd0 : cnt0 + 3'd1; ctx_dat2 <= mrg0; end
                    endcase
                end
            end
            if (go1) begin
                if (!t1) begin
                    case (c1)
                    2'd0: begin ctx_cnt0 <= 3'd0; ctx_dat0 <= 32'd0; end
                    2'd1: begin ctx_cnt1 <= 3'd0; ctx_dat1 <= 32'd0; end
                    default: begin ctx_cnt2 <= 3'd0; ctx_dat2 <= 32'd0; end
                    endcase
                    ctx_wr[c1] <= si1[41];
                end else begin
                    case (c1)
                    2'd0: begin ctx_cnt0 <= last1 ? 3'd0 : cnt1 + 3'd1; ctx_dat0 <= mrg1; end
                    2'd1: begin ctx_cnt1 <= last1 ? 3'd0 : cnt1 + 3'd1; ctx_dat1 <= mrg1; end
                    default: begin ctx_cnt2 <= last1 ? 3'd0 : cnt1 + 3'd1; ctx_dat2 <= mrg1; end
                    endcase
                end
            end
        end
    end
endmodule
