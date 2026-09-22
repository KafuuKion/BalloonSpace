"""验证边界接触刚度会随内部三角形细分变化的最小算例。"""

area = 1.0
mu = 1.0
d_hat = 1.0

# 原三角形ABC的边界顶点A，面积份额为A/3。
coarse_share = area / 3.0
# 在ABC内插重心G后，A只关联ABG和ACG两个三角形，各为A/3。
refined_share = (area / 3.0 + area / 3.0) / 3.0

coarse_kappa = mu * coarse_share / (d_hat * d_hat)
refined_kappa = mu * refined_share / (d_hat * d_hat)

assert abs(refined_share / coarse_share - 2.0 / 3.0) < 1e-15
assert abs(refined_kappa / coarse_kappa - 2.0 / 3.0) < 1e-15
print(f"coarseShare={coarse_share:.12g} refinedShare={refined_share:.12g} ratio={refined_share / coarse_share:.12g}")
print(f"coarseKappa={coarse_kappa:.12g} refinedKappa={refined_kappa:.12g} ratio={refined_kappa / coarse_kappa:.12g}")
