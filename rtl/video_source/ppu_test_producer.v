// Patrón dependiente de X e Y para distinguir copias y cambios de línea.
module ppu_test_producer (
    input CLK_BYTE,
    input RST_BYTE,
    input PIX_READY,
    output PIX_VALID,
    output [15:0] PIX_RGB565
);
  localparam [8:0] LAST_COORD = 9'd359;
  reg [8:0] X, Y;

  assign PIX_VALID = !RST_BYTE;
  assign PIX_RGB565 = {X[4:0], Y[5:0], X[8:4] ^ Y[8:4]};

  always @(negedge CLK_BYTE) begin
    if (RST_BYTE) begin
      X <= 9'd0;
      Y <= 9'd0;
    end else if (PIX_READY) begin
      if (X == LAST_COORD) begin
        X <= 9'd0;
        Y <= (Y == LAST_COORD) ? 9'd0 : Y + 9'd1;
      end else X <= X + 9'd1;
    end
  end
endmodule
