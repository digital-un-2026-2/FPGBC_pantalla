module hud_layer (
    input CLK_BYTE,
    input RST_BYTE,
    input HUD_WR,
    input [3:0] HUD_ROW,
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
  localparam [3:0] TEXT_ROWS = 4'd15;
  localparam [0:TEXT_COLS*8-1] RESET_TEXT = "PUNTOS:0000    ";
  localparam integer FONT_BYTES = 128 * 8;
  localparam [23:0] TEXT_COLOR = 24'hfff080;

  reg [7:0] FONT[0:FONT_BYTES-1];
  initial $readmemh("hud_font.hex", FONT);

  // Fila 0: doble banco PENDING/VISIBLE con publicación atómica en HUD_APPLY.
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
          if (HUD_WR && (HUD_ROW == 4'd0) && (HUD_COL == COL)) PENDING[col] <= HUD_CHAR;
          if (HUD_APPLY) VISIBLE[col] <= PENDING[col];
        end
      end
    end
  endgenerate

  // Filas 1..14: rejilla de texto completa (15 x 14) en 1 BSRAM SDP (256 x 8).
  // EXT_HUD_EN arranca en 0 tras reset para mantener filas 1..14 transparentes
  // y compatibilidad total con la API/pruebas de 1 sola fila.
  (* ram_style = "block" *) reg [7:0] TEXT_MEM[0:255];
  reg [7:0] TEXT_RD_CHAR;
  reg EXT_HUD_EN;

  integer ti;
  initial begin
    for (ti = 0; ti < 256; ti = ti + 1) TEXT_MEM[ti] = 8'h20;
  end

  wire [3:0] PIX_COL  = PIX_X[6:3];
  wire [3:0] PIX_ROW  = PIX_Y[6:3];
  wire [3:0] NEXT_COL = NEXT_PIX_X[6:3];
  wire [3:0] NEXT_ROW = NEXT_PIX_Y[6:3];
  wire TEXT_WE = !RST_BYTE && HUD_WR && (HUD_ROW != 4'd0) &&
                 (HUD_ROW < TEXT_ROWS) && (HUD_COL < TEXT_COLS);

  always @(negedge CLK_BYTE) begin
    if (RST_BYTE) EXT_HUD_EN <= 1'b0;
    else if (TEXT_WE) EXT_HUD_EN <= 1'b1;
  end

  always @(negedge CLK_BYTE) begin
    if (TEXT_WE) TEXT_MEM[{HUD_ROW, HUD_COL}] <= HUD_CHAR;
    TEXT_RD_CHAR <= TEXT_MEM[{NEXT_ROW, NEXT_COL}];
  end

  // Pre-lectura síncrona de FONT sincronizada con PIX_ADV -> infiere 1 BSRAM SDP.
  // NEXT_PIX_X/Y permanecen estables 9 ciclos de CLK_BYTE antes de PIX_ADV,
  // de modo que TEXT_RD_CHAR está listo 8 ciclos antes de indexar FONT.
  wire [7:0] CHAR_CODE = (PIX_COL < TEXT_COLS) ? VISIBLE[PIX_COL] : 8'h20;
  wire [7:0] ROW0_NEXT = (NEXT_COL < TEXT_COLS) ?
                           (HUD_APPLY ? PENDING[NEXT_COL] : VISIBLE[NEXT_COL]) : 8'h20;
  wire [7:0] NEXT_CHAR = (NEXT_ROW == 4'd0) ? ROW0_NEXT :
                         ((NEXT_ROW < TEXT_ROWS) && (NEXT_COL < TEXT_COLS) && EXT_HUD_EN) ?
                           TEXT_RD_CHAR : 8'h20;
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

  wire PIX_IN_GRID = (PIX_ROW < TEXT_ROWS) && (PIX_COL < TEXT_COLS);
  assign HUD_OPAQUE = PIX_IN_GRID && ((PIX_ROW == 4'd0) || EXT_HUD_EN) &&
                      !CHAR_MSB && FONT_ROW[~PIX_X[2:0]];
  assign HUD_RGB = TEXT_COLOR;
endmodule
