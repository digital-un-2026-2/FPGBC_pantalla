// D0 = VID_WORD[7:0], D1 = VID_WORD[15:8].
// Estabilizar RGB y RGB_PHASE antes del flanco descendente de consumo.
module rgb_word_packer (
    input [23:0] RGB,
    input [1:0] RGB_PHASE,

    output reg [15:0] VID_WORD
);
  wire [7:0] R = RGB[23:16];
  wire [7:0] G = RGB[15:8];
  wire [7:0] B = RGB[7:0];

  always @* begin
    case (RGB_PHASE)
      2'd0: VID_WORD = {G, R};
      2'd1: VID_WORD = {R, B};
      2'd2: VID_WORD = {B, G};
      default: VID_WORD = 16'h0000;
    endcase
  end
endmodule
