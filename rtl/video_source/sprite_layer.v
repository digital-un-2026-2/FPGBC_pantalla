module sprite_layer (
    input CLK_BYTE,
    input PAT_WR,
    input [4:0] PAT_ADDR,
    input [7:0] PAT_DATA,
    input [6:0] PIX_X,
    input [6:0] PIX_Y,
    input signed [7:0] SPR_X,
    input signed [7:0] SPR_Y,
    input [1:0] SPR_PATTERN,
    input SPR_ENABLE,
    input [23:0] SPR_COLOR,

    output SPR_OPAQUE,
    output [23:0] SPR_RGB
);
  reg [7:0] PATTERN[0:23];
  initial begin
    $readmemh("sprite_pattern.hex", PATTERN, 0, 7);
    $readmemh("sprite_fixed_pattern.hex", PATTERN, 8, 15);
    $readmemh("sprite_cannon.hex", PATTERN, 16, 23);
  end

  // RAM16SDP4 de Gowin es de flanco de subida; muestrear en posedge CLK_BYTE usa
  // el reloj global directamente (sin LUT inversor) con ~9 ns de setup y hold
  // frente a PAT_WR/PAT_ADDR/PAT_DATA generados en negedge CLK_BYTE.
  always @(posedge CLK_BYTE) begin
    if (PAT_WR && (PAT_ADDR < 5'd24)) PATTERN[PAT_ADDR] <= PAT_DATA;
  end
  // El rango completo de la resta es −127…255, incluso fuera del raster visible.
  wire signed [8:0] DX = $signed({2'b00, PIX_X}) - $signed({SPR_X[7], SPR_X});
  wire signed [8:0] DY = $signed({2'b00, PIX_Y}) - $signed({SPR_Y[7], SPR_Y});
  wire COVERED = (DX >= 9'sd0) && (DX < 9'sd16) && (DY >= 9'sd0) && (DY < 9'sd16);
  wire [7:0] ROW = PATTERN[{SPR_PATTERN, DY[3:1]}];

  // Se duplica cada punto en X e Y; el MSB va a la izquierda.
  assign SPR_OPAQUE = SPR_ENABLE && COVERED && SPR_PATTERN != 2'd3 && ROW[~DX[3:1]];
  assign SPR_RGB = SPR_COLOR;
endmodule
