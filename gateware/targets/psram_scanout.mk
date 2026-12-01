# Entorno SiP de FPGBC_digital_UN (revisiones en docs/ppu_psram_scanout.md).
PSRAM_REF ?= ../FPGBC_digital_UN
PSRAM_ENV := $(abspath $(PSRAM_REF)/.pixi/envs/default/bin)
PSRAM_PYTHON ?= $(PSRAM_ENV)/python
PSRAM_YOSYS ?= $(PSRAM_ENV)/yosys
PSRAM_NEXTPNR ?= $(abspath $(PSRAM_REF)/.nextpnr/bin/nextpnr-himbaechel)
PSRAM_PACK ?= $(PSRAM_ENV)/gowin_pack
PSRAM_UNPACK ?= $(PSRAM_ENV)/gowin_unpack
PSRAM_BUILD ?= build/psram-scanout
PSRAM_OUT := $(abspath $(PSRAM_BUILD))
PSRAM_HW := $(PSRAM_OUT)/gateware
PSRAM_TOP := $(PSRAM_HW)/fpgbc_psram_scanout
PSRAM_FLAGS ?=
PSRAM_SEED ?= $(if $(filter --scanout-enable,$(PSRAM_FLAGS)),3,1)
PSRAM_RTL := $(filter-out $(SCENE_RTL) $(REG) rtl/board/%,$(RTL)) \
	$(filter-out rtl/video_source/ppu_test_producer.v,$(LINE_BUFFER_RTL) $(PPU_RTL)) \
	$(REG) $(filter rtl/board/%,$(RTL)) \
	$(FRAMEBUFFER_RTL) $(sort $(wildcard rtl/video_source/ppu_psram_*.v))
PSRAM_VIDEO_SIM := $(filter $(MIPI)/% rtl/video_source/ppu_%.v,$(PSRAM_RTL))
PSRAM_TARGET := gateware/targets/fpgbc_psram_scanout.py
PSRAM_BENCH := sim/integration/ppu_psram
PSRAM_SIP_MAP := $(abspath $(PSRAM_REF)/scripts/apycula_psram/sip_cst_GW2AR-18C_eLQFP144P.json)
PSRAM_AUDIT := tools/audit/psram_scanout.py

.PHONY: psram-route psram-synth psram-test psram-video-model psram-segment-model psram-diagnostic psram-profile
psram-route: $(PSRAM_TOP)_routed.json
psram-synth: $(PSRAM_TOP).json
psram-diagnostic: $(PSRAM_OUT)/fpgbc_psram_diagnostic.fs
	@echo "Bitstream de diagnóstico (sin scanout): $<"

ifneq ($(filter psram-diagnostic,$(MAKECMDGOALS)),)
ifneq ($(strip $(PSRAM_FLAGS)),)
$(error psram-diagnostic requiere PSRAM_FLAGS vacío)
endif
endif

psram-test: $(PSRAM_OUT)/sim/core-4096.vvp $(PSRAM_OUT)/sim/core-272.vvp $(PSRAM_OUT)/sim/loader.vvp
	cd "$(PSRAM_OUT)/sim" && $(VVP) -N core-4096.vvp +waves
	cd "$(PSRAM_OUT)/sim" && $(VVP) -N core-272.vvp +guarded
	$(VVP) -N "$(PSRAM_OUT)/sim/loader.vvp"

psram-video-model: $(PSRAM_OUT)/sim/core-4096.vvp
	$(VVP) -N "$<" +video

psram-segment-model: $(PSRAM_OUT)/sim/core-272.vvp $(PSRAM_OUT)/sim/segment-16.vvp $(PSRAM_OUT)/sim/segment-1.vvp
	cd "$(PSRAM_OUT)/sim" && $(VVP) -N core-272.vvp +segmented +waves
	$(VVP) -N "$<" +segmented +video +late_wrap
	$(VVP) -N "$<" +segmented +video +phy_phase_ps=3125 +byte_phase_ps=9000
	$(VVP) -N "$(PSRAM_OUT)/sim/segment-16.vvp" +segmented
	$(VVP) -N "$(PSRAM_OUT)/sim/segment-1.vvp" +segmented

$(PSRAM_HW)/init_mem_table.vh: $(CAPTURE) tools/rom/gen_init_mem_table.py
	@mkdir -p "$(@D)"
	$(PSRAM_PYTHON) tools/rom/gen_init_mem_table.py "$@" --capture "$<"

$(PSRAM_HW)/profile: psram-profile
	@mkdir -p "$(@D)"
	@printf '%s\n' '$(PSRAM_FLAGS)' 'nextpnr seed: $(PSRAM_SEED)' > "$@.tmp"
	@cmp -s "$@.tmp" "$@" || mv "$@.tmp" "$@"
	@rm -f "$@.tmp"

