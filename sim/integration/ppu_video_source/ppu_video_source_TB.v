`timescale 1ns / 1fs

module ppu_video_source_TB;
  localparam integer C_LINE = 1166, LAST_WORD_AT = 1135;
  reg CLK_BYTE = 0;
  always #(500.0 / 55.0) CLK_BYTE = !CLK_BYTE;
  reg RST_BYTE = 1, INIT_DONE = 0, PIX_VALID = 0;
  reg [15:0] PIX_RGB565 = 0;
  wire PIX_READY, VID_REQ, VID_LINE_RDY, VID_RD;
  wire [15:0] VID_WORD;
  wire [7:0] HS_BYTE0, HS_BYTE1;
  integer cycle = 0;
  always @(negedge CLK_BYTE) cycle <= cycle + 1;

  ppu_video_source dut (.*);
  mipi_tx tx (
      .CLK_BYTE(CLK_BYTE), .RST_BYTE(RST_BYTE),
      .INIT_REQ(1'b0), .INIT_BYTE(8'd0), .INIT_LAST(1'b0),
      .VID_REQ(VID_REQ), .VID_LINE_RDY(VID_LINE_RDY), .VID_WORD(VID_WORD), .VID_RD(VID_RD),
      .READY(1'b1), .LOCK(1'b1), .HS_BYTE0(HS_BYTE0), .HS_BYTE1(HS_BYTE1)
  );

  function automatic [15:0] pixel(input integer line, x);
    if (x == 0) pixel = line == 0 ? 16'hf800 : 16'h8c47;
    else if (x == 359) pixel = 16'h001f;
    else if (x == 1) pixel = 16'hffff;
    else if (x == 2) pixel = 16'h0000;
    else if (x == 3) pixel = 16'h07e0;
    else pixel = 16'(1831 * x + 3167 * line);
  endfunction

  // Referencia por coordenada física y componente, sin fases del RTL.
  function automatic [7:0] rgb_byte(input integer line, offset);
    reg [15:0] p;
    integer component;
    p = pixel(line, offset / 6);
    case (offset % 3)
      0: begin component = p[15:11]; rgb_byte = 8'(component * 8 + component / 4); end
      1: begin component = p[10:5]; rgb_byte = 8'(component * 4 + component / 16); end
      2: begin component = p[4:0]; rgb_byte = 8'(component * 8 + component / 4); end
    endcase
  endfunction

  task automatic send_pixel(input integer line, x);
    @(posedge CLK_BYTE);
    PIX_RGB565 = pixel(line, x);
    PIX_VALID = 1;
    @(negedge CLK_BYTE);
    while (!PIX_READY) @(negedge CLK_BYTE);
    #1;
    PIX_VALID = 0;
  endtask

  task automatic send_partial(input integer line);
    for (integer x = 0; x < 359; x = x + 1) send_pixel(line, x);
  endtask

  task automatic expect_idle(input integer next_period, cycles);
    repeat (cycles) begin
      @(negedge CLK_BYTE);
      if (tx.link.timing.NEXT_PERIOD !== 10'(next_period) ||
          {VID_REQ, VID_LINE_RDY, VID_RD, tx.link.BURST_START} !== 4'b0000)
        $fatal(1, "Avance u oferta sin línea completa: periodo %0d", next_period);
      #1;
    end
  endtask

  task automatic wait_start(input integer period, output integer start);
    @(negedge CLK_BYTE);
    while (!tx.link.BURST_START) @(negedge CLK_BYTE);
    if (tx.link.timing.NEXT_PERIOD !== 10'(period) || {VID_REQ, VID_LINE_RDY} !== 2'b11)
      $fatal(1, "Admisión incorrecta: esperaba periodo %0d", period);
    start = cycle + 1;
    #1;
  endtask

  task automatic take_payload(input integer line, start);
    reg [15:0] expected;
    for (integer w = 0; w < 1080; w = w + 1) begin
      @(negedge CLK_BYTE);
      if (w == 0) while (!VID_RD) @(negedge CLK_BYTE);
      expected = {rgb_byte(line, 2*w+1), rgb_byte(line, 2*w)};
      if (cycle + 1 != start + 56 + w || !VID_RD || VID_WORD !== expected)
        $fatal(1, "Línea %0d palabra %0d: VID_RD=%b, VID_WORD=%h esperado %h",
               line, w, VID_RD, VID_WORD, expected);
      if ({VID_REQ, VID_LINE_RDY} !== {2{w == 0}})
        $fatal(1, "Oferta incorrecta dentro del payload");
      #1;
      if ({HS_BYTE1, HS_BYTE0} !== expected) $fatal(1, "PHY_IF no capturó la palabra previa");
    end
    if (VID_RD) $fatal(1, "Payload de más de 1080 palabras");
  endtask

  task automatic restart;
    @(posedge CLK_BYTE);
    #1;
    RST_BYTE = 1;
    INIT_DONE = 0;
    PIX_VALID = 0;
    repeat (2) @(negedge CLK_BYTE);
    #1;
    if ({dut.FULL, dut.HEAD_VALID, dut.SECOND_COPY, dut.WR_BANK, dut.RD_BANK,
         dut.WR_IDX, dut.PIX_IDX, dut.RGB_PHASE} !== 26'd0 ||
        {PIX_READY, VID_REQ, VID_LINE_RDY, VID_RD, VID_WORD} !== 20'd0)
      $fatal(1, "Reset no invalidó la línea y la transferencia");
    RST_BYTE = 0;
    INIT_DONE = 1;
  endtask

  task automatic first_active(output integer start);
    integer previous;
    previous = -1;
    for (integer p = 0; p <= 8; p = p + 1) begin
      wait_start(p, start);
      if (previous >= 0 && start - previous != C_LINE) $fatal(1, "Periodo de blanking");
      previous = start;
    end
  endtask

  // Comprueba toda la ráfaga corta, no sólo sus flancos de admisión.
  always @(negedge CLK_BYTE) begin
    if (!RST_BYTE && VID_RD && tx.BURST_KIND != 2'b10)
      $fatal(1, "El TX leyó píxeles en blanking");
  end

  always @(posedge CLK_BYTE) begin
    if (!RST_BYTE && dut.lines.WR_PENDING && dut.RAM_RD_EN &&
        dut.lines.WR_ADDR_Q == dut.RD_ADDR)
      $fatal(1, "Colisión en la BSRAM");
  end

  integer start, previous;
  initial begin
    if ($test$plusargs("waves")) begin
      $dumpfile("ppu_video_source_TB.fst");
      $dumpvars(0, ppu_video_source_TB);
    end
    restart();
    send_partial(4);
    expect_idle(0, 8);
    restart();
    send_partial(0);
    expect_idle(0, 8);
    send_pixel(0, 359);
    if (VID_REQ) $fatal(1, "Oferta sin precarga");
    first_active(start);

    // B llena su banco en el mismo flanco en que A libera el otro.
    fork
      begin
        send_partial(1);
        while (cycle < start + C_LINE + LAST_WORD_AT - 1) begin
          @(negedge CLK_BYTE); #1;
        end
        send_pixel(1, 359);
      end
      begin
        take_payload(0, start);
        if (!VID_REQ || VID_WORD !== 16'h00ff || !dut.SECOND_COPY)
          $fatal(1, "La segunda copia no conserva A");
        wait_start(9, previous);
        if (previous - start != C_LINE) $fatal(1, "Separación de las copias");
        take_payload(0, previous);
      end
    join
    if (dut.FULL !== 2'b10 || !PIX_READY) $fatal(1, "Llenado y liberación simultáneos");
    wait_start(10, start);
    if (start - previous != C_LINE) $fatal(1, "Cambio de banco tardío");

    // C pierde por un ciclo el plazo de admisión nominal.
    fork
      begin
        send_partial(2);
        while (cycle < start + C_LINE + LAST_WORD_AT + 29) begin
          @(negedge CLK_BYTE); #1;
        end
        send_pixel(2, 359);
      end
      begin
        take_payload(1, start);
        wait_start(11, previous);
        take_payload(1, previous);
        expect_idle(12, 29);
      end
    join
    wait_start(12, start);
    if (start - previous != C_LINE + 1) $fatal(1, "Demora no se limitó al intervalo");

    // D presenta su último píxel en el último flanco que cumple el plazo.
    fork
      begin
        send_partial(3);
        while (cycle < start + C_LINE + LAST_WORD_AT + 28) begin
          @(negedge CLK_BYTE); #1;
        end
        send_pixel(3, 359);
      end
      begin
        take_payload(2, start);
        wait_start(13, previous);
        take_payload(2, previous);
      end
    join
    wait_start(14, start);
    if (start - previous != C_LINE) $fatal(1, "No se aceptó el último flanco del plazo");
    wait (VID_RD);
    repeat (6) @(negedge CLK_BYTE);
    restart(); // En mitad de la primera copia.

    send_partial(0);
    send_pixel(0, 359);
    wait_start(0, start);
    restart(); // En blanking, con la oferta ya publicada.
    send_partial(0);
    send_pixel(0, 359);
    fork
      first_active(start);
      begin
        send_partial(1);
        send_pixel(1, 359);
        @(posedge CLK_BYTE);
        PIX_RGB565 = pixel(2, 0);
        PIX_VALID = 1;
        repeat (8) begin
          @(negedge CLK_BYTE);
          if ({PIX_READY, dut.ACCEPT, dut.WR_IDX} !== 11'd0)
            $fatal(1, "El productor en espera sobrescribió un banco lleno");
        end
        // El píxel pendiente debe permanecer ofrecido hasta reset.
      end
    join
    take_payload(0, start);
    wait_start(9, start);
    wait (VID_RD);
    repeat (6) @(negedge CLK_BYTE);
    restart(); // En mitad de la segunda copia.
    expect_idle(0, 8);
    $display("PASS PPU: RGB565, 2x2, bancos, plazo exacto/tardío, blanking y reset");
    $finish;
  end

  initial begin
    #2_000_000;
    $fatal(1, "Tiempo agotado en el banco PPU");
  end
endmodule
