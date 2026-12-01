module sprite_table (
    input CLK_BYTE,
    input RST_BYTE,
    input SPR_WR,
    input [1:0] SPR_ID,
    input signed [7:0] SPR_X,
    input signed [7:0] SPR_Y,
    input [23:0] SPR_COLOR,
    input [1:0] SPR_PATTERN,
    input SPR_ENABLE,
    input SPR_APPLY,

    output signed [7:0] SPR0_X, SPR0_Y,
    output [23:0] SPR0_COLOR,
    output [1:0] SPR0_PATTERN,
    output SPR0_ENABLE,
    output signed [7:0] SPR1_X, SPR1_Y,
    output [23:0] SPR1_COLOR,
    output [1:0] SPR1_PATTERN,
    output SPR1_ENABLE,
    output signed [7:0] SPR2_X, SPR2_Y,
    output [23:0] SPR2_COLOR,
    output [1:0] SPR2_PATTERN,
    output SPR2_ENABLE
);
  localparam [42:0] RESET_SPR0 = {8'sd12, 8'sd10, 24'hff40a0, 2'd0, 1'b1};
  localparam [42:0] RESET_SPR1 = {8'sd65, 8'sd10, 24'hff0000, 2'd1, 1'b1};
  localparam [42:0] RESET_SPR2 = {8'sd89, 8'sd10, 24'hff8800, 2'd2, 1'b1};
  wire [42:0] ENTRY = {SPR_X, SPR_Y, SPR_COLOR, SPR_PATTERN, SPR_ENABLE};
  reg [42:0] PENDING0, PENDING1, PENDING2, VISIBLE0, VISIBLE1, VISIBLE2;

  assign {SPR0_X, SPR0_Y, SPR0_COLOR, SPR0_PATTERN, SPR0_ENABLE} = VISIBLE0;
  assign {SPR1_X, SPR1_Y, SPR1_COLOR, SPR1_PATTERN, SPR1_ENABLE} = VISIBLE1;
  assign {SPR2_X, SPR2_Y, SPR2_COLOR, SPR2_PATTERN, SPR2_ENABLE} = VISIBLE2;

  always @(negedge CLK_BYTE) begin
    if (RST_BYTE) begin
      PENDING0 <= RESET_SPR0;
      PENDING1 <= RESET_SPR1;
      PENDING2 <= RESET_SPR2;
      VISIBLE0 <= RESET_SPR0;
      VISIBLE1 <= RESET_SPR1;
      VISIBLE2 <= RESET_SPR2;
    end else begin
      if (SPR_WR && SPR_ID == 2'd0) PENDING0 <= ENTRY;
      if (SPR_WR && SPR_ID == 2'd1) PENDING1 <= ENTRY;
      if (SPR_WR && SPR_ID == 2'd2) PENDING2 <= ENTRY;
      // Como en el HUD: se publica el pendiente anterior a este flanco.
      if (SPR_APPLY) begin
        VISIBLE0 <= PENDING0;
        VISIBLE1 <= PENDING1;
        VISIBLE2 <= PENDING2;
      end
    end
  end
endmodule
