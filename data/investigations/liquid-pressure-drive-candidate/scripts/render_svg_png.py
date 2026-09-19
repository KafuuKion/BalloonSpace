#!/usr/bin/env python3
"""将本调查生成的简单SVG等比例栅格化为完整PNG。"""

from __future__ import annotations

import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from PIL import Image, ImageChops, ImageColor, ImageDraw, ImageFont


SCALE = 2
FONT = "/System/Library/Fonts/STHeiti Medium.ttc"


def color(value: str, opacity: float = 1.0) -> tuple[int, int, int, int]:
    rgb = ImageColor.getrgb(value)
    return (*rgb, round(255 * opacity))


def polygons(path_data: str) -> list[list[tuple[float, float]]]:
    tokens = re.findall(r"[MLZ]|-?\d+(?:\.\d+)?", path_data)
    result: list[list[tuple[float, float]]] = []
    current: list[tuple[float, float]] = []
    i = 0
    while i < len(tokens):
        token = tokens[i]
        if token in ("M", "L"):
            point = (float(tokens[i + 1]) * SCALE, float(tokens[i + 2]) * SCALE)
            if token == "M" and current:
                result.append(current)
                current = []
            current.append(point)
            i += 3
        elif token == "Z":
            if current:
                result.append(current)
                current = []
            i += 1
        else:
            raise ValueError(f"unexpected path token: {token}")
    if current:
        result.append(current)
    return result


def render(source: Path, target: Path) -> None:
    root = ET.parse(source).getroot()
    width = round(float(root.attrib["width"]) * SCALE)
    height = round(float(root.attrib["height"]) * SCALE)
    image = Image.new("RGBA", (width, height), "white")
    draw = ImageDraw.Draw(image)

    for element in root:
        tag = element.tag.rsplit("}", 1)[-1]
        if tag == "rect":
            x = float(element.attrib.get("x", 0)) * SCALE
            y = float(element.attrib.get("y", 0)) * SCALE
            w = float(element.attrib["width"]) * SCALE
            h = float(element.attrib["height"]) * SCALE
            radius = float(element.attrib.get("rx", 0)) * SCALE
            fill = color(element.attrib.get("fill", "none")) if element.attrib.get("fill") != "none" else None
            stroke = color(element.attrib["stroke"]) if "stroke" in element.attrib else None
            stroke_width = round(float(element.attrib.get("stroke-width", 1)) * SCALE)
            draw.rounded_rectangle((x, y, x + w, y + h), radius=radius, fill=fill, outline=stroke, width=stroke_width)
        elif tag == "path":
            parts = polygons(element.attrib["d"])
            fill_value = element.attrib.get("fill", "none")
            if fill_value != "none":
                mask = Image.new("1", image.size, 0)
                for part in parts:
                    one = Image.new("1", image.size, 0)
                    ImageDraw.Draw(one).polygon(part, fill=1)
                    mask = ImageChops.logical_xor(mask, one)
                layer = Image.new("RGBA", image.size,
                                  color(fill_value, float(element.attrib.get("fill-opacity", 1))))
                image.alpha_composite(Image.composite(layer, Image.new("RGBA", image.size), mask))
                draw = ImageDraw.Draw(image)
            stroke_value = element.attrib.get("stroke")
            if stroke_value:
                stroke_width = round(float(element.attrib.get("stroke-width", 1)) * SCALE)
                for part in parts:
                    draw.line(part + [part[0]], fill=color(stroke_value), width=stroke_width, joint="curve")
        elif tag == "circle":
            cx = float(element.attrib["cx"]) * SCALE
            cy = float(element.attrib["cy"]) * SCALE
            radius = float(element.attrib["r"]) * SCALE
            draw.ellipse((cx - radius, cy - radius, cx + radius, cy + radius),
                         fill=color(element.attrib["fill"]))
        elif tag == "text":
            x = float(element.attrib["x"]) * SCALE
            y = float(element.attrib["y"]) * SCALE
            size = round(float(element.attrib.get("font-size", 12)) * SCALE)
            font = ImageFont.truetype(FONT, size)
            anchor = "ms" if element.attrib.get("text-anchor") == "middle" else "ls"
            draw.text((x, y), element.text or "", font=font,
                      fill=color(element.attrib.get("fill", "#000000")), anchor=anchor)

    target.parent.mkdir(parents=True, exist_ok=True)
    image.convert("RGB").save(target)


if __name__ == "__main__":
    render(Path(sys.argv[1]), Path(sys.argv[2]))
