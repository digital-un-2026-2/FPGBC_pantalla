module hud_layer (
    input CLK_BYTE,
    input RST_BYTE,
    input HUD_WR,
    input [3:0] HUD_COL,
    input [7:0] HUD_CHAR,
    input HUD_APPLY,
    input [6:0] PIX_X,
    input [6:0] PIX_Y,

    output HUD_OPAQUE,
    output [23:0] HUD_RGB
);
  localparam [3:0] TEXT_COLS = 4'd15;
  localparam [0:TEXT_COLS*8-1] RESET_TEXT = "PUNTOS:0000    ";
  localparam integer FONT_BYTES = 128 * 8;  // ASCII de 7 bits, 8 filas por código.
  localparam [23:0] TEXT_COLOR = 24'hfff080;
  reg [7:0] FONT [0:FONT_BYTES-1];
  initial $readmemh("hud_font.hex", FONT);

  reg [7:0] PENDING [0:TEXT_COLS-1];
  reg [7:0] VISIBLE [0:TEXT_COLS-1];
  genvar col;
  generate
    for (col = 0; col < TEXT_COLS; col = col + 1) begin : text_column
      localparam [3:0] COL = col;
      always @(negedge CLK_BYTE) begin
        if (RST_BYTE) begin
          PENDING[col] <= RESET_TEXT[col*8 +: 8];
          VISIBLE[col] <= RESET_TEXT[col*8 +: 8];
        end else begin
          if (HUD_WR && HUD_COL == COL) PENDING[col] <= HUD_CHAR;
          // Publica el valor anterior a ↓ aunque se escriba esta columna.
          if (HUD_APPLY) VISIBLE[col] <= PENDING[col];
        end
      end
    end
  endgenerate

  // Lectura combinacional: el HUD usa la misma coordenada actual que los sprites.
  wire [3:0] PIX_COL = PIX_X[6:3];
  wire [7:0] CHAR_CODE = (PIX_COL < TEXT_COLS) ? VISIBLE[PIX_COL] : 8'h20;
  wire [7:0] ROW = FONT[{CHAR_CODE[6:0], PIX_Y[2:0]}];
  assign HUD_OPAQUE = (PIX_Y[6:3] == 4'd0) && !CHAR_CODE[7] && ROW[~PIX_X[2:0]];
  assign HUD_RGB = TEXT_COLOR;
endmodule
