#!/bin/bash
#=============================================================================
# VCS Gate-Level Simulation Script (后仿真)
#=============================================================================
# Runs gate-level simulation with SDF back-annotation.
#
# Prerequisites:
#   1. Run synthesis first: ../../syn/run_syn.sh
#   2. Standard cell library must be available
#
# Usage:
#   ./gate_sim.sh                   # default: min/typ/max = typ
#   ./gate_sim.sh -min              # minimum delay corner
#   ./gate_sim.sh -max              # maximum delay corner
#   ./gate_sim.sh -g                # GUI (DVE) mode
#   ./gate_sim.sh -sdf              # SDF annotation only, no timing check
#   ./gate_sim.sh -notiming         # zero-delay gate sim (functional only)
#   ./gate_sim.sh -clean            # clean
#
# SDF Annotation:
#   The SDF file maps delays to the synthesized gate-level netlist.
#   VCS uses +sdfverbose and $sdf_annotate for back-annotation.
#=============================================================================

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJ_DIR="$(dirname "$(dirname "$SCRIPT_DIR")")"
RTL_DIR="$PROJ_DIR/rtl"
TB_DIR="$PROJ_DIR/tb"
SYN_DIR="$PROJ_DIR/syn"
SYN_OUT_DIR="$SYN_DIR/output"
BUILD_DIR="$SCRIPT_DIR/build_gate"

#=========================================================================
# Default options
#=========================================================================
SDF_CORNER="typ"        # min | typ | max
GUI_MODE=0
CLEAN_ONLY=0
ZERO_DELAY=0            # zero-delay (functional gate sim)
NO_TIMING_CHECK=0       # skip timing violations
TOP_NETLIST="spi_top_syn.v"
TOP_MODULE="spi_top"
SDF_FILE="spi_top_syn.sdf"
EXTRA_VCS_OPTS=""
EXTRA_SIMV_OPTS=""

#=========================================================================
# Tool detection
#=========================================================================
detect_vcs() {
    if [ -n "$VCS_HOME" ]; then
        export PATH="$VCS_HOME/bin:$PATH"
    elif ! command -v vcs &>/dev/null; then
        echo "ERROR: vcs not found. Set VCS_HOME or add vcs to PATH."
        exit 1
    fi
    echo "[INFO] VCS: $(command -v vcs)"
}

#=========================================================================
# Parse arguments
#=========================================================================
while [ $# -gt 0 ]; do
    case "$1" in
        -min)   SDF_CORNER="min" ;;
        -typ)   SDF_CORNER="typ" ;;
        -max)   SDF_CORNER="max" ;;
        -g|-gui) GUI_MODE=1 ;;
        -notiming) ZERO_DELAY=1 ;;
        -nosdf)   NO_TIMING_CHECK=1 ;;
        -clean)   CLEAN_ONLY=1 ;;
        -netlist) shift; TOP_NETLIST="$1" ;;
        -sdf)     shift; SDF_FILE="$1" ;;
        -top)     shift; TOP_MODULE="$1" ;;
        -debug)   EXTRA_VCS_OPTS="$EXTRA_VCS_OPTS -debug_access+all" ;;
        -kdb)     EXTRA_VCS_OPTS="$EXTRA_VCS_OPTS -kdb" ;;
        -h|-help|--help)
            echo "Usage: $0 [options]"
            echo ""
            echo "Delay corner:"
            echo "  -min          Minimum delay"
            echo "  -typ          Typical delay (default)"
            echo "  -max          Maximum delay"
            echo ""
            echo "Mode:"
            echo "  -g, -gui      GUI mode (DVE)"
            echo "  -notiming     Zero-delay functional gate simulation"
            echo "  -nosdf        Skip timing checks"
            echo ""
            echo "Files:"
            echo "  -netlist <v>  Netlist file (default: spi_top_syn.v)"
            echo "  -sdf <file>   SDF file (default: spi_top_syn.sdf)"
            echo "  -top <name>   Top module (default: spi_top)"
            echo ""
            echo "Other:"
            echo "  -clean        Clean build artifacts"
            echo "  -debug        Full debug access"
            echo "  -kdb          Verdi KDB"
            exit 0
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
    exit 0
fi

detect_vcs

#=========================================================================
# Check prerequisites
#=========================================================================
NETLIST_PATH="$SYN_OUT_DIR/$TOP_NETLIST"
SDF_PATH="$SYN_OUT_DIR/$SDF_FILE"

if [ ! -f "$NETLIST_PATH" ]; then
    echo "============================================================"
    echo " ERROR: Gate-level netlist not found."
    echo ""
    echo "  $NETLIST_PATH"
    echo ""
    echo " Please run synthesis first:"
    echo "  cd $SYN_DIR && ./run_syn.sh"
    echo "============================================================"
    exit 1
