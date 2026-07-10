#!/bin/bash
#=============================================================================
# SPI Protocol Simulation Script
# Uses Icarus Verilog (iverilog) for compilation and simulation
#=============================================================================

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJ_DIR="$(dirname "$SCRIPT_DIR")"
RTL_DIR="$PROJ_DIR/rtl"
TB_DIR="$PROJ_DIR/tb"
BUILD_DIR="$SCRIPT_DIR/build"

echo "============================================"
echo " SPI Protocol RTL Simulation"
echo "============================================"
echo ""

# Create build directory
mkdir -p "$BUILD_DIR"

# Compile
echo "[1/2] Compiling RTL + Testbench..."
cd "$BUILD_DIR"
iverilog -Wall -g2012 \
    -o spi_tb.vvp \
    "$RTL_DIR/spi_master.v" \
    "$RTL_DIR/spi_slave.v" \
    "$TB_DIR/tb_spi.v"

echo "       Compilation successful."

# Run simulation
echo "[2/2] Running simulation..."
echo ""
vvp spi_tb.vvp

echo ""
echo "============================================"
echo " Simulation finished."
echo " Waveform dumped to: $BUILD_DIR/tb_spi.vcd"
echo "============================================"
