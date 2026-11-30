"""Belgian Lambert 72 (EPSG:31370) projection, pure Python, no dependencies.

Why this exists
---------------
Infrabel publishes track geometry natively in Lambert 72 (EPSG:31370) and warns
that the WGS84 copy on the portal has already been reprojected and lost
accuracy. So every Infrabel coordinate stays in Lambert 72 throughout the
pipeline and is never round-tripped through WGS84.

Two conversions are genuinely needed:

  * Lambert 72 <-> WGS84, to place GTFS stops, OpenStreetMap scenery and weather
    lookups against the Lambert 72 track geometry.
  * Lambert 72 -> game world metres, which is a translation plus a rotation by
    the grid convergence (see tools/build_route.py). No reprojection.

Two things make this non-obvious, and both are easy to get wrong:

1. EPSG:31370 is *BD72* / Belgian Lambert 72, not "WGS84 projected". A correct
   conversion needs the BD72 <-> WGS84 datum shift. Omitting it puts every point
   ~180 m out. Verified: see tools/verify_datum.py.

2. The shift is a 7-parameter Helmert whose rotation signs depend on the
   convention. The parameters below are the NGI/EPSG set for BD72 -> WGS84 in
   the position-vector convention; we need the opposite direction, so all seven
   are negated. Verified residual against 8461 Infrabel control vertices:
   5.5 cm maximum.

Ellipsoids: WGS84 uses GRS80; BD72 uses International 1924 (Hayford).
"""

from __future__ import annotations

import math

# --- Ellipsoids --------------------------------------------------------------
# International 1924 / Hayford, used by BD72 and therefore by Lambert 72.
A = 6378388.0
INV_F = 297.0
F = 1.0 / INV_F
E2 = 2.0 * F - F * F
E = math.sqrt(E2)

# WGS84 / GRS80, used only inside the datum shift.
A_WGS = 6378137.0
F_WGS = 1.0 / 298.257223563
E2_WGS = 2.0 * F_WGS - F_WGS * F_WGS

# --- Lambert Conformal Conic 2SP parameters (EPSG:31370) ---------------------
LAT_0 = math.radians(90.0)                 # origin at the pole
LON_0 = math.radians(4.367486666666666)    # 4d22'02.952"E, Brussels meridian
LAT_1 = math.radians(51.16666666666667)    # first standard parallel, 51d10'N
LAT_2 = math.radians(49.83333333333334)    # second standard parallel, 49d50'N
X_0 = 150000.013                           # false easting  (m)
Y_0 = 5400088.438                          # false northing (m)

_M1 = math.cos(LAT_1) / math.sqrt(1.0 - E2 * math.sin(LAT_1) ** 2)
_M2 = math.cos(LAT_2) / math.sqrt(1.0 - E2 * math.sin(LAT_2) ** 2)
_T1 = math.tan(math.pi / 4.0 - LAT_1 / 2.0) / (
    (1.0 - E * math.sin(LAT_1)) / (1.0 + E * math.sin(LAT_1))
) ** (E / 2.0)
_T2 = math.tan(math.pi / 4.0 - LAT_2 / 2.0) / (
    (1.0 - E * math.sin(LAT_2)) / (1.0 + E * math.sin(LAT_2))
) ** (E / 2.0)

N = (math.log(_M1) - math.log(_M2)) / (math.log(_T1) - math.log(_T2))
F_CONST = _M1 / (N * _T1 ** N)

# --- BD72 -> WGS84 Helmert, then negated for WGS84 -> BD72 -------------------
# Published NGI/EPSG set, position-vector convention, BD72 -> WGS84:
#   tx,ty,tz (m) = -106.868628, 52.297783, -103.723893
#   rx,ry,rz (") =    0.336570, -0.456955,    1.842183
#   ds (ppm)     =    1.274
# We need WGS84 -> BD72, so every term is negated.
HELMERT_WGS84_TO_BD72 = (
    106.868628,   # tx m
    -52.297783,   # ty m
    103.723893,   # tz m
    -0.336570,    # rx arcsec
    0.456955,     # ry arcsec
    -1.842183,    # rz arcsec
    -1.274,       # scale ppm
)

__all__ = [
    "A", "F", "E2", "LAT_0", "LON_0", "LAT_1", "LAT_2", "X_0", "Y_0", "N",
    "bd72_to_lambert72", "lambert72_to_bd72",
    "wgs84_to_lambert72", "lambert72_to_wgs84",
    "grid_convergence_deg", "true_bearing_deg",
]


# ---------------------------------------------------------------------------
# Geodetic <-> ECEF
# ---------------------------------------------------------------------------
def _geodetic_to_ecef(lat_deg, lon_deg, h, a, f):
    lat, lon = math.radians(lat_deg), math.radians(lon_deg)
    e2 = 2.0 * f - f * f
    n = a / math.sqrt(1.0 - e2 * math.sin(lat) ** 2)
    return (
        (n + h) * math.cos(lat) * math.cos(lon),
        (n + h) * math.cos(lat) * math.sin(lon),
        (n * (1.0 - e2) + h) * math.sin(lat),
    )


