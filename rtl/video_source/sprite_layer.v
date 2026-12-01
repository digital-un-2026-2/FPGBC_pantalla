module sprite_layer (
    input [6:0] PIX_X,
    input [6:0] PIX_Y,
    input signed [7:0] SPR_X,
    input signed [7:0] SPR_Y,
    input SPR_PATTERN,
    input SPR_ENABLE,
    input [23:0] SPR_COLOR,

    output SPR_OPAQUE,
    output [23:0] SPR_RGB
);
  reg [7:0] PATTERN [0:15];
  initial begin
    $readmemh("sprite_pattern.hex", PATTERN, 0, 7);
    $readmemh("sprite_fixed_pattern.hex", PATTERN, 8, 15);
  end

  // El rango completo de la resta es −127…255, incluso fuera del raster visible.
  wire signed [8:0] DX = $signed({2'b00, PIX_X}) - $signed({SPR_X[7], SPR_X});
  wire signed [8:0] DY = $signed({2'b00, PIX_Y}) - $signed({SPR_Y[7], SPR_Y});
  wire COVERED = (DX >= 9'sd0) && (DX < 9'sd8) && (DY >= 9'sd0) && (DY < 9'sd8);
  wire [7:0] ROW = PATTERN[{SPR_PATTERN, DY[2:0]}];

  // Los índices truncados solo cuentan dentro de la caja; el MSB va a la izquierda.
  assign SPR_OPAQUE = SPR_ENABLE && COVERED && ROW[~DX[2:0]];
  assign SPR_RGB = SPR_COLOR;
endmodule
