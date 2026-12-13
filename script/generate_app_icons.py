#!/usr/bin/env python3
from __future__ import annotations

import json
import math
import subprocess
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter


ROOT = Path(__file__).resolve().parents[1]
MAC_RESOURCES = ROOT / "Sources" / "AgentControlMac" / "Resources"
MAC_ICONSET = MAC_RESOURCES / "AppIcon.iconset"
MAC_ICNS = MAC_RESOURCES / "AppIcon.icns"
IOS_APPICON = (
    ROOT
    / "Sources"
    / "AgentControlCompanion"
    / "Assets.xcassets"
    / "AppIcon.appiconset"
)

BASE_SIZE = 1024
SCALE = 4
IOS_DARK_APPEARANCE = {"appearance": "luminosity", "value": "dark"}


def hex_to_rgba(value: str, alpha: int = 255) -> tuple[int, int, int, int]:
    value = value.lstrip("#")
    return tuple(int(value[index : index + 2], 16) for index in (0, 2, 4)) + (alpha,)


def lerp_color(
    start: tuple[int, int, int, int],
    end: tuple[int, int, int, int],
    amount: float,
) -> tuple[int, int, int, int]:
    return tuple(round(start[index] + (end[index] - start[index]) * amount) for index in range(4))


def rounded_gradient_rect(
    size: int,
    radius: int,
    top: str,
    bottom: str,
) -> Image.Image:
    gradient = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    start = hex_to_rgba(top)
    end = hex_to_rgba(bottom)
    pixels = gradient.load()
    for y in range(size):
        amount = y / max(1, size - 1)
        color = lerp_color(start, end, amount)
        for x in range(size):
            pixels[x, y] = color

    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, size, size), radius=radius, fill=255)
    gradient.putalpha(mask)
    return gradient


def draw_round_line(
    draw: ImageDraw.ImageDraw,
    points: list[tuple[int, int]],
    fill: tuple[int, int, int, int],
    width: int,
) -> None:
    draw.line(points, fill=fill, width=width, joint="curve")
    radius = width // 2
    for x, y in points:
        draw.ellipse((x - radius, y - radius, x + radius, y + radius), fill=fill)


def make_icon(flatten: bool = False, variant: str = "light") -> Image.Image:
    if variant not in {"light", "dark"}:
        raise ValueError(f"unsupported icon variant: {variant}")

    is_dark = variant == "dark"
    palette = {
        "canvas": "#101722" if is_dark else "#ffffff",
        "shadow": (0, 0, 0, 92) if is_dark else (48, 67, 96, 42),
        "body_top": "#172033" if is_dark else "#ffffff",
        "body_bottom": "#0b1220" if is_dark else "#f5f8fb",
        "border": (77, 101, 138, 255) if is_dark else (216, 225, 236, 255),
        "inner_border": (255, 255, 255, 26) if is_dark else (255, 255, 255, 220),
        "prompt": (69, 176, 255, 255) if is_dark else (14, 125, 255, 255),
        "prompt_shadow": (33, 183, 255, 78) if is_dark else (32, 132, 230, 68),
        "bar": (226, 238, 249, 230) if is_dark else (31, 43, 57, 230),
        "node": (36, 213, 231, 255) if is_dark else (18, 199, 209, 255),
        "node_ring": (69, 176, 255, 58) if is_dark else (14, 125, 255, 44),
        "shine": (255, 255, 255, 22) if is_dark else (255, 255, 255, 120),
    }

    canvas_size = BASE_SIZE * SCALE
    canvas = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(canvas)

    inset = 70 * SCALE
    rect = (inset, inset, canvas_size - inset, canvas_size - inset)
    radius = 218 * SCALE

    shadow = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))
    shadow_draw = ImageDraw.Draw(shadow)
    shadow_draw.rounded_rectangle(
        (rect[0], rect[1] + 20 * SCALE, rect[2], rect[3] + 20 * SCALE),
        radius=radius,
        fill=palette["shadow"],
    )
    canvas.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(30 * SCALE)))

    body_size = rect[2] - rect[0]
    body = rounded_gradient_rect(body_size, radius, palette["body_top"], palette["body_bottom"])
    canvas.alpha_composite(body, (rect[0], rect[1]))

    border = ImageDraw.Draw(canvas)
    border.rounded_rectangle(
        rect,
        radius=radius,
        outline=palette["border"],
        width=5 * SCALE,
    )
    border.rounded_rectangle(
        (
            rect[0] + 34 * SCALE,
            rect[1] + 34 * SCALE,
            rect[2] - 34 * SCALE,
            rect[3] - 34 * SCALE,
        ),
        radius=radius - 38 * SCALE,
        outline=palette["inner_border"],
        width=4 * SCALE,
    )

    center = canvas_size // 2
    prompt_shadow = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))
    prompt_shadow_draw = ImageDraw.Draw(prompt_shadow)
    chevron = [
        (center - 122 * SCALE, center - 128 * SCALE),
        (center + 8 * SCALE, center),
        (center - 122 * SCALE, center + 128 * SCALE),
    ]
    draw_round_line(prompt_shadow_draw, chevron, palette["prompt_shadow"], 64 * SCALE)
    canvas.alpha_composite(prompt_shadow.filter(ImageFilter.GaussianBlur(12 * SCALE)))
    draw_round_line(draw, chevron, palette["prompt"], 42 * SCALE)

    bar_y = center + 166 * SCALE
    draw_round_line(
        draw,
        [(center + 10 * SCALE, bar_y), (center + 154 * SCALE, bar_y)],
        palette["bar"],
        25 * SCALE,
    )
    draw.ellipse(
        (
            center - 170 * SCALE,
            bar_y - 14 * SCALE,
            center - 142 * SCALE,
            bar_y + 14 * SCALE,
        ),
        fill=(255, 178, 54, 255),
    )

    for angle in (-42, 222):
        radians = math.radians(angle)
        x = center + round(math.cos(radians) * 248 * SCALE)
        y = center + round(math.sin(radians) * 248 * SCALE)
        draw.ellipse(
            (
                x - 32 * SCALE,
                y - 32 * SCALE,
                x + 32 * SCALE,
                y + 32 * SCALE,
            ),
            fill=palette["node_ring"],
        )
        draw.ellipse(
            (
                x - 14 * SCALE,
                y - 14 * SCALE,
                x + 14 * SCALE,
                y + 14 * SCALE,
            ),
            fill=palette["node"],
        )

    shine = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))
    shine_draw = ImageDraw.Draw(shine)
    shine_draw.rounded_rectangle(
        (rect[0] + 52 * SCALE, rect[1] + 42 * SCALE, rect[2] - 52 * SCALE, center - 28 * SCALE),
        radius=176 * SCALE,
        fill=palette["shine"],
    )
    canvas.alpha_composite(shine)

    icon = canvas.resize((BASE_SIZE, BASE_SIZE), Image.Resampling.LANCZOS)
    if flatten:
        background = Image.new("RGBA", icon.size, hex_to_rgba(palette["canvas"]))
        background.alpha_composite(icon)
        return background.convert("RGB")
    return icon


