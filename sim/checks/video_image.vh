  reg [15:0] image_reference [0:24*24*3-1];

  initial begin
    $readmemh("video_image.hex", image_reference);
    for (integer i = 0; i < 24*24*3; i = i + 3) begin
      if ((^{image_reference[i], image_reference[i+1], image_reference[i+2]}) === 1'bx)
        $fatal(1, "video_image.hex: faltan palabras en el píxel %0d", i / 3);
      if ({image_reference[i+1][15:8], image_reference[i+2]} !==
          {image_reference[i][7:0], image_reference[i+1][7:0], image_reference[i][15:8]})
        $fatal(1, "video_image.hex: se esperaba {G,R}, {R,B}, {B,G} en el píxel %0d", i / 3);
    end
  end

  // Referencia directa por coordenadas, independiente de los contadores del DUT.
  function automatic [15:0] image_word(input integer y, input integer word_index);
    integer pixel_x, pixel_y;
    pixel_x = (word_index * 2 / 3) / 30;
    pixel_y = (y % 720) / 30;
    image_word = image_reference[3 * (24 * pixel_y + pixel_x) + (word_index % 3)];
  endfunction

  `include "hud_reference.vh"

  `include "sprite_reference.vh"

  // Referencia independiente de los .hex del compositor y su direccionamiento.
  function automatic [15:0] scene_word(input integer y, word_index,
                                        input [42:0] sprite0, sprite1, sprite2,
                                        input [0:15*8-1] text);
    integer x, logical_y;
    reg [23:0] color;
    x = word_index / 9;
    logical_y = (y % 720) / 6;
    if (hud_pixel(x, logical_y, text))
      color = 24'hfff080;
    else if (sprite_pixel(x, logical_y, sprite0))
      color = sprite0[26:3];
    else if (sprite_pixel(x, logical_y, sprite1))
      color = sprite1[26:3];
    else if (sprite_pixel(x, logical_y, sprite2))
      color = sprite2[26:3];
    else
      return image_word(y, word_index);

    case (word_index % 3)
      0: scene_word = {color[15:8], color[23:16]};
      1: scene_word = {color[23:16], color[7:0]};
      2: scene_word = {color[7:0], color[15:8]};
    endcase
  endfunction

  function automatic [15:0] composed_word(input integer y, word_index);
    reg [7:0] left;
    left = 12 + ((y / 720 / 4) % 37);
    return scene_word(y, word_index,
                      {left, 8'd10, 24'hff40a0, 3'b001},
                      {8'd65, 8'd10, 24'hff0000, 3'b011},
                      {8'd89, 8'd10, 24'hff8800, 3'b101}, HUD_RESET_TEXT);
  endfunction
