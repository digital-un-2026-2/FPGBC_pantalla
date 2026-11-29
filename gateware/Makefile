PYTHON ?= python3
IVERILOG ?= iverilog
VVP ?= vvp
GTKWAVE ?= gtkwave
YOSYS ?= yosys
NEXTPNR ?= yowasp-nextpnr-himbaechel-gowin

ROOT := $(abspath ..)
BUILD ?= $(ROOT)/build
PHY := $(ROOT)/phy
MIPI := $(ROOT)/mipi_tx
CAPTURE := $(ROOT)/init_sequencer/src/init_mem.hex
CAPTURE_TABLE := $(ROOT)/build/init_sequencer/init_mem_table.vh
ROM_GEN := $(ROOT)/init_sequencer/tools/gen_init_mem_table.py
VARIANT ?= panel-pin26-bars-blmax
PANEL_743_TAP_VARIANTS := panel-capture-743-tap24 panel-capture-743-tap56
BL_MAX_VARIANTS := panel-pin26-white-blmax panel-pin26-bars-blmax
PIN26_VARIANTS := panel-pin26-white panel-pin26-bars $(BL_MAX_VARIANTS)
PANEL_743_VARIANTS := panel-capture-743 $(PANEL_743_TAP_VARIANTS) panel-warm-video panel-capture-743-oser8 $(PIN26_VARIANTS)
PANEL_EARLY_CLK_VARIANTS := panel-capture-early-clk $(PANEL_743_VARIANTS)
PANEL_2120_VARIANTS := panel-capture-2120 $(PANEL_EARLY_CLK_VARIANTS)
PANEL_CLK_VARIANTS := panel-capture-clk $(PANEL_2120_VARIANTS)
STARTUP_VARIANTS := panel-startup panel-startup-video
PANEL_VARIANTS := panel panel-capture $(PANEL_CLK_VARIANTS) $(STARTUP_VARIANTS)
ifneq ($(VARIANT),$(filter $(VARIANT),$(PANEL_VARIANTS) bars white delay white-delay data-only data-timed))
	$(error VARIANT desconocida: $(VARIANT))
