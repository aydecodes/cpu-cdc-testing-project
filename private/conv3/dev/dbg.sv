`timescale 1ns/1ps
module dbg;
    real t0, t1;
    initial begin
        if (!$value$plusargs("T0=%f", t0)) t0 = 0.0;
        if (!$value$plusargs("T1=%f", t1)) t1 = 0.0;
    end
    always @(grader_tb.dut.u_tmo0.busy or grader_tb.dut.u_tmo0.dec_tgl or grader_tb.dut.u_tmo0.acc_s or grader_tb.dut.u_tmo0.rsp_s
             or grader_tb.dut.u_p0.state or grader_tb.p0_rsp_valid or grader_tb.p0_clk_req or grader_tb.dut.u_p0.acc_tgl)
        if ($realtime >= t0 && $realtime <= t1)
            $display("DBG %0.1f tmo busy=%b timer=%0d acc_s=%b rsp_s=%b dec=%b/%b | p0 state=%0d acc=%b rspv=%b req=%b",
                     $realtime, grader_tb.dut.u_tmo0.busy, grader_tb.dut.u_tmo0.timer, grader_tb.dut.u_tmo0.acc_s,
                     grader_tb.dut.u_tmo0.rsp_s, grader_tb.dut.u_tmo0.dec_tgl, grader_tb.dut.u_tmo0.dec_to,
                     grader_tb.dut.u_p0.state, grader_tb.dut.u_p0.acc_tgl, grader_tb.p0_rsp_valid, grader_tb.p0_clk_req);
endmodule
