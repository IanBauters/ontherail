shader_type spatial;
// Close-up surface detail, generated rather than painted: ballast stones,
// concrete, and Flemish brick. Placed in world space, so it needs no UVs on
// the procedurally built meshes and does not crawl as the train moves.
//
// The pattern fades out with distance before it can shimmer; beyond that the
// surface shows its average colour, which is what the eye sees at range anyway.
//
//   mode 0  ballast: grey granite chippings, a few centimetres across
//   mode 1  concrete: sleepers, platforms - fine speckle and stains
//   mode 2  brick: walls get bricks and mortar, tops get roof tiles

uniform int mode = 0;
uniform vec3 base : source_color = vec3(0.5);
uniform bool use_vertex_colour = false;
uniform float fade_start = 25.0;
uniform float fade_end = 70.0;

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

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

// Cellular noise: distance to nearest and second-nearest point, and the cell id.
vec3 cells(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	float id = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 o = hash22(i + g);
			float d = length(g + o - f);
			if (d < d1) { d2 = d1; d1 = d; id = hash12(i + g); }
			else if (d < d2) { d2 = d; }
		}
	}
	return vec3(d1, d2, id);
}

void fragment() {
	vec3 col = use_vertex_colour ? COLOR.rgb * base : base;
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	float detail = 1.0 - smoothstep(fade_start, fade_end, dist);
	float rough = 0.95;
	vec3 n = normalize(wnorm);

	if (mode == 0) {
		// Ballast fades out over a longer distance than the other surfaces, and
		// into the *average* of its pattern rather than the plain base colour:
		// stones with dark gaps between them average about 0.7 of the base, so
		// fading to the base drew a light band across the track where the
		// pattern ended.
		float bdetail = 1.0 - smoothstep(30.0, 140.0, dist);
		vec3 c = cells(wpos.xz * 22.0);
		float edge = smoothstep(0.0, 0.18, c.y - c.x);
		float stone = 0.72 + 0.5 * c.z;
		vec3 tint = mix(vec3(0.92, 0.90, 0.86), vec3(0.75, 0.74, 0.76), hash12(vec2(c.z * 91.0, 3.0)));
		vec3 pat = col * tint * stone * mix(0.35, 1.0, edge);
		vec3 avg = col * vec3(0.835, 0.82, 0.81) * 0.97 * 0.86;
		col = mix(avg, pat, bdetail);
	} else if (mode == 1) {
		vec3 c = cells(wpos.xz * 60.0 + wpos.y * 13.0);
		float speck = 0.9 + 0.2 * c.z;
		vec3 c2 = cells(wpos.xz * 1.7);
		float stain = mix(0.85, 1.05, c2.z);
		col = mix(col, col * speck * stain, detail);
		rough = 0.9;
	} else {
		if (abs(n.y) < 0.6) {
			// Wall: bricks laid along whichever horizontal axis the face runs.
			float along = abs(n.x) > abs(n.z) ? wpos.z : wpos.x;
			vec2 b = vec2(along / 0.215, wpos.y / 0.0675);
			float row = floor(b.y);
			b.x += mod(row, 2.0) * 0.5;
			vec2 f = fract(b);
			vec2 id = floor(b);
			float mortar = step(0.06, f.y) * step(0.035, f.x);
			float v = hash12(id);
			vec3 brick = col * (0.82 + 0.32 * v);
			brick = mix(brick, brick * vec3(1.05, 0.92, 0.85), step(0.85, v));
			vec3 joint = vec3(0.55, 0.53, 0.50) * dot(col, vec3(0.33)) * 1.4;
			col = mix(col, mix(joint, brick, mortar), detail);
		} else {
			// Roof: rows of tiles.
			vec2 t = wpos.xz / vec2(0.30, 0.22);
			float row = floor(t.y);
			t.x += mod(row, 2.0) * 0.5;
			float v = hash12(floor(t));
			float lip = smoothstep(0.0, 0.2, fract(t.y));
			col = mix(col, col * (0.85 + 0.25 * v) * mix(0.7, 1.0, lip), detail);
		}
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.3;
}