def save_resized(source: Image.Image, path: Path, size: int) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    source.resize((size, size), Image.Resampling.LANCZOS).save(path)


def ios_pixel_size(image: dict[str, str]) -> int:
    size_value = image["size"].split("x", maxsplit=1)[0]
    scale_value = image.get("scale")
    scale = int(scale_value.removesuffix("x")) if scale_value else 1
    return round(float(size_value) * scale)


def is_dark_icon(image: dict[str, object]) -> bool:
    appearances = image.get("appearances")
    if not isinstance(appearances, list):
        return False
    return any(
        isinstance(item, dict)
        and item.get("appearance") == IOS_DARK_APPEARANCE["appearance"]
        and item.get("value") == IOS_DARK_APPEARANCE["value"]
        for item in appearances
    )


def ios_single_size_contents() -> dict[str, object]:
    return {
        "images": [
            {
                "filename": "AppIcon.png",
                "idiom": "universal",
                "platform": "ios",
                "size": "1024x1024",
            },
            {
                "appearances": [IOS_DARK_APPEARANCE],
                "filename": "AppIcon-Dark.png",
                "idiom": "universal",
                "platform": "ios",
                "size": "1024x1024",
            },
        ],
        "info": {
            "author": "xcode",
            "version": 1,
        },
    }


def main() -> None:
    mac_icon = make_icon(flatten=False, variant="light")
    ios_light_icon = make_icon(flatten=True, variant="light")
    ios_dark_icon = make_icon(flatten=True, variant="dark")

    MAC_RESOURCES.mkdir(parents=True, exist_ok=True)
    MAC_ICONSET.mkdir(parents=True, exist_ok=True)
    mac_icon.save(MAC_RESOURCES / "AppIcon.png")

    mac_sizes = {
        "icon_16x16.png": 16,
        "icon_16x16@2x.png": 32,
        "icon_32x32.png": 32,
        "icon_32x32@2x.png": 64,
        "icon_128x128.png": 128,
        "icon_128x128@2x.png": 256,
        "icon_256x256.png": 256,
        "icon_256x256@2x.png": 512,
        "icon_512x512.png": 512,
        "icon_512x512@2x.png": 1024,
    }
    for filename, size in mac_sizes.items():
        save_resized(mac_icon, MAC_ICONSET / filename, size)

    subprocess.run(
        ["iconutil", "-c", "icns", str(MAC_ICONSET), "-o", str(MAC_ICNS)],
        check=True,
    )

    contents_path = IOS_APPICON / "Contents.json"
    contents = ios_single_size_contents()
    contents_path.write_text(json.dumps(contents, indent=2) + "\n")
    for image in contents["images"]:
        filename = image.get("filename")
        if not filename:
            continue
        source = ios_dark_icon if is_dark_icon(image) else ios_light_icon
        save_resized(source, IOS_APPICON / filename, ios_pixel_size(image))

    print(MAC_RESOURCES / "AppIcon.png")
    print(MAC_ICONSET)
    print(MAC_ICNS)
    print(IOS_APPICON)


if __name__ == "__main__":
    main()
