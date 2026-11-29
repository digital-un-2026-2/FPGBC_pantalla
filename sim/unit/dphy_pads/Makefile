IVERILOG ?= iverilog
VVP ?= vvp
GTKWAVE ?= gtkwave
YOSYS ?= yosys
NEXTPNR ?= yowasp-nextpnr-himbaechel-gowin
PYTHON ?= python3
ROOT := $(abspath ../../..)
BUILD_DIR ?= $(ROOT)/build/dphy_pads
PRIMITIVES ?= $(ROOT)/sim/models/dphy_pads/primitives_model.v
PHY = $(ROOT)/rtl/phy
RTL = $(PHY)/dphy_pads.v
TB_TOP = dphy_pads_TB
FST = $(BUILD_DIR)/$(TB_TOP).fst
PROBES = $(ROOT)/tools/probes
PROBE = $(PROBES)/dphy_pads/route_probe.v $(PHY)/clock_gen.v $(PHY)/hs_serializer.v $(PHY)/clock_ddr.v
CST = $(PROBES)/dphy_pads/route_probe.cst
SDC = $(PROBES)/clock_ddr/route_probe.sdc
VERIFY = PYTHONPATH="$(ROOT)" $(PYTHON) -B -m tools.probes.dphy_pads.verify_route

.DELETE_ON_ERROR:
.PHONY: test sim wave route route-direct route-delay audit audit-direct audit-delay
test: $(BUILD_DIR)/$(TB_TOP).out
	cd "$(BUILD_DIR)" && $(VVP) $(TB_TOP).out

sim: $(BUILD_DIR)/$(TB_TOP).out
	cd "$(BUILD_DIR)" && $(VVP) $(TB_TOP).out -fst +waves
	$(MAKE) wave

wave:
	@test -s "$(FST)" || { echo "Faltan ondas en $(FST). Ejecuta make sim."; exit 1; }
	$(GTKWAVE) "$(FST)"

$(BUILD_DIR)/$(TB_TOP).out: $(TB_TOP).v $(PRIMITIVES) $(RTL) Makefile
	mkdir -p "$(@D)"
	$(IVERILOG) -g2012 -Wall -Wno-timescale -s $(TB_TOP) -o "$@" $(TB_TOP).v "$(PRIMITIVES)" $(RTL)

$(BUILD_DIR)/direct/probe.json: DELAY=0
$(BUILD_DIR)/delay/probe.json: DELAY=1
$(BUILD_DIR)/direct/probe.json $(BUILD_DIR)/delay/probe.json: $(RTL) $(PROBE) Makefile
	mkdir -p "$(@D)"
	$(YOSYS) -Q -q -l "$(@D)/synth.log" \
		-p 'read_verilog $(RTL) $(PROBE); chparam -set DELAY $(DELAY) route_probe; synth_gowin -family gw2a -top route_probe -json "$@"'

route: route-direct route-delay
route-direct: $(BUILD_DIR)/direct/probe_routed.json
	$(VERIFY) "$(BUILD_DIR)/direct" direct
route-delay: $(BUILD_DIR)/delay/probe_routed.json
	$(VERIFY) "$(BUILD_DIR)/delay" delay

audit: audit-direct audit-delay
audit-direct: $(BUILD_DIR)/direct/probe_routed.json
	$(VERIFY) "$(BUILD_DIR)/direct" direct --fuses
audit-delay: $(BUILD_DIR)/delay/probe_routed.json
	$(VERIFY) "$(BUILD_DIR)/delay" delay --fuses

$(BUILD_DIR)/%/probe_routed.json: $(BUILD_DIR)/%/probe.json $(CST) $(SDC)
	$(NEXTPNR) --device GW2AR-LV18EQ144PC8/I7 --vopt family=GW2A-18C \
		--vopt cst=$(CST) --vopt disable_gp_clock_routing \
		--sdc $(SDC) --json "$<" --write "$@" --log "$(@D)/probe.log" \
		--report "$(@D)/timing.json" --detailed-timing-report
