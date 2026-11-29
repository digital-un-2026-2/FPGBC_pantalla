`timescale 1ns / 1fs

module ppu_framebuffer_reader_TB;
  // Además de probar la base por defecto en la integración, probar una base no trivial.
  localparam [31:0] FB_BASE = 32'h4012_3454;
  reg CLK_SYS = 0, CLK_BYTE = 0;
  reg RUN_SYS = 1, RUN_BYTE = 1;
  real byte_phase_ns;
  always #12.5 if (RUN_SYS) CLK_SYS = !CLK_SYS;
  initial begin
    if (!$value$plusargs("byte_phase_ns=%f", byte_phase_ns)) byte_phase_ns = 3.7;
    #(byte_phase_ns);
    forever #(500.0 / 55.0) if (RUN_BYTE) CLK_BYTE = !CLK_BYTE;
  end

  reg RST_SYS_REQ = 1, RST_BYTE_REQ = 0;
  wire RST_SYS, RST_BYTE;
  wire WB_CYC, WB_STB, WB_WE, WB_ERR, MODEL_ACK;
  wire [29:0] WB_ADR;
  wire [31:0] WB_DAT_W, WB_DAT_R;
  wire [3:0] WB_SEL;
  wire [2:0] WB_CTI;
  wire [1:0] WB_BTE;
  reg STALE_ACK = 0;
  wire WB_ACK = MODEL_ACK || STALE_ACK;
  reg HOLD_ACK = 0, WAIT_MIXED = 0;
  reg [10:0] WAIT_FIRST = 0;
  reg [1:0] INJECT_ERR = 0;
  wire PIX_VALID;
  wire [15:0] PIX_RGB565;
  reg PIX_READY = 0;

  ppu_framebuffer_reset resets (.*);
  ppu_framebuffer_reader #(.FB_BASE(FB_BASE)) dut (.*);
  ppu_framebuffer_memory #(.FB_BASE(FB_BASE)) mem (.WB_ACK(MODEL_ACK), .*);

  integer accepted = 0, written = 0, publications = 0;
  reg waiting = 0;
  reg [15:0] held;
  always @(negedge CLK_BYTE) begin
    if (RST_BYTE) begin
      accepted = 0;
      waiting = 0;
      if ({PIX_VALID, PIX_RGB565, dut.RAM_RD_EN} !== 18'd0)
        $fatal(1, "Reset byte no enmascaró salida/lectura");
    end else begin
      if (waiting && (!PIX_VALID || PIX_RGB565 !== held))
        $fatal(1, "Cambió el píxel %0d bajo backpressure", accepted);
      if (PIX_VALID && PIX_READY) begin
        if (PIX_RGB565 !== mem.pixel(accepted % 129600))
          $fatal(1, "Píxel %0d: %h, esperado %h", accepted, PIX_RGB565,
                 mem.pixel(accepted % 129600));
        accepted = accepted + 1;
      end
      waiting = PIX_VALID && !PIX_READY;
      held = PIX_RGB565;
    end
  end

  always @(posedge CLK_SYS) begin
    if (RST_SYS) begin
      written = 0;
      publications = 0;
      if ({WB_CYC, WB_STB, dut.RAM_WR_EN} !== 3'b000)
        $fatal(1, "Reset sys dejó una solicitud o escritura activa");
    end else begin
      if (dut.RAM_WR_EN && dut.RAM_RD_EN)
        $fatal(1, "La RAM estuvo disponible para ambos puertos al escribir");
      if (dut.RAM_WR_EN !== (WB_CYC && WB_STB && WB_ACK && !WB_ERR))
        $fatal(1, "Escritura sin terminación válida");
      if (dut.PUBLISH !== (dut.RAM_WR_EN && written % 180 == 179))
        $fatal(1, "Publicación prematura o ausente");
      if (dut.RAM_WR_EN) written = written + 1;
      if (dut.PUBLISH) publications = publications + 1;
      if (written > (accepted / 360 + 1)*180)
        $fatal(1, "Se excedió la capacidad de la RAM al adelantar una lectura");
    end
  end

  task automatic after_accept(input integer count);
    while (accepted < count) begin
      @(negedge CLK_BYTE);
      #0.001;
    end
  endtask

  task automatic reset_epoch(input bit from_byte);
    if (from_byte) RST_BYTE_REQ = 1;
    else RST_SYS_REQ = 1;
    #0.001;
    if ({RST_SYS, RST_BYTE, WB_CYC, WB_STB, PIX_VALID} !== 5'b11000)
      $fatal(1, "Petición unilateral no alcanzó ambos dominios");
    repeat (3) @(negedge CLK_SYS);
    #0.001;
    RST_SYS_REQ = 0;
    RST_BYTE_REQ = 0;
    wait (!RST_SYS && !RST_BYTE);
    #0.001;
    if (accepted != 0 || written != 0 || publications != 0 || mem.PENDING ||
        WB_ADR !== FB_BASE[31:2])
      $fatal(1, "Reset no descartó la época anterior");
  endtask

  integer target;
  initial begin
    if ($test$plusargs("waves")) begin
      $dumpfile("ppu_framebuffer_reader_TB.fst");
      $dumpvars(0, ppu_framebuffer_reader_TB);
    end
    // Reset desde byte cuando el modelo ya retiene una lectura sin responder.
    #2;
    reset_epoch(0);
    wait (mem.BEATS == 37);
    @(negedge CLK_SYS);
    HOLD_ACK = 1;
    wait (mem.PENDING);
    #0.001;
    reset_epoch(1);

    // Una respuesta en el flanco reseteado no se convierte en escritura.
    wait (mem.PENDING);
    @(negedge CLK_SYS);
    STALE_ACK = 1;
    reset_epoch(0);
    STALE_ACK = 0;
    HOLD_ACK = 0;
    WAIT_MIXED = 1;
    WAIT_FIRST = 7;

    // Bajo, alto y P359 en espera: nunca se devuelve el espacio antes del último píxel.
    wait (PIX_VALID);
    repeat (6) @(posedge CLK_BYTE);
    if (accepted != 0 || publications != 1 || PIX_RGB565 !== 16'hf800)
      $fatal(1, "P0 no fue retenido sin READY");
    PIX_READY = 1;
    after_accept(1);
    PIX_READY = 0;
    repeat (6) @(posedge CLK_BYTE);
    if (accepted != 1 || publications != 1 || PIX_RGB565 !== 16'h001f)
      $fatal(1, "P1 no fue retenido sin READY");
    PIX_READY = 1;
    after_accept(359);
    PIX_READY = 0;
    repeat (8) @(posedge CLK_BYTE);
    if (written != 180 || WB_CYC || accepted != 359 || !PIX_VALID)
      $fatal(1, "Se ejecutó la siguiente lectura con P359 retenido");
    PIX_READY = 1;
    after_accept(360);

    // Un reset con línea publicada y mitad alta retenida cambia de época.
    after_accept(361);
    PIX_READY = 0;
    reset_epoch(0);

    // ERR sólo y ERR+ACK sobre el último beat: 179 escrituras, ninguna publicación.
    for (integer i = 1; i <= 2; i = i + 1) begin
      wait (WB_CYC && WB_CTI == 3'b111);
      INJECT_ERR = 2'(i);
      wait (!WB_CYC);
      repeat (5) @(negedge CLK_SYS);
      if (written != 179 || PIX_VALID || publications != 0 || WB_CYC)
        $fatal(1, "ERR no descartó la línea incompleta");
      INJECT_ERR = 0;
      reset_epoch(0);
    end

    // sys puede publicar mientras byte está detenido, incluso con FREE_TGL previo a 1.
    PIX_READY = 1;
    after_accept(360);
    PIX_READY = 0;
    @(negedge CLK_BYTE);
    #0.001;
    RUN_BYTE = 0;
    RST_BYTE_REQ = 1;
    repeat (3) @(negedge CLK_SYS);
    RST_BYTE_REQ = 0;
    wait (publications == 1);
    #0.001;
    if (!RST_BYTE || RST_SYS || WB_CYC || PIX_VALID)
      $fatal(1, "El búfer publicado no esperó al dominio byte");
    RUN_BYTE = 1;
    wait (!RST_BYTE);
    PIX_READY = 1;
    after_accept(360);

    // Caso inverso: byte sale de reset antes y espera sin mostrar datos viejos.
    @(negedge CLK_SYS);
    #0.001;
    RUN_SYS = 0;
    RST_SYS_REQ = 1;
    repeat (3) @(negedge CLK_BYTE);
    RST_SYS_REQ = 0;
    wait (!RST_BYTE);
    repeat (5) @(negedge CLK_BYTE);
    if (!RST_SYS || PIX_VALID || WB_CYC) $fatal(1, "Salida sin reset sys liberado");
    RUN_SYS = 1;

    // Un cuadro completo y el siguiente P0/P1; huecos tanto en memoria como en READY.
    for (integer y = 0; y < 360; y = y + 1) begin
      target = y*360 + 127;
      after_accept(target);
      PIX_READY = 0;
      repeat (y % 5 + 1) @(posedge CLK_BYTE);
      PIX_READY = 1;
      after_accept((y+1)*360);
    end
    after_accept(129602);
    if (written != 64980 || publications != 361)
      $fatal(1, "No se completó la vuelta de cuadro");
    $display("PASS lector: 64 800 beats, 129 600 píxeles y vuelta; esperas, READY, ERR y reset bilateral");
    $finish;
  end

  initial begin
    #6_000_000;
    $fatal(1, "Tiempo agotado en banco del lector");
  end
endmodule
