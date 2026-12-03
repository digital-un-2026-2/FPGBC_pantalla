"""Convierte video_image.hex en una entrada RGB888 por píxel."""

import argparse
import re
from pathlib import Path

PIXELS = 24 * 24
WORDS = 3 * PIXELS


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()

    try:
        tokens = args.source.read_text(encoding="ascii").split()
        if len(tokens) != WORDS:
            raise ValueError(f"se esperaban {WORDS} palabras, hay {len(tokens)}")

        colors = []
        for pixel in range(PIXELS):
            triplet = tokens[3 * pixel : 3 * pixel + 3]
            if any(not re.fullmatch(r"[0-9a-fA-F]{1,4}", word) for word in triplet):
                raise ValueError(f"píxel {pixel}: se esperaban palabras hex de 16 bits")
            gr, rb, bg = (int(word, 16) for word in triplet)
            r, g, b = gr & 0xFF, gr >> 8, rb & 0xFF
            if rb >> 8 != r or bg != (b << 8 | g):
                raise ValueError(f"píxel {pixel}: canales repetidos no coinciden")
            colors.append(f"{r:02x}{g:02x}{b:02x}\n")

        args.output.write_text("".join(colors), encoding="ascii")
    except (OSError, ValueError) as exc:
        parser.exit(1, f"{args.source}: {exc}\n")


if __name__ == "__main__":
    main()
