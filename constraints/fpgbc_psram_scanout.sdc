# Los alias de red cambian al aplanar; anclar al puerto generador.
create_clock -period 25 [get_pins clk40_buf/O]
create_clock -period 18.181818 [get_pins link.clocks.pll/CLKOUTD]
create_clock -period 4.545455 [get_pins link.clocks.pll/CLKOUT]
create_clock -period 9.090909 [get_pins link.forwarded.divider/CLKOUT]
create_clock -period 32.258064 [get_pins supervisor.watchdog_clock/O]
create_clock -period 25 [get_pins mem_pll/CLKOUTD]
create_clock -period 12.5 [get_pins mem_pll/CLKOUT]
