  // Acelerar solamente las dos esperas largas del prearranque en el TOP.
  // panel_startup_TB mide sus valores reales en dos fases relativas.
  localparam integer STARTUP_INITIAL = 12_000, STARTUP_FINAL = 32;
  defparam board.startup.INITIAL_TICKS = STARTUP_INITIAL;
  defparam board.startup.FINAL_TICKS = STARTUP_FINAL;

  wire [5:0] startup_pads = {CLK_LP, D1_LP, D0_LP};

  always @(INIT_REQ or INIT_READY or INIT_NEXT or INIT_DONE or INIT_DONE_TX or
           board.init_enable or CLK_REQ or HS_REQ or hs_activity or BL_EN or BL_PWM) begin
    #(SETTLE);
    if (board.init_enable === 1'b0 &&
        {INIT_REQ, INIT_READY, INIT_NEXT, INIT_DONE_TX, CLK_REQ, HS_REQ, hs_activity} !== 0)
      $fatal(1, "Actividad antes de conceder INIT");
`ifdef STARTUP_LP_ONLY
    if ({CLK_REQ, HS_REQ, hs_activity, BL_EN, BL_PWM} !== 0)
      $fatal(1, "CLK/HS/backlight activos en LP-only");
`endif
  end

  task automatic startup_span(input [5:0] pn, input integer ticks);
    realtime started;
    started = $realtime;
    if (startup_pads !== pn || board.init_enable !== 0)
      $fatal(1, "Prearranque: %b en pads, se esperaba %b", startup_pads, pn);
    @(startup_pads);
    if ($realtime - started < ticks * BYTE_PERIOD - SETTLE ||
        $realtime - started > ticks * BYTE_PERIOD + SETTLE)
      $fatal(1, "Prearranque: duración incorrecta de %b", pn);
  endtask

  task automatic check_pre_startup(output realtime final_idle_at);
    realtime initial_idle_at, guard_at, pulse_at, recover_at;
    wait (startup_pads === 6'b11_11_11);
    if (STARTUP_CTRL !== 1'b0) $fatal(1, "Pulso de arranque fuera de reposo antes del evento LP");
    initial_idle_at = $realtime;
    @(startup_pads);
    // El rPLL de prueba redondea cada semiflanco HS a 1 fs; acumula 26 ps.
    if ($realtime - initial_idle_at < STARTUP_INITIAL * BYTE_PERIOD - 0.05 ||
        $realtime - initial_idle_at > STARTUP_INITIAL * BYTE_PERIOD + 0.05)
      $fatal(1, "Desde LP11 conducido: %0.3f ns, esperados %0.3f ns",
             $realtime - initial_idle_at, STARTUP_INITIAL * BYTE_PERIOD);
    startup_span(6'b01_01_01, 421);
    if (startup_pads !== 6'b11_11_11) $fatal(1, "Evento previo no terminó en LP11");
    guard_at = $realtime;
    fork
      begin
        @(posedge STARTUP_CTRL);
        pulse_at = $realtime;
        if (pulse_at - guard_at < 20_281 * BYTE_PERIOD + 40 ||
            pulse_at - guard_at > 20_281 * BYTE_PERIOD + 67)
          $fatal(1, "Guarda del prearranque incorrecta");
        @(negedge STARTUP_CTRL);
        recover_at = $realtime;
        if (recover_at - pulse_at != 200_000) $fatal(1, "Pulso interno distinto de 200 µs");
      end
      begin
        @(startup_pads);
        if (startup_pads !== 6'b11_11_10 || STARTUP_CTRL !== 1'b0 ||
            $realtime - recover_at < 200_340 || $realtime - recover_at > 200_365)
          $fatal(1, "Recuperación incorrecta o actividad LP durante el pulso");
      end
    join
    startup_span(6'b11_11_10, 6);
    startup_span(6'b11_11_00, 5);
    startup_span(6'b11_11_01, 6);
    startup_span(6'b11_11_00, 33);
    startup_span(6'b11_11_10, 6);
    if (startup_pads !== 6'b11_11_11) $fatal(1, "Preámbulo sin retorno a LP11");
    final_idle_at = $realtime;
    wait (board.init_enable || startup_pads !== 6'b11_11_11);
    if (board.init_enable !== 1'b1 || startup_pads !== 6'b11_11_11)
      $fatal(1, "Actividad en pads antes de terminar la espera final");
  endtask

  task automatic check_first_escape(input realtime final_idle_at);
    @(startup_pads);
    if (startup_pads !== 6'b11_11_10 ||
        $realtime - final_idle_at < (STARTUP_FINAL + 3) * BYTE_PERIOD - SETTLE ||
        $realtime - final_idle_at > (STARTUP_FINAL + 3) * BYTE_PERIOD + SETTLE)
      $fatal(1, "El primer LPDT no respetó espera y latencia de entrega");
    $display("PASS prearranque desde pads: evento LP, pulso, preámbulo y entrega");
  endtask

`ifdef STARTUP_LP_ONLY
  task automatic abort_startup(input integer phase);
    case (phase)
      0: begin
        @(posedge STARTUP_CTRL);
        #1 REF_ENABLED = 0;
        @(posedge RST_BYTE);
      end
      1: begin
        @(posedge STARTUP_CTRL);
        @(negedge STARTUP_CTRL);
        wait (startup_pads === 6'b11_11_10);
        #1 board.link.clocks.pll.DROP_LOCK = 1;
      end
      2: begin
        @(posedge board.init_enable);
        #1 GLOBAL_RST_N = 0;
      end
    endcase
    #(SETTLE);
    expect_isolated();
    if ({STARTUP_CTRL, board.init_enable, board.pre_lp_active} !== 0)
      $fatal(1, "Permiso o pulso retenido tras cortar fase %0d", phase);
    #500;
    case (phase)
      0: REF_ENABLED = 1;
      1: board.link.clocks.pll.DROP_LOCK = 0;
      2: GLOBAL_RST_N = 1;
    endcase
    wait (LOCK_RAW === 1'b1);
    check_rearm($realtime);
    $display("PASS corte y rearme de PANEL_STARTUP en fase %0d", phase);
  endtask
`endif
