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
输出：Resources/AppIcon/layers/00-backdrop.png（含内描边）、00b-sheen.png（玻璃高光弧）、01-shadow.png
      Resources/AppIcon/AppIcon-1024.png（合成结果）
      Resources/AppIcon/AppIcon.iconset/（10张缩放图，供`iconutil -c icns`用）
      Resources/AppIcon/AppIcon.psd（若pytoshop可用）
      Resources/MenuBar/MenuBarIcon.png、MenuBarIcon@2x.png（状态栏模板图剪影，见`make_menu_bar_icon`）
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
MENU_BAR_DIR = ROOT / "Resources" / "MenuBar"

CANVAS = 1024
# macOS图标网格：824×824的圆角方形卡片居中（决策见README「图层参数」一节）
CARD_SIZE = 824
CARD_OFFSET = (CANVAS - CARD_SIZE) // 2  # 100
CARD_RADIUS = 185
SUPERSAMPLE = 4

# 背板渐变（需求方2026-09-18需求：图标显得比较灰暗，改浅色、符合macOS 26 Liquid Glass观感）：
# 纵向、顶部浅冷白到底部浅青灰，不再用旧版「暖白到暖灰褐」的对角渐变。
# 改纵向（而不是继续对角）是因为下面新加的SHEEN（顶部玻璃高光弧）天然是「上亮下暗」的方向，
# 背板也顺着同一方向渐变，两层才像同一个光源打出来的，不会一层斜着一层横着显得割裂。
# 色相跟着气球「青色」（`ColorPreset.defaults[0]`，#5CD2EC，需求方2026-09-18需求1指定的标准态预设）
# 走同色系降饱和降对比，而不是像旧版那样跟气球色刻意拉开互补色——需求方要的是「浅色、通透」，
# 同色系的浅色更贴近Liquid Glass那种「材质本身有点透明地包裹住内容」的观感，
# 互补色的对比反而会显得更「设计感强」而不是更「亮」。
BACKDROP_LIGHT = (0xF4, 0xFB, 0xFB)  # 顶部（亮）：浅冷白，微微偏青
BACKDROP_DARK = (0xDD, 0xEF, 0xF1)   # 底部（暗）：浅青灰，仍然明显偏亮，只是比顶部略沉一点给画面留深度

# 内描边（新增）：卡片边缘一圈更亮的细描边，模拟玻璃切边在光线下的一圈反光——
# Liquid Glass图标常见做法，能让浅色背板在深色/浅色两种系统背景下都读出「这是一片独立的玻璃卡片」的边界，
# 不然纯浅色背板在浅色桌面/Dock上容易和背景糊在一起。
RIM_WIDTH = 2          # 描边线宽（1-2px区间取上限，1px在256/512以下尺寸缩放后基本看不见，2px仍然是「若隐若现」）
RIM_INSET = 3           # 描边中心线到卡片外缘的距离（px），必须让整条线（含半宽）都落在卡片内，不能被squircle蒙版切掉一半
RIM_COLOR = (0xFF, 0xFF, 0xFF)
RIM_OPACITY = 0.55

# 玻璃高光弧（新增）：卡片上半部一层柔和白色弧形反光，模拟玻璃/亚克力卡片顶部受光——
# 用一个比卡片宽、大部分中心在卡片上方画布外的椭圆做底，只露出下半段弧形，再用大半径高斯模糊把
# 硬边缘羽化成渐隐的光带，最后统一乘SHEEN_PEAK_OPACITY把峰值钉在需求的25%-40%区间。
SHEEN_ELLIPSE_MARGIN_X = 60     # 椭圆比卡片左右各宽出多少px，避免椭圆左右边缘在卡片内露出直线感
SHEEN_ELLIPSE_TOP_FRAC = -0.55  # 椭圆顶边＝卡片顶部再往上55%卡片高度（大半个椭圆在画布外）
SHEEN_ELLIPSE_BOTTOM_FRAC = 0.36  # 椭圆底边＝卡片顶部往下36%卡片高度（高光只覆盖卡片上半部，不糊到气球主体的中下段）
SHEEN_BLUR_RADIUS = 70
SHEEN_PEAK_OPACITY = 0.32       # 25%-40%区间取中段，比死板的边界值更像「柔和」而不是「卡着规格上限/下限画」

