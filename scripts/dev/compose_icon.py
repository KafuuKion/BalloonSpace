#!/usr/bin/env python3
"""应用图标程序化合成（需求7）。

**不调用任何生成图像的能力**：气球本体（含高光）来自本项目自己的Metal离屏渲染管线
（`RenderPreview.renderIcon`落在`Resources/AppIcon/layers/02-balloon.png`等三张PNG），
这里只做纯算法的图层合成——渐变、高斯模糊、alpha合成、squircle蒙版，全部是确定性公式，
不涉及任何图像生成模型。

用法：
    python3 scripts/dev/compose_icon.py

输入：Resources/AppIcon/layers/02-balloon.png（气球本体，含高光，透明背景）
      Resources/AppIcon/layers/03-highlight.png（单独提出的高光近似图，仅供参考，不参与合成）
      Resources/AppIcon/layers/balloon-alpha-mask.png（气球轮廓的alpha遮罩，供投影用）
输出：Resources/AppIcon/layers/00-backdrop.png、01-shadow.png（新增两层）
      Resources/AppIcon/AppIcon-1024.png（合成结果）
      Resources/AppIcon/AppIcon.iconset/（10张缩放图，供`iconutil -c icns`用）
      Resources/AppIcon/AppIcon.psd（若pytoshop可用）
"""
from __future__ import annotations

import pathlib
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = pathlib.Path(__file__).resolve().parents[2]
ICON_DIR = ROOT / "Resources" / "AppIcon"
LAYERS_DIR = ICON_DIR / "layers"

CANVAS = 1024
# macOS图标网格：824×824的圆角方形卡片居中（决策见README「图层参数」一节）
CARD_SIZE = 824
CARD_OFFSET = (CANVAS - CARD_SIZE) // 2  # 100
CARD_RADIUS = 185
SUPERSAMPLE = 4

# 背板渐变：暖白到暖灰褐，与气球「蓝色」（#719EF9，色相约221度、饱和度约92%）的色相刻意拉开
# （互补色系一冷一暖），亮部对齐渲染管线里高光落在的右上角，让背板与主体的受光方向一致。
BACKDROP_LIGHT = (0xF7, 0xF1, 0xE8)  # 右上角（亮）
BACKDROP_DARK = (0xD9, 0xCB, 0xC0)   # 左下角（暗）

# 投影：由气球alpha遮罩模糊而来，偏移方向与背板暗部同向（左下，即光源反方向），
# 颜色用深靛蓝而不是纯黑，落在暖色背板上不会显脏。
SHADOW_BLUR_RADIUS = 26
SHADOW_OFFSET = (-14, 30)
SHADOW_OPACITY = 0.30
SHADOW_TINT = (0x1B, 0x25, 0x40)


def rounded_rect_mask(size: tuple[int, int], rect: tuple[int, int, int, int], radius: int) -> Image.Image:
    """超采样画圆角矩形再缩小，边缘才不会有锯齿（PIL的`rounded_rectangle`本身没有抗锯齿）。"""
    w, h = size
    ss = SUPERSAMPLE
    big = Image.new("L", (w * ss, h * ss), 0)
    draw = ImageDraw.Draw(big)
    x0, y0, x1, y1 = rect
    draw.rounded_rectangle([x0 * ss, y0 * ss, x1 * ss - 1, y1 * ss - 1], radius=radius * ss, fill=255)
    return big.resize((w, h), Image.LANCZOS)


def make_backdrop(card_mask: Image.Image) -> Image.Image:
    """卡片背板：对角渐变（右上亮到左下暗），只在squircle范围内可见。"""
    xx, yy = np.meshgrid(np.arange(CANVAS), np.arange(CANVAS))
    # 从右上角(CANVAS-1,0)到左下角(0,CANVAS-1)的方向上做线性插值
    dx, dy = -(CANVAS - 1), (CANVAS - 1)
    t = ((xx - (CANVAS - 1)) * dx + (yy - 0) * dy) / float(dx * dx + dy * dy)
    t = np.clip(t, 0.0, 1.0)
    rgb = np.zeros((CANVAS, CANVAS, 3), dtype=np.uint8)
    for c in range(3):
        rgb[:, :, c] = (BACKDROP_LIGHT[c] + (BACKDROP_DARK[c] - BACKDROP_LIGHT[c]) * t).astype(np.uint8)
    alpha = np.array(card_mask, dtype=np.uint8)
    rgba = np.dstack([rgb, alpha])
    return Image.fromarray(rgba, mode="RGBA")


def make_shadow(alpha_mask_path: pathlib.Path, card_mask: Image.Image) -> Image.Image:
    """投影层：alpha遮罩位移+高斯模糊，按`SHADOW_OPACITY`定最大不透明度，裁到卡片范围内。"""
    mask = Image.open(alpha_mask_path).convert("L")
    if mask.size != (CANVAS, CANVAS):
        mask = mask.resize((CANVAS, CANVAS), Image.LANCZOS)
    shifted = Image.new("L", (CANVAS, CANVAS), 0)
    shifted.paste(mask, SHADOW_OFFSET)
    blurred = shifted.filter(ImageFilter.GaussianBlur(radius=SHADOW_BLUR_RADIUS))
    alpha = (np.array(blurred, dtype=np.float64) * SHADOW_OPACITY).clip(0, 255).astype(np.uint8)
    # 裁到卡片范围内：不然模糊会让投影溢出squircle的边界，在透明画布上飘着一圈灰
    card_alpha = np.array(card_mask, dtype=np.float64) / 255.0
    alpha = (alpha.astype(np.float64) * card_alpha).astype(np.uint8)
    rgb = np.zeros((CANVAS, CANVAS, 3), dtype=np.uint8)
    for c in range(3):
        rgb[:, :, c] = SHADOW_TINT[c]
    rgba = np.dstack([rgb, alpha])
    return Image.fromarray(rgba, mode="RGBA")


