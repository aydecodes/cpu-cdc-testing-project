`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// cvt_async_fifo
//   Dual-clock FIFO used for every clock-domain crossing in the converter.
//   * Binary + Gray coded pointers; only the Gray pointers (direct flop
//     outputs, one bit changes per increment) cross between domains, each
//     through a two-flop synchronizer.
//   * The payload memory is written in the write domain and read in the read
//     domain only after the matching write pointer has passed the
//     synchronizer, so payload bits are stable whenever they are sampled.
//   * full/empty are computed from local registers only (conservative).
//   * Each side has its own reset, synchronized to its own clock. Both resets
//     come from the same external reset, so both pointers are zero together.
// -----------------------------------------------------------------------------
module cvt_async_fifo #(
    parameter integer DW = 8,   // payload width
    parameter integer AW = 2    // log2(depth); must be >= 2
) (
    // write domain
    input  wire          wclk,
    input  wire          wrst,
    input  wire          winc,
    input  wire [DW-1:0] wdata,
    output wire          wfull,
    // read domain
    input  wire          rclk,
    input  wire          rrst,
    input  wire          rinc,
    output wire [DW-1:0] rdata,
    output wire          rempty
);
    localparam integer DEPTH = 1 << AW;

    reg [DW-1:0] mem [0:DEPTH-1];

    reg [AW:0] wbin, wgray;
    reg [AW:0] rbin, rgray;
    (* ASYNC_REG = "TRUE" *) reg [AW:0] rgray_w1, rgray_w2;  // read pointer, write domain
    (* ASYNC_REG = "TRUE" *) reg [AW:0] wgray_r1, wgray_r2;  // write pointer, read domain

    // ------------------------------------------------------------ write side
    wire        wpush     = winc & ~wfull;
    wire [AW:0] wbin_nxt  = wbin + {{AW{1'b0}}, wpush};
    wire [AW:0] wgray_nxt = (wbin_nxt >> 1) ^ wbin_nxt;

    // full: pointers equal except the two MSBs of the Gray code
    assign wfull = (wgray == {~rgray_w2[AW:AW-1], rgray_w2[AW-2:0]});

    always @(posedge wclk) begin
        if (wpush) mem[wbin[AW-1:0]] <= wdata;
    end

    always @(posedge wclk or posedge wrst) begin
        if (wrst) begin
            wbin     <= {(AW+1){1'b0}};
            wgray    <= {(AW+1){1'b0}};
            rgray_w1 <= {(AW+1){1'b0}};
            rgray_w2 <= {(AW+1){1'b0}};
        end else begin
            wbin     <= wbin_nxt;
            wgray    <= wgray_nxt;
            rgray_w1 <= rgray;
            rgray_w2 <= rgray_w1;
        end
    end

    // ------------------------------------------------------------- read side
    wire        rpop      = rinc & ~rempty;
    wire [AW:0] rbin_nxt  = rbin + {{AW{1'b0}}, rpop};
    wire [AW:0] rgray_nxt = (rbin_nxt >> 1) ^ rbin_nxt;

    assign rempty = (rgray == wgray_r2);
    assign rdata  = mem[rbin[AW-1:0]];

    always @(posedge rclk or posedge rrst) begin
        if (rrst) begin
            rbin     <= {(AW+1){1'b0}};
            rgray    <= {(AW+1){1'b0}};
            wgray_r1 <= {(AW+1){1'b0}};
            wgray_r2 <= {(AW+1){1'b0}};
        end else begin
            rbin     <= rbin_nxt;
            rgray    <= rgray_nxt;
            wgray_r1 <= wgray;
            wgray_r2 <= wgray_r1;
        end
    end
endmodule
