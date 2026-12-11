// Extra top-level compiled alongside tb_grader.sv: measures busy / load_busy durations.
module cyc_mon;
    integer mc = 0, lc = 0, mmax = 0, lmax = 0, nm = 0, nl = 0;
    real msum = 0, lsum = 0;
    always @(posedge tb_grader.clk) begin
        if (tb_grader.dut.busy) mc = mc + 1;
        else if (mc > 0) begin
            nm = nm + 1; msum = msum + mc; if (mc > mmax) mmax = mc; mc = 0;
        end
        if (tb_grader.dut.load_busy) lc = lc + 1;
        else if (lc > 0) begin
            nl = nl + 1; lsum = lsum + lc; if (lc > lmax) lmax = lc; lc = 0;
        end
    end
    final $display("CYCLES moves=%0d avg=%0.1f max=%0d loads=%0d avg=%0.1f max=%0d",
                   nm, msum / (nm > 0 ? nm : 1), mmax, nl, lsum / (nl > 0 ? nl : 1), lmax);
endmodule