def compose() -> Image.Image:
    balloon_path = LAYERS_DIR / "02-balloon.png"
    mask_path = LAYERS_DIR / "balloon-alpha-mask.png"
    if not balloon_path.exists() or not mask_path.exists():
        sys.exit(f"缺少渲染层，先跑Swift侧的RenderPreview.renderIcon落盘到{LAYERS_DIR}")

    card_rect = (CARD_OFFSET, CARD_OFFSET, CARD_OFFSET + CARD_SIZE, CARD_OFFSET + CARD_SIZE)
    card_mask = rounded_rect_mask((CANVAS, CANVAS), card_rect, CARD_RADIUS)

    backdrop = make_backdrop(card_mask)
    shadow = make_shadow(mask_path, card_mask)
    balloon = Image.open(balloon_path).convert("RGBA")
    if balloon.size != (CANVAS, CANVAS):
        balloon = balloon.resize((CANVAS, CANVAS), Image.LANCZOS)

    backdrop.save(LAYERS_DIR / "00-backdrop.png")
    shadow.save(LAYERS_DIR / "01-shadow.png")

    final = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    final = Image.alpha_composite(final, backdrop)
    final = Image.alpha_composite(final, shadow)
    final = Image.alpha_composite(final, balloon)
    return final


def write_iconset(final: Image.Image) -> pathlib.Path:
    """标准10项iconset，供`iconutil -c icns`用。"""
    iconset_dir = ICON_DIR / "AppIcon.iconset"
    iconset_dir.mkdir(parents=True, exist_ok=True)
    sizes = [
        (16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
        (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
        (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
        (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
        (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png"),
    ]
    for size, name in sizes:
        img = final if size == CANVAS else final.resize((size, size), Image.LANCZOS)
        img.save(iconset_dir / name)
    return iconset_dir


def write_psd() -> bool:
    """尝试写PSD（分层，供Affinity重新组装）。失败（没装pytoshop、或环境不支持）就返回False，
    调用方据此只交付分层PNG。"""
    try:
        import pytoshop
        from pytoshop import enums
        from pytoshop.user import nested_layers
    except ImportError:
        return False

    def channels_for(img: Image.Image) -> dict:
        arr = np.array(img.convert("RGBA"))
        return {
            0: arr[:, :, 0].copy(),
            1: arr[:, :, 1].copy(),
            2: arr[:, :, 2].copy(),
            -1: arr[:, :, 3].copy(),
        }

    names = [
        ("00-backdrop.png", "背板 backdrop", True, 255),
        ("01-shadow.png", "投影 shadow", True, 255),
        ("02-balloon.png", "气球（含高光）balloon", True, 255),
        ("03-highlight.png", "高光参考层（不叠加，仅供调参）highlight-reference", False, 255),
    ]
    layers = []
    for filename, label, visible, opacity in names:
        path = LAYERS_DIR / filename
        img = Image.open(path).convert("RGBA")
        if img.size != (CANVAS, CANVAS):
            img = img.resize((CANVAS, CANVAS), Image.LANCZOS)
        layers.append(nested_layers.Image(
            name=label, visible=visible, opacity=opacity,
            top=0, left=0, bottom=CANVAS, right=CANVAS,
            channels=channels_for(img),
        ))

    # compression=raw：pytoshop 1.2.1的RLE路径依赖未安装的`packbits`包，写盘时会抛`NameError`；
    # raw体积更大但不依赖它，PSD本身能被Affinity/Photoshop正常打开。
    psd = nested_layers.nested_layers_to_psd(layers, enums.ColorMode.rgb, size=(CANVAS, CANVAS),
                                             compression=enums.Compression.raw)
    out_path = ICON_DIR / "AppIcon.psd"
    with open(out_path, "wb") as f:
        psd.write(f)
    return True


def main() -> int:
    LAYERS_DIR.mkdir(parents=True, exist_ok=True)
    final = compose()
    final.save(ICON_DIR / "AppIcon-1024.png")
    print(f"写入 {ICON_DIR / 'AppIcon-1024.png'}")

    iconset_dir = write_iconset(final)
    print(f"写入 {iconset_dir}（10项）")

    icns_path = ICON_DIR.parent / "AppIcon.icns"
    result = subprocess.run(["iconutil", "-c", "icns", str(iconset_dir), "-o", str(icns_path)],
                            capture_output=True, text=True)
    if result.returncode != 0:
        print(f"iconutil失败：{result.stderr}", file=sys.stderr)
        return 1
    print(f"写入 {icns_path}")

    if write_psd():
        print(f"写入 {ICON_DIR / 'AppIcon.psd'}")
    else:
        print("pytoshop不可用，跳过PSD，只交付分层PNG")
    return 0


if __name__ == "__main__":
    sys.exit(main())
