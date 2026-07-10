#!/bin/bash
#=============================================================================
# VCS RTL Simulation Script (前仿真)
#=============================================================================
# Usage:
#   ./rtl_sim.sh                    # default: VCD waveform
#   ./rtl_sim.sh -fsdb              # FSDB waveform (for Verdi)
#   ./rtl_sim.sh -wavescan          # VPD waveform (for DVE)
#   ./rtl_sim.sh -g                 # GUI mode (DVE)
#   ./rtl_sim.sh -nogui             # batch mode (default)
#   ./rtl_sim.sh -clean             # clean build artifacts
#
# Environment:
#   VCS_HOME  — path to VCS installation (default: $VCS_HOME or auto-detect)
#   VERDI_HOME — path to Verdi (for FSDB dumping)
#=============================================================================

set -e

#=========================================================================
# Path setup
#=========================================================================
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJ_DIR="$(dirname "$(dirname "$SCRIPT_DIR")")"
RTL_DIR="$PROJ_DIR/rtl"
TB_DIR="$PROJ_DIR/tb"
BUILD_DIR="$SCRIPT_DIR/build_rtl"

#=========================================================================
# Tool detection
#=========================================================================
detect_vcs() {
    if [ -n "$VCS_HOME" ]; then
        VCS_BIN="$VCS_HOME/bin"
    elif command -v vcs &>/dev/null; then
        VCS_BIN="$(dirname "$(command -v vcs)")"
        VCS_HOME="$(dirname "$VCS_BIN")"
    else
        echo "ERROR: vcs not found. Please set VCS_HOME or add vcs to PATH."
        echo "  Example: export VCS_HOME=/opt/synopsys/vcs/vcs-2023.03"
        exit 1
    fi
    export PATH="$VCS_BIN:$PATH"
    echo "[INFO] VCS found: $VCS_BIN"
}

detect_verdi() {
    if [ -n "$VERDI_HOME" ]; then
        VERDI_BIN="$VERDI_HOME/bin"
        export PATH="$VERDI_BIN:$PATH"
        echo "[INFO] Verdi found: $VERDI_BIN"
        return 0
    elif command -v verdi &>/dev/null; then
        echo "[INFO] Verdi found in PATH"
        return 0
    fi
    echo "[INFO] Verdi not found. FSDB dumping disabled."
    return 1
}

#=========================================================================
# Default options
#=========================================================================
WAVE_FORMAT="vcd"    # vcd | fsdb | vpd
GUI_MODE=0
CLEAN_ONLY=0
EXTRA_VCS_OPTS=""
EXTRA_SIMV_OPTS=""

#=========================================================================
# Parse arguments
#=========================================================================
while [ $# -gt 0 ]; do
    case "$1" in
        -fsdb)
            WAVE_FORMAT="fsdb"
            ;;
        -vcd)
            WAVE_FORMAT="vcd"
            ;;
        -vpd|-wavescan)
            WAVE_FORMAT="vpd"
            ;;
        -g|-gui)
            GUI_MODE=1
            ;;
        -nogui)
            GUI_MODE=0
            ;;
        -clean)
            CLEAN_ONLY=1
            ;;
        -debug)
            EXTRA_VCS_OPTS="$EXTRA_VCS_OPTS -debug_access+all"
            ;;
        -kdb)
            EXTRA_VCS_OPTS="$EXTRA_VCS_OPTS -kdb"
            ;;
        -lca)
            EXTRA_VCS_OPTS="$EXTRA_VCS_OPTS -lca"
            ;;
        -cov)
            EXTRA_VCS_OPTS="$EXTRA_VCS_OPTS -cm line+cond+tgl+fsm -cm_dir $BUILD_DIR/cm"
            EXTRA_SIMV_OPTS="$EXTRA_SIMV_OPTS -cm line+cond+tgl+fsm -cm_dir $BUILD_DIR/cm"
            ;;
        -h|-help|--help)
            echo "Usage: $0 [options]"
            echo ""
            echo "Waveform:"
            echo "  -vcd           VCD format (default, open with GTKWave)"
            echo "  -fsdb          FSDB format (for Verdi)"
            echo "  -vpd           VPD format (for DVE)"
            echo ""
            echo "Mode:"
            echo "  -g, -gui       GUI mode (launch DVE)"
            echo "  -nogui         Batch mode (default)"
            echo ""
            echo "Debug:"
            echo "  -debug         Enable full debug access"
            echo "  -kdb           Enable Verdi KDB generation"
            echo "  -lca           Enable LCA features"
            echo "  -cov           Enable coverage collection"
            echo ""
            echo "Other:"
            echo "  -clean         Clean build artifacts"
            echo "  -h, -help      This help"
            exit 0
            ;;
        *)
            echo "WARNING: Unknown option: $1"
            ;;
    esac
    shift
done

