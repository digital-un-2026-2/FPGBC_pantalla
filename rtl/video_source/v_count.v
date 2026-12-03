module v_count (
    input CLK_BYTE,
    input RST_BYTE,
    input ADV,

    output reg [1:0] RGB_PHASE,
    output AT_START,
    output LINE_END,
    output reg [6:0] PIX_X,
    output reg [6:0] PIX_Y,
    output [6:0] NEXT_PIX_X,
    output [6:0] NEXT_PIX_Y,
    output PIX_ADV,
    output FRAME_ADVANCE
);
  localparam [10:0] LAST_ADDR = 11'd1079;
  localparam [1:0] LAST_X_PAIR = 2'd2;  // Tres pares de píxeles físicos por X.
  localparam [2:0] LAST_Y_LINE = 3'd5;  // Seis líneas físicas por Y.
  localparam [6:0] LAST_X = 7'd119;
  localparam [6:0] LAST_Y = 7'd119;
  reg [10:0] ADDR;
  reg [1:0] X_PAIR;
  reg [2:0] Y_LINE;
  wire PAIR_END = (RGB_PHASE == 2'd2);
  wire X_END = PAIR_END && (X_PAIR == LAST_X_PAIR);
  wire Y_END = (Y_LINE == LAST_Y_LINE);
  wire X_WRAP = (PIX_X == LAST_X);

  assign AT_START = (ADDR == 11'd0);
  assign LINE_END = (ADDR == LAST_ADDR);
  // Siguiente píxel lógico, disponible durante las nueve palabras del actual.
  assign NEXT_PIX_X = X_WRAP ? 7'd0 : PIX_X + 7'd1;
  assign NEXT_PIX_Y = (X_WRAP && Y_END) ?
                      ((PIX_Y == LAST_Y) ? 7'd0 : PIX_Y + 7'd1) : PIX_Y;
  assign PIX_ADV = ADV && X_END;
  // Pulso de habilitación: la última palabra debe consumirse, incluso si hay pausa.
  assign FRAME_ADVANCE = ADV && LINE_END && Y_END && (PIX_Y == LAST_Y);

  // La posición previa a ↓ identifica la palabra que consume el packer.
  always @(negedge CLK_BYTE) begin
    if (RST_BYTE) begin
      ADDR <= 11'd0;
      RGB_PHASE <= 2'd0;
      X_PAIR <= 2'd0;
      Y_LINE <= 3'd0;
      PIX_X <= 7'd0;
      PIX_Y <= 7'd0;
    end else if (ADV) begin
      ADDR <= LINE_END ? 11'd0 : ADDR + 11'd1;
      RGB_PHASE <= PAIR_END ? 2'd0 : RGB_PHASE + 2'd1;
      if (PAIR_END)
        X_PAIR <= X_END ? 2'd0 : X_PAIR + 2'd1;
      if (X_END) begin
        PIX_X <= NEXT_PIX_X;
        PIX_Y <= NEXT_PIX_Y;
      end

      if (LINE_END)
        Y_LINE <= Y_END ? 3'd0 : Y_LINE + 3'd1;
    end
  end
endmodule
