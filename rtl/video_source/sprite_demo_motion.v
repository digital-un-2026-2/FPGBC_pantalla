module sprite_demo_motion (
    input CLK_BYTE,
    input RST_BYTE,
    input FRAME_ADVANCE,
    input CMD_READY,

    output CMD_VALID,
    output SET_SPRITE,
    output reg COMMIT,
    output [1:0] SPR_ID,
    output signed [7:0] SPR_X, SPR_Y,
    output [23:0] SPR_COLOR,
    output [1:0] SPR_PATTERN,
    output SPR_ENABLE
);
  localparam [5:0] X_FIRST = 6'd12, X_LAST = 6'd48;
  localparam [1:0] MOVE_FRAME = 2'd3;
  reg [5:0] X_POS;
  reg [1:0] FRAME_COUNT;

  // Prepara y solicita un paso durante el cuarto cuadro; se ve al terminarlo.
  assign CMD_VALID = FRAME_COUNT == MOVE_FRAME;
  assign SET_SPRITE = !COMMIT;
  assign SPR_ID = 2'd0;
  assign SPR_X = {2'b00, X_POS};
  assign SPR_Y = 8'sd10;
  assign SPR_COLOR = 24'hff40a0;
  assign SPR_PATTERN = 2'd0;
  assign SPR_ENABLE = 1'b1;

  always @(negedge CLK_BYTE) begin
    if (RST_BYTE) begin
      COMMIT <= 1'b0;
      X_POS <= X_FIRST + 6'd1;
      FRAME_COUNT <= 2'd0;
    end else begin
      if (FRAME_ADVANCE) FRAME_COUNT <= FRAME_COUNT + 2'd1;
      if (CMD_VALID && CMD_READY) begin
        COMMIT <= !COMMIT;
        if (SET_SPRITE) X_POS <= (X_POS == X_LAST) ? X_FIRST : X_POS + 6'd1;
      end
    end
  end
endmodule
