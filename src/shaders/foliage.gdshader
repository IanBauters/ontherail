shader_type spatial;
render_mode cull_back;
// Tree crowns and hedges: the vertex colour is the tree's own green; on top of
// it, clumps of leaves in world space (lighter where a clump faces out, dark
// gaps between), a darker inside towards the trunk, and light coming through
// the edges against the sun. No textures, no alpha: cheap on a phone.

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

// 3D cellular noise: distance to the nearest leaf-clump centre.
float clumps(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	float d = 8.0;
	for (int z = -1; z <= 1; z++)
	for (int y = -1; y <= 1; y++)
	for (int x = -1; x <= 1; x++) {
		vec3 g = vec3(float(x), float(y), float(z));
		vec3 o = vec3(hash13(i + g), hash13(i + g + 17.0), hash13(i + g + 41.0));
		d = min(d, length(g + o - f));
	}
	return d;
}

void fragment() {
	vec3 base = COLOR.rgb;
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	float near = 1.0 - smoothstep(40.0, 160.0, dist);
	// Leaf clumps about 0.7 m across, and a coarser variation over the crown.
	float leaf = 1.0;
	if (near > 0.0) {
		float c = clumps(wpos * 1.4);
		leaf = mix(1.0, 0.55 + 0.75 * smoothstep(0.85, 0.15, c), near);
	}
	float coarse = 0.85 + 0.3 * hash13(floor(wpos * 0.45));
	// COLOR.a carries how far out in the crown this vertex is (0 inside, 1 at
	// the outer surface): inner foliage is in its own shade.
	float shade = mix(0.55, 1.0, COLOR.a);
	ALBEDO = base * leaf * coarse * shade;
	ROUGHNESS = 0.95;
	SPECULAR = 0.15;
	BACKLIGHT = base * 0.35;
}
