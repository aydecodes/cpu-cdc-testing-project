"""Plot selected top-level grader TB signals from a VCD to PNG.
Usage: vcd_plot.py VCD OUT.png WINDOW_US TITLE
The window starts 1 us before the first CPU request after reset release.
"""
import sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

vcd, out, win_us, title = sys.argv[1], sys.argv[2], float(sys.argv[3]), sys.argv[4]
SIGS = ["rst", "cpu0_req_valid", "cpu0_req_ready", "cpu1_req_valid", "cpu1_req_ready",
        "cpu2_req_valid", "cpu2_req_ready", "p1_req_valid", "p1_req_ready",
        "p1_rsp_valid", "p1_rsp_ready", "ops_active",
        "cpu0_rsp_valid", "cpu1_rsp_valid", "cpu2_rsp_valid"]
PULSE = {"cpu0_rsp_valid", "cpu1_rsp_valid", "cpu2_rsp_valid"}

id2name = {}
hist = {s: [] for s in SIGS}
t = 0
with open(vcd) as f:
    for line in f:
        if line.startswith("$var"):
            p = line.split()
            if p[4] in hist:
                id2name[p[3]] = p[4]
        if line.startswith("$enddefinitions"):
            break
    for line in f:
        line = line.strip()
        if not line:
            continue
        c = line[0]
        if c == "#":
            t = int(line[1:])
        elif c in "01xz":
            n = id2name.get(line[1:])
            if n:
                hist[n].append((t, 1 if c == "1" else 0))
        elif c == "b":
            v, i = line[1:].split()
            n = id2name.get(i)
            if n:
                try:
                    hist[n].append((t, int(v, 2)))
                except ValueError:
                    hist[n].append((t, 0))

# window: first cpu req_valid rise after rst falls
rst_fall = next((tt for tt, v in hist["rst"] if v == 0 and tt > 0), 0)
first_req = min(tt for s in ("cpu0_req_valid", "cpu1_req_valid", "cpu2_req_valid")
                for tt, v in hist[s] if v == 1 and tt > rst_fall)
t0 = first_req - 1_000_000  # ps
if len(sys.argv) > 5:
    t0 = int(float(sys.argv[5]) * 1000)  # absolute start in ns
t1 = t0 + int(win_us * 1_000_000)

fig, ax = plt.subplots(figsize=(15, 8))
lanes = [s for s in SIGS if s != "rst"]
for k, s in enumerate(lanes):
    y0 = (len(lanes) - 1 - k) * 1.5
    pts = hist[s]
    # value at t0
    cur = 0
    for tt, v in pts:
        if tt <= t0:
            cur = v
    xs, ys = [0.0], []
    if s == "ops_active":
        scale = 0.5
    else:
        scale = 1.0
    if s in PULSE:
        for tt, v in pts:
            if t0 <= tt <= t1 and v == 1:
                ax.vlines((tt - t0) / 1e6, y0, y0 + 1.0, color="tab:red", linewidth=2)
        ax.hlines(y0, 0, win_us, color="gray", linewidth=0.5)
    else:
        X, Y = [0.0], [y0 + cur * scale]
        for tt, v in pts:
            if t0 < tt <= t1:
                x = (tt - t0) / 1e6
                X += [x, x]
                Y += [Y[-1], y0 + v * scale]
        X.append(win_us)
        Y.append(Y[-1])
        ax.plot(X, Y, color="tab:blue" if s != "ops_active" else "tab:green", linewidth=1)
    ax.text(-0.01 * win_us, y0 + 0.4, s, ha="right", va="center", fontsize=9)
ax.set_xlim(0, win_us)
ax.set_yticks([])
ax.set_xlabel("time (us) from window start")
ax.set_title(title)
ax.grid(axis="x", alpha=0.3)
plt.tight_layout()
plt.savefig(out, dpi=110)
print("saved", out, "window", t0, t1)