# 投影：由气球alpha遮罩模糊而来，偏移方向不变（左下）。
# 不透明度从旧版30%降到需求的15%-22%区间（取中段18%）：背板变亮之后，同样30%的投影会显得比背板暗太多，
# 拖累整体明度。颜色也从旧版的深靛蓝（配暖背板用的，靛蓝落在冷色背板上会发闷、显脏）
# 换成气球色本身加深：把气球色「青色」（#5CD2EC）整体乘30%左右亮度得到的深青色（约#1C3F47），同色系加深，
# 投影看起来像「气球自己的影子」而不是「随便叠一块深色」。
SHADOW_BLUR_RADIUS = 26
SHADOW_OFFSET = (-14, 30)
SHADOW_OPACITY = 0.18
SHADOW_TINT = (0x1C, 0x3F, 0x47)

# 菜单栏图标（需求方2026-09-18需求2；同日夜第30批第15条「能否放大一点」重新量过一次）：
# 源直接用`balloon-alpha-mask.png`（同一次`--icon-render`落盘的产物，见上方「输入」注释），
# 不重新截图/重新画——项目原则是"全部图像来自本项目渲染加程序化合成"，菜单栏图标不例外。
# 该mask的灰度值是crystal材质本身的alpha（半透明、边缘因Fresnel而更亮），直接当轮廓alpha用
# 会做出一个"边缘实、中间透"的环形剪影，在16pt模板图上不成形；所以先在原分辨率二值化
# （任何非零覆盖都算"在气球内"），再裁边界框、按`MENU_BAR_PADDING_FRAC`留白、缩小到目标尺寸——
# 缩小这一步的LANCZOS重采样自然产生平滑的抗锯齿边缘，不需要再手工羽化。
# 18pt和36pt(@2x)各自独立从1024px源做一次缩放（不是把18pt再放大2倍），这样@2x在视网膜屏上
# 才是真正更清晰而不是被放大糊掉的18pt。
#
# **第15条三候选的量法与结论**（`data/investigations/pattern-ui-round-2/menubar/README.md`）：
# rabbit-cookie裁剪框是754×592（宽高比1.27，横向的耳朵拉宽了包围盒），在方形画布里贴图
# 天然吃亏在纵向。系统同类「整个剪影即图标」的菜单栏图标（输入法方格图标，实测非SF Symbol细线
# 那一类）纵向占状态栏22pt的约73%；旧参数（0.08留白）只有约59%。仅调`MENU_BAR_PADDING_FRAC`
# （候选甲）或仅加大画布到20/22pt（候选乙）都受756×592这个固有宽高比限制，量出来分别只能到
# 约62%与68%，够不到73%。改用候选丙：`MENU_BAR_CHAMBER_STRETCH`把肩线（两耳与主腔的分界，
# `MENU_BAR_CHAMBER_PIVOT_FRAC`定位置）以下的主腔部分沿纵向按非线性映射向下拉伸，
# 耳朵原样不动、只在肩线附近渐入拉伸量，避免断层；配合把留白从0.08收到0.05，
# 18pt下有效包围盒从16×13升到16×15，纵向占状态栏22pt约68.2%，肉眼判断两耳仍可辨、
# 主腔更圆润饱满，比单纯留白/画布两条路更接近参照，取为默认。
MENU_BAR_MASK_THRESHOLD = 2
MENU_BAR_PADDING_FRAC = 0.05  # 留白比例：候选丙定案值（原0.08，见上方量法）
MENU_BAR_CHAMBER_STRETCH = 1.28  # 主腔向下拉伸的倍率（候选丙）
MENU_BAR_CHAMBER_PIVOT_FRAC = 0.30  # 肩线位置：裁剪框顶部往下的比例，以上（耳朵）不参与拉伸
MENU_BAR_SIZES = ((18, "MenuBarIcon.png"), (36, "MenuBarIcon@2x.png"))


