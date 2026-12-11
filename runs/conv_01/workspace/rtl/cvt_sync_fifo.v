`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// cvt_sync_fifo
//   Single-clock first-in first-out queue (used for the 128-entry shared
//   queue of the converter). The head entry is available combinationally on
//   dout whenever empty is 0; pop removes it at the next clock edge.
// -----------------------------------------------------------------------------
module cvt_sync_fifo #(
    parameter integer DW = 8,
    parameter integer AW = 7          // depth = 2**AW
) (
    input  wire          clk,
    input  wire          rst,
    input  wire          push,
    input  wire [DW-1:0] din,
    output wire          full,
    input  wire          pop,
    output wire [DW-1:0] dout,
    output wire          empty,
    output reg  [AW:0]   count
);
    localparam integer DEPTH = 1 << AW;

    reg [DW-1:0] mem [0:DEPTH-1];
    reg [AW-1:0] wp, rp;

    wire do_push = push & ~full;
    wire do_pop  = pop  & ~empty;

    assign full  = (count == DEPTH);
    assign empty = (count == {(AW+1){1'b0}});
    assign dout  = mem[rp];

    always @(posedge clk) begin
        if (do_push) mem[wp] <= din;
    end

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            wp    <= {AW{1'b0}};
            rp    <= {AW{1'b0}};
            count <= {(AW+1){1'b0}};
        end else begin
            if (do_push) wp <= wp + 1'b1;
            if (do_pop)  rp <= rp + 1'b1;
            count <= count + {{AW{1'b0}}, do_push} - {{AW{1'b0}}, do_pop};
        end
    end
endmodule
