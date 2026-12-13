shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled;

// One tile sample per pixel. In Eco, the floor is paper and ink instead of
// being lit and re-lit by arena lights. Route markings are still world-locked.
uniform sampler2D tile_main : source_color, filter_nearest, repeat_enable;
uniform sampler2D tile_north : source_color, filter_nearest, repeat_enable;
uniform sampler2D tile_east : source_color, filter_nearest, repeat_enable;
uniform int map_style = 0;
uniform int map_tier = 1;
uniform float north_open = 0.0;
uniform float east_open = 0.0;
uniform vec4 paper : source_color = vec4(0.32, 0.29, 0.39, 1.0);
uniform vec4 ribbon : source_color = vec4(1.0, 0.74, 0.49, 1.0);
uniform vec4 icing : source_color = vec4(1.0, 0.56, 0.64, 1.0);

varying vec2 world_xz;

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

float band(float offset, float half_width) {
	return step(abs(offset), half_width);
}

float arrow_path(vec2 p) {
	float head = mod(p.y, 4.0) - 2.0 + abs(p.x) * 0.80;
	return max(band(head, 0.24) * step(abs(p.x), 2.1), band(abs(p.x)-4.7, 0.18) * 0.72);
}

void fragment() {
	vec2 p = (floor(world_xz * 6.0) + 0.5) / 6.0;
	vec2 edge = abs(p);
	vec2 uv = world_xz / 12.0;
	vec3 tile;
	if (map_tier >= 2 && p.y < -46.0 && edge.x <= 46.0) {
		tile = texture(tile_north, uv).rgb;
	} else if (map_tier >= 3 && p.x > 46.0 && edge.y <= 46.0) {
		tile = texture(tile_east, uv).rgb;
	} else {
		tile = texture(tile_main, uv).rgb;
	}
	vec3 color = mix(paper.rgb, tile, 0.48);
	float dist2 = dot(p, p);
	float axis = min(edge.x, edge.y);
	if (map_style == 0) {
		color *= 1.0 - 0.14 * step(axis, 5.4);
		color = mix(color, ribbon.rgb, 0.16 * band(axis - 5.65, 0.24));
		float dash = band(axis, 0.17) * band(mod(max(edge.x, edge.y), 6.0) - 3.0, 1.3);
		color = mix(color, ribbon.rgb, dash * 0.34 * step(196.0, dist2));
	} else if (map_style == 1) {
		color *= 1.0 + 0.15 * step(467.0, dist2) * step(dist2, 888.0);
		float promenade_edge = max(band(dist2 - 467.0, 10.5), band(dist2 - 888.0, 14.0));
		color = mix(color, ribbon.rgb, 0.22 * promenade_edge);
	} else {
		float conduit = band(axis - 2.6, 0.22) * step(182.0, dist2);
		color = mix(color, ribbon.rgb, conduit * 0.29);
	}

	// The spawn-ground stitch and paw keep the same visual landmark.
	if (dist2 < 150.0) {
		float stitched = band(dist2 - 134.6, 4.4);
		color = mix(color, paper.rgb * 0.74, step(dist2, 134.6) * 0.56);
		color = mix(color, ribbon.rgb, stitched * 0.31);
		vec2 pad = vec2(edge.x * 0.84, p.y - 0.72);
		vec2 middle_toe = vec2(edge.x - 0.92, p.y + 1.9);
		vec2 outer_toe = vec2(edge.x - 2.26, p.y + 0.84);
		float paw = max(step(dot(pad, pad), 2.6),
			max(step(dot(middle_toe, middle_toe), 0.43), step(dot(outer_toe, outer_toe), 0.35)));
		color = mix(color, icing.rgb, paw * 0.24);
	} else {
		float trim = band(max(edge.x, edge.y) - 44.8, 0.28);
		color = mix(color, ribbon.rgb, trim * 0.31);
	}

	// Never remove north/east gate state cues at lower quality.
	if (map_tier >= 2 && p.y < -36.5 && p.y > -49.5 && edge.x < 6.0) {
		vec3 sign_color = mix(vec3(0.95, 0.28, 0.42), vec3(0.22, 0.92, 0.68), north_open);
		color = mix(color, sign_color, arrow_path(vec2(p.x, -(p.y + 36.5))) * 0.86);
	}
	if (map_tier == 3 && p.x > 36.5 && p.x < 49.5 && edge.y < 6.0) {
		vec3 sign_color = mix(vec3(0.76, 0.44, 0.98), vec3(0.22, 0.92, 0.68), east_open);
		color = mix(color, sign_color, arrow_path(vec2(p.y, p.x - 36.5)) * 0.86);
	}
	ALBEDO = color;
}
