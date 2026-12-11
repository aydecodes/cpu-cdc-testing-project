// CDC primitives for converter_top (Verilog-2005, synthesizable)

// Reset synchronizer: asynchronous assert, synchronous (2-flop) deassert.
module conv_rst_sync (
    input  wire clk,
    input  wire rst_in,
    output wire rst_out
);
    reg [1:0] s;
    always @(posedge clk or posedge rst_in) begin
        if (rst_in) s <= 2'b11;
        else        s <= {s[0], 1'b0};
    end
    assign rst_out = s[1];
endmodule

// 2-flop synchronizer for a bus whose value changes at most one bit at a
// time (Gray code) or for independent single-bit levels/toggles.
module conv_sync #(
    parameter W = 1
) (
    input  wire         clk,
    input  wire         rst,
    input  wire [W-1:0] d,
    output wire [W-1:0] q
);
    reg [W-1:0] s1, s2;
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            s1 <= {W{1'b0}};
            s2 <= {W{1'b0}};
        end else begin
            s1 <= d;
            s2 <= s1;
        end
    end
    assign q = s2;
endmodule

// Gray -> binary (combinational)
module conv_g2b #(
    parameter W = 4
) (
    input  wire [W-1:0] g,
    output reg  [W-1:0] b
);
    integer i;
    always @(*) begin
        b[W-1] = g[W-1];
        for (i = W - 2; i >= 0; i = i - 1)
            b[i] = b[i+1] ^ g[i];
    end
endmodule

// Asynchronous FIFO, depth 2**A (A >= 2), Gray-coded pointers,
// 2-flop pointer synchronizers. First-word-fall-through read port.
module conv_afifo #(
    parameter W = 8,
    parameter A = 2
) (
    input  wire         wclk,
    input  wire         wrst,
    input  wire         wen,
    input  wire [W-1:0] wdata,
    output wire         wfull,

    input  wire         rclk,
    input  wire         rrst,
    input  wire         ren,
    output wire [W-1:0] rdata,
    output wire         rempty
);
    reg [W-1:0] mem [0:(1<<A)-1];

    reg [A:0] wbin, wgray, rbin, rgray;
    reg [A:0] rg_s1, rg_s2;   // read pointer synchronized into wclk
    reg [A:0] wg_s1, wg_s2;   // write pointer synchronized into rclk

    wire          wdo     = wen & ~wfull;
    wire [A:0]    wbin_n  = wbin + {{A{1'b0}}, wdo};
    wire [A:0]    wgray_n = (wbin_n >> 1) ^ wbin_n;

    always @(posedge wclk or posedge wrst) begin
        if (wrst) begin
            wbin  <= {(A+1){1'b0}};
            wgray <= {(A+1){1'b0}};
        end else begin
            wbin  <= wbin_n;
            wgray <= wgray_n;
        end
    end

    always @(posedge wclk) begin
        if (wdo) mem[wbin[A-1:0]] <= wdata;
    end

    always @(posedge wclk or posedge wrst) begin
        if (wrst) begin
            rg_s1 <= {(A+1){1'b0}};
            rg_s2 <= {(A+1){1'b0}};
        end else begin
            rg_s1 <= rgray;
            rg_s2 <= rg_s1;
        end
    end

    assign wfull = (wgray == {~rg_s2[A:A-1], rg_s2[A-2:0]});

    wire          rdo     = ren & ~rempty;
    wire [A:0]    rbin_n  = rbin + {{A{1'b0}}, rdo};
    wire [A:0]    rgray_n = (rbin_n >> 1) ^ rbin_n;

    always @(posedge rclk or posedge rrst) begin
        if (rrst) begin
            rbin  <= {(A+1){1'b0}};
            rgray <= {(A+1){1'b0}};
        end else begin
            rbin  <= rbin_n;
            rgray <= rgray_n;
        end
    end

    always @(posedge rclk or posedge rrst) begin
        if (rrst) begin
            wg_s1 <= {(A+1){1'b0}};
            wg_s2 <= {(A+1){1'b0}};
        end else begin
            wg_s1 <= wgray;
            wg_s2 <= wg_s1;
        end
    end

    assign rempty = (rgray == wg_s2);
    assign rdata  = mem[rbin[A-1:0]];
endmodule
