// Modelo Wishbone por palabras, con esperas programables. No modela el PHY.
module ppu_framebuffer_memory #(
    parameter [31:0] FB_BASE = 32'h403c_0000
) (
    input CLK_SYS, RST_SYS,
    input WB_CYC, WB_STB, WB_WE,
    input [29:0] WB_ADR,
    input [3:0] WB_SEL,
    input [31:0] WB_DAT_W,
    input [2:0] WB_CTI,
    input [1:0] WB_BTE,
    output WB_ACK, WB_ERR,
    output [31:0] WB_DAT_R,
    input HOLD_ACK, WAIT_MIXED,
    input [10:0] WAIT_FIRST,
    input [1:0] INJECT_ERR
);
  integer OFFSET, LINE_WORD, WAITED;
  reg IN_LINE, EXPECT_GAP, PENDING;
  integer BEATS;
  wire ACTIVE = !RST_SYS && WB_CYC && WB_STB;
  wire [10:0] WAIT_LIMIT = LINE_WORD == 0 ? WAIT_FIRST :
                                    WAIT_MIXED && LINE_WORD == 73 ? 11'd5 :
                                    WAIT_MIXED && LINE_WORD == 179 ? 11'd3 : 11'd0;
  wire RESPOND = ACTIVE && !HOLD_ACK && WAITED >= int'(WAIT_LIMIT);
  assign WB_ACK = RESPOND && INJECT_ERR != 2'b01;
  assign WB_ERR = RESPOND && INJECT_ERR != 2'b00;

  // Patrón reproducible por posición lineal; P0 y P1 además fijan bytes a mano.
  function automatic [15:0] pixel(input integer idx);
    case (idx)
      0: pixel = 16'hf800;
      1: pixel = 16'h001f;
      default: pixel = 16'((idx * 1831) ^ (idx >> 3) ^ ((idx / 360) * 3167));
    endcase
  endfunction

  wire [29:0] ADDR_OFFSET = WB_ADR - FB_BASE[31:2];
  assign WB_DAT_R = WB_ACK ? {pixel(2 * int'(ADDR_OFFSET) + 1),
                              pixel(2 * int'(ADDR_OFFSET))} : 32'hxxxx_xxxx;

  always @(posedge CLK_SYS) begin
    if (RST_SYS) begin
      OFFSET <= 0;
      LINE_WORD <= 0;
      WAITED <= 0;
      BEATS <= 0;
      IN_LINE <= 1'b0;
      EXPECT_GAP <= 1'b0;
      PENDING <= 1'b0;
    end else begin
      if (WB_CYC !== WB_STB || (IN_LINE && !ACTIVE) || (EXPECT_GAP && ACTIVE))
        $fatal(1, "Ciclo Wishbone incompleto o sin separación entre líneas");
      EXPECT_GAP <= 1'b0;
      if (ACTIVE) begin
        if (WB_ADR !== FB_BASE[31:2] + 30'(OFFSET) ||
            WB_CTI !== (LINE_WORD == 179 ? 3'b111 : 3'b010) ||
            {WB_WE, WB_SEL, WB_DAT_W, WB_BTE} !== {1'b0, 4'b1111, 32'd0, 2'b00})
          $fatal(1, "Beat inválido: dirección %h, offset esperado %0d, palabra %0d",
                 WB_ADR, OFFSET, LINE_WORD);
        PENDING <= !RESPOND;
        IN_LINE <= !RESPOND || (!WB_ERR && LINE_WORD != 179);
        if (!RESPOND) begin
          if (WAITED < int'(WAIT_LIMIT)) WAITED <= WAITED + 1;
        end else begin
          WAITED <= 0;
          if (!WB_ERR) begin
            BEATS <= BEATS + 1;
            OFFSET <= OFFSET == 64799 ? 0 : OFFSET + 1;
            LINE_WORD <= LINE_WORD == 179 ? 0 : LINE_WORD + 1;
            EXPECT_GAP <= LINE_WORD == 179;
          end
        end
      end
    end
  end
endmodule
