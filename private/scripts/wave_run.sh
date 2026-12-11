#!/usr/bin/env bash
# Usage: wave_run.sh <rtl_dir> <out_vcd> <test> <seed>
# Runs the hidden grader TB on a design with VCD dumping of top-level TB signals.
SP=/mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6
export PATH=~/tools/oss-cad-suite/bin:$PATH
RTL=$1; VCD=$2; TEST=$3; SEED=$4
cat > /tmp/wave_dump.v <<EOF
module wave_dump;
  initial begin
    \$dumpfile("$VCD");
    \$dumpvars(1, grader_tb);
  end
endmodule
EOF
FILES=$(ls $RTL/*.v $RTL/*.sv 2>/dev/null | tr '\n' ' ')
iverilog -g2012 -o /tmp/wave_sim.vvp -s grader_tb -s wave_dump $SP/private/conv/grader/tb_conv.sv /tmp/wave_dump.v $FILES || exit 1
timeout 900 vvp -n /tmp/wave_sim.vvp +SEED=$SEED +TEST=$TEST | tail -3
ls -la $VCD
echo "viewers:"; ls ~/tools/oss-cad-suite/bin | grep -i -E 'gtkwave|surfer'
echo "DISPLAY=$DISPLAY WAYLAND=$WAYLAND_DISPLAY"
