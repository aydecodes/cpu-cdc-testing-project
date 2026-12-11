// conv_clk-domain control around the queue/slot core:
//   * splits CPU requests: targets 0/1 -> core (shared queue + slots),
//     targets 2/3 -> event counter unit (answered directly, no queue/slot)
//   * event counters: value = (synchronized source event count) - (sum of
//     subtracted amounts). Increments never pass through a read-modify-write,
//     so no event is lost when a subtract happens concurrently.
//   * timeout notices from the ref_clk timers -> error responses (bypass the
//     queue so the 2.6 us limit holds regardless of queue occupancy)
//   * CPU response FIFO arbitration (timeout > core > counters)
//   * peripheral clock requests (flip-flops), high while any command for the
//     peripheral is unfinished or the post-response hold is active.
module conv_ctl (
    input  wire          clk,
    input  wire          rst,

    // CPU request FIFOs (3 x {write, target[1:0], addr[7:0], wdata[31:0]})
    input  wire [2:0]    creq_nempty,
    input  wire [128:0]  creq_data,
    output wire [2:0]    creq_pop,

    // core side
    output wire [2:0]    core_nempty,
    output wire [125:0]  core_data,      // 3 x {write, periph, addr, wdata}
    input  wire [2:0]    core_pop,
    input  wire [2:0]    core_push,
    input  wire [95:0]   core_rdata,
    output wire [2:0]    core_full,
    input  wire [1:0]    pcmd_push,

    // CPU response FIFOs (3 x {error, rdata[31:0]})
    output wire [2:0]    crsp_push,
    output wire [98:0]   crsp_data,
    input  wire [2:0]    crsp_full,

    // asynchronous status inputs
    input  wire [7:0]    done_gray,      // 2 x 4 (p_clk domains)
    input  wire [1:0]    hold_r,         // p_clk domains
    input  wire [47:0]   ev_gray,        // 3 x 16 (p0, p1, ext)
    input  wire [1:0]    to_tgl,         // ref_clk domain
    input  wire [3:0]    to_cpu,         // ref_clk domain, stable with toggle

    output reg  [1:0]    p_clk_req,
    output reg  [31:0]   pev_gray
);
    genvar g;
    integer i, s;

    // ---------------- request split ----------------
    wire [42:0] rq [0:2];
    assign rq[0] = creq_data[42:0];
    assign rq[1] = creq_data[85:43];
    assign rq[2] = creq_data[128:86];

    generate for (g = 0; g < 3; g = g + 1) begin : g_split
        assign core_nempty[g] = creq_nempty[g] & ~rq[g][41];
        assign core_data[g*42 +: 42] = {rq[g][42], rq[g][40], rq[g][39:0]};
    end endgenerate

    // ---------------- timeout notices ----------------
    wire [1:0] to_s;
    conv_sync #(.W(2)) u_tos (.clk(clk), .rst(rst), .d(to_tgl), .q(to_s));
    reg  [1:0] to_seen;
    reg  [2:0] to_pend;
    wire [1:0] to_new = to_s ^ to_seen;
    reg  [2:0] to_set;
    always @(*) begin
        to_set = 3'b000;
        if (to_new[0]) to_set[to_cpu[1:0]] = 1'b1;
        if (to_new[1]) to_set[to_cpu[3:2]] = 1'b1;
    end
    wire [2:0] tpush = to_pend & ~crsp_full;

    assign core_full = crsp_full | to_pend;

    // ---------------- event counters ----------------
    wire [15:0] evg [0:2];
    wire [15:0] evb [0:2];
    reg  [15:0] sub_acc [0:2];
    wire [15:0] cval [0:2];
    // MUTANT: peripheral events arrive as toggles; a change of the
    // synchronized toggle counts one event (two toggles between samples are lost)
    reg [15:0] tcnt0, tcnt1;
    reg [1:0]  tprev;
    generate for (g = 0; g < 3; g = g + 1) begin : g_ev
        conv_sync #(.W(16)) u_s (.clk(clk), .rst(rst), .d(ev_gray[g*16 +: 16]), .q(evg[g]));
        if (g == 0) begin : g_t0
            assign evb[g] = tcnt0;
        end else if (g == 1) begin : g_t1
            assign evb[g] = tcnt1;
        end else begin : g_x
            conv_g2b  #(.W(16)) u_b (.g(evg[g]), .b(evb[g]));
        end
        assign cval[g] = evb[g] - sub_acc[g];
    end endgenerate
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            tcnt0 <= 16'd0; tcnt1 <= 16'd0; tprev <= 2'b00; pev_gray <= 32'd0;
        end else begin
            tprev <= {evg[1][0], evg[0][0]};
            if (evg[0][0] != tprev[0]) tcnt0 <= tcnt0 + 16'd1;
            if (evg[1][0] != tprev[1]) tcnt1 <= tcnt1 + 16'd1;
            pev_gray <= {(tcnt1 >> 1) ^ tcnt1, (tcnt0 >> 1) ^ tcnt0};
        end
    end

    wire [2:0] ctr_ok;
    reg  [32:0] ctr_rsp [0:2];
    generate for (g = 0; g < 3; g = g + 1) begin : g_ctr
        assign ctr_ok[g] = creq_nempty[g] & rq[g][41] & ~crsp_full[g] & ~to_pend[g] & ~core_push[g];
        always @(*) begin
            ctr_rsp[g] = 33'd0;
            if (!rq[g][42] && rq[g][41:40] == 2'b10) begin   // read, target 2
                case (rq[g][39:32])
                8'd0: ctr_rsp[g] = {17'd0, cval[0]};
                8'd1: ctr_rsp[g] = {17'd0, cval[1]};
                8'd2: ctr_rsp[g] = {17'd0, cval[2]};
                default: ctr_rsp[g] = 33'd0;
                endcase
            end
        end
    end endgenerate

    reg [15:0] sub_add [0:2];
    always @(*) begin
        for (s = 0; s < 3; s = s + 1) begin
            sub_add[s] = 16'd0;
            for (i = 0; i < 3; i = i + 1)
                if (ctr_ok[i] && rq[i][42] && rq[i][41:40] == 2'b10 && rq[i][39:32] == s)
                    sub_add[s] = sub_add[s] + rq[i][15:0];
        end
    end

    assign creq_pop = core_pop | ctr_ok;

    // ---------------- response mux ----------------
    generate for (g = 0; g < 3; g = g + 1) begin : g_rsp
        assign crsp_push[g] = tpush[g] | core_push[g] | ctr_ok[g];
        assign crsp_data[g*33 +: 33] = tpush[g]     ? {1'b1, 32'd0} :
                                       core_push[g] ? {1'b0, core_rdata[g*32 +: 32]} :
                                                      ctr_rsp[g];
    end endgenerate

    // ---------------- clock requests ----------------
    wire [7:0] done_s;
    wire [1:0] hold_s;
    wire [3:0] done_b0, done_b1;
    conv_sync #(.W(8)) u_ds (.clk(clk), .rst(rst), .d(done_gray), .q(done_s));
    conv_sync #(.W(2)) u_hs (.clk(clk), .rst(rst), .d(hold_r), .q(hold_s));
    conv_g2b  #(.W(4)) u_d0 (.g(done_s[3:0]), .b(done_b0));
    conv_g2b  #(.W(4)) u_d1 (.g(done_s[7:4]), .b(done_b1));
    reg [3:0] issued0, issued1;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            to_seen    <= 2'b00;
            to_pend    <= 3'b000;
            sub_acc[0] <= 16'd0;
            sub_acc[1] <= 16'd0;
            sub_acc[2] <= 16'd0;
            issued0    <= 4'd0;
            issued1    <= 4'd0;
            p_clk_req  <= 2'b00;
        end else begin
            to_seen <= to_s;
            to_pend <= (to_pend & ~tpush) | to_set;
            sub_acc[0] <= sub_acc[0] + sub_add[0];
            sub_acc[1] <= sub_acc[1] + sub_add[1];
            sub_acc[2] <= sub_acc[2] + sub_add[2];
            if (pcmd_push[0]) issued0 <= issued0 + 4'd1;
            if (pcmd_push[1]) issued1 <= issued1 + 4'd1;
            p_clk_req[0] <= pcmd_push[0] | (issued0 != done_b0) | hold_s[0];
            p_clk_req[1] <= pcmd_push[1] | (issued1 != done_b1) | hold_s[1];
        end
    end
endmodule