fi

if [ $ZERO_DELAY -eq 0 ] && [ ! -f "$SDF_PATH" ]; then
    echo "============================================================"
    echo " WARNING: SDF file not found: $SDF_PATH"
    echo " Falling back to zero-delay simulation."
    echo "============================================================"
    ZERO_DELAY=1
fi

#=========================================================================
# Prepare
#=========================================================================
mkdir -p "$BUILD_DIR"
cd "$BUILD_DIR"

echo "============================================================"
echo " VCS Gate-Level Simulation (后仿真)"
echo "============================================================"
echo " Netlist:    $NETLIST_PATH"
if [ $ZERO_DELAY -eq 0 ]; then
    echo " SDF:        $SDF_PATH"
    echo " Corner:     $SDF_CORNER"
else
    echo " Mode:       Zero-delay (functional gate sim)"
fi
echo " GUI:        $([ $GUI_MODE -eq 1 ] && echo 'YES' || echo 'NO')"
echo "============================================================"
echo ""

#=========================================================================
# Create gate-level testbench wrapper
#=========================================================================
# The original testbench instantiates spi_master + spi_slave.
# For gate-level sim, we replace them with spi_top (synthesized).
# Create a thin wrapper that maps spi_top ports to the testbench signals.

cat > tb_gate_top.v << 'EOF'
//=========================================================================
// Gate-Level Testbench Wrapper
//=========================================================================
// Instantiates the synthesized spi_top and connects to the testbench.
// SDF annotation is done via $sdf_annotate in an initial block.
//=========================================================================

`timescale 1ns / 1ps

module tb_spi_gate;

    //=============================================================
    // Parameters
    //=============================================================
    parameter DATA_WIDTH = 8;
    parameter CLK_DIV    = 5;
    parameter CLK_PERIOD = 10;

    //=============================================================
    // Signals (same as original tb_spi)
    //=============================================================
    reg                     clk;
    reg                     rst_n;
    reg                     start;
    reg                     cpol;
    reg                     cpha;
    reg  [4:0]              data_width;
    reg  [7:0]              clk_div;
    reg  [DATA_WIDTH-1:0]   master_tx_data;
    wire [DATA_WIDTH-1:0]   master_rx_data;
    wire                    master_rx_valid;
    wire                    master_busy;
    wire                    master_done;

    wire                    sclk;
    wire                    mosi;
    wire                    miso;
    wire                    cs_n;

    reg  [DATA_WIDTH-1:0]   slave_tx_data;
    wire [DATA_WIDTH-1:0]   slave_rx_data;
    wire                    slave_rx_valid;
    wire                    slave_transfer_active;

    //=============================================================
    // DUT: Synthesized Gate-Level spi_top
    //=============================================================
    spi_top #(
        .DATA_WIDTH(DATA_WIDTH),
        .CLK_DIV   (CLK_DIV)
    ) u_dut (
        .clk                (clk),
        .rst_n              (rst_n),
        .m_start            (start),
        .m_cpol             (cpol),
        .m_cpha             (cpha),
        .m_data_width       (data_width),
        .m_clk_div          (clk_div),
        .m_tx_data          (master_tx_data),
        .m_rx_data          (master_rx_data),
        .m_rx_valid         (master_rx_valid),
        .m_busy             (master_busy),
        .m_done             (master_done),
        .s_tx_data          (slave_tx_data),
        .s_rx_data          (slave_rx_data),
        .s_rx_valid         (slave_rx_valid),
        .s_transfer_active  (slave_transfer_active),
        .sclk               (sclk),
        .mosi               (mosi),
        .miso               (miso),
        .cs_n               (cs_n)
    );

    //=============================================================
    // SDF Back-Annotation
    //=============================================================
`ifndef ZERO_DELAY
    initial begin
        $sdf_annotate("${SDF_PATH}", u_dut, , "${SDF_LOG}",
                      "MINIMUM=${SDF_MIN}",
                      "TYPICAL=${SDF_TYP}",
                      "MAXIMUM=${SDF_MAX}");
        $display("[SDF] Annotation complete: %s", "${SDF_PATH}");
    end
