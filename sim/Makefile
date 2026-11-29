IVERILOG ?= iverilog
VVP ?= vvp
GTKWAVE ?= gtkwave
SIM_OUT := $(OUT)/sim
MODELS := sim/models
CHECKS := sim/checks

MODULES := lp_tx hs_packer init_sequencer frame_timing link_fsm phy_if reg video_source \
	clock_gen clock_ddr hs_serializer dphy_pads clock_data_phase panel_startup mipi_tx

vpath %_TB.v $(wildcard sim/unit/* sim/integration/*)

test: $(addprefix $(SIM_OUT)/,$(addsuffix .vvp,$(MODULES)))
	@set -e; cd "$(SIM_OUT)"; \
		for module in $(filter-out mipi_tx,$(MODULES)); do \
			$(VVP) -N "$$module.vvp"; \
		done; \
		$(VVP) -N panel_startup.vvp +ref_phase_ns=9; \
		$(VVP) -N mipi_tx.vvp $(MIPI_ARGS)
	$(PYTHON) -B -m unittest sim.python.test_review_io sim.python.test_review_fuses sim.python.test_frame_pack

ifneq ($(filter sim wave,$(MAKECMDGOALS)),)
ifeq ($(and $(filter 1,$(words $(MODULE))),$(filter $(MODULES),$(MODULE))),)
$(error Indica un módulo válido con MODULE=nombre; consulta make help)
endif
endif

WAVE := $(if $(filter mipi_tx,$(MODULE)),fpgbc_white,$(MODULE)_TB).fst
sim: $(SIM_OUT)/$(MODULE).vvp
	@cd "$(SIM_OUT)" && rm -f "$(WAVE)" && \
		{ $(VVP) -N "$(MODULE).vvp" -fst +waves $(if $(filter mipi_tx,$(MODULE)),$(MIPI_ARGS)) \
		  && test -s "$(WAVE)" || { rm -f "$(WAVE)"; exit 1; }; }
	@echo "Ondas: $(SIM_OUT)/$(WAVE)"

ifneq ($(filter sim,$(MAKECMDGOALS)),)
wave: | sim
endif
wave:
	@test -s "$(SIM_OUT)/$(WAVE)" || { echo "Genera las ondas con make sim MODULE=$(MODULE)"; exit 1; }
	$(GTKWAVE) "$(SIM_OUT)/$(WAVE)" $(wildcard sim/waves/$(MODULE)_TB.gtkw)

$(SIM_OUT)/lp_tx.vvp: BENCH_FLAGS := -Plp_tx_TB.LP_DIV=6
$(SIM_OUT)/lp_tx.vvp: $(filter $(MIPI)/lp_tx/%,$(RTL)) $(REG)
$(SIM_OUT)/hs_packer.vvp: $(filter $(MIPI)/hs_packer/%,$(RTL))
$(SIM_OUT)/init_sequencer.vvp: BENCH_FLAGS := -Pinit_sequencer_TB.PROFILE=1
$(SIM_OUT)/init_sequencer.vvp: $(filter rtl/init_sequencer/%,$(RTL)) $(ROM)
$(SIM_OUT)/frame_timing.vvp: BENCH_FLAGS := -Pframe_timing_TB.PROFILE=1 -Pframe_timing_TB.PANEL=1
$(SIM_OUT)/frame_timing.vvp: $(filter $(MIPI)/frame_timing/%,$(RTL))
$(SIM_OUT)/link_fsm.vvp: BENCH_FLAGS := -Plink_fsm_TB.PROFILE=1
$(SIM_OUT)/link_fsm.vvp: $(filter $(MIPI)/link_fsm/%,$(RTL))
$(SIM_OUT)/phy_if.vvp: $(filter $(MIPI)/phy_if/%,$(RTL)) $(REG)
$(SIM_OUT)/reg.vvp: $(REG)
$(SIM_OUT)/video_source.vvp: BENCH_FLAGS := -Pvideo_source_TB.PROFILE=1
$(SIM_OUT)/video_source.vvp: $(filter rtl/video_source/%,$(RTL))
$(SIM_OUT)/clock_gen.vvp: $(PHY)/clock_gen.v $(MODELS)/rpll_model.v
$(SIM_OUT)/clock_ddr.vvp: $(PHY)/clock_ddr.v $(MODELS)/clock_ddr/primitives_model.v
$(SIM_OUT)/hs_serializer.vvp: $(PHY)/hs_serializer.v $(MODELS)/oser8_model.v
$(SIM_OUT)/dphy_pads.vvp: $(PHY)/dphy_pads.v $(MODELS)/dphy_pads/primitives_model.v
$(SIM_OUT)/clock_data_phase.vvp: $(addprefix $(PHY)/,clock_gen.v clock_ddr.v hs_serializer.v) \
	$(addprefix $(MODELS)/,rpll_model.v clock_ddr/primitives_model.v oser8_model.v)
$(SIM_OUT)/panel_startup.vvp: rtl/board/panel_startup.v $(PHY)/phy_supervisor/phy_supervisor_reset_sync.v

MIPI_ARGS := +short_waits +check_tinit +check_eye +init_hex=$(abspath $(CAPTURE))
$(SIM_OUT)/mipi_tx.vvp: BENCH_FLAGS := -DFPGBC_WHITE -DFPGBC_FRAME -DPHY_GOWIN -DPHY_SUPERVISED \
	-DPANEL_STARTUP -DPANEL_CTRL_PAD -DBL_FULL_ACTIVE_LOW \
	-Pmipi_tx_TB.WHITE=0 -Pmipi_tx_TB.PANEL=1 -Pmipi_tx_TB.PANEL_DCS=0 \
	-Pmipi_tx_TB.KEEP_VIDEO_CLK=1 -Pmipi_tx_TB.START_CLK_ONCE=1 \
	-Pmipi_tx_TB.EARLY_VIDEO_CLK=1 -Pmipi_tx_TB.PANEL_FRAME_743=1
$(SIM_OUT)/mipi_tx.vvp: $(TOP).v $(RTL) $(ROM) $(wildcard $(CHECKS)/*.vh) \
	$(addprefix $(MODELS)/,rpll_model.v clock_ddr/primitives_model.v oser8_model.v \
		dphy_pads/primitives_model.v osc_model.v gowin_pad_models.v)

$(addprefix $(SIM_OUT)/,$(addsuffix .vvp,$(MODULES))): $(SIM_OUT)/%.vvp: %_TB.v Makefile sim/Makefile
	@mkdir -p "$(@D)"
	$(IVERILOG) -g2012 -Wall -Wno-timescale -I"$(HW)" -I"$(CHECKS)" \
		$(BENCH_FLAGS) -s $*_TB -o "$@" $(filter %.v,$^)
