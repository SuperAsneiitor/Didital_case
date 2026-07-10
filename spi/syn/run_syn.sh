#!/bin/bash
#=============================================================================
# Synthesis Script (综合)
#=============================================================================
# Uses Yosys to synthesize the SPI design into a gate-level netlist.
# Supports both Yosys and Design Compiler (DC).
#
# Usage:
#   ./run_syn.sh              # Yosys synthesis (default)
#   ./run_syn.sh -dc          # Design Compiler flow
#   ./run_syn.sh -clean       # Clean outputs
#=============================================================================

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJ_DIR="$(dirname "$SCRIPT_DIR")"
RTL_DIR="$PROJ_DIR/rtl"
OUT_DIR="$SCRIPT_DIR/output"

#=========================================================================
# Parse arguments
#=========================================================================
SYN_TOOL="yosys"
CLEAN_ONLY=0
TOP_MODULE="spi_top"

while [ $# -gt 0 ]; do
    case "$1" in
        -dc|--dc)
            SYN_TOOL="dc"
            ;;
        -yosys|--yosys)
            SYN_TOOL="yosys"
            ;;
        -top)
            shift
            TOP_MODULE="$1"
            ;;
        -clean)
            CLEAN_ONLY=1
            ;;
        -h|-help|--help)
            echo "Usage: $0 [options]"
            echo ""
            echo "Options:"
            echo "  -yosys        Use Yosys synthesis (default)"
            echo "  -dc, --dc     Use Design Compiler synthesis"
            echo "  -top <name>   Top module name (default: spi_top)"
            echo "  -clean        Clean output files"
            echo "  -h, --help    This help"
            exit 0
            ;;
        *)
            echo "ERROR: Unknown option: $1"
            exit 1
            ;;
    esac
    shift
done

#=========================================================================
# Clean
#=========================================================================
if [ $CLEAN_ONLY -eq 1 ]; then
    echo "[CLEAN] Removing $OUT_DIR ..."
    rm -rf "$OUT_DIR"
    echo "[CLEAN] Done."
    exit 0
fi

#=========================================================================
# Prepare
#=========================================================================
mkdir -p "$OUT_DIR"
cd "$OUT_DIR"

echo "============================================================"
echo " Synthesis: $TOP_MODULE"
echo " Tool:      $SYN_TOOL"
echo "============================================================"
echo ""

#=========================================================================
# Check RTL files
#=========================================================================
RTL_FILES=(
    "$RTL_DIR/spi_master.v"
    "$RTL_DIR/spi_slave.v"
    "$RTL_DIR/spi_top.v"
)

for f in "${RTL_FILES[@]}"; do
    if [ ! -f "$f" ]; then
        echo "ERROR: RTL file not found: $f"
        exit 1
    fi
done

#=========================================================================
# Yosys Synthesis
#=========================================================================
run_yosys() {
    echo "[YOSYS] Running synthesis ..."
    echo ""

    # Build command
    YOSYS_CMD="
# Read RTL
read_verilog -sv ${RTL_FILES[*]}

# Elaborate and check
hierarchy -check -top $TOP_MODULE
proc
opt
fsm
opt
memory
opt

# Technology mapping to generic gates
techmap
opt

# Map to simple standard cells
abc -g AND,OR,XOR,NAND,NOR,MUX,DFF,DFFE,DFFSRE

# Cleanup
clean -purge
opt
autoname

# Write outputs
write_verilog -noattr -noexpr ${TOP_MODULE}_syn.v
write_sdf -noneg ${TOP_MODULE}_syn.sdf
stat
"

    echo "$YOSYS_CMD" | yosys

    if [ $? -eq 0 ]; then
        echo ""
        echo "[YOSYS] Synthesis completed successfully."
        echo ""
        echo "Output files in: $OUT_DIR"
        ls -lh ${TOP_MODULE}_syn.* 2>/dev/null || true
    else
        echo "[ERROR] Yosys synthesis failed."
        exit 1
    fi
}

#=========================================================================
# Design Compiler Synthesis
#=========================================================================
run_dc() {
    echo "[DC] Running Design Compiler synthesis ..."

    # Check for DC
    if ! command -v dc_shell &>/dev/null && ! command -v dc_shell-t &>/dev/null; then
        echo "ERROR: dc_shell not found. Please set up Synopsys environment."
        echo "  source /opt/synopsys/dc/setup.sh"
        exit 1
    fi

    # Use dc_shell-t for batch, dc_shell for interactive
    DC_EXEC="dc_shell-t"
    command -v dc_shell-t &>/dev/null || DC_EXEC="dc_shell"

    # Generate DC script
    cat > dc_syn.tcl << 'DCTCL'
#==========================================================================
# Design Compiler Synthesis Script
#==========================================================================
set TOP_MODULE   "spi_top"
set RTL_DIR      "../rtl"
set CLK_PORT     "clk"
set RESET_PORT   "rst_n"
set CLK_PERIOD   10.0
set CLK_NAME     "clk"

# ---- Read RTL ----
set rtl_files [list \
    "${RTL_DIR}/spi_master.v" \
    "${RTL_DIR}/spi_slave.v" \
    "${RTL_DIR}/spi_top.v" \
]

foreach f $rtl_files {
    if {[file exists $f]} {
        analyze -format sverilog $f
    } else {
        # Workaround: read_verilog for the variable
        read_verilog $f
    }
}

elaborate $TOP_MODULE
current_design $TOP_MODULE
link

# ---- Check design ----
check_design
report_area
report_timing

# ---- Constraints ----
create_clock -name $CLK_NAME -period $CLK_PERIOD [get_ports $CLK_PORT]
set_dont_touch_network [get_clocks $CLK_NAME]
set_input_delay  [expr $CLK_PERIOD * 0.4] -clock $CLK_NAME [remove_from_collection [all_inputs] [get_ports $CLK_PORT]]
set_output_delay [expr $CLK_PERIOD * 0.4] -clock $CLK_NAME [all_outputs]
set_load 0.05 [all_outputs]

# ---- Compile ----
compile_ultra -gate_clock -retime

# ---- Reports ----
report_area   >  reports/area.rpt
report_timing >  reports/timing.rpt
report_power  >  reports/power.rpt
report_qor    >  reports/qor.rpt

# ---- Output ----
change_names -rules verilog -hierarchy
write -format verilog -hierarchy -output output/spi_top_syn.v
write_sdf output/spi_top_syn.sdf
write_sdc output/spi_top_syn.sdc

echo "DC synthesis complete."
quit
DCTCL

    mkdir -p reports output
    $DC_EXEC -f dc_syn.tcl -output_log_file dc_syn.log

    if [ $? -eq 0 ]; then
        echo ""
        echo "[DC] Synthesis completed successfully."
    else
        echo "[ERROR] DC synthesis failed. See dc_syn.log"
        exit 1
    fi
}

#=========================================================================
# Run
#=========================================================================
case "$SYN_TOOL" in
    yosys)
        run_yosys
        ;;
    dc)
        run_dc
        ;;
    *)
        echo "ERROR: Unknown synthesis tool: $SYN_TOOL"
        exit 1
        ;;
esac

echo ""
echo "============================================================"
echo " Synthesis Complete"
echo "============================================================"
echo " Netlist:  $OUT_DIR/${TOP_MODULE}_syn.v"
echo " SDF:      $OUT_DIR/${TOP_MODULE}_syn.sdf"
echo "============================================================"
