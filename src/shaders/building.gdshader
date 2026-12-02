shader_type spatial;
// Lineside buildings, generated rather than textured: Flemish brick, painted
// render, ribbed industrial cladding, roof tiles, and windows with frames.
//
// The mesh tells the shader what each surface is:
//   COLOR.rgb  base colour of the wall or roof
//   COLOR.a    surface class (see below)
//   UV         wall: (distance along the wall, height above the ground)
//              roof: (distance along the ridge, distance down the slope)
//
//   class 1.00  brick wall with windows        (houses, terraces)
//   class 0.75  rendered wall with windows     (painted houses, flats)
//   class 0.62  render, no windows             (rendered gables)
//   class 0.50  brick, no windows              (gables, outbuildings)
//   class 0.25  ribbed cladding, few windows   (sheds, warehouses, retail)
//   class 0.10  flat roof: bitumen and gravel
//   class 0.00  pitched roof: rows of tiles
//
// Windows stay visible far beyond the brick detail - they are what makes a
// facade read as a house at 300 m - and are antialiased with fwidth so they do
// not shimmer. After dark a share of them light up, warm.

uniform float night : hint_range(0.0, 1.0) = 0.0;
uniform float brick_fade_start = 30.0;
uniform float brick_fade_end = 90.0;

varying vec3 wpos;
varying vec3 wnorm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// Antialiased box: 1 inside [lo, hi], 0 outside, soft over one pixel.
float band(float x, float lo, float hi) {
	float w = max(fwidth(x), 1e-4);
	return clamp((x - lo) / w + 0.5, 0.0, 1.0) * clamp((hi - x) / w + 0.5, 0.0, 1.0);
}

void fragment() {
	vec3 base = COLOR.rgb;
	float cls = COLOR.a;
	vec2 uv = UV;
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	float near = 1.0 - smoothstep(brick_fade_start, brick_fade_end, dist);

	vec3 col = base;
	float rough = 0.92;
	float spec = 0.25;
	vec3 emit = vec3(0.0);

	if (cls < 0.05) {
		// Pitched roof: courses of tiles parallel to the ridge.
		vec2 t = uv / vec2(0.30, 0.25);
		float row = floor(t.y);
		t.x += mod(row, 2.0) * 0.5;
		float v = hash12(floor(t));
		float lip = smoothstep(0.0, 0.25, fract(t.y));
		vec3 tiles = base * (0.86 + 0.24 * v) * mix(0.62, 1.0, lip);
		// Weathering: moss and soot in broad patches.
		float patchy = hash12(floor(uv / 3.0) + 7.0);
		col = mix(base * (0.92 + 0.12 * patchy), tiles, near);
		rough = 0.8;
	} else if (cls < 0.17) {
		// Flat roof: bitumen with gravel.
		float g = hash12(floor(wpos.xz * 9.0));
		col = base * mix(1.0, 0.85 + 0.3 * g, near);
	} else if (cls < 0.37) {
		// Industrial cladding: vertical ribs every 25 cm, a darker plinth.
		float rib = fract(uv.x / 0.25);
		float shade = mix(0.82, 1.0, smoothstep(0.0, 0.25, rib) * smoothstep(1.0, 0.7, rib));
		col = base * mix(1.0, shade, clamp(near * 2.0, 0.0, 1.0));
		col = mix(col, base * 0.55, band(uv.y, -1.0, 0.6));
		// A strip of high windows on some sheds.
		float strip = band(uv.y, 4.2, 5.0) * step(0.5, hash12(floor(wpos.xz / 40.0)));
		col = mix(col, vec3(0.10, 0.12, 0.14), strip * 0.9);
		rough = 0.6;
		spec = 0.4;
	} else {
		// Masonry wall: brick or render.
		bool brick = cls > 0.87 || (cls > 0.4 && cls < 0.6);
		if (brick) {
			vec2 b = vec2(uv.x / 0.215, uv.y / 0.0675);
			float row = floor(b.y);
			b.x += mod(row, 2.0) * 0.5;
			vec2 f = fract(b);
			float mortar = band(f.y, 0.08, 1.0) * band(f.x, 0.04, 1.0);
			float v = hash12(floor(b));
			vec3 bk = base * (0.80 + 0.36 * v);
			bk = mix(bk, bk * vec3(1.08, 0.90, 0.82), step(0.86, v));
			vec3 joint = vec3(0.62, 0.60, 0.56) * dot(base, vec3(0.333)) * 1.5;
			col = mix(base, mix(joint, bk, mortar), near);
		} else {
			// Render: a faint blotchy weathering.
			float w = hash12(floor(uv / vec2(1.7, 1.3)));
			col = base * mix(1.0, 0.94 + 0.08 * w, near);
		}
		// Plinth: a darker band at the foot of every wall.
		col = mix(col, col * 0.62, band(uv.y, -1.0, 0.35));

		bool windows = cls > 0.7;
		if (windows) {
			// Storeys of 2.9 m; windows 1.25 m wide every 3.3 m, sills at
			// 0.95 m. The ground floor window is taller on alternate bays,
			// as shop fronts and living-room windows are.
			float storey = floor(uv.y / 2.9);
			float sy = uv.y - storey * 2.9;
			float bay = floor(uv.x / 3.3);
			float sx = uv.x - bay * 3.3;
			float h = hash12(vec2(bay, storey) + floor(wpos.xz / 50.0));
			float top = 2.45;
			float bottom = storey < 0.5 && h > 0.7 ? 0.25 : 0.95;
			float win = band(sx, 1.0, 2.25) * band(sy, bottom, top) * band(uv.y, 0.3, 1000.0);
			// The frame: a white or dark border 7 cm wide.
			float glass = band(sx, 1.07, 2.18) * band(sy, bottom + 0.07, top - 0.07);
			float mullion = 1.0 - band(sx, 1.595, 1.655) * step(0.5, h);
			glass *= mullion;
			vec3 frame = h > 0.35 ? vec3(0.88, 0.88, 0.86) : vec3(0.16, 0.15, 0.14);
			// Glass: dark, a little of the sky in it, curtains in some.
			vec3 sky = vec3(0.30, 0.36, 0.42);
			vec3 g = mix(vec3(0.05, 0.06, 0.07), sky, 0.35 * (1.0 - sy / 3.0));
			g = mix(g, vec3(0.55, 0.52, 0.46), step(0.82, h) * 0.6);
			vec3 wcol = mix(frame, g, glass);
			col = mix(col, wcol, win);
			rough = mix(rough, 0.15, glass * win);
			spec = mix(spec, 0.6, glass * win);
			// After dark: about a third of the windows lit, warm.
			float lit = step(0.66, hash12(vec2(bay * 3.1, storey + 9.0) + floor(wpos.xz / 30.0)));
			emit = vec3(1.0, 0.72, 0.40) * 1.6 * lit * glass * win * night;
		}
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = spec;
	EMISSION = emit;
}
