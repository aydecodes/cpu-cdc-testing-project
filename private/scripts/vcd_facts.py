"""Clock frequencies, bus widths, and first-round byte transfers from a grader VCD."""
import sys
vcd = sys.argv[1]
CLK = ["cpu0_clk", "cpu1_clk", "cpu2_clk", "conv_clk", "p0_clk", "p1_clk"]
WATCH = CLK + ["cpu0_req_valid", "cpu0_req_ready", "cpu1_req_valid", "cpu1_req_ready",
               "cpu0_rsp_valid", "cpu1_rsp_valid", "cpu0_rsp_rdata", "cpu1_rsp_rdata",
               "p1_req_valid", "p1_req_ready", "p1_req_addr"]
id2n, width = {}, {}
val = {}
rises = {c: [] for c in CLK}
events = []
t = 0
with open(vcd) as f:
    for line in f:
        if line.startswith("$var"):
            p = line.split()
            width[p[4]] = p[2]
            if p[4] in WATCH:
                id2n[p[3]] = p[4]
        if line.startswith("$enddefinitions"):
            break
    for line in f:
        line = line.strip()
        if not line:
            continue
        if line[0] == "#":
            t = int(line[1:])
            if t > 60_000_000:   # first 60 us
                break
            continue
        if line[0] == "b":
            v, i = line[1:].split()
            n = id2n.get(i)
            if n:
                val[n] = v
            continue
        n = id2n.get(line[1:])
        if not n:
            continue
        old = val.get(n)
        val[n] = line[0]
        if n in CLK and line[0] == "1" and old == "0":
            rises[n].append(t)
            # sample handshakes on the relevant clock edge
            if n == "p1_clk" and val.get("p1_req_valid") == "1" and val.get("p1_req_ready") == "1":
                events.append((t, "p1 byte request accepted, addr=0x%02x" % int(val["p1_req_addr"], 2)))
            if n == "cpu0_clk" and val.get("cpu0_req_valid") == "1" and val.get("cpu0_req_ready") == "1":
                events.append((t, "CPU0 request accepted"))
            if n == "cpu1_clk" and val.get("cpu1_req_valid") == "1" and val.get("cpu1_req_ready") == "1":
                events.append((t, "CPU1 request accepted"))
            if n == "cpu0_clk" and val.get("cpu0_rsp_valid") == "1":
                events.append((t, "CPU0 response, rdata=0x%08x (32 bits)" % int(val["cpu0_rsp_rdata"], 2)))
            if n == "cpu1_clk" and val.get("cpu1_rsp_valid") == "1":
                events.append((t, "CPU1 response, rdata=0x%06x (23 bits)" % int(val["cpu1_rsp_rdata"], 2)))

print("Measured clock frequencies (first 60 us):")
for c in CLK:
    r = rises[c][5:]
    per = (r[-1] - r[0]) / (len(r) - 1)
    print("  %-9s period %8.3f ns  -> %7.2f MHz" % (c, per / 1000, 1e6 / per))
print("Declared widths: cpu0_rsp_rdata=%s cpu1_rsp_rdata=%s cpu2_rsp_rdata=%s p1_req_wdata=%s" % (
    width["cpu0_rsp_rdata"], width["cpu1_rsp_rdata"], width["cpu2_rsp_rdata"], width["p1_req_wdata"]))
print("First events:")
for tt, e in events[:14]:
    print("  %10.1f ns  %s" % (tt / 1000, e))
