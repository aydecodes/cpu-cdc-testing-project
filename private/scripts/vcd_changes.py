"""Print the first N value changes of a signal in a VCD. Usage: vcd_changes.py VCD SIGNAL N"""
import sys
vcd, sig, n = sys.argv[1], sys.argv[2], int(sys.argv[3])
ids = set()
t = 0
out = 0
with open(vcd) as f:
    for line in f:
        if line.startswith("$var") and line.split()[4] == sig:
            ids.add(line.split()[3])
        if line.startswith("$enddefinitions"):
            break
    for line in f:
        line = line.strip()
        if line.startswith("#"):
            t = int(line[1:])
        elif line.startswith("b") and line.split()[-1] in ids:
            print("%12.3f ns  %s = %s" % (t / 1000.0, sig, line.split()[0][1:]))
            out += 1
        elif line[:1] in "01" and line[1:] in ids:
            print("%12.3f ns  %s = %s" % (t / 1000.0, sig, line[0]))
            out += 1
        if out >= n:
            break
