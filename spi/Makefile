#=============================================================================
# SPI Project — Top-Level Makefile
#=============================================================================
# Targets:
#   make rtl_sim       RTL simulation (Icarus Verilog)
#   make vcs_rtl       VCS RTL simulation (前仿真)
#   make syn            Synthesis (Yosys)
#   make vcs_gate      VCS gate-level simulation (后仿真, with SDF)
#   make vcs_all       Full flow: syn → vcs_rtl → vcs_gate
#   make clean          Clean all build artifacts
#   make help           Show this help
#=============================================================================

# ---- Tool selection ----
IVERILOG  ?= iverilog
VVP       ?= vvp
YOSYS     ?= yosys
VCS       ?= vcs

# ---- Directories ----
RTL_DIR   = rtl
TB_DIR    = tb
SIM_DIR   = sim
SYN_DIR   = syn
VCS_DIR   = sim/vcs

# ---- RTL files ----
RTL_SRCS  = $(RTL_DIR)/spi_master.v $(RTL_DIR)/spi_slave.v
TB_SRCS   = $(TB_DIR)/tb_spi.v
TOP_RTL   = $(RTL_DIR)/spi_top.v

# ---- Default ----
.PHONY: help

help:
	@echo "============================================================"
	@echo " SPI Project Makefile"
	@echo "============================================================"
	@echo ""
	@echo " Simulation:"
	@echo "  make rtl_sim       RTL simulation (Icarus Verilog)"
	@echo "  make vcs_rtl       VCS RTL simulation (前仿真)"
	@echo "  make vcs_gate      VCS gate-level simulation (后仿真)"
	@echo ""
	@echo " Synthesis:"
	@echo "  make syn            Run Yosys synthesis"
	@echo "  make syn_dc         Run Design Compiler synthesis"
	@echo ""
	@echo " Full Flow:"
	@echo "  make vcs_all        syn → vcs_rtl → vcs_gate"
	@echo ""
	@echo " Utilities:"
	@echo "  make clean          Clean Icarus build"
	@echo "  make clean_vcs      Clean VCS build"
	@echo "  make clean_all      Clean everything"
	@echo "  make view_wave      View waveform (GTKWave)"
	@echo ""
	@echo " Options:"
	@echo "  GUI=1               Enable GUI mode"
	@echo "  SDF_CORNER=min|typ|max   SDF corner (default: typ)"
	@echo "============================================================"

#=========================================================================
# Icarus Verilog RTL Simulation
#=========================================================================
.PHONY: rtl_sim
rtl_sim:
	@chmod +x $(SIM_DIR)/run_sim.sh
	@cd $(SIM_DIR) && bash run_sim.sh

#=========================================================================
# VCS RTL Simulation (前仿真)
#=========================================================================
.PHONY: vcs_rtl
vcs_rtl:
	@chmod +x $(VCS_DIR)/rtl_sim.sh
	@cd $(VCS_DIR) && bash rtl_sim.sh $(if $(filter 1,$(GUI)),-g,) $(VCS_OPTS)

#=========================================================================
# Synthesis
#=========================================================================
.PHONY: syn
syn:
	@chmod +x $(SYN_DIR)/run_syn.sh
	@cd $(SYN_DIR) && bash run_syn.sh -yosys

.PHONY: syn_dc
syn_dc:
	@chmod +x $(SYN_DIR)/run_syn.sh
	@cd $(SYN_DIR) && bash run_syn.sh -dc

#=========================================================================
# VCS Gate-Level Simulation (后仿真)
#=========================================================================
.PHONY: vcs_gate
vcs_gate: syn
	@chmod +x $(VCS_DIR)/gate_sim.sh
	@cd $(VCS_DIR) && bash gate_sim.sh \
		$(if $(SDF_CORNER),-$(SDF_CORNER),-typ) \
		$(if $(filter 1,$(GUI)),-g,) \
		$(VCS_OPTS)

#=========================================================================
# Full VCS Flow
#=========================================================================
.PHONY: vcs_all
vcs_all: syn vcs_rtl vcs_gate
	@echo ""
	@echo "============================================================"
	@echo " Full VCS Flow Complete"
	@echo "============================================================"
	@echo " RTL sim log:    $(VCS_DIR)/build_rtl/simv_rtl.log"
	@echo " Gate sim log:   $(VCS_DIR)/build_gate/simv_gate.log"
	@echo "============================================================"

#=========================================================================
# View waveform
#=========================================================================
.PHONY: view_wave
view_wave:
	@if [ -f "$(SIM_DIR)/build/tb_spi.vcd" ]; then \
		gtkwave $(SIM_DIR)/build/tb_spi.vcd & \
	elif [ -f "$(VCS_DIR)/build_rtl/tb_spi.vcd" ]; then \
		gtkwave $(VCS_DIR)/build_rtl/tb_spi.vcd & \
	elif [ -f "$(VCS_DIR)/build_gate/tb_spi_gate.vcd" ]; then \
		gtkwave $(VCS_DIR)/build_gate/tb_spi_gate.vcd & \
	else \
		echo "ERROR: No VCD file found. Run simulation first."; \
	fi

#=========================================================================
# Clean
#=========================================================================
.PHONY: clean
clean:
	rm -rf $(SIM_DIR)/build

.PHONY: clean_vcs
clean_vcs:
	rm -rf $(VCS_DIR)/build_rtl $(VCS_DIR)/build_gate
	rm -f $(SIM_DIR)/build/spi_tb.vvp

.PHONY: clean_syn
clean_syn:
	cd $(SYN_DIR) && bash run_syn.sh -clean

.PHONY: clean_all
clean_all: clean clean_vcs clean_syn
	@echo "All build artifacts removed."

#=========================================================================
# Lint (Verilator)
#=========================================================================
.PHONY: lint
lint:
	verilator --lint-only -Wall -Wno-DECLFILENAME -Wno-UNUSED \
		$(RTL_SRCS) 2>&1 | head -50
	@echo ""
	@echo "Lint complete."
