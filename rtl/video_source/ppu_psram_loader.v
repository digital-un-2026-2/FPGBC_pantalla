// Carga y comprueba un cuadro fijo. MEM_IDLE acredita el cierre físico.
module ppu_psram_loader (
    input CLK_SYS, RST_SYS, MEM_READY, MEM_IDLE, SCANOUT_ENABLE,
    output WB_CYC, WB_WE,
    output reg [19:0] WB_ADR,
    output [31:0] WB_DAT_W,
    input WB_ACK, WB_ERR,
    input [31:0] WB_DAT_R,
    output reg VERIFIED, FAULT,
    output FB_VALID
);
  localparam [19:0] FIRST = 20'hf0000, LAST = 20'hffd1f;
  localparam [2:0] START = 0, WRITE_WORD = 1, CLOSE_WRITE = 2,
                   READ_WORD = 3, CLOSE_READ = 4, DONE = 5, FAILED = 6;
  reg [2:0] STATE;
  reg [7:0] J;
  reg [8:0] Y;
  wire [5:0] ROW_LOW = Y[5:0];
  wire [4:0] ROW_HIGH = {2'b0, Y[8:6]};
  wire [4:0] PAIR_COLOR = J[4:0] ^ ROW_HIGH;
  wire [4:0] BAND = {1'b0, J[7:4]};
  wire [4:0] EVEN_BLUE = 5'd4 + BAND, ODD_BLUE = 5'd27 - BAND;
  wire [4:0] EDGE = 5'd16 + ROW_HIGH;
  wire [15:0] EVEN_PIXEL = J == 0 ? {5'd31, ROW_LOW, ROW_HIGH} :
      J == 179 ? {5'd0, ROW_LOW, EDGE} : {PAIR_COLOR, ROW_LOW, EVEN_BLUE};
  wire [15:0] ODD_PIXEL = J == 0 ? {ROW_HIGH, ROW_LOW, 5'd31} :
      J == 179 ? {EDGE, ROW_LOW, 5'd0} : {~PAIR_COLOR, ~ROW_LOW, ODD_BLUE};

  assign WB_CYC = !RST_SYS && MEM_READY && (STATE == WRITE_WORD || STATE == READ_WORD);
  assign WB_WE = STATE == WRITE_WORD;
  assign WB_DAT_W = {ODD_PIXEL, EVEN_PIXEL};
  assign FB_VALID = !RST_SYS && VERIFIED && SCANOUT_ENABLE;

  always @(posedge CLK_SYS) begin
    if (RST_SYS) begin
      STATE <= START;
      WB_ADR <= FIRST;
      J <= 0;
      Y <= 0;
      VERIFIED <= 0;
      FAULT <= 0;
    end else if (WB_CYC && (WB_ERR || (WB_ACK && !WB_WE && WB_DAT_R != WB_DAT_W))) begin
      STATE <= FAILED;
      FAULT <= 1;
    end else begin
      case (STATE)
        START: if (MEM_READY && MEM_IDLE) STATE <= WRITE_WORD;
        WRITE_WORD: if (WB_CYC && WB_ACK) STATE <= CLOSE_WRITE;
        READ_WORD: if (WB_CYC && WB_ACK) STATE <= CLOSE_READ;
        CLOSE_WRITE, CLOSE_READ: if (MEM_IDLE) begin
          if (WB_ADR == LAST) begin
            WB_ADR <= FIRST;
            J <= 0;
            Y <= 0;
            if (STATE == CLOSE_WRITE)
              STATE <= READ_WORD;
            else begin
              VERIFIED <= 1;
              STATE <= DONE;
            end
          end else begin
            WB_ADR <= WB_ADR + 1'b1;
            J <= J == 179 ? 0 : J + 1'b1;
            if (J == 179) Y <= Y + 1'b1;
            STATE <= STATE == CLOSE_WRITE ? WRITE_WORD : READ_WORD;
          end
        end
        default: begin end
      endcase
    end
  end
endmodule