def _stretch_menu_bar_chamber(solid: np.ndarray, stretch: float, pivot_frac: float) -> np.ndarray:
    """候选丙：把二值化剪影「肩线」以下的主腔部分沿纵向拉伸，模拟「主腔向下拉圆一点」。

    只对`make_menu_bar_icon`这一条路径生效，不影响应用图标（`compose()`用的仍是原始
    `02-balloon.png`/`balloon-alpha-mask.png`，气球本体渲染与合成一个字不改）。
    `pivot_frac`以上（耳朵、上半身）原样保留；以下按`y_out -> pivot + (y_out-pivot)/stretch`
    反向映射取原图对应行（双线性插值），越往下被压缩得越靠近原图更浅处，
    即整体向下拉长、越靠下拉伸感越明显，肩线两侧因为是同一个映射函数的极限值
    （`stretch`趋近1处）而没有断层。"""
    ys, xs = np.where(solid > 0)
    x0, y0, x1, y1 = xs.min(), ys.min(), xs.max() + 1, ys.max() + 1
    crop = solid[y0:y1, x0:x1].astype(np.float64)
    h, w = crop.shape
    pivot_y = h * pivot_frac
    extra = (stretch - 1) * (h - pivot_y)
    new_h = int(round(h + extra))
    out = np.zeros((new_h, w), dtype=np.float64)
    for y_out in range(new_h):
        y_in = y_out if y_out < pivot_y else pivot_y + (y_out - pivot_y) / stretch
        y_in = min(max(y_in, 0), h - 1 - 1e-6)
        y0i = int(np.floor(y_in))
        frac = y_in - y0i
        out[y_out] = crop[y0i] * (1 - frac) + crop[min(y0i + 1, h - 1)] * frac
    full = np.zeros((solid.shape[0] + (new_h - h), solid.shape[1]), dtype=np.uint8)
    full[y0:y0 + new_h, x0:x1] = np.clip(out, 0, 255).astype(np.uint8)
    return full


def rounded_rect_mask(size: tuple[int, int], rect: tuple[int, int, int, int], radius: int) -> Image.Image:
    """超采样画圆角矩形再缩小，边缘才不会有锯齿（PIL的`rounded_rectangle`本身没有抗锯齿）。"""
    w, h = size
    ss = SUPERSAMPLE
    big = Image.new("L", (w * ss, h * ss), 0)
    draw = ImageDraw.Draw(big)
    x0, y0, x1, y1 = rect
    draw.rounded_rectangle([x0 * ss, y0 * ss, x1 * ss - 1, y1 * ss - 1], radius=radius * ss, fill=255)
    return big.resize((w, h), Image.LANCZOS)


def rounded_rect_stroke_mask(size: tuple[int, int], rect: tuple[int, int, int, int],
                              radius: int, width: int) -> Image.Image:
    """同`rounded_rect_mask`的超采样思路，但画描边而不是填充——供内描边用，线宽在缩小后仍保持平滑。"""
    w, h = size
    ss = SUPERSAMPLE
    big = Image.new("L", (w * ss, h * ss), 0)
    draw = ImageDraw.Draw(big)
    x0, y0, x1, y1 = rect
    draw.rounded_rectangle([x0 * ss, y0 * ss, x1 * ss - 1, y1 * ss - 1],
                           radius=radius * ss, outline=255, width=max(1, width * ss))
    return big.resize((w, h), Image.LANCZOS)


