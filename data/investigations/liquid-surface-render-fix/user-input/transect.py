"""需求方参考图的水平横切读数。重跑：python3 transect.py > transect.txt"""
from PIL import Image
import numpy as np
im = Image.open("water-balloon-appearance-2026-09-19.png").convert("RGB")
a = np.asarray(im).astype(float)
mask = (a[:, :, 2] - a[:, :, 0]) > 12
ys, xs = np.nonzero(mask)
cy = int(np.median(ys))
row, m = a[cy], mask[cy]
idx = np.nonzero(m)[0]
print("size %dx%d  横切y=%d  球体x范围 %d..%d" % (a.shape[1], a.shape[0], cy, idx.min(), idx.max()))
print("   x    R    G    B    V  B-R     S")
for t in np.linspace(idx.min() + 2, idx.max() - 2, 16):
    x = int(t)
    r, g, b = row[x]
    v, mn = max(r, g, b), min(r, g, b)
    print("%4d %4.0f %4.0f %4.0f %4.0f %4.0f %6.2f" % (x, r, g, b, v, b - r, 0 if v == 0 else (v - mn) / v))
