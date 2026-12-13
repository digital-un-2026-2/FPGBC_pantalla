`timescale 1ns / 1ps

module hud_layer_TB;
  reg CLK_BYTE = 0;
  always #5 CLK_BYTE = !CLK_BYTE;

  reg RST_BYTE = 1;
  reg HUD_WR = 0, HUD_APPLY = 0;
  reg [3:0] HUD_ROW = 0;
  reg [3:0] HUD_COL = 0;
  reg [7:0] HUD_CHAR = 0;
  reg FONT_WR = 0;
  reg [9:0] FONT_ADDR = 0;
  reg [7:0] FONT_DATA = 0;
  reg PIX_ADV = 0;
  reg [6:0] NEXT_PIX_X = 0, NEXT_PIX_Y = 0;
  reg [6:0] PIX_X = 0, PIX_Y = 0;
  wire HUD_OPAQUE;
  wire [23:0] HUD_RGB;
  reg [0:63] MASK;

  hud_layer dut (.*);

  `include "hud_reference.vh"

  task automatic check_pixel(input integer x, y, input bit opaque);
    NEXT_PIX_X = x;
    NEXT_PIX_Y = y;
    PIX_ADV = 1;
    @(negedge CLK_BYTE);
    PIX_X = x;
    PIX_Y = y;
    #1;
    PIX_ADV = 0;
    if ({HUD_OPAQUE, HUD_RGB} !== {opaque, 24'hfff080})
      $fatal(1, "(%0d,%0d) ASCII %h: opacidad %b (esperada %b), RGB=%h",
             x, y, dut.CHAR_CODE, HUD_OPAQUE, opaque, HUD_RGB);
  endtask

  task automatic hud_step(input bit wr, apply, input [3:0] col, input [7:0] code);
    HUD_WR = wr;
    HUD_APPLY = apply;
    HUD_COL = col;
    HUD_CHAR = code;
    @(negedge CLK_BYTE); #1;
    HUD_WR = 0;
    HUD_APPLY = 0;
  endtask

  task automatic check_code(input integer col, input [7:0] code);
    PIX_X = 8 * col;
    #1;
    if (dut.CHAR_CODE !== code)
      $fatal(1, "Columna %0d: ASCII=%h, esperado=%h", col, dut.CHAR_CODE, code);
  endtask

  initial begin
    @(negedge CLK_BYTE); #1;
    RST_BYTE = 0;
    check_pixel(1, 6, 1);  // P: asta a la izquierda y hueco a la derecha.
    check_pixel(6, 6, 0);
    check_pixel(7, 1, 0);  // P, último bit; U, primer bit y primer trazo.
    if (dut.CHAR_CODE !== "P") $fatal(1, "X=7 debe seleccionar P");
    check_pixel(8, 1, 0);
    if (dut.CHAR_CODE !== "U") $fatal(1, "X=8 debe seleccionar U");
    check_pixel(9, 1, 1);
    check_pixel(1, 7, 1);
    check_pixel(1, 8, 0);

    for (integer y = 0; y < 128; y = y + 1)
      for (integer x = 0; x < 128; x = x + 1)
        check_pixel(x, y, hud_pixel(x, y));

    // Columna 14 válida, 15 ignorada. Publicación simultánea en la misma columna.
    hud_step(1, 0, 14, "P");
    check_code(14, " ");
    hud_step(1, 0, 15, "9");
    hud_step(1, 1, 14, "2");
    for (integer col = 0; col < 14; col = col + 1)
      check_code(col, HUD_RESET_TEXT[col*8 +: 8]);
    check_code(14, "P");
    check_code(15, " ");
    hud_step(0, 1, 0, 0);
    check_code(14, "2");

    // El reset tiene prioridad sobre escritura y publicación, y solo actúa en ↓.
    hud_step(1, 0, 14, "3");
    @(negedge CLK_BYTE); #1;
    RST_BYTE = 1;
    HUD_WR = 1;
    HUD_APPLY = 1;
    HUD_COL = 14;
    HUD_CHAR = "4";
    @(posedge CLK_BYTE); #1;
    check_code(14, "2");
    @(negedge CLK_BYTE); #1;
    RST_BYTE = 0;
    HUD_WR = 0;
    HUD_APPLY = 0;
    check_code(14, " ");
    hud_step(0, 1, 0, 0);
    for (integer col = 0; col < 15; col = col + 1)
      check_code(col, HUD_RESET_TEXT[col*8 +: 8]);

    // Recorre la ROM a través de la interfaz de escritura y publicación.
    for (integer code = 0; code < 128; code = code + 1) begin
      hud_step(1, 0, 14, code[7:0]);
      hud_step(0, 1, 0, 0);
      check_code(14, code[7:0]);
      MASK = glyph(code[7:0]);
      for (integer y = 0; y < 8; y = y + 1)
        for (integer x = 0; x < 8; x = x + 1)
          check_pixel(14*8 + x, y, MASK[8 * y + x]);
    end
    hud_step(1, 0, 14, 8'hd0);  // El bit alto no convierte 8'hd0 en "P".
    hud_step(0, 1, 0, 0);
    check_code(14, 8'hd0);
    check_pixel(14*8 + 1, 6, 0);

    // Escritura dinámica de fuente (FONT_WR): carga fila 3 del carácter 'A' (0x41) = 8'b1100_0011.
    FONT_WR = 1;
    FONT_ADDR = {7'h41, 3'd3};
    FONT_DATA = 8'b1100_0011;
    @(negedge CLK_BYTE); #1;
    FONT_WR = 0;
    hud_step(1, 0, 14, "A");
    hud_step(0, 1, 0, 0);
    for (integer x = 0; x < 8; x = x + 1)
      check_pixel(14*8 + x, 3, FONT_DATA[7 - x]);

    // Escritura en filas 1..14 (HUD multifila 15x15).
    HUD_ROW = 4'd3;
    HUD_COL = 4'd5;
    HUD_CHAR = "A";
    HUD_WR = 1;
    @(negedge CLK_BYTE); #1;
    HUD_WR = 0;
    HUD_ROW = 4'd0;
    // Simula la ventana de 9 ciclos de v_count antes de PIX_ADV (1 ciclo basta para TEXT_MEM).
    for (integer x = 0; x < 8; x = x + 1) begin
      NEXT_PIX_X = 5*8 + x;
      NEXT_PIX_Y = 3*8 + 3;
      @(negedge CLK_BYTE); #1;
      check_pixel(5*8 + x, 3*8 + 3, FONT_DATA[7 - x]);
    end
    // Reset vuelve a ocultar filas 1..14 (EXT_HUD_EN = 0).
    RST_BYTE = 1;
    @(negedge CLK_BYTE); #1;
    RST_BYTE = 0;
    NEXT_PIX_X = 5*8 + 0;
    NEXT_PIX_Y = 3*8 + 3;
    @(negedge CLK_BYTE); #1;
    check_pixel(5*8 + 0, 3*8 + 3, 0);

    $display("PASS: HUD 15x15, reset, columna 15, escritura/publicación, 128 ASCII y FONT_WR");
    $finish;
  end
endmodule
