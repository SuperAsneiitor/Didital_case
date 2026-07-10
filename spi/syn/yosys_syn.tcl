#=============================================================================
# Yosys Synthesis Script
#=============================================================================
# Synthesizes SPI Master + Slave into a gate-level netlist.
#
# Usage:
#   yosys -c yosys_syn.tcl
#
# Outputs:
#   syn/output/spi_top_syn.v   — gate-level netlist
#   syn/output/spi_top_syn.sdf — SDF delay file (estimated)
#=============================================================================

# ---- Configuration ----
set TOP_MODULE    "spi_master"   ;# Can change to spi_slave for slave synth
set RTL_FILES     "../rtl/spi_master.v ../rtl/spi_slave.v"
set CLK_PORT      "clk"
set RESET_PORT    "rst_n"
set CLK_PERIOD    10.0           ;# 100 MHz, in ns

# ---- Read RTL ----
echo "============================================"
echo " Yosys Synthesis: $TOP_MODULE"
echo "============================================"

foreach f $RTL_FILES {
    echo "  Reading: $f"
    read_verilog -sv $f
}

# ---- Elaborate ----
hierarchy -check -top $TOP_MODULE

# ---- Coarse-grain synthesis ----
proc;                               # convert processes to muxes/FFs
opt;                                # basic optimization
fsm;                                # FSM optimization
opt;
memory;                             # memory pass
opt;

# ---- Techmap to internal cells ----
techmap;                            # map to internal cell library
opt;

# ---- Map to generic gate library ----
# Using Yosys built-in "synth" for a complete flow to generic gates
# synth -top $TOP_MODULE

# Alternative: manual fine-grain mapping
# Map to a simple CMOS cell library (built-in)
abc -liberty /usr/share/yosys/ice40/cells.lib 2>/dev/null || \
abc -g AND,OR,XOR,NAND,NOR,MUX,DFF,DFFE,DFFSRE

# ---- Cleanup ----
clean -purge
opt

# ---- Rename to avoid issues ----
autoname

# ---- Write outputs ----
echo ""
echo "============================================"
echo " Writing Outputs"
echo "============================================"

# Gate-level Verilog netlist
write_verilog -noattr -noexpr output/${TOP_MODULE}_syn.v
echo "  Netlist:   output/${TOP_MODULE}_syn.v"

# SDF for delay back-annotation
# Yosys can write estimated SDF with wire-load model delays
write_sdf -noneg output/${TOP_MODULE}_syn.sdf
echo "  SDF:       output/${TOP_MODULE}_syn.sdf"

# SDC timing constraints (for reference)
write_sdc output/${TOP_MODULE}_syn.sdc
echo "  SDC:       output/${TOP_MODULE}_syn.sdc"

# Reports
tee -o output/${TOP_MODULE}_syn.rpt stat
tee -o output/${TOP_MODULE}_syn.rpt stat -liberty 2>/dev/null

echo ""
echo "============================================"
echo " Synthesis Complete"
echo "============================================"
echo " Cells: $(grep -c 'cell' output/${TOP_MODULE}_syn.rpt 2>/dev/null || echo 'see report')"
echo "============================================"
