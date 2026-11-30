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

varying vec3 wpos;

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
	ALBEDO = col;
	ROUGHNESS = roughness_val;
	SPECULAR = 0.25;
}