`endif

    //=============================================================
    // Clock
    //=============================================================
    always #(CLK_PERIOD/2) clk = ~clk;

    //=============================================================
    // VCD Dump
    //=============================================================
    initial begin
        $dumpfile("tb_spi_gate.vcd");
        $dumpvars(0, tb_spi_gate);
    end

    //=============================================================
    // Test Sequence (same as original tb_spi)
    //=============================================================
    integer test_pass, test_fail, test_id;

    task automatic spi_transfer;
        input [DATA_WIDTH-1:0] m_tx;
        input [DATA_WIDTH-1:0] s_tx;
        input [4:0]            width;
        begin
            master_tx_data = m_tx;
            slave_tx_data  = s_tx;
            data_width     = width;
            @(posedge clk);
            start = 1'b1;
            @(posedge clk);
            start = 1'b0;
            wait (master_done);
            @(posedge clk);
        end
    endtask

    task automatic set_spi_mode;
        input mode;
        begin
            case (mode)
                0: begin cpol = 1'b0; cpha = 1'b0; end
                1: begin cpol = 1'b0; cpha = 1'b1; end
                2: begin cpol = 1'b1; cpha = 1'b0; end
                3: begin cpol = 1'b1; cpha = 1'b1; end
            endcase
            @(posedge clk);
        end
    endtask

    task automatic wait_slave_rx;
        reg [3:0] wait_cnt;
        begin
            wait_cnt = 4'd0;
            while (!slave_rx_valid && wait_cnt < 4'd10) begin
                @(posedge clk);
                wait_cnt = wait_cnt + 4'd1;
            end
        end
    endtask

    task automatic check_result;
        input [DATA_WIDTH-1:0] expected_slave_rx;
        input [DATA_WIDTH-1:0] expected_master_rx;
        input [DATA_WIDTH-1:0] actual_slave_rx;
        input [DATA_WIDTH-1:0] actual_master_rx;
        input [255:0]          test_name;
        begin
            if (expected_slave_rx == actual_slave_rx &&
                expected_master_rx == actual_master_rx) begin
                $display("[PASS] Test %0d: %s", test_id, test_name);
                test_pass = test_pass + 1;
            end else begin
                $display("[FAIL] Test %0d: %s", test_id, test_name);
                if (expected_slave_rx != actual_slave_rx)
                    $display("       Slave RX mismatch: got 0x%h, expected 0x%h",
                             actual_slave_rx, expected_slave_rx);
                if (expected_master_rx != actual_master_rx)
                    $display("       Master RX mismatch: got 0x%h, expected 0x%h",
                             actual_master_rx, expected_master_rx);
                test_fail = test_fail + 1;
            end
        end
    endtask

    //=============================================================
    // Main Test
    //=============================================================
    initial begin
        clk        = 0;
        rst_n      = 0;
        start      = 0;
        cpol       = 0;
        cpha       = 0;
        data_width = 5'd8;
        clk_div    = CLK_DIV;
        master_tx_data = 0;
        slave_tx_data  = 0;
        test_pass  = 0;
        test_fail  = 0;
        test_id    = 0;

        repeat (5) @(posedge clk);
        rst_n = 1;
        repeat (5) @(posedge clk);

        $display("============================================================");
        $display(" SPI Gate-Level Simulation");
        $display("============================================================");

        // ---- Mode 0 ----
        test_id = test_id + 1;
        set_spi_mode(0);
        spi_transfer(8'hA5, 8'h5A, 5'd8);
        wait_slave_rx();
        check_result(8'hA5, 8'h5A, slave_rx_data, master_rx_data,
                     "Mode 0 (0xA5 ↔ 0x5A)");

        // ---- Mode 1 ----
        test_id = test_id + 1;
        set_spi_mode(1);
        spi_transfer(8'h3C, 8'hC3, 5'd8);
        wait_slave_rx();
        check_result(8'h3C, 8'hC3, slave_rx_data, master_rx_data,
                     "Mode 1 (0x3C ↔ 0xC3)");

        // ---- Mode 2 ----
        test_id = test_id + 1;
        set_spi_mode(2);
        spi_transfer(8'h69, 8'h96, 5'd8);
        wait_slave_rx();
        check_result(8'h69, 8'h96, slave_rx_data, master_rx_data,
                     "Mode 2 (0x69 ↔ 0x96)");

        // ---- Mode 3 ----
        test_id = test_id + 1;
        set_spi_mode(3);
        spi_transfer(8'hE7, 8'h18, 5'd8);
        wait_slave_rx();
        check_result(8'hE7, 8'h18, slave_rx_data, master_rx_data,
                     "Mode 3 (0xE7 ↔ 0x18)");

        // ---- Back-to-back ----
        test_id = test_id + 1;
        set_spi_mode(0);
        spi_transfer(8'h12, 8'h34, 5'd8);
        wait_slave_rx();
        check_result(8'h12, 8'h34, slave_rx_data, master_rx_data,
                     "Back-to-back #1");
        spi_transfer(8'h56, 8'h78, 5'd8);
        wait_slave_rx();
        check_result(8'h56, 8'h78, slave_rx_data, master_rx_data,
                     "Back-to-back #2");

        // ---- All modes check ----
        test_id = test_id + 1;
        begin
            integer m;
            reg all_pass;
            all_pass = 1'b1;
            for (m = 0; m < 4; m = m + 1) begin
                set_spi_mode(m);
                spi_transfer(8'hD3, 8'h2C, 5'd8);
                wait_slave_rx();
                if (slave_rx_data != 8'hD3 || master_rx_data != 8'h2C) begin
                    all_pass = 1'b0;
                    $display("       Mode %0d FAIL: Slave RX=0x%h, Master RX=0x%h",
                             m, slave_rx_data, master_rx_data);
                end
            end
            if (all_pass) begin
                $display("[PASS] Test %0d: All Modes Consistency", test_id);
                test_pass = test_pass + 1;
            end else begin
                $display("[FAIL] Test %0d: All Modes Consistency", test_id);
                test_fail = test_fail + 1;
            end
        end

        // ---- Summary ----
        $display("");
        $display("============================================================");
        $display(" GATE-LEVEL TEST SUMMARY");
        $display("============================================================");
        $display(" Total Tests:  %0d", test_pass + test_fail);
        $display(" Passed:       %0d", test_pass);
        $display(" Failed:       %0d", test_fail);
        $display("============================================================");
        if (test_fail == 0)
            $display(" ✓ ALL GATE-LEVEL TESTS PASSED");
        else
            $display(" ✗ SOME TESTS FAILED");

        $finish;
    end

    // Timeout
    initial begin
        #10000000;
        $display("ERROR: Gate sim timed out!");
        $finish;
    end

endmodule
EOF

echo "  Gate-level TB wrapper: tb_gate_top.v"

#=========================================================================
# Setup SDF options
#=========================================================================
SDF_LOG="sdf_annotate.log"
SDF_MIN="1:2:3"
SDF_TYP="1:1:1"
SDF_MAX="3:2:1"

# SDF annotation options for VCS
SDF_VCS_OPTS=""
if [ $ZERO_DELAY -eq 0 ]; then
    SDF_VCS_OPTS="+define+SDF_ANNOTATE +sdfverbose"
fi

#=========================================================================
# VCS Compile
#=========================================================================
echo ""
echo "[1/3] VCS Compiling (gate-level) ..."

VCS_OPTS=(
    -full64
    -sverilog
    -timescale=1ns/1ps
    +v2k
    +neg_tchk
    +sdfverbose
    -negdelay
    -l vcs_compile_gate.log
    -j$(nproc)
    -Mupdate
    -notice
    ${EXTRA_VCS_OPTS}
    -top tb_spi_gate
    -o simv_gate
    tb_gate_top.v
    "$NETLIST_PATH"
)

if [ $ZERO_DELAY -eq 0 ]; then
    # Pass SDF info to the testbench
    VCS_OPTS+=(
        +define+SDF_PATH=\"${SDF_PATH}\"
        +define+SDF_LOG=\"${SDF_LOG}\"
        +define+SDF_MIN=\"${SDF_MIN}\"
        +define+SDF_TYP=\"${SDF_TYP}\"
        +define+SDF_MAX=\"${SDF_MAX}\"
    )
else
    VCS_OPTS+=(+define+ZERO_DELAY)
fi

echo "  vcs ${VCS_OPTS[*]}"
vcs "${VCS_OPTS[@]}"

if [ $? -ne 0 ]; then
    echo "[ERROR] Gate-level compilation failed."
    exit 1
fi
echo "  Compilation successful."
echo ""

#=========================================================================
# Run Simulation
#=========================================================================
echo "[2/3] Running Gate-Level Simulation ..."

SIMV_OPTS=(
    -l simv_gate.log
    ${EXTRA_SIMV_OPTS}
)

if [ $GUI_MODE -eq 1 ]; then
    SIMV_OPTS+=(-gui)
fi

echo "  ./simv_gate ${SIMV_OPTS[*]}"
./simv_gate "${SIMV_OPTS[@]}"

SIM_RESULT=$?
echo ""

#=========================================================================
# Results
#=========================================================================
echo "[3/3] Checking Results ..."

if grep -q "ALL GATE-LEVEL TESTS PASSED" simv_gate.log 2>/dev/null; then
    echo "  ✓ ALL GATE-LEVEL TESTS PASSED"
elif grep -q "SOME TESTS FAILED" simv_gate.log 2>/dev/null; then
    echo "  ✗ Gate-level test(s) FAILED"
    SIM_RESULT=1
fi

echo ""
echo "============================================================"
echo " Gate-Level Simulation Complete"
echo "============================================================"
echo " Log:       $BUILD_DIR/simv_gate.log"
echo " SDF Log:   $BUILD_DIR/$SDF_LOG"
echo " Waveform:  $BUILD_DIR/tb_spi_gate.vcd"
echo "============================================================"

exit $SIM_RESULT
