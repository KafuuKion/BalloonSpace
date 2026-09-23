#!/usr/bin/env python3
"""Static 12-inch spherical-equivalent mass and drag estimate from project constants."""
from math import pi

R = 8.314_462_618                 # J/(mol K)
T = 293.15                        # K
P = 101_325.0                     # Pa
M_AIR = 28.97e-3                   # kg/mol
RHO_WATER = 998.21                 # kg/m^3
DIAMETER = 12.0 * 0.0254          # m
LATEX_MASS = 2.8e-3                # kg
CD_SPHERE = 0.47                   # dimensionless
C_ADDED_SPHERE = 0.5               # dimensionless

radius = DIAMETER / 2
rho_air = P * M_AIR / (R * T)
volume = 4.0 * pi * radius**3 / 3.0
area = pi * radius**2
gas_mass = rho_air * volume
added_mass = C_ADDED_SPHERE * rho_air * volume
water_mass = RHO_WATER * volume
drag_factor = 0.5 * rho_air * CD_SPHERE * area

print(f"diameter_m={DIAMETER:.9f}")
print(f"standard_equivalent_volume_m3={volume:.12f}")
print(f"standard_equivalent_volume_L={volume * 1000:.9f}")
print(f"air_density_kg_m3={rho_air:.12f}")
print(f"latex_mass_g={LATEX_MASS * 1000:.6f}")
print(f"ambient_air_mass_g={gas_mass * 1000:.6f}")
print(f"sphere_added_mass_g={added_mass * 1000:.6f}")
print(f"inertial_total_g={1000 * (LATEX_MASS + gas_mass + added_mass):.6f}")
print(f"full_liquid_water_mass_kg={water_mass:.9f}")
print(f"projected_area_m2={area:.12f}")
print(f"sphere_drag_factor_N_per_(m_s)^2={drag_factor:.12f}")
