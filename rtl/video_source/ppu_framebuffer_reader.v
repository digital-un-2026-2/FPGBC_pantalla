module ppu_framebuffer_reader #(
    parameter [31:0] FB_BASE = 32'h403c_0000
) (
    input CLK_SYS, RST_SYS,
    output WB_CYC, WB_STB,
    output [29:0] WB_ADR,
    output WB_WE,
    output [3:0] WB_SEL,
    output [31:0] WB_DAT_W,
    output [2:0] WB_CTI,
    output [1:0] WB_BTE,
    input WB_ACK, WB_ERR,
    input [31:0] WB_DAT_R,
    input CLK_BYTE, RST_BYTE,
    output PIX_VALID,
    output [15:0] PIX_RGB565,
    input PIX_READY
);
  localparam [7:0] LAST_WORD = 8'd179;
  localparam [8:0] LAST_LINE = 9'd359;
  localparam [1:0] WAIT_BUFFER = 2'd0, READ_LINE = 2'd1, FAULT = 2'd2;

  reg [1:0] STATE;
  reg [7:0] WR_IDX;
  reg [8:0] LINE_IDX;
  reg [29:0] FB_ADR;
  reg PUB_TGL, FREE_TGL;
  (* async_reg = "true" *) reg [1:0] FREE_SYNC, PUB_SYNC;
  wire FREE_SYS = FREE_SYNC[1];
  wire PUB_BYTE = PUB_SYNC[1];

  assign WB_CYC = !RST_SYS && STATE == READ_LINE;
  assign WB_STB = WB_CYC;
  assign WB_ADR = FB_ADR;
  assign WB_WE = 1'b0;
  assign WB_SEL = 4'b1111;
  assign WB_DAT_W = 32'd0;
  assign WB_CTI = WR_IDX == LAST_WORD ? 3'b111 : 3'b010;
  assign WB_BTE = 2'b00;

  wire RAM_WR_EN = WB_CYC && WB_ACK && !WB_ERR;
  wire PUBLISH = RAM_WR_EN && WR_IDX == LAST_WORD;
  wire WRAP_FRAME = PUBLISH && LINE_IDX == LAST_LINE;

  always @(posedge CLK_SYS or posedge RST_SYS) begin
    if (RST_SYS) begin
      FREE_SYNC <= 2'b00;
      PUB_TGL <= 1'b0;
    end else begin
      FREE_SYNC <= {FREE_SYNC[0], FREE_TGL};
      if (PUBLISH) PUB_TGL <= !PUB_TGL;
    end
  end

  always @(posedge CLK_SYS) begin
    if (RST_SYS) STATE <= WAIT_BUFFER;
    else begin
      case (STATE)
        WAIT_BUFFER: if (PUB_TGL == FREE_SYS) STATE <= READ_LINE;
        READ_LINE: if (WB_ERR) STATE <= FAULT;
                   else if (PUBLISH) STATE <= WAIT_BUFFER;
        default: STATE <= FAULT;
      endcase
    end
  end

  always @(posedge CLK_SYS) begin
    if (RST_SYS) begin
      FB_ADR <= FB_BASE[31:2];
      WR_IDX <= 8'd0;
      LINE_IDX <= 9'd0;
    end else if (RAM_WR_EN) begin
      FB_ADR <= WRAP_FRAME ? FB_BASE[31:2] : FB_ADR + 30'd1;
      WR_IDX <= PUBLISH ? 8'd0 : WR_IDX + 8'd1;
      if (PUBLISH) LINE_IDX <= WRAP_FRAME ? 9'd0 : LINE_IDX + 9'd1;
    end
  end

  // La devolución sólo ocurre al aceptar P359; no hay accesos simultáneos a la RAM.
  (* ram_style = "block", no_rw_check *) reg [31:0] LINE_WORDS [0:255];
  reg [31:0] RAM_Q;
  reg RAM_Q_VALID, NEXT_WORD, HI;
  reg [7:0] RD_IDX;
  wire HAVE_LINE = PUB_BYTE != FREE_TGL;
  wire RAM_RD_EN = !RST_BYTE && HAVE_LINE && (!RAM_Q_VALID || NEXT_WORD);
  wire ACCEPT = PIX_VALID && PIX_READY;
  wire RETURN_LINE = ACCEPT && HI && RD_IDX == LAST_WORD;

  always @(posedge CLK_SYS) begin
    if (RAM_WR_EN) LINE_WORDS[WR_IDX] <= WB_DAT_R;
  end

  always @(posedge CLK_BYTE or posedge RST_BYTE) begin
    if (RST_BYTE) PUB_SYNC <= 2'b00;
    else PUB_SYNC <= {PUB_SYNC[0], PUB_TGL};
  end

  always @(posedge CLK_BYTE) begin
    if (RAM_RD_EN) RAM_Q <= LINE_WORDS[RD_IDX];
    if (RST_BYTE || !HAVE_LINE) RAM_Q_VALID <= 1'b0;
    else if (RAM_RD_EN) RAM_Q_VALID <= 1'b1;
  end

  assign PIX_VALID = !RST_BYTE && HAVE_LINE && RAM_Q_VALID;
  assign PIX_RGB565 = PIX_VALID ? (HI ? RAM_Q[31:16] : RAM_Q[15:0]) : 16'd0;

  // Los tokens de origen también se borran con el reloj de su dominio detenido.
  always @(negedge CLK_BYTE or posedge RST_BYTE) begin
    if (RST_BYTE) FREE_TGL <= 1'b0;
    else if (RETURN_LINE) FREE_TGL <= !FREE_TGL;
  end

  always @(negedge CLK_BYTE) begin
    if (RST_BYTE) begin
      NEXT_WORD <= 1'b0;
      RD_IDX <= 8'd0;
      HI <= 1'b0;
    end else begin
      NEXT_WORD <= ACCEPT && HI && !RETURN_LINE;
      if (ACCEPT) begin
        HI <= !HI;
        if (HI) RD_IDX <= RETURN_LINE ? 8'd0 : RD_IDX + 8'd1;
      end
    end
  end

`ifndef SYNTHESIS
  initial begin
    if (FB_BASE[1:0] != 2'b00 || FB_BASE > 32'hffff_ffff - (360 * 720 - 1))
      $fatal(1, "FB_BASE desalineada o framebuffer fuera del rango de direcciones");
  end
`endif
endmodule
