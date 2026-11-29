`timescale 1ns / 1ps

module backlight_control_TB;
  reg CLK_REF = 0, CLK_BYTE = 0;
  reg REF_RUN = 1, BYTE_RUN = 1;
  always #12.5 if (REF_RUN) CLK_REF = !CLK_REF;
  always #9 if (BYTE_RUN) CLK_BYTE = !CLK_BYTE;
  reg GLOBAL_RST_N = 0, RST_BYTE = 1, ISO = 1, INIT_DONE = 0;
  wire RST_SUP, BL_EN, BL_PWM;

  board_control dut (
      .CLK_REF(CLK_REF), .CLK_BYTE(CLK_BYTE), .GLOBAL_RST_N(GLOBAL_RST_N),
      .RST_BYTE(RST_BYTE), .ISO(ISO), .INIT_DONE(INIT_DONE),
      .RST_SUP(RST_SUP), .BL_EN(BL_EN), .BL_PWM(BL_PWM)
  );

  task automatic expect_off;
    if ({BL_EN, BL_PWM} !== 2'b01) $fatal(1, "Backlight no se apagó");
  endtask

  task automatic enable_and_hold;
    INIT_DONE = 1;
    @(posedge BL_EN);
    repeat (16) begin
      #1;
      if ({BL_EN, BL_PWM} !== 2'b10) $fatal(1, "Brillo máximo no sostenido");
      @(negedge CLK_REF);
    end
  endtask

  task automatic restart_without_end;
    INIT_DONE = 0;
    // Reiniciar ambos dominios evita conservar el END de la ejecución previa.
    RST_BYTE = 1;
    REF_RUN = 1;
    BYTE_RUN = 1;
    repeat (8) @(negedge CLK_BYTE);
    #1;
    RST_BYTE = 0;
    ISO = 0;
    repeat (16) begin @(negedge CLK_REF); #1; expect_off(); end
  endtask

  initial begin
    if ($test$plusargs("waves")) begin
      $dumpfile("backlight_control_TB.fst");
      $dumpvars(1, backlight_control_TB, dut);
    end
    #100;
    expect_off();
    GLOBAL_RST_N = 1;
    wait (!RST_SUP);
    restart_without_end();
    enable_and_hold();

    @(negedge CLK_REF); #1;
    REF_RUN = 0;
    BYTE_RUN = 0;
    #3 ISO = 1;
    #1;
    expect_off();
    restart_without_end();
    enable_and_hold();

    @(negedge CLK_BYTE); #1;
    BYTE_RUN = 0;
    #3 RST_BYTE = 1;
    #1;
    expect_off();
    restart_without_end();
    enable_and_hold();

    @(negedge CLK_REF); #1;
    REF_RUN = 0;
    BYTE_RUN = 0;
    #3 GLOBAL_RST_N = 0;
    #1;
    expect_off();
    $display("PASS backlight: EN=1/PWM=0 tras END; corte sin flancos por ISO, RST_BYTE y botón");
    $finish;
  end

  initial begin
    #100_000;
    $fatal(1, "Tiempo agotado");
  end
endmodule
