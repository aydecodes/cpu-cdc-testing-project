import sys
names = []
with open(sys.argv[1]) as f:
    for line in f:
        if line.startswith("$var"):
            p = line.split()
            names.append("%s[%s]" % (p[4], p[2]))
        if line.startswith("$enddefinitions"):
            break
print(" ".join(names))
