`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// cvt_reset_sync
//   Reset synchronizer for one clock domain: the reset asserts asynchronously
//   (immediately when rst_in rises) and is released synchronously, two clock
//   edges after rst_in falls. One instance per clock domain is used because
//   the external reset is deasserted asynchronously to all clocks.
// -----------------------------------------------------------------------------
module cvt_reset_sync (
    input  wire clk,
    input  wire rst_in,     // asynchronous, active high
    output wire rst_out     // active high, released synchronously to clk
);
    (* ASYNC_REG = "TRUE" *) reg [1:0] sync_q;

    always @(posedge clk or posedge rst_in) begin
        if (rst_in) sync_q <= 2'b11;
        else        sync_q <= {sync_q[0], 1'b0};
    end

    assign rst_out = sync_q[1];
endmodule
