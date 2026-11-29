`timescale 1ps / 1fs

// Diagnostico de fase, no modelo electrico: registra los instantes de
// transicion, en vez de leer el dato 10 ps despues del flanco de reloj.
module clock_data_phase_TB;
  reg CLK_REF = 0, RESET = 1, ISO = 1, RST_BYTE = 1;
  always #12500 CLK_REF = !CLK_REF;
  wire CLK_BYTE, CLK_HS, LOCK;
  wire DATA0, DATA1, DIRECT_CLK, DELAYED_CLK;
  clock_gen clocks (
      .CLK_REF(CLK_REF), .RESET(RESET), .CLK_BYTE(CLK_BYTE),
      .CLK_HS(CLK_HS), .LOCK_RAW(LOCK)
  );
  hs_serializer d0 (
      .CLK_BYTE(CLK_BYTE), .CLK_HS(CLK_HS), .RST_BYTE(RST_BYTE),
      .ISO(ISO), .SER_MODE(2'b10), .HS_BYTE(8'haa), .HS_D(DATA0)
  );
  hs_serializer d1 (
      .CLK_BYTE(CLK_BYTE), .CLK_HS(CLK_HS), .RST_BYTE(RST_BYTE),
      .ISO(ISO), .SER_MODE(2'b10), .HS_BYTE(8'h55), .HS_D(DATA1)
  );
  clock_ddr direct (
      .CLK_HS(CLK_HS), .ISO(ISO), .CLK_TOGGLE(1'b1), .HS_CLK(DIRECT_CLK)
  );
  clock_ddr #(.USE_IODELAY(1'b1), .STATIC_DELAY_TAPS(32)) delayed (
      .CLK_HS(CLK_HS), .ISO(ISO), .CLK_TOGGLE(1'b1), .HS_CLK(DELAYED_CLK)
  );
`ifdef GOWIN_VENDOR_SIM
  GSR GSR (.GSRI(1'b1));
`endif
  bit measure = 0;
  realtime data0_edges[0:255], data1_edges[0:255];
  realtime direct_edges[0:255], delayed_edges[0:255];
  integer nd0 = 0, nd1 = 0, nc0 = 0, nc1 = 0;

  always @(DATA0) if (measure && nd0 < 256) begin
    data0_edges[nd0] = $realtime; nd0 = nd0 + 1;
  end
  always @(DATA1) if (measure && nd1 < 256) begin
    data1_edges[nd1] = $realtime; nd1 = nd1 + 1;
  end
  always @(DIRECT_CLK) if (measure && nc0 < 256) begin
    direct_edges[nc0] = $realtime; nc0 = nc0 + 1;
  end
  always @(DELAYED_CLK) if (measure && nc1 < 256) begin
    delayed_edges[nc1] = $realtime; nc1 = nc1 + 1;
  end

  task automatic check_phase(input bit delayed_path, input integer lane);
    realtime ce, de, setup_margin, hold_margin, min_setup, min_hold;
    min_setup = 1.0e9;
    min_hold = 1.0e9;
    for (integer c = 2; c < 120; c = c + 1) begin
      ce = delayed_path ? delayed_edges[c] : direct_edges[c];
      setup_margin = 1.0e9;
      hold_margin = 1.0e9;
      for (integer d = 0; d < 128; d = d + 1) begin
        de = lane ? data1_edges[d] : data0_edges[d];
        if (de <= ce && ce - de < setup_margin) setup_margin = ce - de;
        if (de >= ce && de - ce < hold_margin) hold_margin = de - ce;
      end
      if (setup_margin < min_setup) min_setup = setup_margin;
      if (hold_margin < min_hold) min_hold = hold_margin;
    end
    $display("%s D%0d: setup minimo=%0.3f ps, hold minimo=%0.3f ps (modelo)",
             delayed_path ? "DELAY32" : "DIRECTO", lane, min_setup, min_hold);
    if (delayed_path) begin
      if (min_setup < 700 || min_hold < 1300)
        $fatal(1, "El retardo modelado no separa reloj y datos");
    end else if (min_setup != 0 || min_hold != 0)
      $fatal(1, "La hipotesis de coincidencia directa no se reproduce");
  endtask

  initial begin
    #100000 RESET = 0;
    wait (LOCK);
    repeat (4) @(negedge CLK_BYTE);
    #1;
    RST_BYTE = 0;
    ISO = 0;
    #1000000;
    measure = 1;
    #300000;
    measure = 0;
    #1;
    if (nd0 < 128 || nd1 < 128 || nc0 < 128 || nc1 < 128)
      $fatal(1, "No hay suficientes transiciones para medir fase");
    check_phase(0, 0);
    check_phase(0, 1);
    check_phase(1, 0);
    check_phase(1, 1);
    $display("CONFIRMADO EN MODELO: la ruta directa no tiene margen; DELAY32 lo introduce.");
    $display("No certifica los taps ni la fase fisica del panel.");
    $finish;
  end
  initial begin
    if ($test$plusargs("waves")) begin
      $dumpfile("clock_data_phase_TB.fst");
      $dumpvars(1, clock_data_phase_TB);
    end
    #2000000;
    $fatal(1, "Tiempo agotado en diagnostico de fase");
  end
endmodule