#=========================================================================
# Clean
#=========================================================================
if [ $CLEAN_ONLY -eq 1 ]; then
    echo "[CLEAN] Removing $BUILD_DIR ..."
    rm -rf "$BUILD_DIR"
    echo "[CLEAN] Done."
    exit 0
fi

detect_vcs

#=========================================================================
# Prepare build directory
#=========================================================================
mkdir -p "$BUILD_DIR"
cd "$BUILD_DIR"

echo "============================================================"
echo " VCS RTL Simulation (前仿真)"
echo "============================================================"
echo " Project:    $PROJ_DIR"
echo " Build Dir:  $BUILD_DIR"
echo " Waveform:   $WAVE_FORMAT"
echo " GUI:        $([ $GUI_MODE -eq 1 ] && echo 'YES' || echo 'NO')"
echo "============================================================"
echo ""

#=========================================================================
# Setup waveform generation
#=========================================================================
WAVE_DEFINE=""
WAVE_TB_LOAD=""

case "$WAVE_FORMAT" in
    vcd)
        # VCD is generated by $dumpfile/$dumpvars in the testbench
        WAVE_DEFINE=""
        WAVE_TB_LOAD=""
        ;;
    fsdb)
        detect_verdi
        # Need to add FSDB dumping calls via a small wrapper or +define
        WAVE_DEFINE="+define+FSDB_DUMP"
        # The testbench needs to call $fsdbDumpfile/$fsdbDumpvars when FSDB_DUMP is defined
        WAVE_TB_LOAD="-P $VERDI_HOME/share/PLI/VCS/LINUX64/novas.tab $VERDI_HOME/share/PLI/VCS/LINUX64/pli.a"
        ;;
    vpd)
        WAVE_DEFINE="+define+VPD_DUMP"
        # VPD is built into VCS
        ;;
esac

#=========================================================================
# VCS Compile (2-step flow)
#=========================================================================
echo "[1/3] VCS Compiling ..."

VCS_OPTS=(
    -full64
    -sverilog
    -timescale=1ns/1ps
    +v2k
    -l vcs_compile.log
    -j$(nproc)
    -Mupdate
    -notice
    -assert svaext
    +lint=TFIPC-L
    ${WAVE_TB_LOAD}
    ${WAVE_DEFINE}
    ${EXTRA_VCS_OPTS}
    -top tb_spi
    -o simv_rtl
    "$TB_DIR/tb_spi.v"
    "$RTL_DIR/spi_master.v"
    "$RTL_DIR/spi_slave.v"
)

echo "  vcs ${VCS_OPTS[*]}"
vcs "${VCS_OPTS[@]}"

if [ $? -ne 0 ]; then
    echo ""
    echo "[ERROR] VCS compilation failed. See vcs_compile.log"
    exit 1
fi
echo "  Compilation successful."
echo ""

#=========================================================================
# Simulation
#=========================================================================
echo "[2/3] Running Simulation ..."

SIMV_OPTS=(
    -l simv_rtl.log
    ${EXTRA_SIMV_OPTS}
)

if [ $GUI_MODE -eq 1 ]; then
    SIMV_OPTS+=(-gui)
fi

echo "  ./simv_rtl ${SIMV_OPTS[*]}"
./simv_rtl "${SIMV_OPTS[@]}"

SIM_RESULT=$?
echo ""

#=========================================================================
# Check results
#=========================================================================
echo "[3/3] Checking Results ..."

if [ $SIM_RESULT -ne 0 ]; then
    echo "  Simulation exited with non-zero code: $SIM_RESULT"
fi

# Parse simv log for PASS/FAIL summary
if grep -q "ALL TESTS PASSED" simv_rtl.log 2>/dev/null; then
    echo "  ✓ ALL TESTS PASSED"
elif grep -q "SOME TESTS FAILED" simv_rtl.log 2>/dev/null; then
    FAIL_COUNT=$(grep -c "\[FAIL\]" simv_rtl.log 2>/dev/null || echo "?")
    echo "  ✗ $FAIL_COUNT test(s) FAILED"
else
    echo "  See simv_rtl.log for details"
fi

echo ""
echo "============================================================"
echo " RTL Simulation Complete"
echo "============================================================"
echo " Log:       $BUILD_DIR/simv_rtl.log"
echo " Waveform:  $BUILD_DIR/tb_spi.vcd (or .fsdb/.vpd)"
echo ""
echo " View waveform:"
case "$WAVE_FORMAT" in
    vcd)  echo "  gtkwave $BUILD_DIR/tb_spi.vcd &" ;;
    fsdb) echo "  verdi -ssf $BUILD_DIR/tb_spi.fsdb &" ;;
    vpd)  echo "  dve -vpd $BUILD_DIR/tb_spi.vpd &"  ;;
esac
echo "============================================================"

exit $SIM_RESULT
