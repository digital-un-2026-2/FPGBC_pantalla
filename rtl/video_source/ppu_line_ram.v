module ppu_line_ram (
    input CLK_BYTE,
    input RST_BYTE,
    input ACCEPT,
    input [9:0] WR_ADDR,
    input [15:0] PIX_RGB565,
    input RAM_RD_EN,
    input [9:0] RD_ADDR,
    output reg [15:0] P_CUR
);
  reg WR_PENDING;
  reg [9:0] WR_ADDR_Q;
  reg [15:0] WR_PIXEL_Q;
  reg [15:0] RAM_PIXEL;

  // La BSRAM usa ↑ del reloj dedicado. La interfaz conserva su contrato en ↓.
  // Al publicar el banco, sólo puede coincidir la escritura de 359 con la
  // lectura de 0. Los demás accesos concurrentes usan bancos distintos.
  (* ram_style = "block", no_rw_check *)
  reg [15:0] PIXELS [0:1023];

  always @(negedge CLK_BYTE) begin
    WR_PENDING <= ACCEPT;
    if (ACCEPT) begin
      WR_ADDR_Q <= WR_ADDR;
      WR_PIXEL_Q <= PIX_RGB565;
    end
    if (RAM_RD_EN) P_CUR <= RAM_PIXEL;
  end

  always @(posedge CLK_BYTE) begin
    if (WR_PENDING && !RST_BYTE) PIXELS[WR_ADDR_Q] <= WR_PIXEL_Q;
    if (RAM_RD_EN) RAM_PIXEL <= PIXELS[RD_ADDR];
  end
endmodule
