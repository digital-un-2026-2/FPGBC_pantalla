module sprite_table (
    input CLK_BYTE,
    input RST_BYTE,
    input SPR_WR,
    input SPR_ID,
    input signed [7:0] SPR_X,
    input signed [7:0] SPR_Y,
    input [23:0] SPR_COLOR,
    input SPR_PATTERN,
    input SPR_ENABLE,
    input SPR_APPLY,

    output signed [7:0] SPR0_X, SPR0_Y,
    output [23:0] SPR0_COLOR,
    output SPR0_PATTERN, SPR0_ENABLE,
    output signed [7:0] SPR1_X, SPR1_Y,
    output [23:0] SPR1_COLOR,
    output SPR1_PATTERN, SPR1_ENABLE
);
  localparam [41:0] RESET_SPR0 = {8'sd17, 8'sd13, 24'hff40a0, 1'b0, 1'b1};
  localparam [41:0] RESET_SPR1 = {8'sd25, 8'sd13, 24'h20e0ff, 1'b1, 1'b1};
  wire [41:0] ENTRY = {SPR_X, SPR_Y, SPR_COLOR, SPR_PATTERN, SPR_ENABLE};
  reg [41:0] PENDING0, PENDING1, VISIBLE0, VISIBLE1;

  assign {SPR0_X, SPR0_Y, SPR0_COLOR, SPR0_PATTERN, SPR0_ENABLE} = VISIBLE0;
  assign {SPR1_X, SPR1_Y, SPR1_COLOR, SPR1_PATTERN, SPR1_ENABLE} = VISIBLE1;

  always @(negedge CLK_BYTE) begin
    if (RST_BYTE) begin
      PENDING0 <= RESET_SPR0;
      PENDING1 <= RESET_SPR1;
      VISIBLE0 <= RESET_SPR0;
      VISIBLE1 <= RESET_SPR1;
    end else begin
      if (SPR_WR && !SPR_ID) PENDING0 <= ENTRY;
      if (SPR_WR &&  SPR_ID) PENDING1 <= ENTRY;
      // Como en el HUD: se publica el pendiente anterior a este flanco.
      if (SPR_APPLY) begin
        VISIBLE0 <= PENDING0;
        VISIBLE1 <= PENDING1;
      end
    end
  end
endmodule