def make_inner_rim(card_rect: tuple[int, int, int, int]) -> Image.Image:
    """卡片边缘内侧一圈更亮描边（见上方`RIM_*`常量的理由）。描边中心线整体向卡片内侧收进
    `RIM_INSET`px，确保连同线宽在内都落在squircle范围内，不会被外面裁掉半条线。"""
    x0, y0, x1, y1 = card_rect
    rim_rect = (x0 + RIM_INSET, y0 + RIM_INSET, x1 - RIM_INSET, y1 - RIM_INSET)
    rim_radius = max(1, CARD_RADIUS - RIM_INSET)
    rim_mask = rounded_rect_stroke_mask((CANVAS, CANVAS), rim_rect, rim_radius, RIM_WIDTH)
    alpha = (np.array(rim_mask, dtype=np.float64) * RIM_OPACITY).clip(0, 255).astype(np.uint8)
    rgb = np.zeros((CANVAS, CANVAS, 3), dtype=np.uint8)
    for c in range(3):
        rgb[:, :, c] = RIM_COLOR[c]
    return Image.fromarray(np.dstack([rgb, alpha]), mode="RGBA")


def make_backdrop(card_mask: Image.Image, card_rect: tuple[int, int, int, int]) -> Image.Image:
    """卡片背板：纵向渐变（顶部亮到底部暗，方向理由见`BACKDROP_*`常量注释），只在squircle范围内可见，
    叠上内描边（`make_inner_rim`）后返回——两者本来就是同一张「背板」视觉上的一体，不必分成两个PSD层。"""
    xx, yy = np.meshgrid(np.arange(CANVAS), np.arange(CANVAS))
    t = yy / float(CANVAS - 1)
    rgb = np.zeros((CANVAS, CANVAS, 3), dtype=np.uint8)
    for c in range(3):
        rgb[:, :, c] = (BACKDROP_LIGHT[c] + (BACKDROP_DARK[c] - BACKDROP_LIGHT[c]) * t).astype(np.uint8)
    alpha = np.array(card_mask, dtype=np.uint8)
    rgba = np.dstack([rgb, alpha])
    backdrop = Image.fromarray(rgba, mode="RGBA")
    return Image.alpha_composite(backdrop, make_inner_rim(card_rect))


def make_sheen(card_mask: Image.Image) -> Image.Image:
    """玻璃高光弧：见上方`SHEEN_*`常量注释。用一个大半截在画布外的椭圆做底、高斯模糊羽化边缘，
    再按峰值归一化后乘`SHEEN_PEAK_OPACITY`，保证不管椭圆多大，弧形最亮处的不透明度都精确落在目标值上，
    而不会因为模糊半径/椭圆尺寸的变化意外把峰值顶到超过40%或压到低于25%。"""
    ex0 = CARD_OFFSET - SHEEN_ELLIPSE_MARGIN_X
    ex1 = CARD_OFFSET + CARD_SIZE + SHEEN_ELLIPSE_MARGIN_X
    ey0 = CARD_OFFSET + CARD_SIZE * SHEEN_ELLIPSE_TOP_FRAC
    ey1 = CARD_OFFSET + CARD_SIZE * SHEEN_ELLIPSE_BOTTOM_FRAC
    base = Image.new("L", (CANVAS, CANVAS), 0)
    ImageDraw.Draw(base).ellipse([ex0, ey0, ex1, ey1], fill=255)
    blurred = base.filter(ImageFilter.GaussianBlur(radius=SHEEN_BLUR_RADIUS))
    arr = np.array(blurred, dtype=np.float64)
    peak = arr.max()
    if peak > 0:
        arr = arr / peak
    alpha = (arr * SHEEN_PEAK_OPACITY * 255).clip(0, 255)
    card_alpha = np.array(card_mask, dtype=np.float64) / 255.0
    alpha = (alpha * card_alpha).astype(np.uint8)
    rgb = np.full((CANVAS, CANVAS, 3), 255, dtype=np.uint8)
    return Image.fromarray(np.dstack([rgb, alpha]), mode="RGBA")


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


