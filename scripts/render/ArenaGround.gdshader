shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

uniform sampler2D tile_main : source_color, filter_nearest, repeat_enable;
uniform sampler2D tile_north : source_color, filter_nearest, repeat_enable;
uniform sampler2D tile_east : source_color, filter_nearest, repeat_enable;

uniform int map_style = 0; // 0=Sunset Harbor, 1=Rain-Lit Night Market, 2=Emerald Bio-Lab
uniform int map_tier = 1;
uniform float north_open = 0.0;
uniform float east_open = 0.0;

varying vec2 v_wxz;

void vertex() {
	v_wxz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

float px_band(float dist, float half_w) {
	return step(abs(dist), half_w);
}

float px_box(vec2 p, vec2 half_ext) {
	vec2 e = abs(p) - half_ext;
	return step(max(e.x, e.y), 0.0);
}

float px_chevrons(vec2 p) {
	float tip = mod(p.y, 4.0) - 2.0;
	float chev = px_band(tip + abs(p.x) * 0.80, 0.24) * step(abs(p.x), 2.1);
	float rail = px_band(abs(p.x) - 4.7, 0.18);
	return max(chev, rail * 0.72);
}

float hash21(vec2 p) {
	vec3 s = fract(p.xyx * 0.1031);
	s += dot(s, s.yzx + 33.33);
	return fract((s.x + s.y) * s.z);
}

void fragment() {
	// Crisp pixel-snapped world coordinates (6 texels per meter) for 16-bit pixel cohesion
	vec2 p = (floor(v_wxz * 6.0) + 0.5) / 6.0;
	vec2 axes = abs(p);
	float radius = length(p);

	bool in_north = p.y < -46.0 && axes.x <= 46.0 && map_tier >= 2;
	bool in_east = p.x > 46.0 && axes.y <= 46.0 && map_tier >= 3;

	vec2 tile_uv = v_wxz / 12.0;
	vec3 base = texture(tile_main, tile_uv).rgb;
	if (in_north) {
		base = texture(tile_north, tile_uv).rgb;
	} else if (in_east) {
		base = texture(tile_east, tile_uv).rgb;
	}

	vec3 glow = vec3(0.0);
	float rough = 0.88;
	float metal = 0.04;

	if (map_style == 0) {
		// Sunset Harbor: crisp warm concrete + pixel crossroad + amber cargo markings
		if (!in_north && !in_east) {
			float axis_d = min(axes.x, axes.y);
			float road = step(axis_d, 5.4);
			float curb = px_band(axis_d - 5.65, 0.26);
			float dash_x = px_band(p.x, 0.14) * step(abs(mod(p.y, 6.0) - 3.0), 1.35);
			float dash_y = px_band(p.y, 0.14) * step(abs(mod(p.x, 6.0) - 3.0), 1.35);
			float lanes = max(dash_x, dash_y) * step(21.0, radius);

			base = mix(base, base * vec3(0.76, 0.77, 0.80), road);
			base = mix(base, base * vec3(1.16, 1.13, 1.08), curb * 0.80);
			base = mix(base, vec3(0.84, 0.72, 0.48), lanes * 0.48);

			// Crisp amber loading-bay outlines
			vec2 bay = axes - vec2(28.0, 22.0);
			float bay_edge = max(
				px_band(abs(bay.x) - 6.6, 0.22) * px_box(bay, vec2(6.9, 4.4)),
				px_band(abs(bay.y) - 4.3, 0.22) * px_box(bay, vec2(6.9, 4.4))
			);
			base = mix(base, vec3(0.88, 0.58, 0.22), bay_edge * 0.72);
		} else if (in_north) {
			float border = px_band(axes.x - 36.0, 0.24) * step(-74.0, p.y) * step(p.y, -50.0);
			base = mix(base, vec3(0.88, 0.58, 0.22), border * 0.72);
		} else if (in_east) {
			float runway = px_band(axes.y - 12.0, 0.26) * step(50.0, p.x);
			base = mix(base, vec3(0.32, 0.78, 0.88), runway * 0.78);
			glow += vec3(0.08, 0.22, 0.28) * runway * 0.35;
		}
	} else if (map_style == 1) {
		// Rain-Lit Night Market: warm stone promenade + sparse organic pixel rain puddles (no grid stamp!)
		if (!in_north && !in_east) {
			float walk_ring = step(21.6, radius) * step(radius, 29.8);
			float walk_trim = max(px_band(radius - 21.6, 0.24), px_band(radius - 29.8, 0.24));
			base = mix(base, base * vec3(1.16, 1.14, 1.20), walk_ring * 0.85);
			base = mix(base, vec3(0.76, 0.58, 0.34), walk_trim * 0.62);

			// Sparse varied pixel puddles (only ~22% of 16m macro-cells, randomized position & shape)
			vec2 cell = floor(p / 16.0);
			float ch = hash21(cell + vec2(3.7, 9.1));
			if (ch > 0.76) {
				vec2 local = p - (cell + 0.5) * 16.0;
				vec2 off = vec2(hash21(cell + 1.2) - 0.5, hash21(cell + 5.4) - 0.5) * 6.0;
				vec2 d = (local - off) / vec2(2.6 + fract(ch * 7.3) * 1.4, 1.6 + fract(ch * 13.1) * 0.9);
				if (dot(d, d) < 1.0) {
					base = mix(base, vec3(0.16, 0.22, 0.38), 0.72);
					float shimmer = step(abs(d.y - 0.15), 0.14) * step(abs(d.x), 0.58);
					vec3 refl = fract(ch * 19.7) > 0.5 ? vec3(0.34, 0.76, 0.92) : vec3(0.86, 0.38, 0.68);
					base = mix(base, refl, shimmer * 0.42);
					rough = 0.50;
				}
			}
		}
		rough = min(rough, 0.84);
	} else {
		// Emerald Bio-Lab: clean slate-teal deck + crisp pixel conduits + sparse muted floor vents
		if (!in_north && !in_east) {
			float conduit = px_band(min(axes.x, axes.y) - 2.6, 0.20) * step(13.5, radius);
			base = mix(base, vec3(0.14, 0.68, 0.54), conduit * 0.72);
			glow += vec3(0.05, 0.26, 0.20) * conduit * 0.24;

			// Sparse subtle recessed coolant vents (~18% of 18m macro-cells, muted so mint enemies pop!)
			vec2 cell = floor(p / 18.0);
			float vh = hash21(cell + vec2(11.3, 4.2));
			if (vh > 0.80) {
				vec2 local = abs(p - (cell + 0.5) * 18.0);
				if (max(local.x, local.y) < 1.15) {
					float bar = step(0.45, fract(p.y * 2.0));
					base = mix(vec3(0.14, 0.42, 0.40), vec3(0.24, 0.34, 0.42), bar);
				}
			}
		}
		rough = 0.80;
		metal = 0.06;
	}

	// Crisp pixel-art central arena landmark ring
	float c_ring = max(px_band(radius - 11.4, 0.22), px_band(radius - 13.0, 0.16));
	vec3 ring_col = map_style == 0 ? vec3(0.86, 0.64, 0.34)
		: (map_style == 1 ? vec3(0.82, 0.56, 0.76) : vec3(0.24, 0.78, 0.66));
	base = mix(base, ring_col, c_ring * 0.50);
	glow += ring_col * c_ring * 0.12;

	// Pixel-art sector gate guide chevrons (Tier II North / Tier III East)
	if (map_tier >= 2 && p.y < -36.5 && p.y > -49.5 && axes.x < 6.0) {
		float guide = px_chevrons(vec2(p.x, -(p.y + 36.5)));
		vec3 gcol = mix(vec3(0.95, 0.28, 0.42), vec3(0.22, 0.92, 0.68), north_open);
		base = mix(base, gcol, guide * 0.78);
		glow += gcol * guide * (0.20 + north_open * 0.25);
	}
	if (map_tier == 3 && p.x > 36.5 && p.x < 49.5 && axes.y < 6.0) {
		float guide = px_chevrons(vec2(p.y, p.x - 36.5));
		vec3 gcol = mix(vec3(0.76, 0.44, 0.98), vec3(0.22, 0.92, 0.68), east_open);
		base = mix(base, gcol, guide * 0.78);
		glow += gcol * guide * (0.20 + east_open * 0.25);
	}

	// Subtle perimeter border accent
	float edge_d = max(axes.x, axes.y);
	if (!in_north && !in_east && edge_d > 44.0) {
		float trim = px_band(edge_d - 44.8, 0.28);
		base = mix(base, ring_col * 0.85, trim * 0.62);
	}

	ALBEDO = base;
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = glow;
}
