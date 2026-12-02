shader_type spatial;
// Vehicle paint, rubber and trim for the MS96.
//
// What makes a painted train read as a real one rather than a model is not the
// colour but what happens on top of it: a clear-coat sheen that picks up the
// sky, brake dust and road dirt building up towards the underframe, a duller
// roof where the pantograph and the weather have been at it, and faint vertical
// streaks where rain has run down the sides. All of that is computed here from
// the height above the rail, so it needs no hand-painted textures and costs a
// couple of texture reads per pixel - fine on a Pixel 8.
//
// `car_inv` takes a world position into the car's own frame (origin at the
// rail, y up), so `h` is height above rail and `opos` is a position on the car
// that does not slide as the train moves. TrainVisual keeps one material per
// car and updates it every frame. (Per-instance uniforms would be neater but
// the Compatibility renderer drops them.)

uniform vec3 paint : source_color = vec3(0.8);
uniform float roughness_base : hint_range(0.0, 1.0) = 0.32;
uniform float clearcoat_amt : hint_range(0.0, 1.0) = 0.6;
uniform float metal : hint_range(0.0, 1.0) = 0.0;
uniform float grime : hint_range(0.0, 2.0) = 1.0;
uniform vec3 glow : source_color = vec3(0.0);
// How much of the sky reaches this surface. 1 outside; low inside the cab,
// where the roof and walls block most of it. There is no GI on a phone, so
// this is set per finish rather than computed.
uniform float sky_occlusion : hint_range(0.0, 1.0) = 1.0;
// Specular strength. Matt cab plastics reflect far less sky than paint.
uniform float specular_amt : hint_range(0.0, 1.0) = 0.5;
uniform sampler2D noise_tex : hint_default_white, repeat_enable, filter_linear_mipmap;

uniform mat4 car_inv = mat4(1.0);

varying float h;
varying vec3 opos;

void vertex() {
	vec3 cp = (car_inv * (MODEL_MATRIX * vec4(VERTEX, 1.0))).xyz;
	h = cp.y;
	opos = cp;
}

void fragment() {
	// Long thin noise: stretched vertically so it reads as rain streaks.
	float along = opos.z + opos.x * 0.7;
	float streak = texture(noise_tex, vec2(along * 0.55, h * 0.045)).r;
	float blotch = texture(noise_tex, vec2(along * 0.05, h * 0.05) + 0.37).r;

	// Dirt rises from the underframe and fades out below the windows.
	float low = 1.0 - smoothstep(0.75, 2.25, h);
	// The roof collects a grey film above the shoulder.
	float roof = smoothstep(3.62, 4.0, h);
	float dirt = low * 0.62 + roof * 0.28;
	dirt += (streak - 0.5) * 0.40 * low * low;
	dirt += (blotch - 0.5) * 0.18;
	dirt = clamp(dirt, 0.0, 1.0) * grime;

	vec3 brake_dust = vec3(0.105, 0.082, 0.060);
	vec3 col = mix(paint, brake_dust, clamp(dirt * 0.62, 0.0, 0.9));
	col *= 0.955 + 0.09 * blotch;

	ALBEDO = col;
	METALLIC = metal;
	ROUGHNESS = mix(roughness_base, 0.88, clamp(dirt * 1.1, 0.0, 1.0));
	SPECULAR = specular_amt;
	CLEARCOAT = clearcoat_amt * (1.0 - clamp(dirt * 1.4, 0.0, 1.0));
	CLEARCOAT_ROUGHNESS = 0.18;
	EMISSION = glow;
	AO = sky_occlusion;
	AO_LIGHT_AFFECT = 0.0;
}
