// ref_clk-domain blocks (real-time measurements) and the ext_event counter.

// ---------------------------------------------------------------------------
// Peripheral request timeout timer (one per peripheral), ref_clk = 100 MHz.
// The acceptance toggle from the peripheral port starts the timer. The
// peripheral's rsp_valid (a level held until accepted) is synchronized
// directly. Decision:
//   rsp_valid seen before TH cycles  -> normal   (dec_to = 0)
//   TH cycles reached without it     -> timeout  (dec_to = 1, notify conv)
// Timer start lags acceptance by <= 20 ns and rsp_valid is seen <= 20 ns
// after it rises; TH = 200 (2.00 us) therefore classifies responses raised
// within 1.92 us as normal and responses not raised by 2.02 us as timeouts.
// ---------------------------------------------------------------------------
module conv_tmo #(
    parameter TH = 200
) (
    input  wire       ref_clk,
    input  wire       ref_rst,
    input  wire       acc_tgl,      // p_clk domain toggle
    input  wire [1:0] acc_cpu,      // stable while a request is outstanding
    input  wire       p_rsp_valid,  // raw peripheral output
    output reg        dec_tgl,
    output reg        dec_to,
    output reg        to_tgl,       // towards conv_clk domain
    output reg  [1:0] to_cpu
);
    wire acc_s, rsp_s;
    conv_sync #(.W(2)) u_s (.clk(ref_clk), .rst(ref_rst), .d({acc_tgl, p_rsp_valid}), .q({acc_s, rsp_s}));

    reg       acc_seen;
    reg       busy;
    reg [7:0] timer;

    always @(posedge ref_clk or posedge ref_rst) begin
        if (ref_rst) begin
            acc_seen <= 1'b0;
            busy     <= 1'b0;
            timer    <= 8'd0;
            dec_tgl  <= 1'b0;
            dec_to   <= 1'b0;
            to_tgl   <= 1'b0;
            to_cpu   <= 2'd0;
        end else if (!busy) begin
            if (acc_s != acc_seen) begin
                acc_seen <= acc_s;
                busy     <= 1'b1;
                timer    <= 8'd0;
            end
        end else begin
            timer <= timer + 8'd1;
            if (rsp_s) begin
                dec_to  <= 1'b0;
                dec_tgl <= ~dec_tgl;
                busy    <= 1'b0;
            end else if (timer == TH - 1) begin
                dec_to  <= 1'b1;
                dec_tgl <= ~dec_tgl;
                to_cpu  <= acc_cpu;
                to_tgl  <= ~to_tgl;
                busy    <= 1'b0;
            end
        end
    end
endmodule

// ---------------------------------------------------------------------------
// event_out pulse generator (one per source): pulses HI cycles high and at
// least LO cycles low, one per event counted by the source's Gray counter.
// ---------------------------------------------------------------------------
module conv_evout #(
    parameter HI = 4,
    parameter LO = 3
) (
    input  wire        ref_clk,
    input  wire        ref_rst,
    input  wire [15:0] ev_gray,     // source-domain Gray count
    output reg         pulse
);
    wire [15:0] g_s, b_s;
    conv_sync #(.W(16)) u_s (.clk(ref_clk), .rst(ref_rst), .d(ev_gray), .q(g_s));
    conv_g2b  #(.W(16)) u_b (.g(g_s), .b(b_s));

    reg [15:0] done;
    reg [3:0]  cnt;

    always @(posedge ref_clk or posedge ref_rst) begin
        if (ref_rst) begin
            done  <= 16'd0;
            cnt   <= 4'd0;
            pulse <= 1'b0;
        end else if (cnt != 4'd0) begin
            cnt <= cnt - 4'd1;
            if (cnt == LO) pulse <= 1'b0;
        end else if (b_s != done) begin
            done  <= done + 16'd1;
            pulse <= 1'b1;
            cnt   <= HI + LO - 1;
        end
    end
endmodule

// ---------------------------------------------------------------------------
// ext_event counter: clocked by ext_event itself (each rising edge is one
// event), so no clock has to sample the short pulses. Gray output for CDC.
// ---------------------------------------------------------------------------
// MUTANT: ext_event sampled by a 2-flop synchronizer on conv_clk, rising
// edges detected in the conv_clk domain.
module conv_extcnt (
    input  wire        ext_event,
    input  wire        rst,
    input  wire        clk,
    output reg  [15:0] ev_gray
);
    reg  [15:0] bin;
    reg  [2:0]  s;
    wire [15:0] bin_n = bin + 16'd1;
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            s       <= 3'd0;
            bin     <= 16'd0;
            ev_gray <= 16'd0;
        end else begin
            s <= {s[1:0], ext_event};
            if (s[1] & ~s[2]) begin
                bin     <= bin_n;
                ev_gray <= (bin_n >> 1) ^ bin_n;
            end
        end
    end
endmodule
