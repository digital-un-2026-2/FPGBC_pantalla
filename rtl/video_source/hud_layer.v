module hud_layer (
    input CLK_BYTE,
    input RST_BYTE,
    input HUD_WR,
    input [3:0] HUD_COL,
    input [7:0] HUD_CHAR,
    input HUD_APPLY,
    input FONT_WR,
    input [9:0] FONT_ADDR,
    input [7:0] FONT_DATA,
    input PIX_ADV,
    input [6:0] NEXT_PIX_X,
    input [6:0] NEXT_PIX_Y,
    input [6:0] PIX_X,
    input [6:0] PIX_Y,

    output HUD_OPAQUE,
    output [23:0] HUD_RGB
);
  localparam [3:0] TEXT_COLS = 4'd15;
  localparam [0:TEXT_COLS*8-1] RESET_TEXT = "PUNTOS:0000    ";
  localparam integer FONT_BYTES = 128 * 8;
  localparam [23:0] TEXT_COLOR = 24'hfff080;

  reg [7:0] FONT[0:FONT_BYTES-1];
  initial $readmemh("hud_font.hex", FONT);

  reg [7:0] PENDING[0:TEXT_COLS-1];
  reg [7:0] VISIBLE[0:TEXT_COLS-1];
  genvar col;
  generate
    for (col = 0; col < TEXT_COLS; col = col + 1) begin : text_column
      localparam [3:0] COL = col;
      always @(negedge CLK_BYTE) begin
        if (RST_BYTE) begin
          PENDING[col] <= RESET_TEXT[col*8+:8];
          VISIBLE[col] <= RESET_TEXT[col*8+:8];
        end else begin
          if (HUD_WR && HUD_COL == COL) PENDING[col] <= HUD_CHAR;
          if (HUD_APPLY) VISIBLE[col] <= PENDING[col];
        end
      end
    end
  endgenerate

  // Pre-lectura síncrona de FONT sincronizada con PIX_ADV -> infiere 1 BSRAM SDP.
  wire [3:0] PIX_COL = PIX_X[6:3];
  wire [7:0] CHAR_CODE = (PIX_COL < TEXT_COLS) ? VISIBLE[PIX_COL] : 8'h20;
  wire [3:0] NEXT_COL = NEXT_PIX_X[6:3];
  wire [7:0] NEXT_CHAR = (NEXT_COL < TEXT_COLS) ?
                             (HUD_APPLY ? PENDING[NEXT_COL] : VISIBLE[NEXT_COL]) : 8'h20;
  wire [9:0] FONT_RD_ADDR = RST_BYTE ? {RESET_TEXT[1:7], 3'd0} : {NEXT_CHAR[6:0], NEXT_PIX_Y[2:0]};

  reg [7:0] FONT_ROW;
  reg CHAR_MSB;

  always @(negedge CLK_BYTE) begin
    if (FONT_WR) FONT[FONT_ADDR] <= FONT_DATA;
    if (RST_BYTE || PIX_ADV) begin
      FONT_ROW <= FONT[FONT_RD_ADDR];
      CHAR_MSB <= RST_BYTE ? RESET_TEXT[0] : NEXT_CHAR[7];
    end
  end

  assign HUD_OPAQUE = (PIX_Y[6:3] == 4'd0) && !CHAR_MSB && FONT_ROW[~PIX_X[2:0]];
  assign HUD_RGB = TEXT_COLOR;
endmodule