def make_menu_bar_icon() -> pathlib.Path:
    """状态栏模板图（黑色剪影+透明背景，`NSImage.isTemplate = true`交给AppKit按系统外观上色）。
    见上方`MENU_BAR_*`常量注释：源是`balloon-alpha-mask.png`，先二值化再裁边界框、留白、缩小。"""
    mask_path = LAYERS_DIR / "balloon-alpha-mask.png"
    if not mask_path.exists():
        sys.exit(f"缺少{mask_path}，先跑Swift侧的RenderPreview.renderIcon")
    mask = Image.open(mask_path).convert("L")
    arr = np.array(mask)
    solid = np.where(arr > MENU_BAR_MASK_THRESHOLD, 255, 0).astype(np.uint8)
    # 候选丙定案（第15条）：主腔向下拉圆一点，只影响这一条菜单栏图标路径，见上方常量注释
    solid = _stretch_menu_bar_chamber(solid, MENU_BAR_CHAMBER_STRETCH, MENU_BAR_CHAMBER_PIVOT_FRAC)
    ys, xs = np.where(solid > 0)
    if len(xs) == 0:
        sys.exit(f"{mask_path}里没有找到气球轮廓（全零）")
    x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
    crop = Image.fromarray(solid, "L").crop((x0, y0, x1, y1))

    w, h = crop.size
    pad = round(max(w, h) * MENU_BAR_PADDING_FRAC)
    padded = Image.new("L", (w + 2 * pad, h + 2 * pad), 0)
    padded.paste(crop, (pad, pad))

    MENU_BAR_DIR.mkdir(parents=True, exist_ok=True)
    for size, filename in MENU_BAR_SIZES:
        scale = size / max(padded.size)
        rw = max(1, round(padded.size[0] * scale))
        rh = max(1, round(padded.size[1] * scale))
        resized = padded.resize((rw, rh), Image.LANCZOS)
        canvas = Image.new("L", (size, size), 0)
        canvas.paste(resized, ((size - rw) // 2, (size - rh) // 2))
        alpha = np.array(canvas, dtype=np.uint8)
        rgba = np.zeros((size, size, 4), dtype=np.uint8)  # RGB=0（纯黑），模板图颜色本就由AppKit接管
        rgba[:, :, 3] = alpha
        Image.fromarray(rgba, "RGBA").save(MENU_BAR_DIR / filename)
    return MENU_BAR_DIR


def compose() -> Image.Image:
    balloon_path = LAYERS_DIR / "02-balloon.png"
    mask_path = LAYERS_DIR / "balloon-alpha-mask.png"
    if not balloon_path.exists() or not mask_path.exists():
        sys.exit(f"缺少渲染层，先跑Swift侧的RenderPreview.renderIcon落盘到{LAYERS_DIR}")

    card_rect = (CARD_OFFSET, CARD_OFFSET, CARD_OFFSET + CARD_SIZE, CARD_OFFSET + CARD_SIZE)
    card_mask = rounded_rect_mask((CANVAS, CANVAS), card_rect, CARD_RADIUS)

    backdrop = make_backdrop(card_mask, card_rect)
    sheen = make_sheen(card_mask)
    shadow = make_shadow(mask_path, card_mask)
    balloon = Image.open(balloon_path).convert("RGBA")
    if balloon.size != (CANVAS, CANVAS):
        balloon = balloon.resize((CANVAS, CANVAS), Image.LANCZOS)

    backdrop.save(LAYERS_DIR / "00-backdrop.png")
    sheen.save(LAYERS_DIR / "00b-sheen.png")
    shadow.save(LAYERS_DIR / "01-shadow.png")

    final = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    final = Image.alpha_composite(final, backdrop)
    final = Image.alpha_composite(final, sheen)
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
        ("00-backdrop.png", "背板（含内描边） backdrop", True, 255),
        ("00b-sheen.png", "玻璃高光弧 sheen", True, 255),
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

    menu_bar_dir = make_menu_bar_icon()
    print(f"写入 {menu_bar_dir}（MenuBarIcon.png 18×18、MenuBarIcon@2x.png 36×36）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
