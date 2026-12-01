module ppu_framebuffer_reset (
    input CLK_SYS, CLK_BYTE,
    input RST_SYS_REQ, RST_BYTE_REQ,
    output RST_SYS, RST_BYTE
);
  wire RESET_REQUEST = RST_SYS_REQ || RST_BYTE_REQ;
  (* async_reg = "true" *) reg [1:0] SYS_RELEASE = 2'b11;
  (* async_reg = "true" *) reg [1:0] BYTE_RELEASE = 2'b11;

  // Cada petición invalida la época de ambos lados; se libera con su propio reloj.
  always @(posedge CLK_SYS or posedge RESET_REQUEST) begin
    if (RESET_REQUEST) SYS_RELEASE <= 2'b11;
    else SYS_RELEASE <= {SYS_RELEASE[0], 1'b0};
  end

  always @(posedge CLK_BYTE or posedge RESET_REQUEST) begin
    if (RESET_REQUEST) BYTE_RELEASE <= 2'b11;
    else BYTE_RELEASE <= {BYTE_RELEASE[0], 1'b0};
  end

  assign RST_SYS = SYS_RELEASE[1];
  assign RST_BYTE = BYTE_RELEASE[1];
endmodule