def _ecef_to_geodetic(x, y, z, a, f):
    e2 = 2.0 * f - f * f
    lon = math.atan2(y, x)
    p = math.hypot(x, y)
    lat = math.atan2(z, p * (1.0 - e2))
    h = 0.0
    for _ in range(20):
        n = a / math.sqrt(1.0 - e2 * math.sin(lat) ** 2)
        h = p / math.cos(lat) - n
        lat_new = math.atan2(z, p * (1.0 - e2 * n / (n + h)))
        if abs(lat_new - lat) < 1e-14:
            lat = lat_new
            break
        lat = lat_new
    return math.degrees(lat), math.degrees(lon), h


def _helmert(x, y, z, p):
    """Position-vector 7-parameter Helmert, small-angle rotation matrix."""
    tx, ty, tz, rx, ry, rz, ds = p
    rx, ry, rz = (math.radians(v / 3600.0) for v in (rx, ry, rz))
    s = 1.0 + ds * 1e-6
    return (
        tx + s * (x - rz * y + ry * z),
        ty + s * (rz * x + y - rx * z),
        tz + s * (-ry * x + rx * y + z),
    )


def _helmert_inverse(x, y, z, p):
    """Inverse of _helmert, by fixed-point iteration (exact to well below 1 mm)."""
    tx, ty, tz, rx, ry, rz, ds = p
    rx, ry, rz = (math.radians(v / 3600.0) for v in (rx, ry, rz))
    s = 1.0 + ds * 1e-6
    x0, y0, z0 = x - tx, y - ty, z - tz
    for _ in range(6):
        x = (x0 + s * (rz * y - ry * z)) / s
        y = (y0 + s * (-rz * x + rx * z)) / s
        z = (z0 + s * (ry * x - rx * y)) / s
    return x, y, z


# ---------------------------------------------------------------------------
# Lambert 72 projection on the BD72 ellipsoid (no datum shift)
# ---------------------------------------------------------------------------
def bd72_to_lambert72(lat: float, lon: float) -> tuple[float, float]:
    """BD72 geographic degrees -> Lambert 72 easting/northing in metres."""
    phi = math.radians(lat)
    lam = math.radians(lon)
    t = math.tan(math.pi / 4.0 - phi / 2.0) / (
        (1.0 - E * math.sin(phi)) / (1.0 + E * math.sin(phi))
    ) ** (E / 2.0)
    rho = A * F_CONST * t ** N
    theta = N * (lam - LON_0)
    # The cone apex is at the pole, so rho_0 = 0 and Y_0 carries the offset.
    return X_0 + rho * math.sin(theta), Y_0 - rho * math.cos(theta)


def lambert72_to_bd72(x: float, y: float) -> tuple[float, float]:
    """Lambert 72 easting/northing -> BD72 geographic degrees (lat, lon)."""
    dx = x - X_0
    dy = -(y - Y_0)
    rho = math.copysign(math.hypot(dx, dy), N)
    theta = math.atan2(dx, dy)
    t = (rho / (A * F_CONST)) ** (1.0 / N)
    phi = math.pi / 2.0 - 2.0 * math.atan(t)
    for _ in range(12):
        es = E * math.sin(phi)
        phi_next = math.pi / 2.0 - 2.0 * math.atan(
            t * ((1.0 - es) / (1.0 + es)) ** (E / 2.0)
        )
        if abs(phi_next - phi) < 1e-13:
            phi = phi_next
            break
        phi = phi_next
    return math.degrees(phi), math.degrees(theta / N + LON_0)


# ---------------------------------------------------------------------------
# Full conversions, WGS84 <-> Lambert 72
# ---------------------------------------------------------------------------
def wgs84_to_lambert72(lat: float, lon: float, h: float = 0.0) -> tuple[float, float]:
    """WGS84 geographic degrees -> Lambert 72 easting/northing in metres."""
    x, y, z = _geodetic_to_ecef(lat, lon, h, A_WGS, F_WGS)
    x, y, z = _helmert(x, y, z, HELMERT_WGS84_TO_BD72)
    lat2, lon2, _ = _ecef_to_geodetic(x, y, z, A, F)
    return bd72_to_lambert72(lat2, lon2)


def lambert72_to_wgs84(x: float, y: float) -> tuple[float, float]:
    """Lambert 72 easting/northing -> WGS84 (lat, lon) degrees."""
    lat, lon = lambert72_to_bd72(x, y)
    ex, ey, ez = _geodetic_to_ecef(lat, lon, 0.0, A, F)
    ex, ey, ez = _helmert_inverse(ex, ey, ez, HELMERT_WGS84_TO_BD72)
    lat2, lon2, _ = _ecef_to_geodetic(ex, ey, ez, A_WGS, F_WGS)
    return lat2, lon2


# ---------------------------------------------------------------------------
# Orientation
# ---------------------------------------------------------------------------
def grid_convergence_deg(lat: float, lon: float) -> float:
    """Angle from grid north to true north, in degrees (positive = east)."""
    return math.degrees(N * (math.radians(lon) - LON_0))


def true_bearing_deg(grid_bearing_deg: float, lat: float, lon: float) -> float:
    """Convert a bearing measured on the Lambert 72 grid to a true bearing."""
    return (grid_bearing_deg + grid_convergence_deg(lat, lon)) % 360.0
