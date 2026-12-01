`timescale 1ns / 1fs

module ppu_framebuffer_video_TB;
  localparam real BYTE_NS = 1000.0 / 55.0;
  localparam [29:0] BASE_WORD = 30'h100f_0000;
  localparam integer C_LINE = 1166, LAST_WRITE = C_LINE - 2;
  reg CLK_SYS = 0, CLK_BYTE = 0;
  always #12.5 CLK_SYS = !CLK_SYS;
  initial begin
    #3.7;
    forever #(BYTE_NS / 2) CLK_BYTE = !CLK_BYTE;
  end

  reg RST_SYS_REQ = 1, RST_BYTE_REQ = 0, INIT_DONE = 0;
  wire RST_SYS, RST_BYTE;
  wire WB_CYC, WB_STB, WB_WE, WB_ACK, WB_ERR;
  wire [29:0] WB_ADR;
  wire [31:0] WB_DAT_W, WB_DAT_R;
  wire [3:0] WB_SEL;
  wire [2:0] WB_CTI;
  wire [1:0] WB_BTE;
  reg BLOCK_ALL = 1, BLOCK_LAST = 1, CHECK_SERVICE = 0, CHECK_DEADLINES = 1;
  reg DELAY_WRAP;
  reg [29:0] BLOCK_ADDR = BASE_WORD + 30'd539;
  reg [10:0] WAIT_FIRST = 0;
  wire HOLD_ACK = BLOCK_ALL || (BLOCK_LAST && WB_ADR == BLOCK_ADDR);
  wire PIX_READY, PIX_VALID;
  wire [15:0] PIX_RGB565;
  wire VID_REQ, VID_LINE_RDY, VID_RD;
  wire [15:0] VID_WORD;
  wire [7:0] HS_BYTE0, HS_BYTE1;

  ppu_framebuffer_reset resets (.*);
  ppu_framebuffer_reader dut (.*);
  ppu_framebuffer_memory mem (.WAIT_MIXED(1'b0), .INJECT_ERR(2'b00), .*);
  ppu_video_source source (.*);
  mipi_tx tx (
      .CLK_BYTE(CLK_BYTE), .RST_BYTE(RST_BYTE),
      .INIT_REQ(1'b0), .INIT_BYTE(8'd0), .INIT_LAST(1'b0),
      .VID_REQ(VID_REQ), .VID_LINE_RDY(VID_LINE_RDY), .VID_WORD(VID_WORD), .VID_RD(VID_RD),
      .READY(1'b1), .LOCK(1'b1), .HS_BYTE0(HS_BYTE0), .HS_BYTE1(HS_BYTE1)
  );

  // Referencia por coordenada física y canal; el test no usa la fase ni el MUX del RTL.
  function automatic [7:0] rgb_byte(input integer y, offset);
    reg [15:0] p;
    integer component;
    p = mem.pixel(360*y + offset/6);
    case (offset % 3)
      0: begin component = int'(p[15:11]); rgb_byte = 8'(component*8 + component/4); end
      1: begin component = int'(p[10:5]); rgb_byte = 8'(component*4 + component/16); end
      2: begin component = int'(p[4:0]); rgb_byte = 8'(component*8 + component/4); end
    endcase
  endfunction

  integer cycles_in_request = 0, tested_lines = 0;
  always @(posedge CLK_SYS) begin
    if (RST_SYS || !WB_CYC) cycles_in_request = 0;
    else begin
      cycles_in_request = cycles_in_request + 1;
      if (CHECK_SERVICE && WB_ACK && WB_CTI == 3'b111 &&
          WB_ADR != BASE_WORD + 30'd719 && (!DELAY_WRAP || WB_ADR != BASE_WORD + 30'd179)) begin
        if (cycles_in_request != 1429)
          $fatal(1, "Servicio de línea: %0d ciclos sys, se esperaban 1429", cycles_in_request);
        tested_lines = tested_lines + 1;
      end
    end
  end

  integer tick = 0, last_start = 0, starts = 0, period = -1, words = 0, pixels = 0;
  real last_start_ns;
  reg active = 0;
  reg [15:0] expected;
  always @(negedge CLK_BYTE) begin
    tick = tick + 1;
    if (RST_BYTE) begin
      starts = 0;
      period = -1;
      active = 0;
      words = 0;
      pixels = 0;
    end else begin
      if (PIX_VALID && PIX_READY) begin
        if (PIX_RGB565 !== mem.pixel(pixels % 129600))
          $fatal(1, "Entrada de la fuente: píxel %0d fuera de orden", pixels);
        if (CHECK_DEADLINES && pixels == 1079 && tick-last_start != LAST_WRITE)
          $fatal(1, "La línea 2 no terminó en el último flanco del plazo");
        if (CHECK_DEADLINES && pixels == 1439 && tick-last_start != LAST_WRITE+1)
          $fatal(1, "La línea 3 no terminó un flanco después del plazo");
        pixels = pixels + 1;
      end
      if (tx.link.BURST_START) begin
        if (words != (active ? 1080 : 0))
          $fatal(1, "La ráfaga previa no tuvo su número de lecturas");
        period = starts % 743;
        active = period >= 8 && period < 728;
        if (tx.link.timing.NEXT_PERIOD !== 10'(period) ||
            {VID_REQ, VID_LINE_RDY} !== 2'b11)
          $fatal(1, "Admisión fuera de orden en periodo %0d", period);
        if (starts > 0) begin
          if (CHECK_DEADLINES && DELAY_WRAP && starts == 728) begin
            if (tick-last_start <= C_LINE)
              $fatal(1, "Admitió la primera corta sin línea 0 lista");
          end else if (tick-last_start != C_LINE + int'(CHECK_DEADLINES && starts == 14))
            $fatal(1, "Cadencia irregular en ráfaga %0d: %0d ciclos", starts, tick-last_start);
        end
        starts = starts + 1;
        last_start = tick;
        last_start_ns = $realtime;
        words = 0;
      end
      if (VID_RD) begin
        if (!active || words >= 1080 || tick-last_start != 56 + words)
          $fatal(1, "Lectura en corta, fuera de tiempo o con hueco");
        expected = {rgb_byte((period-8)/2, 2*words+1), rgb_byte((period-8)/2, 2*words)};
        if (VID_WORD !== expected)
          $fatal(1, "Línea lógica %0d, palabra %0d: %h != %h",
                 (period-8)/2, words, VID_WORD, expected);
        words = words + 1;
        #0.001;
        if ({HS_BYTE1, HS_BYTE0} !== expected)
          $fatal(1, "El enlace no capturó el payload RGB");
      end
    end
  end

  task automatic wait_start(input integer count);
    while (starts < count) begin
      @(negedge CLK_BYTE);
      #0.001;
    end
  endtask

  task automatic finish_line_at(input integer late);
    real sync_sample;
    // El ACK debe caer antes del primer ↑ del sincronizador, y después del anterior.
    // Desde ese ↑: otro ↑ de CDC, ↑ de RAM, ↓ P0 y 359 ↓ adicionales.
    sync_sample = last_start_ns + (LAST_WRITE + late - 361.5) * BYTE_NS;
    wait (WB_CYC && WB_ADR == BLOCK_ADDR);
    @(negedge CLK_SYS);
    while ($realtime + 12.5 <= sync_sample - BYTE_NS) @(negedge CLK_SYS);
    if ($realtime + 12.5 >= sync_sample)
      $fatal(1, "La fase de prueba no alcanza la ventana de ACK: t=%0.3f, ↑byte=%0.3f",
             $realtime + 12.5, sync_sample);
    BLOCK_LAST = 0;
    wait (!WB_CYC);
    #0.001;
  endtask

  task automatic expect_wait(input integer next_period);
    if ({VID_REQ, VID_LINE_RDY, VID_RD, tx.link.BURST_START} !== 4'b0000 ||
        tx.link.timing.NEXT_PERIOD !== 10'(next_period))
      $fatal(1, "Hubo oferta/lectura/avance sin la línea requerida, periodo %0d", next_period);
  endtask

  initial begin
    DELAY_WRAP = !$test$plusargs("wrap_on_time");
    if ($test$plusargs("waves")) begin
      $dumpfile("ppu_framebuffer_video_TB.fst");
      $dumpvars(0, ppu_framebuffer_video_TB);
    end
    #40;
    RST_SYS_REQ = 0;
    wait (!RST_BYTE);
    INIT_DONE = 1;
    // Arranque tardío: la falta de la línea 0 bloquea incluso el primer VSS.
    repeat (80) begin
      @(negedge CLK_BYTE);
      expect_wait(0);
    end
    #0.001;
    BLOCK_ALL = 0;

    wait_start(12); // Segunda copia lógica 1.
    finish_line_at(0);
    BLOCK_ADDR = BASE_WORD + 30'd719;
    BLOCK_LAST = 1;
    wait_start(14); // Segunda copia lógica 2.
    finish_line_at(1);
    WAIT_FIRST = 1249; // 180 ACK + 1249 ciclos de espera.
    CHECK_SERVICE = 1;
    BLOCK_ADDR = BASE_WORD + 30'd179; // Próxima línea 0, al cruzar cuadro.
    BLOCK_LAST = DELAY_WRAP;

    if (DELAY_WRAP) begin
      wait_start(728); // Última copia de la línea 359.
      repeat (C_LINE) @(negedge CLK_BYTE);
      #0.001;
      for (integer i = 0; i < 80; i = i + 1) begin
        expect_wait(728);
        @(negedge CLK_BYTE);
        #0.001;
      end
      if (!WB_CYC || WB_ADR !== BLOCK_ADDR || !mem.PENDING || tested_lines != 356)
        $fatal(1, "No se agotaron los dos bancos con servicio de línea verificado");
      BLOCK_LAST = 0;
    end else begin
      wait_start(729); // Primera corta sin pérdida de cadencia.
      if (tested_lines != 357) $fatal(1, "Falta verificar el servicio de la próxima línea 0");
    end
    wait_start(753); // Las 23 cortas entre cuadros y las dos copias nuevas de la línea 0.
    wait (words == 1080);
    @(posedge CLK_BYTE);

    // Reset desde sys con la fuente y el enlace ya activos: arranque otra vez desde VSS/P0.
    #0.001;
    RST_SYS_REQ = 1;
    INIT_DONE = 0;
    CHECK_DEADLINES = 0;
    CHECK_SERVICE = 0;
    WAIT_FIRST = 0;
    repeat (4) @(negedge CLK_BYTE);
    #0.001;
    RST_SYS_REQ = 0;
    wait (!RST_SYS && !RST_BYTE);
    INIT_DONE = 1;
    wait (mem.BEATS == 540);
    wait (source.FULL == 2'b11 && PIX_VALID && !PIX_READY);
    repeat (8) begin
      @(negedge CLK_BYTE);
      if (WB_CYC || mem.BEATS != 540 || PIX_READY || !PIX_VALID ||
          PIX_RGB565 !== mem.pixel(720))
        $fatal(1, "La tercera línea no quedó retenida con ambos bancos llenos");
    end
    wait_start(9);
    wait (words == 1080);
    @(posedge CLK_BYTE);
    $display("PASS vídeo: último flanco y +1; cruce de cuadro %s, 23 cortas, orden y reset",
             DELAY_WRAP ? "con espera" : "a tiempo");
    $finish;
  end

  initial begin
    #18_000_000;
    $fatal(1, "Tiempo agotado en la integración framebuffer/DSI");
  end
endmodule
