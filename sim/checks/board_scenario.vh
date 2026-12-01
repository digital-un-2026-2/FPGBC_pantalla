  `include "board_startup.vh"

  always @(BL_EN or BL_PWM or INIT_DONE or RST_BYTE) begin
    #(SETTLE);
    if ((RST_BYTE || !INIT_DONE) && {BL_EN, BL_PWM} !== BACKLIGHT_OFF)
      $fatal(1, "Backlight encendido antes de END o durante reset");
    if (BL_PWM !== !BL_EN) $fatal(1, "Pin 47 no conserva su polaridad");
  end

  always @(negedge BL_EN) begin
    #(SETTLE);
    if (INIT_DONE && !board.rst_sup && !RST_BYTE && !board.iso)
      $fatal(1, "EN cayó con el enlace sano entre ráfagas");
  end

  task automatic check_backlight;
    @(posedge BL_EN);
    #(SETTLE);
    if (!INIT_DONE || {BL_EN, BL_PWM} !== 2'b10)
      $fatal(1, "Brillo máximo no habilitado");
    $display("PASS TOP: EN alto y pin 47 bajo sostenido tras END");
  endtask

  `include "frame_target_checks.vh"

  task automatic check_start(input string stage);
    realtime final_idle_at;
    check_pre_startup(final_idle_at);
    fork
      check_init(stage);
      check_first_escape(final_idle_at);
    join
  endtask

  initial begin : scenario
    string init_hex;
    if (!$value$plusargs("init_hex=%s", init_hex)) $fatal(1, "Falta ROM de referencia");
    $readmemh(init_hex, reference_rom);
    if (reference_rom[ROM_WORDS-1] !== ROM_END) $fatal(1, "Falta END en la ROM de referencia");
    if ($test$plusargs("short_waits"))
      $display("Pausas LP acortadas solo en el banco");

    #500 GLOBAL_RST_N = 1;
    #10000;
    expect_isolated();
    if (RESET !== 1'b1) $fatal(1, "La PLL salió de reset sin referencia");
    REF_ENABLED = 1;
    wait (LOCK_RAW === 1'b1);
    check_rearm($realtime);
    check_start("TOP desde el arranque");
    fork
      check_backlight();
      begin
         // La regresión extendida sigue la demo hasta después de salir del cruce.
         if ($test$plusargs("full_frames")) begin
           check_frames();
           check_first_rgb(2, 21 * 6 + 1);
         end else
           check_first_rgb(0, 21 * 6 + 1);
      end
    join
    $display("PASS TOP: trafico desde pads y control de backlight");

    active_payload();
    if (BL_EN !== 1'b1 || READY !== 1'b0)
      $fatal(1, "Backlight no sostenido durante la ráfaga previa al corte");
    stop_clock(0);
    check_start("TOP tras perder CLK_REF");
     check_first_rgb(0, 2);

    active_payload();
    if (BL_EN !== 1'b1) $fatal(1, "No se habilitó tras el nuevo END");
    stop_clock(1);
    check_start("TOP tras perder CLK_BYTE");
     check_first_rgb(0, 2);

    active_payload();
    if (BL_EN !== 1'b1) $fatal(1, "Backlight apagado antes de probar botón");
    REF_ENABLED = 0;
    GLOBAL_RST_N = 0;
    #(SETTLE);
    expect_isolated();
    $display("PASS botón FPGA: corte asíncrono con CLK_REF detenido");
    $finish;
  end

  initial begin
    if ($test$plusargs("waves")) begin
      $dumpfile("fpgbc.fst");
      $dumpvars(1, mipi_tx_TB, board, board.control, board.supervisor, board.link);
      $dumpvars(1, board.startup);
    end
    #900_000_000;
    $fatal(1, "Tiempo agotado en el banco del TOP");
  end