endif
ifneq ($(filter $(VARIANT),$(STARTUP_VARIANTS)),)
ifneq ($(filter bitstream fs synth route audit,$(MAKECMDGOALS)),)
$(error $(VARIANT) es solo para simulación)
endif
endif
review_variant = $(if $(filter panel-capture-743-oser8,$1),oser8,$(if $(filter data-only data-timed,$1),data-only,$(if $(filter $(PANEL_VARIANTS) delay white-delay,$1),delay,direct)))
pin26_arg = $(if $(filter $(PIN26_VARIANTS),$1),--panel-ctrl-pad)
clock_taps = $(or $(patsubst panel-capture-743-tap%,%,$(filter $(PANEL_743_TAP_VARIANTS),$1)),32)
WHITE_VARIANTS := white white-delay panel-pin26-white panel-pin26-white-blmax
PANEL_DIR := $(BUILD)/$(VARIANT)
PANEL_ARGS ?= +short_waits
PANEL_CHECKS := +check_tinit +check_eye $(PANEL_ARGS)
panel_init_ref = $(if $(filter-out panel panel-warm-video,$1),"+init_hex=$(CAPTURE)")
SDC := $(ROOT)/gateware/targets/fpgbc_white.sdc
DATA_ONLY_SDC := $(ROOT)/gateware/targets/fpgbc_data_only.sdc
TOP := fpgbc_white
RTL := $(wildcard $(PHY)/src/*.v $(PHY)/*/src/*.v $(MIPI)/src/*.v $(MIPI)/*/src/*.v \
	$(ROOT)/init_sequencer/src/*.v $(ROOT)/video_source/src/*.v) \
	$(ROOT)/motor_lpdt/src/reg_0.v $(ROOT)/gateware/cores/fpgbc_white_control.v \
	$(ROOT)/gateware/cores/panel_startup.v
MODELS := $(PHY)/clock_gen/TB/rpll_model.v $(PHY)/clock_ddr/TB/primitives_model.v \
	$(PHY)/hs_serializer/TB/oser8_model.v $(PHY)/dphy_pads/TB/primitives_model.v \
	$(PHY)/phy_supervisor/TB/osc_model.v $(ROOT)/gateware/tests/gowin_pad_models.v
TB := $(MIPI)/TB/mipi_tx_TB.v
TEST_INCLUDES := $(PHY)/TB/check_hs_pads.vh $(PHY)/phy_supervisor/TB/supervised_link.vh \
	$(wildcard $(ROOT)/gateware/tests/white_target_*.vh) tests/frame_target_checks.vh

.PHONY: test $(PANEL_VARIANTS:%=test-%) test-final-wait test-white test-bars test-delay test-delay-white \
	test-data-only test-data-timed test-data-timing-control test-video-fix test-backlight test-startup-core \
	sim wave synth route audit fs bitstream
.DELETE_ON_ERROR:
.PRECIOUS: $(BUILD)/%/$(TOP).v $(BUILD)/%/$(TOP).ys $(BUILD)/%/$(TOP).cst \
	$(BUILD)/%/$(TOP).sdc $(BUILD)/%/$(TOP)_routed.json $(BUILD)/%/init_mem_table.vh
.SECONDARY: $(BUILD)/$(VARIANT)/$(TOP).json

ifneq ($(filter $(VARIANT),$(PANEL_VARIANTS)),)
test: $(VARIANT:%=test-%)
else
test: test-white test-bars
endif

$(PANEL_VARIANTS:%=test-%): test-%: $(BUILD)/%/test.out
	@cd "$(BUILD)/$*" && $(VVP) -i test.out $(PANEL_CHECKS) $(call panel_init_ref,$*)

test-panel-startup: test-startup-core

test-startup-core: $(BUILD)/panel-startup/core.out
	@$(VVP) "$<" +ref_phase_ns=0
	@$(VVP) "$<" +ref_phase_ns=9

$(BUILD)/panel-startup/core.out: tests/panel_startup_TB.v cores/panel_startup.v \
		$(PHY)/phy_supervisor/src/phy_supervisor_reset_sync.v
	@mkdir -p "$(@D)"
	$(IVERILOG) -g2012 -Wall -Wno-timescale -s panel_startup_TB -o "$@" $^

test-backlight:
	mkdir -p "$(BUILD)"
	$(IVERILOG) -g2012 -Wall -Wno-timescale -s backlight_control_TB \
		-o "$(BUILD)/backlight_control.out" tests/backlight_control_TB.v \
		cores/fpgbc_white_control.v $(PHY)/phy_supervisor/src/phy_supervisor_reset_sync.v
	cd "$(BUILD)" && $(VVP) backlight_control.out

test-final-wait: VVP_ARGS = +short_waits
test-final-wait: test-white test-bars

test-white: $(BUILD)/white/test.out
	cd "$(BUILD)/white" && $(VVP) -i test.out "+init_hex=$(CAPTURE)" $(VVP_ARGS)

test-bars: $(BUILD)/bars/test.out
	cd "$(BUILD)/bars" && $(VVP) -i test.out "+init_hex=$(CAPTURE)" $(VVP_ARGS)

test-data-only: $(BUILD)/data-only/test.out
	cd "$(BUILD)/data-only" && $(VVP) -i test.out "+init_hex=$(CAPTURE)" +check_tinit $(VVP_ARGS)

test-data-timed: $(BUILD)/data-timed/test.out
	cd "$(BUILD)/data-timed" && $(VVP) -i test.out "+init_hex=$(CAPTURE)" +check_tinit +check_eye $(VVP_ARGS)

test-data-timing-control: $(BUILD)/data_timing_control.out
	cd "$(BUILD)" && $(VVP) data_timing_control.out

$(BUILD)/data_timing_control.out: tests/data_timing_control_TB.v $(PHY)/phy_ctrl/src/phy_ctrl_gowin.v $(PHY)/phy_ctrl/src/phy_ctrl_guard.v Makefile
	mkdir -p "$(@D)"
	$(IVERILOG) -g2012 -Wall -Wno-timescale -s data_timing_control_TB \
		-o "$@" $< $(PHY)/phy_ctrl/src/phy_ctrl_gowin.v $(PHY)/phy_ctrl/src/phy_ctrl_guard.v

test-delay: $(BUILD)/delay/test.out
	cd "$(BUILD)/delay" && $(VVP) -i test.out "+init_hex=$(CAPTURE)" +check_eye +check_tinit $(VVP_ARGS)

test-delay-white: $(BUILD)/white-delay/test.out
	cd "$(BUILD)/white-delay" && $(VVP) -i test.out "+init_hex=$(CAPTURE)" +check_eye +check_tinit $(VVP_ARGS)

test-video-fix: test-delay test-delay-white

ifneq ($(filter $(VARIANT),$(PANEL_VARIANTS)),)
sim: $(PANEL_DIR)/test.out
	@cd "$(PANEL_DIR)" && $(VVP) test.out -fst +waves $(PANEL_CHECKS) $(call panel_init_ref,$(VARIANT))
	@echo "Ondas: $(PANEL_DIR)/$(TOP).fst"
ifneq ($(filter sim,$(MAKECMDGOALS)),)
wave: | sim
endif
else
sim: $(BUILD)/$(VARIANT)/test.out
	cd "$(BUILD)/$(VARIANT)" && $(VVP) test.out -fst "+init_hex=$(CAPTURE)" +waves
	$(MAKE) wave
endif

wave:
	@test -s "$(BUILD)/$(VARIANT)/$(TOP).fst" || { echo "Genera las ondas con make sim"; exit 1; }
	$(GTKWAVE) "$(BUILD)/$(VARIANT)/$(TOP).fst"

$(CAPTURE_TABLE): $(CAPTURE) $(ROM_GEN) ../init_sequencer/Makefile
	$(MAKE) -C ../init_sequencer rom

$(BUILD)/panel/init_mem_table.vh: $(ROM_GEN) Makefile
	@mkdir -p "$(@D)"
	@$(PYTHON) "$(ROM_GEN)" "$@" --panel

$(BUILD)/%/init_mem_table.vh: $(CAPTURE_TABLE)
	mkdir -p "$(@D)"
	cp "$<" "$@"

$(BUILD)/%/$(TOP).v $(BUILD)/%/$(TOP).ys $(BUILD)/%/$(TOP).cst &: targets/fpgbc_white.py platforms/fpgbc.py $(RTL) Makefile
	@cd "$(ROOT)" && $(PYTHON) -m gateware.targets.fpgbc_white --output-dir "$(@D)" \
		--rom-include "$(@D)" \
		$(if $(filter $(PANEL_VARIANTS),$*),--panel-video) \
		$(if $(filter $(PANEL_CLK_VARIANTS),$*),--keep-video-clk) \
		$(if $(filter $(PANEL_2120_VARIANTS),$*),--panel-line-2120) \
		$(if $(filter $(PANEL_EARLY_CLK_VARIANTS),$*),--early-video-clk) \
		$(if $(filter $(PANEL_743_VARIANTS),$*),--panel-frame-743) \
		$(if $(filter panel-warm-video,$*),--warm-video) \
		$(if $(filter panel-capture-743-oser8,$*),--stock-clk-oser8) \
		$(if $(filter panel-startup,$*),--panel-startup lp) \
		$(if $(filter panel-startup-video $(PIN26_VARIANTS),$*),--panel-startup video) \
		$(call pin26_arg,$*) \
		$(if $(filter $(BL_MAX_VARIANTS),$*),--bl-full-active-low) \
		--clock-taps "$(call clock_taps,$*)" \
		$(if $(filter $(WHITE_VARIANTS),$*),--white,--bars) \
		$(if $(filter-out panel-capture-743-oser8,$(filter $(PANEL_VARIANTS) delay white-delay,$*)),--delay) \
		$(if $(filter data-only data-timed,$*),--data-only) $(if $(filter data-timed,$*),--data-timing)

$(BUILD)/%/test.out: $(BUILD)/%/$(TOP).v $(RTL) $(MODELS) $(TB) $(TEST_INCLUDES) $(BUILD)/%/init_mem_table.vh
	@$(IVERILOG) -g2012 -Wall -Wno-timescale -DFPGBC_WHITE -DFPGBC_FRAME -DPHY_GOWIN -DPHY_SUPERVISED \
		-I"$(@D)" -I"$(PHY)/TB" -I"$(PHY)/phy_supervisor/TB" -Itests \
		-s mipi_tx_TB -Pmipi_tx_TB.WHITE=$(if $(filter $(WHITE_VARIANTS),$*),1,0) \
		-Pmipi_tx_TB.PANEL=$(if $(filter $(PANEL_VARIANTS),$*),1,0) \
		-Pmipi_tx_TB.PANEL_DCS=$(if $(filter panel,$*),1,0) \
		-Pmipi_tx_TB.KEEP_VIDEO_CLK=$(if $(filter $(PANEL_CLK_VARIANTS),$*),1,0) \
		-Pmipi_tx_TB.START_CLK_ONCE=$(if $(filter $(PANEL_2120_VARIANTS),$*),1,0) \
		-Pmipi_tx_TB.EARLY_VIDEO_CLK=$(if $(filter $(PANEL_EARLY_CLK_VARIANTS),$*),1,0) \
		-Pmipi_tx_TB.PANEL_FRAME_743=$(if $(filter $(PANEL_743_VARIANTS),$*),1,0) \
		-Pmipi_tx_TB.WARM_VIDEO=$(if $(filter panel-warm-video,$*),1,0) \
		-Pmipi_tx_TB.STOCK_CLK_OSER8=$(if $(filter panel-capture-743-oser8,$*),1,0) \
		$(if $(filter $(STARTUP_VARIANTS) $(PIN26_VARIANTS),$*),-DPANEL_STARTUP) \
		$(if $(filter $(PIN26_VARIANTS),$*),-DPANEL_CTRL_PAD) \
		$(if $(filter $(BL_MAX_VARIANTS),$*),-DBL_FULL_ACTIVE_LOW) \
		$(if $(filter panel-startup,$*),-DSTARTUP_LP_ONLY) \
		$(if $(filter data-only data-timed,$*),-DDATA_ONLY) $(if $(filter data-timed,$*),-DDATA_TIMING) \
		-o "$@" $(TB) $(MODELS) "$(BUILD)/$*/$(TOP).v" $(RTL)

synth: $(BUILD)/$(VARIANT)/$(TOP).json
route: $(BUILD)/$(VARIANT)/$(TOP)_routed.json
audit: route
	@cd "$(ROOT)" && $(PYTHON) -m gateware.tests.review_white "$(BUILD)/$(VARIANT)" "$(call review_variant,$(VARIANT))" \
		--clock-taps "$(call clock_taps,$(VARIANT))" $(call pin26_arg,$(VARIANT))

bitstream: fs
fs: $(BUILD)/$(VARIANT)/$(TOP).fs $(BUILD)/$(VARIANT)/$(TOP).fs.review.json
	@echo "Bitstream: $(BUILD)/$(VARIANT)/$(TOP).fs"

# Empaquetar en un temporal: si falla la revisión, el último .fs válido sigue intacto.
$(BUILD)/%/$(TOP).fs $(BUILD)/%/$(TOP).fs.review.json &: $(BUILD)/%/$(TOP)_routed.json \
		tests/review_white.py tests/review_io.py $(PHY)/dphy_pads/tools/verify_route.py
	@stage=$$(mktemp -d "$(@D)/.pack.XXXXXX") && \
		trap 'rm -f "$$stage/$(TOP).fs" "$$stage/$(TOP).fs.review.json"; rmdir "$$stage"' EXIT && \
		cd "$(ROOT)" && $(PYTHON) -m gateware.tests.review_white "$(@D)" "$(call review_variant,$*)" \
			--clock-taps "$(call clock_taps,$*)" $(call pin26_arg,$*) --output "$$stage/$(TOP).fs" && \
		mv "$$stage/$(TOP).fs" "$$stage/$(TOP).fs.review.json" "$(@D)/"

$(BUILD)/%/$(TOP).json: $(BUILD)/%/$(TOP).v $(BUILD)/%/$(TOP).ys $(BUILD)/%/init_mem_table.vh
	@echo "Síntesis: $(@D)/synth.log"
	@cd "$(@D)" && $(YOSYS) -Q -q -l synth.log -s $(TOP).ys

$(BUILD)/%/$(TOP).sdc: $(SDC)
	@mkdir -p "$(@D)"
	@cp "$<" "$@"

$(BUILD)/panel-capture-743-oser8/$(TOP).sdc: $(SDC) Makefile
	@mkdir -p "$(@D)"
	@sed 's/link\.forwarded\.PCLK_110/link.CLK_HS_FWD/; s/9\.090909/4.545455/' "$<" > "$@"

$(BUILD)/data-only/$(TOP).sdc: $(DATA_ONLY_SDC)
	mkdir -p "$(@D)"
	cp "$<" "$@"

$(BUILD)/data-timed/$(TOP).sdc: $(DATA_ONLY_SDC)
	mkdir -p "$(@D)"
	cp "$<" "$@"

$(BUILD)/%/$(TOP)_routed.json: $(BUILD)/%/$(TOP).json $(BUILD)/%/$(TOP).cst $(BUILD)/%/$(TOP).sdc
	@echo "Enrutado: $(@D)/route.log"
	@cd "$(@D)" && $(NEXTPNR) -q --device GW2AR-LV18EQ144PC8/I7 \
		--vopt family=GW2A-18C --vopt cst=$(TOP).cst --vopt disable_gp_clock_routing \
		--sdc "$(TOP).sdc" --json "$(TOP).json" --write "$(@F)" --log route.log --report timing.json
