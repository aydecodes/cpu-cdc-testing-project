`timescale 1ns/1ps
// =============================================================================
// tb_converter : system testbench for converter_top
//
// Plusargs
//   +TEST=<name>   directed | latency | stress | private | hotspot | slow | fast
//   +SEED=<n>      random seed (clock frequencies within +-1%, phases, traffic)
//   +N=<n>         accesses per CPU (random tests) / iterations (latency)
//   +STALL=<pct>   % of idle peripheral cycles with req_ready held low
//   +NOM           use exact nominal clock frequencies
//   +CORNER        latency corner: conv_clk +1%, CPU clocks -1%, others nominal
//   +P0LAT=<n> +P1LAT=<n>  override peripheral response latency (default 2 / 200)
//   +VCD           dump waves to tb_converter.vcd
//
// Checks
//   * every request gets exactly one response; rsp_valid is a 1-cycle pulse
//   * scoreboard: every CPU access is matched to a contiguous run of byte
//     accesses at the peripheral (address = addr+k mod 256, LSB first, write
//     bytes zero above W, read data assembled and truncated to W bits, write
//     ack only after the last byte response transferred). Every peripheral
//     access must belong to a CPU access (no spurious peripheral traffic).
//   * private-region test: exact shadow-memory reference model
//   * latency (black box): peripheral response transfer of the last byte to
//     CPU response <= 24 conv_clk cycles. The spec requires this when the
//     system is otherwise idle (test "latency"); it is enforced in every test
//   * latency (white box): last-byte response at the head of the shared
//     queue to CPU response <= 24 conv_clk cycles (checked in every test)
//   * ops_active <= 2 always, 0 during/after reset and when idle
//   * peripheral request held stable until accepted; no valid during reset
//   * completion: watchdog / per-access timeouts detect deadlock
// =============================================================================
module tb_converter;
    // ------------------------------------------------------------ signals
    reg         rst;
    reg         cpu0_clk = 1'b0, cpu1_clk = 1'b0, cpu2_clk = 1'b0;
    reg         conv_clk = 1'b0, p0_clk = 1'b0, p1_clk = 1'b0;

    wire        cpu0_req_valid, cpu0_req_ready, cpu0_req_write, cpu0_req_periph;
    wire [7:0]  cpu0_req_addr;
    wire [31:0] cpu0_req_wdata;
    wire        cpu0_rsp_valid;
    wire [31:0] cpu0_rsp_rdata;

    wire        cpu1_req_valid, cpu1_req_ready, cpu1_req_write, cpu1_req_periph;
    wire [7:0]  cpu1_req_addr;
    wire [22:0] cpu1_req_wdata;
    wire        cpu1_rsp_valid;
    wire [22:0] cpu1_rsp_rdata;

    wire        cpu2_req_valid, cpu2_req_ready, cpu2_req_write, cpu2_req_periph;
    wire [7:0]  cpu2_req_addr;
    wire [16:0] cpu2_req_wdata;
    wire        cpu2_rsp_valid;
    wire [16:0] cpu2_rsp_rdata;

    wire [1:0]  ops_active;

    wire        p0_req_valid, p0_req_ready, p0_req_write;
    wire [7:0]  p0_req_addr, p0_req_wdata;
    wire        p0_rsp_valid, p0_rsp_ready;
    wire [7:0]  p0_rsp_rdata;
    wire        p1_req_valid, p1_req_ready, p1_req_write;
    wire [7:0]  p1_req_addr, p1_req_wdata;
    wire        p1_rsp_valid, p1_rsp_ready;
    wire [7:0]  p1_rsp_rdata;

    // ---------------------------------------------------------------- DUT
    converter_top dut (
        .rst(rst),
        .cpu0_clk(cpu0_clk), .cpu0_req_valid(cpu0_req_valid), .cpu0_req_ready(cpu0_req_ready),
        .cpu0_req_write(cpu0_req_write), .cpu0_req_periph(cpu0_req_periph),
        .cpu0_req_addr(cpu0_req_addr), .cpu0_req_wdata(cpu0_req_wdata),
        .cpu0_rsp_valid(cpu0_rsp_valid), .cpu0_rsp_rdata(cpu0_rsp_rdata),
        .cpu1_clk(cpu1_clk), .cpu1_req_valid(cpu1_req_valid), .cpu1_req_ready(cpu1_req_ready),
        .cpu1_req_write(cpu1_req_write), .cpu1_req_periph(cpu1_req_periph),
        .cpu1_req_addr(cpu1_req_addr), .cpu1_req_wdata(cpu1_req_wdata),
        .cpu1_rsp_valid(cpu1_rsp_valid), .cpu1_rsp_rdata(cpu1_rsp_rdata),
        .cpu2_clk(cpu2_clk), .cpu2_req_valid(cpu2_req_valid), .cpu2_req_ready(cpu2_req_ready),
        .cpu2_req_write(cpu2_req_write), .cpu2_req_periph(cpu2_req_periph),
        .cpu2_req_addr(cpu2_req_addr), .cpu2_req_wdata(cpu2_req_wdata),
        .cpu2_rsp_valid(cpu2_rsp_valid), .cpu2_rsp_rdata(cpu2_rsp_rdata),
        .conv_clk(conv_clk), .ops_active(ops_active),
        .p0_clk(p0_clk), .p0_req_valid(p0_req_valid), .p0_req_ready(p0_req_ready),
        .p0_req_write(p0_req_write), .p0_req_addr(p0_req_addr), .p0_req_wdata(p0_req_wdata),
        .p0_rsp_valid(p0_rsp_valid), .p0_rsp_ready(p0_rsp_ready), .p0_rsp_rdata(p0_rsp_rdata),
        .p1_clk(p1_clk), .p1_req_valid(p1_req_valid), .p1_req_ready(p1_req_ready),
        .p1_req_write(p1_req_write), .p1_req_addr(p1_req_addr), .p1_req_wdata(p1_req_wdata),
        .p1_rsp_valid(p1_rsp_valid), .p1_rsp_ready(p1_rsp_ready), .p1_rsp_rdata(p1_rsp_rdata)
    );

    // ------------------------------------------------------------- models
    tb_cpu_model #(.ID(0), .W(32)) cpu0 (
        .clk(cpu0_clk), .rst(rst), .req_valid(cpu0_req_valid), .req_ready(cpu0_req_ready),
        .req_write(cpu0_req_write), .req_periph(cpu0_req_periph), .req_addr(cpu0_req_addr),
        .req_wdata(cpu0_req_wdata), .rsp_valid(cpu0_rsp_valid), .rsp_rdata(cpu0_rsp_rdata));
    tb_cpu_model #(.ID(1), .W(23)) cpu1 (
        .clk(cpu1_clk), .rst(rst), .req_valid(cpu1_req_valid), .req_ready(cpu1_req_ready),
        .req_write(cpu1_req_write), .req_periph(cpu1_req_periph), .req_addr(cpu1_req_addr),
        .req_wdata(cpu1_req_wdata), .rsp_valid(cpu1_rsp_valid), .rsp_rdata(cpu1_rsp_rdata));
    tb_cpu_model #(.ID(2), .W(17)) cpu2 (
        .clk(cpu2_clk), .rst(rst), .req_valid(cpu2_req_valid), .req_ready(cpu2_req_ready),
        .req_write(cpu2_req_write), .req_periph(cpu2_req_periph), .req_addr(cpu2_req_addr),
        .req_wdata(cpu2_req_wdata), .rsp_valid(cpu2_rsp_valid), .rsp_rdata(cpu2_rsp_rdata));

    // white-box: CPU whose access the byte sequencer is serving; used only to
    // attribute peripheral byte accesses to CPU accesses unambiguously
    wire [1:0] p0_tag = dut.u_per0.cur_cpu;
    wire [1:0] p1_tag = dut.u_per1.cur_cpu;

    tb_periph_model #(.ID(0), .LAT(2)) pm0 (
        .clk(p0_clk), .rst(rst), .req_valid(p0_req_valid), .req_ready(p0_req_ready),
        .req_write(p0_req_write), .req_addr(p0_req_addr), .req_wdata(p0_req_wdata),
        .rsp_valid(p0_rsp_valid), .rsp_ready(p0_rsp_ready), .rsp_rdata(p0_rsp_rdata),
        .tag(p0_tag));
    tb_periph_model #(.ID(1), .LAT(200)) pm1 (
        .clk(p1_clk), .rst(rst), .req_valid(p1_req_valid), .req_ready(p1_req_ready),
        .req_write(p1_req_write), .req_addr(p1_req_addr), .req_wdata(p1_req_wdata),
        .rsp_valid(p1_rsp_valid), .rsp_ready(p1_rsp_ready), .rsp_rdata(p1_rsp_rdata),
        .tag(p1_tag));

    // ------------------------------------------------------- configuration
    reg  [8*16-1:0] test_name;
    integer seed, n_ops, stall, rs;
    reg     cfg_ready = 1'b0;
    real    T_c0, T_c1, T_c2, T_cv, T_p0, T_p1;      // effective periods (ns)
    real    ph_c0, ph_c1, ph_c2, ph_cv, ph_p0, ph_p1; // start phases (ns)
    integer errors = 0;
    integer lat_check_bb = 1;                         // black-box latency check enabled
    integer shadow_en = 0;
    reg [7:0] sh0 [0:255];
    reg [7:0] sh1 [0:255];

    // statistics
    real    lat_bb_max = 0.0, lat_wb_max = 0.0;
    integer lat_bb_n = 0, lat_wb_n = 0;
    integer ops_max = 0;
    integer ops_hist0 = 0, ops_hist1 = 0, ops_hist2 = 0;
    integer q_max = 0;
    integer lo0 = 0, lo1 = 0;                         // first unclaimed log index

    // pick a period: nominal * (1 +- 1%), rounded so that half a period is a
    // whole number of picoseconds
    //   mode 0: random within +-1%, 1: nominal, 2: 1% slow, 3: 1% fast
    function real mk_period(input real nominal_ns, input integer mode);
        integer ppm, half_ps;
        real p;
        begin
            ppm = ($unsigned($random(rs)) % 20001) - 10000;   // -1% .. +1%
            if (mode == 1) ppm = 0;
            if (mode == 2) ppm = 10000;                         // longer period
            if (mode == 3) ppm = -10000;                        // shorter period
            p = nominal_ns * (1.0 + ppm / 1000000.0);
            half_ps = $rtoi(p * 500.0 + 0.5);
            mk_period = half_ps * 2 / 1000.0;
        end
    endfunction

    function real mk_phase(input real period);
        begin
            mk_phase = ($unsigned($random(rs)) % 1000) * period / 1000.0;
        end
    endfunction

    // --------------------------------------------------------------- clocks
    initial begin wait (cfg_ready); #(ph_c0); forever #(T_c0 / 2.0) cpu0_clk = ~cpu0_clk; end
    initial begin wait (cfg_ready); #(ph_c1); forever #(T_c1 / 2.0) cpu1_clk = ~cpu1_clk; end
    initial begin wait (cfg_ready); #(ph_c2); forever #(T_c2 / 2.0) cpu2_clk = ~cpu2_clk; end
    initial begin wait (cfg_ready); #(ph_cv); forever #(T_cv / 2.0) conv_clk = ~conv_clk; end
    initial begin wait (cfg_ready); #(ph_p0); forever #(T_p0 / 2.0) p0_clk   = ~p0_clk;   end
    initial begin wait (cfg_ready); #(ph_p1); forever #(T_p1 / 2.0) p1_clk   = ~p1_clk;   end

    // ---------------------------------------------------------- utilities
    task automatic terr(input [8*96-1:0] msg);
        begin
            errors = errors + 1;
            $display("[%0t] ERROR tb: %0s", $time, msg);
        end
    endtask

    task automatic fatal_end(input [8*64-1:0] msg);
        begin
            $display("[%0t] FATAL: %0s", $time, msg);
            print_summary();
            $display("TEST FAILED (%0s seed %0d)", test_name, seed);
            $finish;
        end
    endtask

    function automatic integer lg_n(input integer p);
        lg_n = p ? pm1.nlog : pm0.nlog;
    endfunction
    function automatic integer lg_wr(input integer p, input integer j);
        lg_wr = p ? pm1.log_wr[j] : pm0.log_wr[j];
    endfunction
    function automatic [7:0] lg_addr(input integer p, input integer j);
        lg_addr = p ? pm1.log_addr[j] : pm0.log_addr[j];
    endfunction
    function automatic [7:0] lg_data(input integer p, input integer j);
        lg_data = p ? pm1.log_data[j] : pm0.log_data[j];
    endfunction
    function automatic real lg_treq(input integer p, input integer j);
        lg_treq = p ? pm1.log_treq[j] : pm0.log_treq[j];
    endfunction
    function automatic real lg_trsp(input integer p, input integer j);
        lg_trsp = p ? pm1.log_trsp[j] : pm0.log_trsp[j];
    endfunction
    function automatic integer lg_claim(input integer p, input integer j);
        lg_claim = p ? pm1.log_claim[j] : pm0.log_claim[j];
    endfunction
    function automatic integer lg_tag(input integer p, input integer j);
        lg_tag = p ? pm1.log_tag[j] : pm0.log_tag[j];
    endfunction

    // ------------------------------------------- white-box queue monitor
    // Time at which the last-byte response of each CPU reached the head of
    // the shared queue (sampled with pre-edge values: an item seen at the
    // head at edge k has been there since edge k-1).
    reg  [2:0] front_seen = 3'b000;
    real       t_front [0:2];
    real       t_conv_prev = 0.0;
    integer    fc;
    always @(posedge conv_clk) begin
        if (!rst) begin
            if (!dut.u_core.q_empty && dut.u_core.q_head[44] && dut.u_core.q_head[37]) begin
                fc = dut.u_core.q_head[43:42];
                if (!front_seen[fc]) begin
                    front_seen[fc] = 1'b1;
                    t_front[fc]    = t_conv_prev;
                end
            end
            if (dut.u_core.q_count > q_max) q_max = dut.u_core.q_count;
        end
        t_conv_prev = $realtime;
    end

    // ------------------------------------------------- ops_active checks
    always @(posedge conv_clk) begin
        if (ops_active !== 2'd0 && ops_active !== 2'd1 && ops_active !== 2'd2) begin
            if (!(rst && ops_active === 2'bxx)) terr("ops_active out of range (>2 or X)");
        end
        if (rst && ops_active !== 2'd0 && ops_active !== 2'bxx) terr("ops_active != 0 during reset");
        if (!rst) begin
            if (ops_active > ops_max) ops_max = ops_active;
            case (ops_active)
                2'd0: ops_hist0 = ops_hist0 + 1;
                2'd1: ops_hist1 = ops_hist1 + 1;
                2'd2: ops_hist2 = ops_hist2 + 1;
                default: ;
            endcase
        end
    end
    always @(ops_active) begin
        if (ops_active === 2'd3) terr("ops_active == 3 (even transiently)");
    end

    // ------------------------------------------------------- scoreboard
    task automatic sb_check(input integer cpu, input integer w, input integer p,
                            input [7:0] a, input [31:0] d, input [31:0] r,
                            input real t_req, input real t_rsp);
        integer nb, j, k, jf, n, ok;
        reg [31:0] mask, dm, rm, asmv, expv;
        reg [7:0]  ad;
        real lat_bb, lat_wb, t_last;
        begin
            nb   = (cpu == 0) ? 4 : 3;
            mask = (cpu == 0) ? 32'hFFFF_FFFF : (cpu == 1) ? 32'h007F_FFFF : 32'h0001_FFFF;
            dm   = d & mask;
            rm   = r & mask;
            n    = lg_n(p);
            jf   = -1;
            // find the contiguous run of byte accesses that served this access
            for (j = (p ? lo1 : lo0); (j + nb <= n) && (jf < 0); j = j + 1) begin
                ok = 1;
                for (k = 0; k < nb; k = k + 1) begin
                    ad = a + k;
                    if (lg_claim(p, j + k))                                 ok = 0;
                    else if (lg_tag(p, j + k) != cpu)                       ok = 0;
                    else if (lg_wr(p, j + k) != w)                          ok = 0;
                    else if (lg_addr(p, j + k) != ad)                       ok = 0;
                    else if (w && (lg_data(p, j + k) != ((dm >> (8 * k)) & 32'hFF))) ok = 0;
                end
                if (ok) begin
                    if (!(lg_treq(p, j) > t_req)) ok = 0;
                    t_last = lg_trsp(p, j + nb - 1);
                    if (!(t_last > 0.0 && t_last < t_rsp)) ok = 0;
                end
                if (ok && !w) begin
                    asmv = 32'd0;
                    for (k = 0; k < nb; k = k + 1)
                        asmv = asmv | ({24'd0, lg_data(p, j + k)} << (8 * k));
                    if ((asmv & mask) != rm) ok = 0;
                end
                if (ok) jf = j;
            end

            if (jf < 0) begin
                errors = errors + 1;
                $display("[%0t] ERROR sb: cpu%0d %s p%0d addr=%02h wdata=%08h rdata=%08h: no matching peripheral byte sequence",
                         $time, cpu, w ? "WR" : "RD", p, a, dm, rm);
            end else begin
                for (k = 0; k < nb; k = k + 1) begin
                    if (p) pm1.log_claim[jf + k] = 1'b1;
                    else   pm0.log_claim[jf + k] = 1'b1;
                end
                if (p) begin while (lo1 < n && pm1.log_claim[lo1]) lo1 = lo1 + 1; end
                else   begin while (lo0 < n && pm0.log_claim[lo0]) lo0 = lo0 + 1; end
                // black-box latency: last byte response transfer -> CPU response
                lat_bb = (t_rsp - lg_trsp(p, jf + nb - 1)) / T_cv;
                if (lat_check_bb) begin
                    lat_bb_n = lat_bb_n + 1;
                    if (lat_bb > lat_bb_max) lat_bb_max = lat_bb;
                    if (lat_bb > 24.0) begin
                        errors = errors + 1;
                        $display("[%0t] ERROR latency: cpu%0d p%0d %0.2f conv cycles from last peripheral response to CPU response",
                                 $time, cpu, p, lat_bb);
                    end
                end
            end

            if (w && rm != 32'd0) begin
                errors = errors + 1;
                $display("[%0t] ERROR sb: cpu%0d write acknowledge with non-zero rdata %08h", $time, cpu, rm);
            end

            // exact reference model (private address regions only)
            if (shadow_en) begin
                if (w) begin
                    for (k = 0; k < nb; k = k + 1) begin
                        ad = a + k;
                        if (p) sh1[ad] = (dm >> (8 * k)) & 32'hFF;
                        else   sh0[ad] = (dm >> (8 * k)) & 32'hFF;
                    end
                end else begin
                    expv = 32'd0;
                    for (k = 0; k < nb; k = k + 1) begin
                        ad = a + k;
                        expv = expv | ({24'd0, (p ? sh1[ad] : sh0[ad])} << (8 * k));
                    end
                    expv = expv & mask;
                    if (expv != rm) begin
                        errors = errors + 1;
                        $display("[%0t] ERROR ref: cpu%0d RD p%0d addr=%02h got %08h expected %08h",
                                 $time, cpu, p, a, rm, expv);
                    end
                end
            end

            // white-box latency: last byte response at head of queue -> CPU
            if (!front_seen[cpu]) begin
                errors = errors + 1;
                $display("[%0t] ERROR wb: cpu%0d response delivered but its last byte was never seen at the queue head", $time, cpu);
            end else begin
                lat_wb = (t_rsp - t_front[cpu]) / T_cv;
                front_seen[cpu] = 1'b0;
                lat_wb_n = lat_wb_n + 1;
                if (lat_wb > lat_wb_max) lat_wb_max = lat_wb;
                if (lat_wb > 24.0) begin
                    errors = errors + 1;
                    $display("[%0t] ERROR latency: cpu%0d %0.2f conv cycles from queue head to CPU response",
                             $time, cpu, lat_wb);
                end
            end
        end
    endtask

    // -------------------------------------------------------- test helpers
    task automatic expect_mem(input integer p, input [7:0] a, input [7:0] v);
        reg [7:0] got;
        begin
            got = p ? pm1.mem[a] : pm0.mem[a];
            if (got !== v) begin
                errors = errors + 1;
                $display("[%0t] ERROR directed: p%0d mem[%02h] = %02h, expected %02h", $time, p, a, got, v);
            end
        end
    endtask

    task automatic set_mem(input integer p, input [7:0] a, input [7:0] v);
        begin
            if (p) pm1.mem[a] = v; else pm0.mem[a] = v;
        end
    endtask

    task automatic expect_val(input [31:0] got, input [31:0] exp, input [8*40-1:0] what);
        begin
            if (got !== exp) begin
                errors = errors + 1;
                $display("[%0t] ERROR directed: %0s = %08h, expected %08h", $time, what, got, exp);
            end
        end
    endtask

    // --------------------------------------------------- directed test
    task automatic run_directed;
        reg [31:0] r0;
        reg [22:0] r1;
        reg [16:0] r2;
        integer p;
        begin
            for (p = 0; p < 2; p = p + 1) begin
                // basic write / read back, byte order and zero fill above W
                cpu0.access(1, p, 8'h10, 32'h1234_5678, r0);
                expect_val(r0, 0, "cpu0 write ack data");
                expect_mem(p, 8'h10, 8'h78); expect_mem(p, 8'h11, 8'h56);
                expect_mem(p, 8'h12, 8'h34); expect_mem(p, 8'h13, 8'h12);
                cpu0.access(0, p, 8'h10, 32'h0, r0);
                expect_val(r0, 32'h1234_5678, "cpu0 read");

                cpu1.access(1, p, 8'h20, 23'h7F_FFFF, r1);
                expect_val(r1, 0, "cpu1 write ack data");
                expect_mem(p, 8'h20, 8'hFF); expect_mem(p, 8'h21, 8'hFF); expect_mem(p, 8'h22, 8'h7F);
                cpu1.access(0, p, 8'h20, 23'h0, r1);
                expect_val(r1, 23'h7F_FFFF, "cpu1 read");

                cpu2.access(1, p, 8'h30, 17'h1_FFFF, r2);
                expect_val(r2, 0, "cpu2 write ack data");
                expect_mem(p, 8'h30, 8'hFF); expect_mem(p, 8'h31, 8'hFF); expect_mem(p, 8'h32, 8'h01);
                cpu2.access(0, p, 8'h30, 17'h0, r2);
                expect_val(r2, 17'h1_FFFF, "cpu2 read");

                cpu2.access(1, p, 8'h38, 17'h0_A55A, r2);
                expect_mem(p, 8'h38, 8'h5A); expect_mem(p, 8'h39, 8'hA5); expect_mem(p, 8'h3A, 8'h00);

                // read: bits above W are discarded, registers are not modified
                set_mem(p, 8'h40, 8'hFF); set_mem(p, 8'h41, 8'hFE);
                set_mem(p, 8'h42, 8'hFD); set_mem(p, 8'h43, 8'hFC);
                cpu0.access(0, p, 8'h40, 32'h0, r0);
                expect_val(r0, 32'hFCFD_FEFF, "cpu0 read all bits");
                cpu1.access(0, p, 8'h40, 23'h0, r1);
                expect_val(r1, 23'h7D_FEFF, "cpu1 read upper bit discarded");
                cpu2.access(0, p, 8'h40, 17'h0, r2);
                expect_val(r2, 17'h1_FEFF, "cpu2 read upper bits discarded");
                expect_mem(p, 8'h42, 8'hFD);

                // address wrap-around (mod 256)
                cpu0.access(1, p, 8'hFE, 32'hDEAD_BEEF, r0);
                expect_mem(p, 8'hFE, 8'hEF); expect_mem(p, 8'hFF, 8'hBE);
                expect_mem(p, 8'h00, 8'hAD); expect_mem(p, 8'h01, 8'hDE);
                cpu0.access(0, p, 8'hFE, 32'h0, r0);
                expect_val(r0, 32'hDEAD_BEEF, "cpu0 wrap read");
                cpu1.access(1, p, 8'hFF, 23'h5A_C3A5, r1);
                expect_mem(p, 8'hFF, 8'hA5); expect_mem(p, 8'h00, 8'hC3); expect_mem(p, 8'h01, 8'h5A);
                cpu1.access(0, p, 8'hFF, 23'h0, r1);
                expect_val(r1, 23'h5A_C3A5, "cpu1 wrap read");
                cpu2.access(1, p, 8'hFF, 17'h1_8001, r2);
                expect_mem(p, 8'hFF, 8'h01); expect_mem(p, 8'h00, 8'h80); expect_mem(p, 8'h01, 8'h01);
                cpu2.access(0, p, 8'hFF, 17'h0, r2);
                expect_val(r2, 17'h1_8001, "cpu2 wrap read");
            end

            // all three CPUs at once, same peripheral, then mixed peripherals
            fork
                cpu0.access(1, 1, 8'h80, 32'hA1B2_C3D4, r0);
                cpu1.access(1, 1, 8'h90, 23'h65_4321, r1);
                cpu2.access(1, 1, 8'hA0, 17'h1_2345, r2);
            join
            fork
                cpu0.access(0, 1, 8'h90, 32'h0, r0);
                cpu1.access(0, 0, 8'h10, 23'h0, r1);
                cpu2.access(0, 1, 8'h80, 17'h0, r2);
            join
            expect_val(r0, {8'h00 /* mem[0x93] untouched */, 24'h65_4321} | ({24'd0, pm1.mem[8'h93]} << 24),
                       "cpu0 read of cpu1 data");
            expect_val(r1, 23'h34_5678, "cpu1 read of cpu0 data (p0)");
            expect_val(r2, 17'h0_C3D4, "cpu2 read of cpu0 data");   // bit 16 = bit 0 of 8'hB2
        end
    endtask

    // ------------------------------------------- idle latency test
    task automatic run_latency(input integer n);
        integer k, c, w, p;
        reg [7:0]  a;
        reg [31:0] d, r;
        reg [31:0] r0;
        reg [22:0] r1;
        reg [16:0] r2;
        begin
            for (k = 0; k < n; k = k + 1) begin
                c = $unsigned($random(rs)) % 3;
                w = $random(rs) & 1;
                p = (($unsigned($random(rs)) % 100) < 25);
                a = $random(rs);
                d = $random(rs);
                // random idle time so that all clock phase relations occur
                #(($unsigned($random(rs)) % 40000) / 1000.0);
                case (c)
                    0: cpu0.access(w, p, a, d,         r0);
                    1: cpu1.access(w, p, a, d[22:0],   r1);
                    default: cpu2.access(w, p, a, d[16:0], r2);
                endcase
            end
        end
    endtask

    // ------------------------------------------- concurrent random traffic
    task automatic run_random3(input integer n, input integer p1_pct, input integer gap_max,
                               input integer addr_mode);
        begin
            cpu0.p1_pct = p1_pct; cpu1.p1_pct = p1_pct; cpu2.p1_pct = p1_pct;
            cpu0.gap_max = gap_max; cpu1.gap_max = gap_max; cpu2.gap_max = gap_max;
            cpu0.addr_mode = addr_mode; cpu1.addr_mode = addr_mode; cpu2.addr_mode = addr_mode;
            fork
                cpu0.run_random(n);
                cpu1.run_random(n);
                cpu2.run_random(n);
            join
        end
    endtask

    // ---------------------------------------------------------- summary
    task automatic print_summary;
        begin
            $display("------------------------------------------------------------------");
            $display(" test %0s  seed %0d", test_name, seed);
            $display(" clock periods (ns): cpu0 %0.4f cpu1 %0.4f cpu2 %0.4f conv %0.4f p0 %0.4f p1 %0.4f",
                     T_c0, T_c1, T_c2, T_cv, T_p0, T_p1);
            $display(" peripheral latency (cycles): p0 %0d  p1 %0d   req_ready stall: %0d%%",
                     pm0.lat, pm1.lat, pm0.stall_pct);
            $display(" accesses: cpu0 %0d  cpu1 %0d  cpu2 %0d   peripheral bytes: p0 %0d  p1 %0d",
                     cpu0.n_acc, cpu1.n_acc, cpu2.n_acc, pm0.nlog, pm1.nlog);
            $display(" handshakes seen by monitors (req/rsp): cpu0 %0d/%0d  cpu1 %0d/%0d  cpu2 %0d/%0d   back-to-back requests: %0d",
                     cpu0.n_req, cpu0.n_rsp, cpu1.n_req, cpu1.n_rsp, cpu2.n_req, cpu2.n_rsp,
                     cpu0.n_b2b + cpu1.n_b2b + cpu2.n_b2b);
            if (lat_bb_n > 0)
                $display(" periph-rsp latency (last byte rsp transfer -> CPU rsp): max %0.2f conv cycles over %0d accesses (limit 24)",
                         lat_bb_max, lat_bb_n);
            $display(" queue-head latency (head -> CPU rsp): max %0.2f conv cycles over %0d accesses (limit 24)",
                     lat_wb_max, lat_wb_n);
            $display(" ops_active: max %0d, cycles at 0/1/2 = %0d/%0d/%0d; shared queue max occupancy %0d",
                     ops_max, ops_hist0, ops_hist1, ops_hist2, q_max);
            $display(" errors: tb %0d  cpu %0d/%0d/%0d  periph %0d/%0d",
                     errors, cpu0.errors, cpu1.errors, cpu2.errors, pm0.errors, pm1.errors);
            $display("------------------------------------------------------------------");
        end
    endtask

    // ------------------------------------------------------------ main
    integer total_err, i, nominal, corner, k, lat0, lat1;
    real    rst_len;
    initial begin
        if (!$value$plusargs("TEST=%s", test_name)) test_name = "stress";
        if (!$value$plusargs("SEED=%d", seed))      seed = 1;
        if (!$value$plusargs("N=%d", n_ops))        n_ops = 100;
        if (!$value$plusargs("STALL=%d", stall))    stall = 20;
        nominal = $test$plusargs("NOM");
        corner  = $test$plusargs("CORNER");
        if ($test$plusargs("VCD")) begin
            $dumpfile("tb_converter.vcd");
            $dumpvars(0, tb_converter);
        end
        rs = seed;
        cpu0.rs = seed * 3 + 11; cpu1.rs = seed * 5 + 23; cpu2.rs = seed * 7 + 37;
        pm0.rs  = seed * 11 + 5; pm1.rs  = seed * 13 + 9;

        T_c0 = mk_period(1000.0 / 110.0, corner ? 2 : nominal);
        T_c1 = mk_period(1000.0 / 70.0,  corner ? 2 : nominal);
        T_c2 = mk_period(1000.0 / 190.0, corner ? 2 : nominal);
        T_cv = mk_period(1000.0 / 130.0, corner ? 3 : nominal);
        T_p0 = mk_period(1000.0 / 170.0, corner ? 1 : nominal);
        T_p1 = mk_period(1000.0 / 50.0,  corner ? 1 : nominal);
        if ($value$plusargs("P0LAT=%d", lat0)) pm0.lat = lat0;
        if ($value$plusargs("P1LAT=%d", lat1)) pm1.lat = lat1;
        ph_c0 = mk_phase(T_c0); ph_c1 = mk_phase(T_c1); ph_c2 = mk_phase(T_c2);
        ph_cv = mk_phase(T_cv); ph_p0 = mk_phase(T_p0); ph_p1 = mk_phase(T_p1);

        for (i = 0; i < 256; i = i + 1) begin
            pm0.mem[i] = $random(rs); pm1.mem[i] = $random(rs);
            sh0[i] = pm0.mem[i];      sh1[i] = pm1.mem[i];
        end
        pm0.stall_pct = stall; pm1.stall_pct = stall;

        rst = 1'b1;
        cfg_ready = 1'b1;
        // reset: >= 20 cycles of the slowest clock, released at a random time
        rst_len = 25.0 * T_p1 + ($unsigned($random(rs)) % 20000) / 1000.0;
        #(rst_len);
        if (ops_active !== 2'd0) terr("ops_active != 0 at reset release");
        rst = 1'b0;

        if (test_name == "directed") begin
            run_directed();
        end else if (test_name == "latency") begin
            pm0.stall_pct = 0; pm1.stall_pct = 0;
            run_latency(n_ops);
        end else if (test_name == "stress") begin
            run_random3(n_ops, 25, 6, 0);
        end else if (test_name == "private") begin
            shadow_en = 1;
            run_random3(n_ops, 25, 4, 1);
        end else if (test_name == "hotspot") begin
            run_random3(n_ops, 30, 3, 2);
        end else if (test_name == "slow") begin
            run_random3(n_ops, 85, 2, 0);
        end else if (test_name == "fast") begin
            pm0.stall_pct = 0; pm1.stall_pct = 0;
            run_random3(n_ops, 0, 0, 0);
        end else begin
            $display("unknown test %0s", test_name);
            $finish;
        end

        // drain and final checks
        repeat (100) @(posedge conv_clk);
        if (ops_active !== 2'd0) terr("ops_active != 0 when idle");
        if (pm0.nlog != pm0.ndone || pm1.nlog != pm1.ndone)
            terr("peripheral request without transferred response");
        if (cpu0.n_req != cpu0.n_rsp || cpu1.n_req != cpu1.n_rsp || cpu2.n_req != cpu2.n_rsp)
            terr("number of responses differs from number of requests");
        if (cpu0.n_req != cpu0.n_acc || cpu1.n_req != cpu1.n_acc || cpu2.n_req != cpu2.n_acc)
            terr("monitor handshake count differs from completed accesses");
        for (k = 0; k < pm0.nlog; k = k + 1)
            if (!pm0.log_claim[k]) begin
                terr("peripheral 0 access not belonging to any CPU access");
                k = pm0.nlog;
            end
        for (k = 0; k < pm1.nlog; k = k + 1)
            if (!pm1.log_claim[k]) begin
                terr("peripheral 1 access not belonging to any CPU access");
                k = pm1.nlog;
            end
        if (shadow_en) begin
            for (i = 0; i < 256; i = i + 1) begin
                if (pm0.mem[i] !== sh0[i] || pm1.mem[i] !== sh1[i]) begin
                    terr("final peripheral memory differs from reference model");
                    i = 256;
                end
            end
        end
        if (test_name == "fast" && ops_max != 2) terr("ops_active never reached 2 under load");

        total_err = errors + cpu0.errors + cpu1.errors + cpu2.errors + pm0.errors + pm1.errors;
        print_summary();
        if (total_err == 0) $display("TEST PASSED (%0s seed %0d)", test_name, seed);
        else                $display("TEST FAILED (%0s seed %0d): %0d errors", test_name, seed, total_err);
        $finish;
    end

    // watchdog (simulated time)
    initial begin
        #(50_000_000.0);
        fatal_end("global watchdog expired");
    end
endmodule
