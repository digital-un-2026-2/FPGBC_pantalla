IVERILOG ?= iverilog
VVP ?= vvp
GTKWAVE ?= gtkwave
ROOT := $(abspath ../../..)
BUILD_DIR ?= $(ROOT)/build/link_fsm
SIM_PROFILE ?= 1
RTL = $(wildcard $(ROOT)/rtl/mipi_tx/link_fsm/*.v)
TB_TOP = link_fsm_TB
TB = $(TB_TOP).v
FST = $(BUILD_DIR)/$(TB_TOP).fst

.PHONY: test sim wave compile
test: compile
	cd "$(BUILD_DIR)" && $(VVP) $(TB_TOP)_p0.out
	cd "$(BUILD_DIR)" && $(VVP) $(TB_TOP)_p1.out

sim: $(BUILD_DIR)/$(TB_TOP)_p$(SIM_PROFILE).out
	cd "$(BUILD_DIR)" && $(VVP) $(TB_TOP)_p$(SIM_PROFILE).out -fst +waves
	$(MAKE) wave

wave:
	@test -s "$(FST)" || { echo "Faltan ondas en $(FST). Ejecuta make sim."; exit 1; }
	$(GTKWAVE) "$(FST)"

compile: $(BUILD_DIR)/$(TB_TOP)_p0.out $(BUILD_DIR)/$(TB_TOP)_p1.out

$(BUILD_DIR)/$(TB_TOP)_p%.out: $(TB) $(RTL) Makefile
	mkdir -p "$(BUILD_DIR)"
	$(IVERILOG) -g2012 -Wall -Wno-timescale -s $(TB_TOP) -P$(TB_TOP).PROFILE=$* -o "$@" $(TB) $(RTL)
