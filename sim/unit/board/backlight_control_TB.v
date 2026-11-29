`timescale 1ns / 1ps

module backlight_control_TB;
  reg CLK_REF = 0, CLK_BYTE = 0;
  reg REF_RUN = 1, BYTE_RUN = 1;
  always #12.5 if (REF_RUN) CLK_REF = !CLK_REF;
  always #9 if (BYTE_RUN) CLK_BYTE = !CLK_BYTE;
  reg GLOBAL_RST_N = 0, RST_BYTE = 1, ISO = 1, INIT_DONE = 0;
  wire RST_SUP, BL_EN, BL_PWM;

  fpgbc_white_control dut (
      .CLK_REF(CLK_REF), .CLK_BYTE(CLK_BYTE), .GLOBAL_RST_N(GLOBAL_RST_N),
      .RST_BYTE(RST_BYTE), .ISO(ISO), .INIT_DONE(INIT_DONE),
      .RST_SUP(RST_SUP), .BL_EN(BL_EN), .BL_PWM(BL_PWM)
  );

  task automatic expect_off;
    if ({BL_EN, BL_PWM} !== 2'b00) $fatal(1, "Backlight no se apago");
  endtask

  task automatic enable_and_hold;
    realtime enable_time, pwm_rise;
    INIT_DONE = 1;
    @(posedge BL_EN);
    enable_time = $realtime;
    if (BL_PWM !== 0) $fatal(1, "PWM no espero a EN");
    @(posedge BL_PWM);
    if ($realtime - enable_time != 25) $fatal(1, "Falta el ciclo de EN a PWM");
    repeat (3) begin
      pwm_rise = $realtime;
      @(negedge BL_PWM);
      if ($realtime - pwm_rise != 500000 || !BL_EN)
        $fatal(1, "PWM no conserva duty de 50 %%");
      @(posedge BL_PWM);
      if ($realtime - pwm_rise != 1000000 || !BL_EN)
        $fatal(1, "PWM no conserva 1 kHz");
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
    #100;
    expect_off();
    GLOBAL_RST_N = 1;
    wait (!RST_SUP);
    restart_without_end();
    enable_and_hold();
    $display("PASS brillo: PWM 1 kHz / 50 %%, solo tras END y un ciclo despues de EN");

    @(negedge CLK_REF); #1;
    REF_RUN = 0;
    BYTE_RUN = 0;
    #3 ISO = 1;
    #1;
    expect_off();
    $display("PASS ISO: corte con ambos relojes detenidos");
    restart_without_end();
    enable_and_hold();

    @(negedge CLK_BYTE); #1;
    BYTE_RUN = 0;
    #3 RST_BYTE = 1;
    #1;
    expect_off();
    $display("PASS RST_BYTE: corte sin flancos de byte");
    restart_without_end();
    enable_and_hold();

    @(negedge CLK_REF); #1;
    REF_RUN = 0;
    BYTE_RUN = 0;
    #3 GLOBAL_RST_N = 0;
    #1;
    expect_off();
    $display("PASS boton: corte sin relojes; sin rearme antes de nuevo END");
    $finish;
  end

  initial begin
    #10_000_000;
    $fatal(1, "Tiempo agotado");
  end
endmodule
