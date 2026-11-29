`timescale 1ns/1ps
module data_timing_control_TB;
  reg CLK_BYTE = 0, RST_BYTE = 1, LOCK_RAW = 1;
  reg HS_REQ = 0, CLK_REQ = 0;
  wire LOCK, READY, ISO, HS_EN, CLK_EN, CLK_TOGGLE;
  wire [1:0] LP_DAT_MODE, LP_CLK_MODE, LP_CLK_PN, SER_MODE;
  always #10 CLK_BYTE = !CLK_BYTE;
  phy_ctrl_gowin #(.T_INIT(4), .DATA_TIMING(1'b1)) dut (
      .CLK_BYTE(CLK_BYTE), .RST_BYTE(RST_BYTE), .LOCK_RAW(LOCK_RAW),
      .HS_REQ(HS_REQ), .CLK_REQ(CLK_REQ), .LOCK(LOCK), .READY(READY), .ISO(ISO),
      .LP_DAT_MODE(LP_DAT_MODE), .LP_CLK_MODE(LP_CLK_MODE), .LP_CLK_PN(LP_CLK_PN),
      .HS_EN(HS_EN), .CLK_EN(CLK_EN), .CLK_TOGGLE(CLK_TOGGLE), .SER_MODE(SER_MODE)
  );
  task automatic reset_control;
    RST_BYTE = 1;
    HS_REQ = 0;
    CLK_REQ = 0;
    repeat (3) @(negedge CLK_BYTE);
    #1 RST_BYTE = 0;
    wait (READY === 1);
    #1;
    if (dut.DAT_LONG !== 0 || !LOCK || ISO)
      $fatal(1, "Rearme sin limpiar clasificación/guardas");
  endtask
  task automatic burst(input bit rgb);
    integer last, off, symbol, hs_drop, clk_drop;
    reg [1:0] expected_mode;
    last = rgb ? 1155 : 33;
    off = rgb ? 1139 : 26;
    symbol = rgb ? 1154 : 32;
    hs_drop = rgb ? 1106 : 17;
    clk_drop = rgb ? 1135 : 22;
    @(posedge CLK_BYTE); #1 CLK_REQ = 1;
    for (integer d = 0; d < 1166; d = d + 1) begin
      @(negedge CLK_BYTE); #1;
      if (d < 6 || d >= symbol) expected_mode = 1;
      else if (d == 6 || d == off + 1) expected_mode = 0;
      else expected_mode = 2;
      if (ISO || !LOCK || {CLK_EN, CLK_TOGGLE} !== 0 || LP_CLK_MODE !== 1 ||
          LP_DAT_MODE !== expected_mode || HS_EN !== (d >= 9 && d < off) ||
          READY !== (d >= last))
        $fatal(1, "Control d%0d RGB=%b: LP_MODE=%b HS=%b READY=%b ISO=%b",
               d, rgb, LP_DAT_MODE, HS_EN, READY, ISO);
      if (d >= 47 && d <= hs_drop && rgb &&
          (dut.DAT_AGE !== 31 || dut.DAT_LONG !== 1))
        $fatal(1, "WORD no satura/clasifica la ráfaga larga");
      if (rgb && d >= 16 && d <= 45 && dut.DAT_LONG !== 0)
        $fatal(1, "La marca larga se adelanto al umbral");
      if (!rgb && dut.DAT_LONG !== 0)
        $fatal(1, "Una corta heredó la clasificación de RGB");
      @(posedge CLK_BYTE); #1;
      if (d == 7) HS_REQ = 1;
      if (d == hs_drop) HS_REQ = 0;
      if (d == clk_drop) CLK_REQ = 0;
    end
    $display("PASS control DATA_TIMING %s: admision, saturacion, cierre y READY", rgb ? "RGB" : "corto");
  endtask
  initial begin
    reset_control();
    burst(1);
    burst(0);
    burst(1);
    reset_control();
    // Petición HS fuera de PREP: debe aislar, no iniciar una ráfaga.
    @(posedge CLK_BYTE); #1 HS_REQ = 1;
    repeat (2) @(posedge CLK_BYTE);
    #1;
    if (!ISO || READY) $fatal(1, "HS fuera de fase no causó aislamiento");
    reset_control();
    @(posedge CLK_BYTE); #1 CLK_REQ = 1;
    repeat (12) @(posedge CLK_BYTE);
    #1;
    if (!ISO || READY) $fatal(1, "Falta de HS en la ventana PREP no causo aislamiento");
    reset_control();
    burst(0);
    $display("PASS control: reset, corta tras larga, umbral y fallos de protocolo");
    $finish;
  end
  initial begin
    #200000;
    $fatal(1, "Timeout control DATA_TIMING");
  end
endmodule
