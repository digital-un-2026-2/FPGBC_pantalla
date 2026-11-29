module ppu_video_source (
    input CLK_BYTE,
    input RST_BYTE,
    input INIT_DONE,
    input PIX_VALID,
    input [15:0] PIX_RGB565,
    output PIX_READY,
    input VID_RD,
    output VID_REQ,
    output VID_LINE_RDY,
    output [15:0] VID_WORD
);
  localparam [8:0] LAST_PIXEL = 9'd359;
  localparam [1:0] LAST_PHASE = 2'd2;

  reg [1:0] FULL;
  reg WR_BANK, RD_BANK;
  reg [8:0] WR_IDX, PIX_IDX;
  reg [1:0] RGB_PHASE;
  reg HEAD_VALID, SECOND_COPY;

  assign PIX_READY = !RST_BYTE && !FULL[WR_BANK];
  wire ACCEPT = PIX_VALID && PIX_READY;
  wire FILL_BANK = ACCEPT && WR_IDX == LAST_PIXEL;

  wire WORD_VALID = !RST_BYTE && INIT_DONE && HEAD_VALID;
  wire ADV = WORD_VALID && VID_RD;
  wire FINISH_PIXEL = ADV && RGB_PHASE == LAST_PHASE;
  wire FINISH_LINE = FINISH_PIXEL && PIX_IDX == LAST_PIXEL;
  wire RELEASE_BANK = FINISH_LINE && SECOND_COPY;
  wire PREFETCH = !RST_BYTE && FULL[RD_BANK] && !HEAD_VALID;
  wire RAM_RD_EN = PREFETCH || (FINISH_PIXEL && !RELEASE_BANK);
  wire [8:0] NEXT_PIXEL = PIX_IDX + 9'd1;
  wire [9:0] WR_ADDR = {WR_BANK, WR_IDX};
  wire [9:0] RD_ADDR = {RD_BANK, (PREFETCH || FINISH_LINE) ? 9'd0 : NEXT_PIXEL};
  wire [15:0] P_CUR;

  assign VID_REQ = WORD_VALID && PIX_IDX == 0 && RGB_PHASE == 0;
  assign VID_LINE_RDY = VID_REQ;

  always @(negedge CLK_BYTE) begin
    if (RST_BYTE) begin
      WR_BANK <= 1'b0;
      WR_IDX <= 9'd0;
    end else if (ACCEPT) begin
      WR_IDX <= FILL_BANK ? 9'd0 : WR_IDX + 9'd1;
      if (FILL_BANK) WR_BANK <= !WR_BANK;
    end
  end

  // Llenar y liberar pueden coincidir, pero nunca en el mismo banco.
  always @(negedge CLK_BYTE) begin
    if (RST_BYTE) FULL <= 2'b00;
    else begin
      if (FILL_BANK) FULL[WR_BANK] <= 1'b1;
      if (RELEASE_BANK) FULL[RD_BANK] <= 1'b0;
    end
  end

  always @(negedge CLK_BYTE) begin
    if (RST_BYTE) begin
      RD_BANK <= 1'b0;
      PIX_IDX <= 9'd0;
      RGB_PHASE <= 2'd0;
      SECOND_COPY <= 1'b0;
      HEAD_VALID <= 1'b0;
    end else begin
      if (ADV) RGB_PHASE <= FINISH_PIXEL ? 2'd0 : RGB_PHASE + 2'd1;
      if (FINISH_PIXEL) PIX_IDX <= FINISH_LINE ? 9'd0 : NEXT_PIXEL;
      if (FINISH_LINE) SECOND_COPY <= !SECOND_COPY;
      if (PREFETCH) HEAD_VALID <= 1'b1;
      if (RELEASE_BANK) begin
        RD_BANK <= !RD_BANK;
        HEAD_VALID <= 1'b0;
      end
    end
  end

  ppu_line_ram lines (
      .CLK_BYTE(CLK_BYTE), .RST_BYTE(RST_BYTE), .ACCEPT(ACCEPT),
      .WR_ADDR(WR_ADDR), .PIX_RGB565(PIX_RGB565),
      .RAM_RD_EN(RAM_RD_EN), .RD_ADDR(RD_ADDR), .P_CUR(P_CUR)
  );

  ppu_rgb_pack pack (
      .P_CUR(P_CUR), .RGB_PHASE(RGB_PHASE), .WORD_VALID(WORD_VALID), .VID_WORD(VID_WORD)
  );
endmodule
