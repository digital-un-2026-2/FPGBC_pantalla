module sprite_demo_motion (
    input CLK_BYTE,
    input RST_BYTE,
    input CMD_READY,

    output CMD_VALID,
    output SET_SPRITE,
    output reg COMMIT,
    output SPR_ID,
    output signed [7:0] SPR_X, SPR_Y,
    output [23:0] SPR_COLOR,
    output SPR_PATTERN, SPR_ENABLE
);
  localparam [3:0] FIRST_BLOCK = 4'd2;  // X=17.
  localparam [3:0] SECOND_BLOCK = 4'd3; // X=25, para la primera publicación.
  localparam [3:0] LAST_BLOCK = 4'd13;  // X=105, última caja completa de la secuencia.
  reg [3:0] X_BLOCK;

  // Alterna escritura y solicitud; READY impide preparar otra hasta publicar.
  assign CMD_VALID = 1'b1;
  assign SET_SPRITE = !COMMIT;
  assign SPR_ID = 1'b0;
  assign SPR_X = {1'b0, X_BLOCK, 3'b001};
  assign SPR_Y = 8'sd13;
  assign SPR_COLOR = 24'hff40a0;
  assign SPR_PATTERN = 1'b0;
  assign SPR_ENABLE = 1'b1;

  always @(negedge CLK_BYTE) begin
    if (RST_BYTE) begin
      COMMIT <= 1'b0;
      X_BLOCK <= SECOND_BLOCK;
    end else if (CMD_READY) begin
      COMMIT <= !COMMIT;
      if (SET_SPRITE)
        X_BLOCK <= (X_BLOCK == LAST_BLOCK) ? FIRST_BLOCK : X_BLOCK + 4'd1;
    end
  end
endmodule
