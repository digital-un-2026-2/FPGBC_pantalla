`timescale 1ns / 1ps

module sprite_layer_TB;
  localparam [0:63] MASK0 = 64'hc180b8a4a4b880fe, MASK1 = 64'ha042241818244281;
  reg [6:0] PIX_X, PIX_Y;
  reg signed [7:0] SPR_X, SPR_Y;
  reg SPR_ENABLE;
  reg SPR_PATTERN;
  reg [23:0] SPR_COLOR;
  wire SPR_OPAQUE;
  wire [23:0] SPR_RGB;

  sprite_layer dut (
      .PIX_X(PIX_X), .PIX_Y(PIX_Y), .SPR_X(SPR_X), .SPR_Y(SPR_Y),
      .SPR_PATTERN(SPR_PATTERN), .SPR_ENABLE(SPR_ENABLE), .SPR_COLOR(SPR_COLOR),
      .SPR_OPAQUE(SPR_OPAQUE), .SPR_RGB(SPR_RGB)
  );

  task automatic comprobar_raster(input integer origen_x, origen_y, input bit enable,
                                  input [23:0] color, input bit pattern = 0);
    bit opaco;
    reg [0:63] mask;
    begin
      SPR_X = origen_x;
      SPR_Y = origen_y;
      SPR_ENABLE = enable;
      SPR_COLOR = color;
      SPR_PATTERN = pattern;
      mask = pattern ? MASK1 : MASK0;
      for (integer y = 0; y < 120; y = y + 1) begin
        for (integer x = 0; x < 120; x = x + 1) begin
          PIX_X = x;
          PIX_Y = y;
          opaco = 0;
          if (enable && x >= origen_x && x < origen_x + 8 && y >= origen_y && y < origen_y + 8)
            opaco = mask[8 * (y - origen_y) + (x - origen_x)];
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
    $display("PASS sprite_layer: orientación, bordes, huecos, deshabilitado, negro y recortes");
    $finish;
  end
endmodule
