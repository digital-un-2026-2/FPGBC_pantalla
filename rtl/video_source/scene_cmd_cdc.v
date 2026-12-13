// Puente CDC de comandos de escena: dominio SYS (posedge) -> CLK_BYTE (negedge).
// Protocolo toggle req/ack: el bus HOLD_* permanece estable desde el registro
// en SYS hasta que ACK_TOG regresa sincronizado a SYS.
module scene_cmd_cdc (
    input CLK_SYS,
    input RST_SYS,
    input SYS_CMD_VALID,
    input SYS_SET_SPRITE,
    input SYS_WRITE_HUD,
    input SYS_COMMIT,
    input [3:0] SYS_HUD_ROW,
    input [3:0] SYS_HUD_COL,
    input [7:0] SYS_HUD_CHAR,
    input [1:0] SYS_SPR_ID,
    input signed [7:0] SYS_SPR_X,
    input signed [7:0] SYS_SPR_Y,
    input [23:0] SYS_SPR_COLOR,
    input [1:0] SYS_SPR_PATTERN,
    input SYS_SPR_ENABLE,
    input SYS_WRITE_PAT,
    input SYS_WRITE_BG,
    input SYS_WRITE_FONT,
    input [9:0] SYS_MEM_ADDR,
    input [23:0] SYS_MEM_DATA,

    output SYS_CMD_READY,
    output reg SYS_COMMIT_PENDING,

    input CLK_BYTE,
    input RST_BYTE,
    input BYTE_CMD_READY,
    input BYTE_COMMIT_APPLIED,

    output BYTE_CMD_VALID,
    output BYTE_SET_SPRITE,
    output BYTE_WRITE_HUD,
    output BYTE_COMMIT,
    output [3:0] BYTE_HUD_ROW,
    output [3:0] BYTE_HUD_COL,
    output [7:0] BYTE_HUD_CHAR,
    output [1:0] BYTE_SPR_ID,
    output signed [7:0] BYTE_SPR_X,
    output signed [7:0] BYTE_SPR_Y,
    output [23:0] BYTE_SPR_COLOR,
    output [1:0] BYTE_SPR_PATTERN,
    output BYTE_SPR_ENABLE,
    output BYTE_WRITE_PAT,
    output BYTE_WRITE_BG,
    output BYTE_WRITE_FONT,
    output [9:0] BYTE_MEM_ADDR,
    output [23:0] BYTE_MEM_DATA
);
  // ---------------------------------------------------------------------------
  // Dominio CLK_SYS (posedge)
  // ---------------------------------------------------------------------------
  reg REQ_TOG;
  reg ACK_SYNC1, ACK_SYNC2;
  reg COMMIT_SYNC1, COMMIT_SYNC2, COMMIT_PREV;

  reg HOLD_SET_SPRITE;
  reg HOLD_WRITE_HUD;
  reg HOLD_COMMIT;
  reg [3:0] HOLD_HUD_ROW;
  reg [3:0] HOLD_HUD_COL;
  reg [7:0] HOLD_HUD_CHAR;
  reg [1:0] HOLD_SPR_ID;
  reg signed [7:0] HOLD_SPR_X;
  reg signed [7:0] HOLD_SPR_Y;
  reg [23:0] HOLD_SPR_COLOR;
  reg [1:0] HOLD_SPR_PATTERN;
  reg HOLD_SPR_ENABLE;
  reg HOLD_WRITE_PAT;
  reg HOLD_WRITE_BG;
  reg HOLD_WRITE_FONT;
  reg [9:0] HOLD_MEM_ADDR;
  reg [23:0] HOLD_MEM_DATA;

  // ---------------------------------------------------------------------------
  // Dominio CLK_BYTE (negedge, contrato común con scene_commit y video_source)
  // ---------------------------------------------------------------------------
  reg REQ_SYNC1, REQ_SYNC2;
  reg  ACK_TOG;
  reg  COMMIT_TOG;

  wire SYS_BUSY = (REQ_TOG != ACK_SYNC2);
  assign SYS_CMD_READY = !RST_SYS && !SYS_BUSY;
  wire SYS_ACCEPT = SYS_CMD_VALID && SYS_CMD_READY;
  wire SYS_COMMIT_PULSE = (COMMIT_SYNC2 != COMMIT_PREV);

  always @(posedge CLK_SYS) begin
    if (RST_SYS) begin
      REQ_TOG            <= 1'b0;
      ACK_SYNC1          <= 1'b0;
      ACK_SYNC2          <= 1'b0;
      COMMIT_SYNC1       <= 1'b0;
      COMMIT_SYNC2       <= 1'b0;
      COMMIT_PREV        <= 1'b0;
      SYS_COMMIT_PENDING <= 1'b0;
      HOLD_SET_SPRITE    <= 1'b0;
      HOLD_WRITE_HUD     <= 1'b0;
      HOLD_COMMIT        <= 1'b0;
      HOLD_HUD_ROW       <= 4'd0;
      HOLD_HUD_COL       <= 4'd0;
      HOLD_HUD_CHAR      <= 8'd0;
      HOLD_SPR_ID        <= 2'd0;
      HOLD_SPR_X         <= 8'sd0;
      HOLD_SPR_Y         <= 8'sd0;
      HOLD_SPR_COLOR     <= 24'd0;
      HOLD_SPR_PATTERN   <= 2'd0;
      HOLD_SPR_ENABLE    <= 1'b0;
      HOLD_WRITE_PAT     <= 1'b0;
      HOLD_WRITE_BG      <= 1'b0;
      HOLD_WRITE_FONT    <= 1'b0;
      HOLD_MEM_ADDR      <= 10'd0;
      HOLD_MEM_DATA      <= 24'd0;
    end else begin
      ACK_SYNC1    <= ACK_TOG;
      ACK_SYNC2    <= ACK_SYNC1;
      COMMIT_SYNC1 <= COMMIT_TOG;
      COMMIT_SYNC2 <= COMMIT_SYNC1;
      COMMIT_PREV  <= COMMIT_SYNC2;

      if (SYS_COMMIT_PULSE) SYS_COMMIT_PENDING <= 1'b0;

      if (SYS_ACCEPT) begin
        HOLD_SET_SPRITE  <= SYS_SET_SPRITE;
        HOLD_WRITE_HUD   <= SYS_WRITE_HUD;
        HOLD_COMMIT      <= SYS_COMMIT;
        HOLD_HUD_ROW     <= SYS_HUD_ROW;
        HOLD_HUD_COL     <= SYS_HUD_COL;
        HOLD_HUD_CHAR    <= SYS_HUD_CHAR;
        HOLD_SPR_ID      <= SYS_SPR_ID;
        HOLD_SPR_X       <= SYS_SPR_X;
        HOLD_SPR_Y       <= SYS_SPR_Y;
        HOLD_SPR_COLOR   <= SYS_SPR_COLOR;
        HOLD_SPR_PATTERN <= SYS_SPR_PATTERN;
        HOLD_SPR_ENABLE  <= SYS_SPR_ENABLE;
        HOLD_WRITE_PAT   <= SYS_WRITE_PAT;
        HOLD_WRITE_BG    <= SYS_WRITE_BG;
        HOLD_WRITE_FONT  <= SYS_WRITE_FONT;
        HOLD_MEM_ADDR    <= SYS_MEM_ADDR;
        HOLD_MEM_DATA    <= SYS_MEM_DATA;
        REQ_TOG          <= ~REQ_TOG;
        if (SYS_COMMIT && !SYS_SET_SPRITE && !SYS_WRITE_HUD &&
            !SYS_WRITE_PAT && !SYS_WRITE_BG && !SYS_WRITE_FONT)
          SYS_COMMIT_PENDING <= 1'b1;
      end
    end
  end

  wire BYTE_PENDING = (REQ_SYNC2 != ACK_TOG);
  assign BYTE_CMD_VALID   = !RST_BYTE && BYTE_PENDING;
  assign BYTE_SET_SPRITE  = HOLD_SET_SPRITE;
  assign BYTE_WRITE_HUD   = HOLD_WRITE_HUD;
  assign BYTE_COMMIT      = HOLD_COMMIT;
  assign BYTE_HUD_ROW     = HOLD_HUD_ROW;
  assign BYTE_HUD_COL     = HOLD_HUD_COL;
  assign BYTE_HUD_CHAR    = HOLD_HUD_CHAR;
  assign BYTE_SPR_ID      = HOLD_SPR_ID;
  assign BYTE_SPR_X       = HOLD_SPR_X;
  assign BYTE_SPR_Y       = HOLD_SPR_Y;
  assign BYTE_SPR_COLOR   = HOLD_SPR_COLOR;
  assign BYTE_SPR_PATTERN = HOLD_SPR_PATTERN;
  assign BYTE_SPR_ENABLE  = HOLD_SPR_ENABLE;
  assign BYTE_WRITE_PAT   = HOLD_WRITE_PAT;
  assign BYTE_WRITE_BG    = HOLD_WRITE_BG;
  assign BYTE_WRITE_FONT  = HOLD_WRITE_FONT;
  assign BYTE_MEM_ADDR    = HOLD_MEM_ADDR;
  assign BYTE_MEM_DATA    = HOLD_MEM_DATA;

  always @(negedge CLK_BYTE) begin
    if (RST_BYTE) begin
      REQ_SYNC1  <= 1'b0;
      REQ_SYNC2  <= 1'b0;
      ACK_TOG    <= 1'b0;
      COMMIT_TOG <= 1'b0;
    end else begin
      REQ_SYNC1 <= REQ_TOG;
      REQ_SYNC2 <= REQ_SYNC1;
      if (BYTE_PENDING && BYTE_CMD_READY) ACK_TOG <= REQ_SYNC2;
      if (BYTE_COMMIT_APPLIED) COMMIT_TOG <= ~COMMIT_TOG;
    end
  end
endmodule
