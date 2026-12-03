  function automatic [0:63] glyph(input [7:0] code);
    case (code)
      "P": glyph = 64'h7c62627c60606060;
      "U": glyph = 64'h4242424242423c00;
      "N": glyph = 64'h4262524a46424200;
      "T": glyph = 64'h7e18181818181800;
      "O": glyph = 64'h3c42424242423c00;
      "S": glyph = 64'h3c42403c02423c00;
      ":": glyph = 64'h0000181800181800;
      "0": glyph = 64'h3c42464a52423c00;
      "1": glyph = 64'h1838181818187e00;
      "2": glyph = 64'h3c42020c30407e00;
      "3": glyph = 64'h3c42021c02423c00;
      "4": glyph = 64'h0c1424447e040400;
      "5": glyph = 64'h7e407c0202423c00;
      "6": glyph = 64'h1c20407c42423c00;
      "7": glyph = 64'h7e02040810101000;
      "8": glyph = 64'h3c42423c42423c00;
      "9": glyph = 64'h3c42423e02043800;
      default: glyph = 64'd0;
    endcase
  endfunction

  localparam [0:15*8-1] HUD_RESET_TEXT = "PUNTOS:0000    ";

  function automatic bit hud_pixel(input integer x, y,
                                   input [0:15*8-1] text = HUD_RESET_TEXT);
    reg [0:63] mask;
    if (x >= 120 || y >= 8)
      return 0;
    mask = glyph(text[8 * (x / 8) +: 8]);
    return mask[8 * y + x % 8];
  endfunction
