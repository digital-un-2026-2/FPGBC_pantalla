`timescale 1ns / 1fs

module panel_startup_TB;
  localparam realtime BYTE_NS = 1000.0 / 55.0;
  reg CLK_BYTE = 0, CLK_REF = 0;
  reg CUT = 0, LP_DRIVEN = 0, READY = 0, LOCK = 0, REF_RUNNING = 1;
  wire [5:0] PRE_LP_PN;
  wire PRE_LP_ACTIVE, INIT_ENABLE, PANEL_CTRL;
  reg [5:0] LP_PADS = 6'b11_11_11;
  integer ref_phase, pulses = 0;

  panel_startup dut (
      .CLK_REF(CLK_REF), .CLK_BYTE(CLK_BYTE), .CUT(CUT),
      .LP_DRIVEN(LP_DRIVEN), .READY(READY), .LOCK(LOCK),
      .PRE_LP_PN(PRE_LP_PN), .PRE_LP_ACTIVE(PRE_LP_ACTIVE),
      .INIT_ENABLE(INIT_ENABLE), .PANEL_CTRL(PANEL_CTRL)
  );
  always #(BYTE_NS / 2) CLK_BYTE = !CLK_BYTE;
  initial begin
    if (!$value$plusargs("ref_phase_ns=%d", ref_phase)) ref_phase = 0;
    #(ref_phase);
    forever #12.5 if (REF_RUNNING) CLK_REF = !CLK_REF;
  end
  always @(negedge CLK_BYTE) LP_PADS <= PRE_LP_ACTIVE ? PRE_LP_PN : 6'b11_11_11;
  always @(posedge PANEL_CTRL) pulses = pulses + 1;

  task automatic expect_lp(input [5:0] pn, input integer ticks);
    realtime started;
    started = $realtime;
    if (LP_PADS !== pn || !PRE_LP_ACTIVE || INIT_ENABLE)
      $fatal(1, "Símbolo LP o dueño incorrecto: %b, esperado %b", LP_PADS, pn);
    @(LP_PADS);
    if ($realtime - started < ticks * BYTE_NS - 0.001 ||
        $realtime - started > ticks * BYTE_NS + 0.001)
      $fatal(1, "Símbolo %b duró %0.3f ns en vez de %0d ciclos", pn, $realtime - started, ticks);
  endtask

  initial begin : test
    realtime started, guard_at, rise_at, fall_at, final_idle_at;
    realtime initial_ns, final_ns;
    #1 CUT = 1;
    #100 CUT = 0;
    repeat (10) @(negedge CLK_BYTE);
    if (PANEL_CTRL !== 0 || INIT_ENABLE !== 0 || LP_PADS !== 6'b11_11_11)
      $fatal(1, "El arranque no esperó LP11 conducido");

    #0.01;
    LP_DRIVEN = 1;
    LOCK = 1;
    started = $realtime;
    initial_ns = 15_474_682 * BYTE_NS;
    if (ref_phase != 0) begin
      // En la segunda ejecución, retener READY más allá de la espera inicial.
      #(initial_ns + 100);
      if (LP_PADS !== 6'b11_11_11 || PANEL_CTRL !== 0 || INIT_ENABLE !== 0)
        $fatal(1, "El evento LP no esperó READY");
      started = $realtime;
      initial_ns = 0;
    end
    READY = 1;
    @(LP_PADS);
    if (ref_phase == 0 && ($realtime - started < initial_ns - 4 ||
                           $realtime - started > initial_ns + 4))
      $fatal(1, "Espera inicial incorrecta desde LP11: %0.3f ns", $realtime - started);
    if (ref_phase != 0 && $realtime - started > 1.5 * BYTE_NS)
      $fatal(1, "Inicio incorrecto tras LP11 y READY");
    expect_lp(6'b01_01_01, 421);
    if (LP_PADS !== 6'b11_11_11) $fatal(1, "Falta LP11 tras evento previo");
    guard_at = $realtime;
    @(posedge PANEL_CTRL);
    rise_at = $realtime;
    if (rise_at - guard_at < 20_281 * BYTE_NS + 40 ||
        rise_at - guard_at > 20_281 * BYTE_NS + 67)
      $fatal(1, "Guarda o CDC antes del pulso incorrecto");
    @(negedge PANEL_CTRL);
    fall_at = $realtime;
    if (fall_at - rise_at != 200_000) $fatal(1, "PANEL_CTRL no duró 8000 ciclos");

    @(LP_PADS);
    if ($realtime - fall_at < 200_340 || $realtime - fall_at > 200_365)
      $fatal(1, "Recuperación o CDC antes del preámbulo incorrecto");
    expect_lp(6'b11_11_10, 6);
    expect_lp(6'b11_11_00, 5);
    expect_lp(6'b11_11_01, 6);
    expect_lp(6'b11_11_00, 33);
    expect_lp(6'b11_11_10, 6);
    if (LP_PADS !== 6'b11_11_11) $fatal(1, "El preámbulo no cerró en LP11");
    final_idle_at = $realtime;
    @(posedge INIT_ENABLE);
    final_ns = 5_500_000 * BYTE_NS;
    if ($realtime - final_idle_at < final_ns - 4 || $realtime - final_idle_at > final_ns + 4)
      $fatal(1, "Espera final incorrecta: %0.3f ns", $realtime - final_idle_at);
    repeat (8) @(negedge CLK_BYTE);
    if (pulses != 1 || PANEL_CTRL !== 0 || PRE_LP_ACTIVE !== 0 || INIT_ENABLE !== 1)
      $fatal(1, "La entrega no se mantuvo");
    // El corte cancela la sesión aunque CLK_REF esté detenido.
    REF_RUNNING = 0;
    #1 CUT = 1;
    #0.01;
    if ({PANEL_CTRL, PRE_LP_ACTIVE, INIT_ENABLE} !== 0)
      $fatal(1, "Corte dependiente de CLK_REF");
    $display("PASS PANEL_STARTUP a escala real: flancos LP, CDC, 8000 ciclos y 100 ms (fase ref %0d ns)", ref_phase);
    $finish;
  end

  initial begin
    if ($test$plusargs("waves")) begin
      $dumpfile("panel_startup_TB.fst");
      $dumpvars(0, PRE_LP_ACTIVE, LP_PADS, INIT_ENABLE, PANEL_CTRL, CUT, LP_DRIVEN, READY, LOCK);
    end
    #385_000_000;
    $fatal(1, "Timeout en PANEL_STARTUP");
  end
endmodule
