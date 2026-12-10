`timescale 1ns / 1ps

module sprite_layer_TB;
  reg CLK_BYTE = 0;
  always #5 CLK_BYTE = !CLK_BYTE;
  reg PAT_WR = 0;
  reg [4:0] PAT_ADDR = 0;
  reg [7:0] PAT_DATA = 0;
  reg [6:0] PIX_X, PIX_Y;
  reg signed [7:0] SPR_X, SPR_Y;
  reg SPR_ENABLE;
  reg [1:0] SPR_PATTERN;
  reg [23:0] SPR_COLOR;
  wire SPR_OPAQUE;
  wire [23:0] SPR_RGB;

  sprite_layer dut (
      .CLK_BYTE(CLK_BYTE), .PAT_WR(PAT_WR), .PAT_ADDR(PAT_ADDR), .PAT_DATA(PAT_DATA),
      .PIX_X(PIX_X), .PIX_Y(PIX_Y), .SPR_X(SPR_X), .SPR_Y(SPR_Y),
      .SPR_PATTERN(SPR_PATTERN), .SPR_ENABLE(SPR_ENABLE), .SPR_COLOR(SPR_COLOR),
      .SPR_OPAQUE(SPR_OPAQUE), .SPR_RGB(SPR_RGB)
  );

  `include "sprite_reference.vh"

  task automatic comprobar_raster(input integer origen_x, origen_y, input bit enable,
                                  input [23:0] color, input [1:0] pattern = 0);
    bit opaco;
    begin
      SPR_X = origen_x;
      SPR_Y = origen_y;
      SPR_ENABLE = enable;
      SPR_COLOR = color;
      SPR_PATTERN = pattern;
      for (integer y = 0; y < 120; y = y + 1) begin
        for (integer x = 0; x < 120; x = x + 1) begin
          PIX_X = x;
          PIX_Y = y;
          opaco = sprite_pixel(x, y, {SPR_X, SPR_Y, color, pattern, enable});
          #1;
          if (SPR_OPAQUE !== opaco || SPR_RGB !== color)
            $fatal(1, "píxel (%0d,%0d), origen (%0d,%0d), enable=%b: opacidad %b/%b, RGB %06h/%06h",
                   x, y, origen_x, origen_y, enable, SPR_OPAQUE, opaco, SPR_RGB, color);
        end
      end
    end
  endtask

  initial begin
    if ($test$plusargs("waves")) begin
      $dumpfile("sprite_layer_TB.fst");
      $dumpvars(1, sprite_layer_TB);
    end
    comprobar_raster(17, 13, 1, 24'hff40a0);
    comprobar_raster(17, 13, 0, 24'hff40a0);
    comprobar_raster(17, 13, 1, 24'h000000);
    comprobar_raster(-3, 13, 1, 24'h12ab34);
    comprobar_raster(17, -2, 1, 24'h12ab34);
    comprobar_raster(117, 118, 1, 24'h12ab34);
    comprobar_raster(-128, 13, 1, 24'h12ab34);
    comprobar_raster(17, -128, 1, 24'h12ab34);
    comprobar_raster(127, 127, 1, 24'h12ab34);
    comprobar_raster(-2, -7, 1, 24'h12ab34, 1);
    comprobar_raster(89, 10, 1, 24'hff8800, 2);
    comprobar_raster(89, 10, 1, 24'hff8800, 3);

    // Escritura dinámica de patrón: el productor (scene_commit) presenta PAT_WR
    // tras negedge CLK_BYTE y lo retira en el siguiente negedge; sprite_layer
    // captura en el posedge intermedio (RAM16SDP4 sobre el reloj global).
    @(negedge CLK_BYTE); #1;
    PAT_WR = 1;
    PAT_ADDR = 5'd0;
    PAT_DATA = 8'b1010_0101;
    @(negedge CLK_BYTE); #1;
    PAT_WR = 0;
    SPR_X = 0; SPR_Y = 0; SPR_ENABLE = 1; SPR_PATTERN = 0; SPR_COLOR = 24'h00ff00;
    PIX_Y = 0;
    for (integer x = 0; x < 16; x = x + 1) begin
      PIX_X = x;
      #1;
      if (SPR_OPAQUE !== PAT_DATA[7 - (x >> 1)])
        $fatal(1, "PAT_WR falló en x=%0d: SPR_OPAQUE=%b", x, SPR_OPAQUE);
    end
    $display("PASS sprite_layer: orientación, bordes, huecos, deshabilitado, negro, recortes y PAT_WR");
    $finish;
  end
endmodule
