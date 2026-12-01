# SoC LiteX (gateware/targets/fpgbc_soc.py). Los alias de red cambian al
# aplanar; anclar cada reloj al pin que lo genera.
create_clock -period 25 [get_pins dsi_startup.CLK_REF_IBUF_O/O]
create_clock -period 25 [get_pins sys_pll/CLKOUTD]
create_clock -period 12.5 [get_pins sys_pll/CLKOUT]
create_clock -period 18.181818 [get_pins video_pll/CLKOUTD]
create_clock -period 4.545455 [get_pins video_pll/CLKOUT]
create_clock -period 9.090909 [get_pins dsi_phy.forwarded.divider/CLKOUT]
