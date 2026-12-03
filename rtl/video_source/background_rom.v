// 24 × 24 colores RGB888. Las coordenadas siguientes (0…119) se
// anuncian al menos dos ↓ antes de que PIX_ADV confirme su consumo.
module background_rom (
    input CLK_BYTE,
    input RST_BYTE,
    input PIX_ADV,
    input [6:0] NEXT_PIX_X,
    input [6:0] NEXT_PIX_Y,

    output reg [23:0] RGB
);
  localparam integer PIXELS = 24 * 24;
  reg [23:0] COLORS [0:PIXELS-1];
  initial $readmemh("background_rgb.hex", COLORS);

  // Cociente por 5 en el rango del raster: dos tablas pequeñas de lógica
  // combinacional en vez de divisores o contadores de repetición.
  function [4:0] div5(input [6:0] coord);
    case (coord)
       0,   1,   2,   3,   4: div5 = 5'd0;
       5,   6,   7,   8,   9: div5 = 5'd1;
      10,  11,  12,  13,  14: div5 = 5'd2;
      15,  16,  17,  18,  19: div5 = 5'd3;
      20,  21,  22,  23,  24: div5 = 5'd4;
      25,  26,  27,  28,  29: div5 = 5'd5;
      30,  31,  32,  33,  34: div5 = 5'd6;
      35,  36,  37,  38,  39: div5 = 5'd7;
      40,  41,  42,  43,  44: div5 = 5'd8;
      45,  46,  47,  48,  49: div5 = 5'd9;
      50,  51,  52,  53,  54: div5 = 5'd10;
      55,  56,  57,  58,  59: div5 = 5'd11;
      60,  61,  62,  63,  64: div5 = 5'd12;
      65,  66,  67,  68,  69: div5 = 5'd13;
      70,  71,  72,  73,  74: div5 = 5'd14;
      75,  76,  77,  78,  79: div5 = 5'd15;
      80,  81,  82,  83,  84: div5 = 5'd16;
      85,  86,  87,  88,  89: div5 = 5'd17;
      90,  91,  92,  93,  94: div5 = 5'd18;
      95,  96,  97,  98,  99: div5 = 5'd19;
      100, 101, 102, 103, 104: div5 = 5'd20;
      105, 106, 107, 108, 109: div5 = 5'd21;
      110, 111, 112, 113, 114: div5 = 5'd22;
      115, 116, 117, 118, 119: div5 = 5'd23;
      default: div5 = 5'd0;
    endcase
  endfunction

  reg [4:0] COL, ROW;
  reg [9:0] NEXT_ADDR;
  wire [6:0] ROW_TIMES_3 = {1'b0, ROW, 1'b0} + {2'b0, ROW};
  wire [9:0] READ_ADDR = RST_BYTE ? 10'd0 : NEXT_ADDR;

  always @(negedge CLK_BYTE) begin
    COL <= div5(NEXT_PIX_X);
    ROW <= div5(NEXT_PIX_Y);
    // 24 * ROW = (3 * ROW) << 3. Separar el cálculo de la lectura.
    NEXT_ADDR <= {ROW_TIMES_3, 3'b000} + {5'b0, COL};
    if (RST_BYTE || PIX_ADV)
      RGB <= COLORS[READ_ADDR];
  end
endmodule