$(PSRAM_TOP).v $(PSRAM_TOP).ys $(PSRAM_TOP).cst &: $(PSRAM_TARGET) $(TARGET) \
		gateware/psram.py gateware/platforms/fpgbc.py $(PSRAM_RTL) \
		Makefile gateware/targets/psram_scanout.mk $(PSRAM_HW)/profile
	$(PSRAM_PYTHON) -B -m gateware.targets.fpgbc_psram_scanout "$(PSRAM_HW)" $(PSRAM_FLAGS) $(PSRAM_RTL)

$(PSRAM_TOP).json: $(PSRAM_TOP).ys $(PSRAM_TOP).v $(PSRAM_HW)/init_mem_table.vh
	cd "$(PSRAM_HW)" && $(PSRAM_YOSYS) -Q -q -l synth.log -s "$(notdir $<)"

$(PSRAM_TOP)_sip.json: $(PSRAM_TOP).json gateware/targets/psram_sip.ys
	cd "$(PSRAM_HW)" && $(PSRAM_YOSYS) -Q -q -s "$(abspath gateware/targets/psram_sip.ys)"

$(PSRAM_TOP).sdc: constraints/fpgbc_psram_scanout.sdc
	@mkdir -p "$(@D)"
	cp "$<" "$@"

$(PSRAM_TOP)_routed.json: $(PSRAM_TOP)_sip.json $(PSRAM_TOP).cst $(PSRAM_TOP).sdc
	cd "$(PSRAM_HW)" && $(PSRAM_NEXTPNR) -q --device GW2AR-LV18EQ144PC8/I7 \
		--vopt family=GW2A-18C --vopt cst=fpgbc_psram_scanout.cst \
		--sdc fpgbc_psram_scanout.sdc --json "$(notdir $<)" --seed "$(PSRAM_SEED)" \
		--write "$(@F)" --log route.log --report timing.json --detailed-timing-report

$(PSRAM_OUT)/fpgbc_psram_diagnostic.fs: $(PSRAM_TOP)_routed.json $(PSRAM_AUDIT) $(PSRAM_SIP_MAP)
	@test -z "$(PSRAM_FLAGS)"
	$(PSRAM_PYTHON) $(PSRAM_AUDIT) "$<" "$(PSRAM_SIP_MAP)"
	$(PSRAM_PACK) -d GW2A-18C -o "$(PSRAM_HW)/diagnostic-candidate.fs" "$<"
	$(PSRAM_UNPACK) -d GW2A-18C -o "$(PSRAM_HW)/diagnostic-readback.v" \
		-s "$(PSRAM_HW)/diagnostic-readback.cst" "$(PSRAM_HW)/diagnostic-candidate.fs"
	$(PSRAM_PYTHON) $(PSRAM_AUDIT) "$<" "$(PSRAM_SIP_MAP)" \
		--readback-cst "$(PSRAM_HW)/diagnostic-readback.cst"
	mv "$(PSRAM_HW)/diagnostic-candidate.fs" "$@"

$(PSRAM_OUT)/sim/core-%.vvp: $(PSRAM_BENCH)/psram_core_TB.v $(PSRAM_BENCH)/export_core.py \
		gateware/psram.py $(PSRAM_VIDEO_SIM) gateware/targets/psram_scanout.mk
	@mkdir -p "$(@D)"
	PYTHONPATH=. $(PSRAM_PYTHON) -B $(PSRAM_BENCH)/export_core.py "$(@:.vvp=.v)" "$*"
	$(PSRAM_YOSYS) -Q -q -p 'read_verilog "$(@:.vvp=.v)"; proc; opt; write_verilog -noattr "$(@:.vvp=_sim.v)"'
	$(IVERILOG) -g2012 -s psram_core_TB -o "$@" "$(@:.vvp=_sim.v)" $(filter %.v,$^)

$(PSRAM_OUT)/sim/segment-%.vvp: $(PSRAM_OUT)/sim/core-272.vvp \
		$(PSRAM_BENCH)/psram_core_TB.v $(PSRAM_VIDEO_SIM)
	$(IVERILOG) -g2012 -s psram_core_TB -Ppsram_core_TB.SEG_WORDS=$* \
		-o "$@" "$(PSRAM_OUT)/sim/core-272_sim.v" $(filter %.v,$^)

$(PSRAM_OUT)/sim/loader.vvp: $(PSRAM_BENCH)/psram_loader_TB.v rtl/video_source/ppu_psram_loader.v
	@mkdir -p "$(@D)"
	$(IVERILOG) -g2012 -s psram_loader_TB -o "$@" $^
