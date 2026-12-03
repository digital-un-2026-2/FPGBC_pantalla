`timescale 1ns / 1ps

module sprite_layer_TB;
  reg [6:0] PIX_X, PIX_Y;
  reg signed [7:0] SPR_X, SPR_Y;
  reg SPR_ENABLE;
  reg [1:0] SPR_PATTERN;
  reg [23:0] SPR_COLOR;
  wire SPR_OPAQUE;
  wire [23:0] SPR_RGB;

  sprite_layer dut (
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
    $display("PASS sprite_layer: orientación, bordes, huecos, deshabilitado, negro y recortes");
    $finish;
  end
endmodule
