IVERILOG ?= iverilog
VVP ?= vvp
GTKWAVE ?= gtkwave
SIM_OUT := $(OUT)/sim
MODELS := sim/models
CHECKS := sim/checks

MODULES := lp_tx hs_packer init_sequencer frame_timing link_fsm phy_if reg \
	rgb_word_packer sprite_layer sprite_demo_motion hud_layer scene_cmd_cdc video_source \
	ppu_video_source ppu_framebuffer_reader ppu_framebuffer_video \
	clock_gen clock_ddr hs_serializer dphy_pads clock_data_phase \
	panel_startup backlight_control mipi_tx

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

WAVE := $(if $(filter mipi_tx,$(MODULE)),fpgbc,$(MODULE)_TB).fst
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
$(SIM_OUT)/frame_timing.vvp: BENCH_FLAGS := -Pframe_timing_TB.PROFILE=1
$(SIM_OUT)/frame_timing.vvp: $(filter $(MIPI)/frame_timing/%,$(RTL))
$(SIM_OUT)/link_fsm.vvp: BENCH_FLAGS := -Plink_fsm_TB.PROFILE=1
$(SIM_OUT)/link_fsm.vvp: $(filter $(MIPI)/link_fsm/% $(MIPI)/frame_timing/%,$(RTL))
$(SIM_OUT)/phy_if.vvp: $(filter $(MIPI)/phy_if/%,$(RTL)) $(REG)
$(SIM_OUT)/reg.vvp: $(REG)
$(SIM_OUT)/rgb_word_packer.vvp: rtl/video_source/rgb_word_packer.v
$(SIM_OUT)/sprite_layer.vvp: rtl/video_source/sprite_layer.v \
	$(addprefix $(SIM_OUT)/,$(SPRITE_ROMS)) $(CHECKS)/sprite_reference.vh
$(SIM_OUT)/sprite_demo_motion.vvp: rtl/video_source/sprite_demo_motion.v rtl/video_source/scene_commit.v
$(SIM_OUT)/hud_layer.vvp: rtl/video_source/hud_layer.v $(SIM_OUT)/hud_font.hex $(CHECKS)/hud_reference.vh
$(SIM_OUT)/scene_cmd_cdc.vvp: rtl/video_source/scene_cmd_cdc.v rtl/video_source/scene_commit.v rtl/video_source/sprite_table.v
$(SIM_OUT)/video_source.vvp: BENCH_FLAGS := -Pvideo_source_TB.PROFILE=1
VIDEO_MEM := $(SIM_OUT)/video_image.hex $(SIM_OUT)/background_rgb.hex $(addprefix $(SIM_OUT)/,$(VIDEO_ROMS))
$(SIM_OUT)/video_source.vvp: $(SCENE_RTL) $(VIDEO_MEM) \
	$(CHECKS)/video_image.vh $(CHECKS)/hud_reference.vh $(CHECKS)/sprite_reference.vh
$(SIM_OUT)/ppu_video_source.vvp: $(PPU_RTL) $(filter $(MIPI)/%,$(RTL))
FRAMEBUFFER_SIM := $(FRAMEBUFFER_RTL) $(MODELS)/ppu_framebuffer_memory.v
$(SIM_OUT)/ppu_framebuffer_reader.vvp: $(FRAMEBUFFER_SIM)
$(SIM_OUT)/ppu_framebuffer_video.vvp: $(FRAMEBUFFER_SIM) \
	$(PPU_RTL) $(filter $(MIPI)/%,$(RTL))
$(SIM_OUT)/clock_gen.vvp: $(PHY)/clock_gen.v $(MODELS)/rpll_model.v
$(SIM_OUT)/clock_ddr.vvp: $(PHY)/clock_ddr.v $(MODELS)/clock_ddr/primitives_model.v
$(SIM_OUT)/hs_serializer.vvp: $(PHY)/hs_serializer.v $(MODELS)/oser8_model.v
$(SIM_OUT)/dphy_pads.vvp: $(PHY)/dphy_pads.v $(MODELS)/dphy_pads/primitives_model.v
$(SIM_OUT)/clock_data_phase.vvp: $(addprefix $(PHY)/,clock_gen.v clock_ddr.v hs_serializer.v) \
	$(addprefix $(MODELS)/,rpll_model.v clock_ddr/primitives_model.v oser8_model.v)
$(SIM_OUT)/panel_startup.vvp: rtl/board/panel_startup.v $(PHY)/phy_supervisor/phy_supervisor_reset_sync.v
$(SIM_OUT)/backlight_control.vvp: rtl/board/board_control.v $(PHY)/phy_supervisor/phy_supervisor_reset_sync.v

MIPI_ARGS := +short_waits +check_eye +init_hex=$(abspath $(CAPTURE))
$(SIM_OUT)/mipi_tx.vvp: $(TOP).v $(RTL) $(ROM) $(VIDEO_MEM) $(wildcard $(CHECKS)/*.vh) \
	$(addprefix $(MODELS)/,rpll_model.v clock_ddr/primitives_model.v oser8_model.v \
		dphy_pads/primitives_model.v osc_model.v gowin_pad_models.v)

$(addprefix $(SIM_OUT)/,$(addsuffix .vvp,$(MODULES))): $(SIM_OUT)/%.vvp: %_TB.v Makefile sim/Makefile
	@mkdir -p "$(@D)"
	$(IVERILOG) -g2012 -Wall -Wno-timescale -I"$(HW)" -I"$(CHECKS)" \
		$(BENCH_FLAGS) -s $*_TB -o "$@" $(filter %.v,$^)
