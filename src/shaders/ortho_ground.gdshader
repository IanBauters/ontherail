shader_type spatial;
// Ground draped with the real aerial photograph.
//
// The photo is a window texture covering a few kilometres round the train,
// assembled by OrthoPhoto from 1 km tiles of the Flemish orthophoto mosaic. It
// is placed by world position, not by UVs, so every ground surface - the
// corridor, OSM land areas, roads - picks up the same photo at the same place.
//
// World space is Lambert 72 shifted to the route origin and turned by the grid
// convergence (see TrackData.world_from_lambert); this undoes that turn to find
// the Lambert offset of each pixel, then looks it up in the window.
//
// Where no tile is loaded (offline, still downloading, or past the window) the
// surface keeps its own vertex colour, so nothing ever goes black.

render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D ortho_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// x, y: Lambert offset from the route origin of the window's south-west corner;
// z: window size in metres; w: 1 when a window is loaded.
uniform vec4 window = vec4(0.0, 0.0, 3000.0, 0.0);
// cos and sin of the grid convergence.
uniform vec2 conv = vec2(1.0, 0.0);
// Multiplies the vertex colour for the fallback.
uniform vec3 fallback_tint : source_color = vec3(1.0);
// Grading for the photo: winter photos are flat and brown under a game sky.
uniform float photo_gain = 1.0;
uniform float photo_saturation = 1.12;
uniform float roughness_val = 0.95;
// Grass: 0 for roads and hard standing, 1 for fields and verges. Adds field-
// sized colour variation where there is no photo, and blades-and-tufts detail
// close to the camera whether there is a photo or not - an aerial photo is a
// blur at the distance a cab looks down at the verge.
uniform float grass = 0.0;

varying vec3 wpos;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1, 0)), u.x),
			mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), u.x), u.y);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 fallback = COLOR.rgb * fallback_tint;
	vec3 col = fallback;
	if (window.w > 0.5) {
		float X = wpos.x;
		float Y = -wpos.z;
		float dx = X * conv.x - Y * conv.y;
		float dy = X * conv.y + Y * conv.x;
		vec2 uv = vec2((dx - window.x) / window.z, 1.0 - (dy - window.y) / window.z);
		vec2 edge = min(uv, 1.0 - uv);
		float inside = clamp(min(edge.x, edge.y) * 25.0, 0.0, 1.0);
		vec3 photo = texture(ortho_tex, uv).rgb;
		// Black is "no tile here".
		float have = step(0.003, max(max(photo.r, photo.g), photo.b)) * inside;
		float l = dot(photo, vec3(0.2126, 0.7152, 0.0722));
		photo = mix(vec3(l), photo, photo_saturation) * photo_gain;
		col = mix(fallback, photo, have);
	}
	if (grass > 0.0) {
		vec2 p = wpos.xz;
		float dist = length(wpos - CAMERA_POSITION_WORLD);
		// Fields: patches tens of metres across, a little greener or browner,
		// only where the photo is missing.
		if (window.w < 0.5) {
			float field = vnoise(p / 45.0) * 0.6 + vnoise(p / 11.0) * 0.4;
			vec3 dry = vec3(1.06, 1.01, 0.90);
			vec3 lush = vec3(0.80, 0.87, 0.82);
			col *= mix(lush, dry, field) * grass + (1.0 - grass);
		}
		// Tufts and blades: fade out before they can shimmer.
		float near = (1.0 - smoothstep(12.0, 60.0, dist)) * grass;
		float tuft = vnoise(p * 2.3) * 0.55 + vnoise(p * 7.0) * 0.30 + hash12(floor(p * 28.0)) * 0.15;
		vec3 tint = mix(vec3(0.74, 0.78, 0.72), vec3(1.03, 1.03, 0.96), tuft);
		col = mix(col, col * tint, near);
	}
	ALBEDO = col;
	ROUGHNESS = roughness_val;
	SPECULAR = 0.25;
}
