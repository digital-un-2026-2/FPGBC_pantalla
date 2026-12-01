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

  function automatic bit sprite_pixel(input integer x, y, input [41:0] entry);
    localparam [0:63] MASK0 = 64'hc180b8a4a4b880fe;
    localparam [0:63] MASK1 = 64'ha042241818244281;
    integer dx, dy;
    dx = x - int'($signed(entry[41:34]));
    dy = y - int'($signed(entry[33:26]));
    if (!entry[0] || dx < 0 || dx >= 8 || dy < 0 || dy >= 8)
      return 0;
    return entry[1] ? MASK1[8 * dy + dx] : MASK0[8 * dy + dx];
  endfunction

  // Referencia independiente de los .hex del compositor y su direccionamiento.
  function automatic [15:0] scene_word(input integer y, word_index,
                                        input [41:0] sprite0, sprite1,
                                        input [0:15*8-1] text);
    integer x, logical_y;
    reg [23:0] color;
    x = word_index / 9;
    logical_y = (y % 720) / 6;
    if (hud_pixel(x, logical_y, text))
      color = 24'hfff080;
    else if (sprite_pixel(x, logical_y, sprite0))
      color = sprite0[25:2];
    else if (sprite_pixel(x, logical_y, sprite1))
      color = sprite1[25:2];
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
    left = 17 + 8 * ((y / 720) % 12);
    return scene_word(y, word_index,
                      {left, 8'd13, 24'hff40a0, 2'b01},
                      {8'd25, 8'd13, 24'h20e0ff, 2'b11}, HUD_RESET_TEXT);
  endfunction
