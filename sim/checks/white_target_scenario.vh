`ifdef PANEL_STARTUP
  `include "white_target_startup.vh"
`endif

  always @(BL_EN or BL_PWM or INIT_DONE or RST_BYTE) begin
    #(SETTLE);
    if ((RST_BYTE || !INIT_DONE) && {BL_EN, BL_PWM} !== BACKLIGHT_OFF)
      $fatal(1, "Backlight encendido antes de END o durante reset");
`ifdef BL_FULL_ACTIVE_LOW
    if (BL_PWM !== !BL_EN) $fatal(1, "Pin 47 no conserva la polaridad del ensayo");
`endif
  end

  always @(negedge BL_EN) begin
    #(SETTLE);
    if (INIT_DONE && !board.rst_sup && !RST_BYTE && !board.iso)
      $fatal(1, "EN cayó con el enlace sano entre ráfagas");
  end

  task automatic check_pwm;
`ifdef BL_FULL_ACTIVE_LOW
    @(posedge BL_EN);
    #(SETTLE);
    if (!INIT_DONE || {BL_EN, BL_PWM} !== 2'b10)
      $fatal(1, "Brillo máximo candidato no habilitado");
    $display("PASS TOP: EN alto y pin 47 bajo sostenido tras END");
`else
    realtime enable_time, start_time;
    @(posedge BL_EN);
    enable_time = $realtime;
    if (!INIT_DONE || BL_PWM !== 1'b0) $fatal(1, "Secuencia de habilitación incorrecta");
    @(posedge BL_PWM);
    start_time = $realtime;
    if (start_time - enable_time != 25) $fatal(1, "El PWM no esperó un ciclo tras EN");
    @(negedge BL_PWM);
    if ($realtime - start_time != 500_000) $fatal(1, "Pulso de PWM distinto de 500 µs");
    @(posedge BL_PWM);
    if ($realtime - start_time != 1_000_000) $fatal(1, "PWM distinto de 1 kHz");
    $display("PASS TOP: PWM a 1 kHz, 50 %%");
`endif
  endtask

`ifdef FPGBC_FRAME
  `include "frame_target_checks.vh"
`endif

  task automatic panel_packet(inout integer addr, input integer length,
                              input reg [119:0] bytes, input reg [7:0] delay_ms);
    for (integer n = length - 1; n >= 0; n = n - 1) begin
      reference_rom[addr] = {ROM_BYTE, bytes[8*n +: 8]};
      addr = addr + 1;
    end
    reference_rom[addr] = {ROM_WAIT, delay_ms};
    addr = addr + 1;
  endtask

  // Vectores DCS de referencia: incluyen ECC y, para los largos, CRC.
  task automatic load_panel_reference;
    integer addr;
    addr = 0;
    panel_packet(addr, 4,  32'h05_01_00_10, 20);
    panel_packet(addr, 4,  32'h15_b0_00_3a, 5);
    panel_packet(addr, 12, 96'h39_06_00_30_e4_00_00_00_00_08_87_16, 0);
    panel_packet(addr, 10, 80'h39_04_00_2c_d0_45_45_71_42_9e, 0);
    panel_packet(addr, 4,  32'h15_6f_01_2b, 0);
    panel_packet(addr, 4,  32'h05_11_00_36, 120);
    panel_packet(addr, 10, 80'h39_04_00_2c_d0_52_4a_71_1a_14, 0);
    panel_packet(addr, 15, 120'h39_09_00_30_be_ff_0f_00_18_04_04_00_5d_e7_c4, 0);
    panel_packet(addr, 4,  32'h15_bb_2f_39, 0);
    panel_packet(addr, 4,  32'h15_b0_2f_1a, 20);
    panel_packet(addr, 4,  32'h05_29_00_1c, 120);
    reference_rom[addr] = ROM_END;
  endtask

  always @(D0_LP or D1_LP or INIT_DONE) begin
    #(SETTLE);
    if (WARM_VIDEO && !INIT_DONE &&
        ((D0_LP !== PAD_Z && D0_LP !== 2'b11) || (D1_LP !== PAD_Z && D1_LP !== 2'b11)))
      $fatal(1, "La toma de vídeo en caliente emitió un símbolo LPDT");
  end

  task automatic check_start(input string stage);
`ifdef PANEL_STARTUP
    realtime final_idle_at;
    check_pre_startup(final_idle_at);
    fork
      check_init(stage);
      check_first_escape(final_idle_at);
    join
`else
    realtime ready_at;
    if (!WARM_VIDEO) check_init(stage);
    else begin
      wait (READY === 1'b1);
      ready_at = $realtime;
      fork
        begin
          #((6 * P - 1) * BYTE_PERIOD);
          early_clk_allowed = 1;
          first_clock = 0;
          last_clock = 0;
          track_clock = 1;
        end
        begin
          while (!INIT_DONE) begin
            sample_negedge();
            if (!INIT_DONE) begin
              check_lp_idle_lanes();
              expect_wait_idle();
              expect_d0(2'b11);
            end
          end
        end
      join
      if (!READY || board.seq.ADDR !== 8'd0 ||
          $realtime - ready_at < 6_999_950 || $realtime - ready_at > 7_000_100 ||
          first_clock - ready_at < 6_000_000 || first_clock - ready_at > 6_001_000 ||
          $realtime - last_clock > UI + SETTLE)
        $fatal(1, "Arranque en caliente: WAIT o adelanto de CLK incorrecto");
      early_clk_allowed = 0;
      $display("PASS vídeo en caliente (%s): sin LPDT, 7 ms de espera desde READY", stage);
    end
`endif
  endtask

  initial begin : scenario
    string init_hex;
    integer first_line, second_line;
    if (PANEL_DCS) load_panel_reference();
    else if (!WARM_VIDEO) begin
      if (!$value$plusargs("init_hex=%s", init_hex)) $fatal(1, "Falta ROM de referencia");
      $readmemh(init_hex, reference_rom);
    end
    if (!WARM_VIDEO && $test$plusargs("short_waits"))
      $display("Pausas LP acortadas solo en el banco");

    #500 GLOBAL_RST_N = 1;
    #10000;
    expect_isolated();
    if (RESET !== 1'b1) $fatal(1, "La PLL salió de reset sin referencia");
    REF_ENABLED = 1;
    wait (LOCK_RAW === 1'b1);
    check_rearm($realtime);
`ifdef STARTUP_LP_ONLY
    abort_startup(0);
    abort_startup(1);
    abort_startup(2);
`endif
    check_start("TOP desde el arranque");
`ifdef STARTUP_LP_ONLY
    repeat (64) sample_negedge();
    if (!INIT_DONE || !READY || {D0_LP, D1_LP, CLK_LP} !== 6'b11_11_11)
      $fatal(1, "LP-only no quedó en reposo tras END");
    $display("PASS TOP LP-only: END, reposo LP11 y ningún driver HS o backlight");
`else
    fork
      check_pwm();
      begin
`ifdef FPGBC_FRAME
        if (PANEL && !$test$plusargs("full_frames")) check_first_rgb();
        else check_frames();
`else
        full_line(WHITE, first_line);
        full_line(WHITE, second_line);
        if (second_line - first_line != C_LINE) $fatal(1, "Periodo de línea incorrecto");
`endif
      end
    join
    $display("PASS TOP: trafico desde pads y control de backlight");

`ifdef PANEL_STARTUP
    if (1) begin  // Este perfil prueba siempre el rearme desde HS.
`elsif DATA_ONLY
    if (1) begin  // Barras también debe probar watchdogs y botón.
`else
    if (WHITE || WARM_VIDEO || (PANEL && $test$plusargs("short_waits"))) begin
`endif
      active_payload();
      if (BL_EN !== 1'b1 || READY !== 1'b0)
        $fatal(1, "Backlight no sostenido durante la ráfaga previa al corte");
      stop_clock(0);
      check_start("TOP tras perder CLK_REF");
`ifdef FPGBC_FRAME
      check_first_rgb();
`endif

      active_payload();
      if (BL_EN !== 1'b1) $fatal(1, "No se habilitó tras el nuevo END");
      stop_clock(1);
      check_start("TOP tras perder CLK_BYTE");
`ifdef FPGBC_FRAME
      check_first_rgb();
`else
      full_line(WHITE, first_line);
`endif

      active_payload();
      if (BL_EN !== 1'b1) $fatal(1, "Backlight apagado antes de probar botón");
      REF_ENABLED = 0;
      GLOBAL_RST_N = 0;
      #(SETTLE);
      expect_isolated();
      $display("PASS botón FPGA: corte asíncrono con CLK_REF detenido");
    end
`endif
    $finish;
  end

  initial begin
    if ($test$plusargs("waves")) begin
      $dumpfile("fpgbc_white.fst");
      $dumpvars(1, mipi_tx_TB, board, board.control, board.supervisor, board.link);
`ifdef PANEL_STARTUP
      $dumpvars(1, board.startup);
`endif
    end
    #900_000_000;
    $fatal(1, "Tiempo agotado en el banco del TOP");
  end
