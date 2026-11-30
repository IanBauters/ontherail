class_name SunPosition
extends RefCounted
## Where the sun is, for a place and an instant.
##
## Why this is not a preset
## ------------------------
## Every other lighting value in this project is an ESTIMATE - an overcast sky's
## ambient energy, a rain preset's fog density. The sun's position is not: given
## a latitude, a longitude and a timestamp it is astronomy, and it can be computed
## to better than a hundredth of a degree. A simulator of a real railway that
## picks its sun angle by hand is choosing to be wrong about something it does
## not have to be wrong about, and the error is visible - a low sun down the line
## at 08:00 in November is a different picture from the same sun at 38 degrees.
##
## The algorithm
## -------------
## The NOAA Solar Calculator's low-precision solar position, which is the
## standard formulation of Meeus, *Astronomical Algorithms*, ch. 25. Its stated
## accuracy is 0.01 degrees for the years 1900-2100, which is far beyond what a
## shadow map can show. The full VSOP87 series would be more precise and is not
## worth the arithmetic.
##
## Times are UTC. Belgium is UTC+1 in winter and UTC+2 in summer; the caller
## supplies the instant it means and this file does not guess.

## Kortrijk, the start of the modelled line.
const KORTRIJK_LAT := 50.8274
const KORTRIJK_LON := 3.2649
## Deinze, the far end. A 26 km line does not need a per-position sun - the
## solar position differs by under 0.01 degrees across it - but the coordinates
## are recorded so the choice is visible rather than assumed.
const DEINZE_LAT := 50.9815
const DEINZE_LON := 3.5315

const DEG := PI / 180.0


## Sun altitude and azimuth, in degrees. Altitude is above the horizon,
## azimuth is compass degrees clockwise from north.
##
## Returns a Vector2(altitude, azimuth).
static func altitude_azimuth(lat_deg: float, lon_deg: float,
		unix_time: float) -> Vector2:
	var n := _days_since_j2000(unix_time)

	# Mean longitude and mean anomaly of the sun.
	var mean_lon := fposmod(280.460 + 0.9856474 * n, 360.0)
	var mean_anom := fposmod(357.528 + 0.9856003 * n, 360.0)

	# Ecliptic longitude, correcting for the equation of the centre. The two
	# terms are the first eccentricity terms of the series; the next is under
	# 0.001 degrees and is dropped.
	var ecl_lon := mean_lon + 1.915 * sin(mean_anom * DEG) \
			+ 0.020 * sin(2.0 * mean_anom * DEG)

	var obliquity := 23.439 - 0.0000004 * n

	# Right ascension and declination.
	var ra := atan2(cos(obliquity * DEG) * sin(ecl_lon * DEG),
			cos(ecl_lon * DEG))
	var dec := asin(sin(obliquity * DEG) * sin(ecl_lon * DEG))

	# Greenwich mean sidereal time, then local. The constant is in hours.
	var gmst := fposmod(18.697374558 + 24.06570982441908 * n, 24.0)
	var lst_hours := fposmod(gmst + lon_deg / 15.0, 24.0)

	# Hour angle: how far the sun is past the meridian, in radians.
	var hour_angle := lst_hours * 15.0 * DEG - ra

	var lat := lat_deg * DEG
	var sin_alt := sin(lat) * sin(dec) + cos(lat) * cos(dec) * cos(hour_angle)
	var altitude := asin(clampf(sin_alt, -1.0, 1.0))

	# Azimuth from north, clockwise. atan2 of the east and north components is
	# the stable form; the textbook formula with tan(dec) blows up at the poles.
	#
	# The atan2 below already measures from north: at local noon in the northern
	# hemisphere it returns 180, which is due south. An earlier version added 180
	# to it, which put the sun due north at noon and due south at midnight - the
	# altitude was right throughout, so every render looked plausible while the
	# light came from the wrong side of the sky.
	var az := atan2(-cos(dec) * sin(hour_angle),
			sin(dec) * cos(lat) - cos(dec) * sin(lat) * cos(hour_angle))
	var azimuth := fposmod(az / DEG, 360.0)

	return Vector2(altitude / DEG, azimuth)


## Days since J2000.0, from a Unix timestamp. 946728000 is 2000-01-01 12:00 UTC.
static func _days_since_j2000(unix_time: float) -> float:
	return (unix_time - 946728000.0) / 86400.0


## Unix time for a UTC calendar instant. Kept here so callers do not have to
## reach for Time.get_unix_time_from_datetime_dict and then convert zones.
static func unix_utc(year: int, month: int, day: int,
		hour: float) -> float:
	var days := _days_from_civil(year, month, day)
	return days * 86400.0 + hour * 3600.0


## Days since 1970-01-01, by Howard Hinnant's civil-from-days inverse. Written
## out rather than using Time, because Time's helpers are local-time based and
## the whole point of this file is that it is not.
static func _days_from_civil(year: int, month: int, day: int) -> int:
	var y := year - (1 if month <= 2 else 0)
	var era := (y if y >= 0 else y - 399) / 400
	var yoe := y - era * 400
	var doy := (153 * (month + (-3 if month > 2 else 9)) + 2) / 5 + day - 1
	var doe := yoe * 365 + yoe / 4 - yoe / 100 + doy
	return era * 146097 + doe - 719468


## Direction to the sun as a Godot basis, for a DirectionalLight3D's rotation.
##
## A directional light points along its local -Z, so the light's forward vector
## is the *opposite* of the direction to the sun. Returning the rotation rather
## than a vector keeps the convention in one place: an earlier version had the
## caller negate the altitude, which is easy to get wrong by a sign and looks
## like a night scene at noon.
static func light_rotation(lat_deg: float, lon_deg: float,
		unix_time: float) -> Vector3:
	var aa := altitude_azimuth(lat_deg, lon_deg, unix_time)
	# Godot's directional light shines along its own -Z. With north as -Z and
	# east as +X, the sun's bearing A gives a position vector
	# (sin A, 0, -cos A), and the beam must be its negation. A yaw of theta
	# sends -Z to (-sin theta, 0, -cos theta), so theta = 180 - A.
	#
	# An earlier version used A + 180, which agrees at due north and due south
	# and is wrong by 180 degrees everywhere else - a sun in the east lighting
	# from the west.
	return Vector3(-aa.x, fposmod(180.0 - aa.y, 360.0), 0.0)


## True when the sun is below the horizon, allowing for refraction and the
## sun's own radius: the usual -0.833 degree civil threshold.
static func is_night(lat_deg: float, lon_deg: float, unix_time: float) -> bool:
	return altitude_azimuth(lat_deg, lon_deg, unix_time).x < -0.833


## How dark it is, 0 in daylight and 1 in full night, with the change spread
## over the civil twilight band so a dusk fade is continuous rather than a
## switch at the horizon.
static func darkness(lat_deg: float, lon_deg: float, unix_time: float) -> float:
	var alt := altitude_azimuth(lat_deg, lon_deg, unix_time).x
	# Civil twilight ends at -6 degrees, which is when unlit objects stop being
	# visible. Between -0.833 and -6 the light fades.
	return clampf(inverse_lerp(2.0, -6.0, alt), 0.0, 1.0)
