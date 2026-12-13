class_name BattleStage3D
extends Node3D
## Pixel-stage presentation. No effect modifies simulation data or uses the
## world's seeded RNG, so co-op and replays see the same gameplay.

var camera: Camera3D
var floating_layer: Control
var world_env: WorldEnvironment

const POCKET_ART := preload("res://scripts/render/PocketArt.gd")
const MAP_SIGNS := ["postcat", "moonbun", "seedling"]
const PAPER_COLOURS := ["#644664", "#473768", "#365267"]
const TRIM_COLOURS := ["#ffbf68", "#fba9d5", "#75f0c0"]
const ICING_COLOURS := ["#ff89a4", "#b6a8ff", "#abeefe"]
const PICKUP_HEIGHTS := {
	"gold_coin": 0.73, "access_card": 1.08, "health_pack": 0.89, "magnet_orb": 0.90,
	"exp_large": 0.76, "exp_medium": 0.56, "exp_small": 0.40,
}
const ARENA_GROUND: Shader = preload("res://scripts/render/ArenaGround.gdshader")
const FLAT_GROUND: Shader = preload("res://scripts/render/ArenaGroundLite.gdshader")
const CULL_PADDING: float = 8.0

var _visual_quality: int = 0 if OS.has_feature("web") else 2
var _view_bounds: Rect2
var _ground_planes: Array[MeshInstance3D] = []
var _ambient_lamps: Array[OmniLight3D] = []
var _small_hp_mesh: QuadMesh
var _elite_hp_mesh: QuadMesh
var _small_hp_back_mesh: QuadMesh
var _elite_hp_back_mesh: QuadMesh
var _small_hp_mat: StandardMaterial3D
var _elite_hp_mat: StandardMaterial3D
var _hp_back_mat: StandardMaterial3D
var _ring_directions: Dictionary = {}
var _zones_dirty: bool = true
var _north_gate_state: float = -1.0
var _east_gate_state: float = -1.0
var _main_light: DirectionalLight3D
var _rim_light: DirectionalLight3D
var _ground_shader_mat: ShaderMaterial
var _ground_lite_mat: ShaderMaterial
var _arena_style: int = 0
var _current_map_id: String = "warehouse"

var _arena_root: Node3D
var _gate_visuals: Dictionary = {}
var _sightlines: Array[Dictionary] = []
var _sector_device_visuals: Dictionary = {}
var _zones_mesh_inst: MeshInstance3D
var _zones_im: ImmediateMesh
var _fx_mesh_inst: MeshInstance3D
var _fx_im: ImmediateMesh
var _unshaded_alpha_mat: StandardMaterial3D

var _player_nodes: Dictionary = {}
var _player_hp_bars: Dictionary = {}
var _enemy_nodes: Dictionary = {}
var _summon_nodes: Dictionary = {}
var _crate_nodes: Dictionary = {}
var _feather_nodes: Dictionary = {}
var _proj_nodes: Dictionary = {}
var _proj_trails: Dictionary = {}
var _pickup_nodes: Dictionary = {}
var _tutorial_callouts: Array[PanelContainer] = []

var _aim_reticle: MeshInstance3D
var _aim_arrow: MeshInstance3D

var _transient_fx: Array[Dictionary] = []
var _floating_labels: Array[Dictionary] = []
var _label_pool: Array[Label] = []

var _cam_focus: Vector2 = Vector2.ZERO
var _shake_timer: float = 0.0
var _shake_span: float = 0.0
var _zoom: float = 1.0
var _hit_lane: int = 0
var _stage_rng := RandomNumberGenerator.new()
var _shake_intensity: float = 0.0
var _last_sim_tick: int = -1
var _proj_pos_interp: Dictionary = {}

var _tex_cache: Dictionary = {}
var _sphere_mesh: SphereMesh
var _box_mesh: BoxMesh
var _cyl_mesh: CylinderMesh
var _prism_mesh: PrismMesh
var _mob_shield_mesh: Mesh
var _mob_hex_mesh: CylinderMesh
var _mob_volatile_orb_mesh: SphereMesh
var _mob_cannon_mesh: CylinderMesh
var _mob_fin_mesh: Mesh
var _mob_base_ring_mesh: TorusMesh
var _mob_part_mat_cache: Dictionary = {}
var _mob_foot_anchor_cache: Dictionary = {}
var _quad_shadow_mesh: QuadMesh
var _shadow_mat: StandardMaterial3D
var _hurt_overlay_mat: StandardMaterial3D
var _freeze_overlay_mat: StandardMaterial3D
var _stun_overlay_mat: StandardMaterial3D
var _vuln_overlay_mat: StandardMaterial3D
var _frenzy_overlay_mat: StandardMaterial3D
var _dead_overlay_mat: StandardMaterial3D
var _boss_p2_overlay_mat: StandardMaterial3D


func _ready() -> void:
	_init_shared_resources()
	_setup_environment_and_lights()
	_setup_camera()
	_setup_dynamic_meshes()
	set_visual_quality(_visual_quality)
	# The lobby is 2D, including after a match returns here.
	get_viewport().disable_3d = true


func set_visual_quality(mode: int) -> void:
	_visual_quality = clampi(mode, 0, 2)
	var detailed: bool = _visual_quality == 2
	var eco: bool = _visual_quality == 0
	if world_env == null:
		return
	_main_light.shadow_enabled = detailed
	_rim_light.visible = not eco
	world_env.environment.glow_enabled = detailed
	world_env.environment.fog_enabled = not eco
	for lamp in _ambient_lamps:
		lamp.visible = not eco
	for plane in _ground_planes:
		plane.material_override = _ground_lite_mat if eco else _ground_shader_mat
	_zones_dirty = true


func _update_view_bounds() -> void:
	# Ground projection of the viewport corners + margin for sprite height,
	# interpolation, and wide projectiles. This never drops simulation entities.
	var rect: Rect2 = get_viewport().get_visible_rect()
	var bounds := Rect2(screen_to_ground(rect.position), Vector2.ZERO)
	bounds = bounds.expand(screen_to_ground(Vector2(rect.end.x, rect.position.y)))
	bounds = bounds.expand(screen_to_ground(Vector2(rect.position.x, rect.end.y)))
	bounds = bounds.expand(screen_to_ground(rect.end))
	_view_bounds = bounds.grow(CULL_PADDING * _zoom)


func _visible_world_xz(point: Vector2, extra: float = 0.0) -> bool:
	# Empty bounds during startup / before the first frame are not a cull.
	return not _view_bounds.has_area() or _view_bounds.grow(extra).has_point(point)


func _make_torus(inner: float, outer: float, rings: int = 16) -> TorusMesh:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = rings
	mesh.ring_segments = 6
	return mesh


func _init_shared_resources() -> void:
	_unshaded_alpha_mat = StandardMaterial3D.new()
	_unshaded_alpha_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_unshaded_alpha_mat.vertex_color_use_as_albedo = true
	_unshaded_alpha_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_unshaded_alpha_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_sphere_mesh = SphereMesh.new()
	_sphere_mesh.radius = 1.0
	_sphere_mesh.height = 2.0
	_sphere_mesh.radial_segments = 10
	_sphere_mesh.rings = 4

	_box_mesh = BoxMesh.new()
	_box_mesh.size = Vector3.ONE

	_cyl_mesh = CylinderMesh.new()
	_cyl_mesh.top_radius = 0.65
	_cyl_mesh.bottom_radius = 0.65
	_cyl_mesh.height = 1.45
	_cyl_mesh.radial_segments = 12

	_prism_mesh = PrismMesh.new()
	_prism_mesh.size = Vector3.ONE

	_mob_shield_mesh = _box_mesh
	_mob_fin_mesh = _prism_mesh

	_mob_volatile_orb_mesh = SphereMesh.new()
	_mob_volatile_orb_mesh.radius = 0.5
	_mob_volatile_orb_mesh.height = 1.0
	_mob_volatile_orb_mesh.radial_segments = 10
	_mob_volatile_orb_mesh.rings = 5

	_mob_hex_mesh = CylinderMesh.new()
	_mob_hex_mesh.top_radius = 0.5
	_mob_hex_mesh.bottom_radius = 0.5
	_mob_hex_mesh.height = 1.0
	_mob_hex_mesh.radial_segments = 6

	_mob_cannon_mesh = CylinderMesh.new()
	_mob_cannon_mesh.top_radius = 0.5
	_mob_cannon_mesh.bottom_radius = 0.5
	_mob_cannon_mesh.height = 1.0
	_mob_cannon_mesh.radial_segments = 10

	_mob_base_ring_mesh = _make_torus(0.89, 1.0)

	_small_hp_mesh = QuadMesh.new()
	_small_hp_mesh.size = Vector2(1.20, 0.12)
	_elite_hp_mesh = QuadMesh.new()
	_elite_hp_mesh.size = Vector2(2.40, 0.20)
	_small_hp_back_mesh = QuadMesh.new()
	_small_hp_back_mesh.size = _small_hp_mesh.size + Vector2(0.08, 0.05)
	_elite_hp_back_mesh = QuadMesh.new()
	_elite_hp_back_mesh.size = _elite_hp_mesh.size + Vector2(0.08, 0.05)
	_small_hp_mat = _make_hp_material(Color("#ff3b6b"))
	_elite_hp_mat = _make_hp_material(Color("#ffbe0b"))
	_hp_back_mat = _make_hp_material(Color(0.06, 0.08, 0.14, 0.85))

	for count: int in [12, 16, 24]:
		var directions: Array[Vector2] = []
		for i in range(count):
			directions.append(Vector2.from_angle(TAU * float(i) / float(count)))
		_ring_directions[count] = directions

	_quad_shadow_mesh = QuadMesh.new()
	_quad_shadow_mesh.size = Vector2(2.1, 1.75)
	_quad_shadow_mesh.orientation = PlaneMesh.FACE_Y

	var sh_img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for sy in range(32):
		for sx in range(32):
			var ux: float = (float(sx) + 0.5) / 16.0 - 1.0
			var uy: float = (float(sy) + 0.5) / 16.0 - 1.0
			var dist: float = sqrt(ux * ux + uy * uy)
			var falloff: float = pow(clampf(1.0 - dist, 0.0, 1.0), 1.45)
			sh_img.set_pixel(sx, sy, Color(0.01, 0.015, 0.035, falloff * 0.70))
	var sh_tex := ImageTexture.create_from_image(sh_img)
	_shadow_mat = StandardMaterial3D.new()
	_shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shadow_mat.albedo_color = Color.WHITE
	_shadow_mat.albedo_texture = sh_tex
	_shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shadow_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED

	_hurt_overlay_mat = _make_overlay_mat(Color(1.0, 0.86, 0.72, 0.34), false, 0.35)
	_freeze_overlay_mat = _make_overlay_mat(Color(0.32, 0.88, 0.96, 0.42), false, 0.25)
	_stun_overlay_mat = _make_overlay_mat(Color(1.0, 0.85, 0.28, 0.38), false, 0.25)
	_vuln_overlay_mat = _make_overlay_mat(Color(0.76, 0.35, 0.96, 0.32), false, 0.20)
	_frenzy_overlay_mat = _make_overlay_mat(Color(1.0, 0.16, 0.32, 0.36), false, 0.30)
	_dead_overlay_mat = _make_overlay_mat(Color(0.12, 0.14, 0.22, 0.65), true, 0.0)
	_boss_p2_overlay_mat = _make_overlay_mat(Color(1.0, 0.25, 0.12, 0.24), false, 0.22)


func _make_hp_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat


func _make_overlay_mat(col: Color, unshaded: bool = false, glow_energy: float = 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if unshaded else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.albedo_color = col
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if glow_energy > 0.01:
		mat.emission_enabled = true
		mat.emission = Color(col.r, col.g, col.b, 1.0)
		mat.emission_energy_multiplier = glow_energy
	return mat


func _set_meshes_overlay(meshes: Array, overlay: Material) -> void:
	for mi in meshes:
		if mi is MeshInstance3D:
			(mi as MeshInstance3D).material_overlay = overlay


func _get_tex(res_path: String) -> Texture2D:
	if _tex_cache.has(res_path):
		return _tex_cache[res_path]
	var tex: Texture2D = load(res_path) as Texture2D
	_tex_cache[res_path] = tex
	return tex


func _sticker_texture(kind: String) -> Texture2D:
	if not _tex_cache.has(kind):
		_tex_cache[kind] = POCKET_ART.make_texture(kind)
	return _tex_cache[kind]


func _sticker(parent: Node3D, kind: String, pos: Vector3, height: float) -> Sprite3D:
	var sprite := Sprite3D.new()
	sprite.texture = _sticker_texture(kind)
	sprite.position = pos
	sprite.pixel_size = height / float(sprite.texture.get_height())
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sprite.shaded = false
	parent.add_child(sprite)
	return sprite


func _setup_environment_and_lights() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#0b0e1a")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#a8beff")
	env.ambient_light_energy = 1.12
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_normalized = true
	env.glow_intensity = 0.42
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 1.08
	env.fog_enabled = true
	env.fog_light_color = Color("#0b0e1a")
	env.fog_density = 0.005

	world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	_main_light = DirectionalLight3D.new()
	_main_light.shadow_enabled = true
	_main_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_main_light.directional_shadow_max_distance = 96.0
	_main_light.shadow_opacity = 0.42
	_main_light.shadow_blur = 1.5
	add_child(_main_light)

	_rim_light = DirectionalLight3D.new()
	_rim_light.rotation_degrees = Vector3(-35.0, -145.0, 0.0)
	add_child(_rim_light)

	_arena_root = Node3D.new()
	add_child(_arena_root)


func _setup_camera() -> void:
	camera = Camera3D.new()
	camera.fov = 44.0
	camera.near = 0.5
	camera.far = 220.0
	camera.position = Vector3(0.0, 24.0, 18.5)
	add_child(camera)
	camera.look_at(Vector3.ZERO, Vector3.UP)


func _setup_dynamic_meshes() -> void:
	_zones_im = ImmediateMesh.new()
	_zones_mesh_inst = MeshInstance3D.new()
	_zones_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_zones_mesh_inst.mesh = _zones_im
	_zones_mesh_inst.material_override = _unshaded_alpha_mat
	add_child(_zones_mesh_inst)

	_fx_im = ImmediateMesh.new()
	_fx_mesh_inst = MeshInstance3D.new()
	_fx_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_mesh_inst.mesh = _fx_im
	_fx_mesh_inst.material_override = _unshaded_alpha_mat
	add_child(_fx_mesh_inst)

	_aim_reticle = MeshInstance3D.new()
	_aim_reticle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_aim_reticle.mesh = _make_torus(0.48, 0.68, 24)
	var ret_mat := StandardMaterial3D.new()
	ret_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ret_mat.albedo_color = Color(0.23, 0.94, 1.0, 0.88)
	ret_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_aim_reticle.material_override = ret_mat
	_aim_reticle.visible = false
	add_child(_aim_reticle)

	var arr_mesh := PrismMesh.new()
	arr_mesh.size = Vector3(0.60, 0.70, 0.08)
	_aim_arrow = MeshInstance3D.new()
	_aim_arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_aim_arrow.mesh = arr_mesh
	var arr_mat := StandardMaterial3D.new()
	arr_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	arr_mat.albedo_color = Color(0.22, 0.95, 0.69, 0.80)
	arr_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_aim_arrow.material_override = arr_mat
	var keyline := MeshInstance3D.new()
	keyline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	keyline.mesh = arr_mesh
	keyline.scale = Vector3(1.43, 1.43, 0.65)
	keyline.position.z = 0.03
	var ink := StandardMaterial3D.new()
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ink.albedo_color = Color("#352341")
	keyline.material_override = ink
	_aim_arrow.add_child(keyline)
	_aim_arrow.visible = false
	add_child(_aim_arrow)


func bind_floating_layer(layer_ctrl: Control) -> void:
	floating_layer = layer_ctrl


func screen_to_ground(screen_pos: Vector2) -> Vector2:
	if camera == null or not is_inside_tree():
		return _cam_focus
	var origin: Vector3 = camera.project_ray_origin(screen_pos)
	var normal: Vector3 = camera.project_ray_normal(screen_pos)
	var hit: Variant = Plane(Vector3.UP, 0.0).intersects_ray(origin, normal)
	if hit != null:
		var pt: Vector3 = hit
		return Vector2(pt.x, pt.z)
	return _cam_focus


func rebuild_arena(world: SimWorld) -> void:
	clear_dynamic_entities()
	get_viewport().disable_3d = false
	_ground_planes.clear()
	_ambient_lamps.clear()
	_north_gate_state = -1.0
	_east_gate_state = -1.0
	for child in _arena_root.get_children():
		_arena_root.remove_child(child)
		child.queue_free()

	_current_map_id = world.map_id
	var mdef: Dictionary = GameCatalog.MAPS[_current_map_id]
	_arena_style = GameCatalog.MAP_ORDER.find(world.map_id)
	_apply_arena_lighting(Color(mdef["bg_color"]))
	_ground_shader_mat = ShaderMaterial.new()
	_ground_shader_mat.shader = ARENA_GROUND
	_ground_lite_mat = ShaderMaterial.new()
	_ground_lite_mat.shader = FLAT_GROUND
	var tile_prefix: String = "harbor" if _arena_style == 0 else ("market" if _arena_style == 1 else "lab")
	for material: ShaderMaterial in [_ground_shader_mat, _ground_lite_mat]:
		material.set_shader_parameter("map_style", _arena_style)
		material.set_shader_parameter("map_tier", world.map_tier)
		material.set_shader_parameter("paper", Color(PAPER_COLOURS[_arena_style]))
		material.set_shader_parameter("ribbon", Color(TRIM_COLOURS[_arena_style]))
		material.set_shader_parameter("icing", Color(ICING_COLOURS[_arena_style]))
		for sector: String in ["main", "north", "east"]:
			material.set_shader_parameter("tile_" + sector,
				_get_tex("res://assets/sprites/maps/tile_%s_%s.png" % [tile_prefix, sector]))

	var floor_root := Node3D.new()
	floor_root.name = "ArenaGround"
	_arena_root.add_child(floor_root)
	var floor_material: ShaderMaterial = _ground_lite_mat if _visual_quality == 0 else _ground_shader_mat
	_ground_planes.append(_add_arena_plane(floor_root, Vector3.ZERO, Vector2(92, 92), floor_material))
	if world.map_tier >= 2:
		_ground_planes.append(_add_arena_plane(floor_root, Vector3(0, 0, -62), Vector2(92, 32), floor_material))
	if world.map_tier == 3:
		_ground_planes.append(_add_arena_plane(floor_root, Vector3(62, 0, 0), Vector2(32, 92), floor_material))

	_gate_visuals.clear()
	_sightlines.clear()
	_sector_device_visuals.clear()
	for obs in world.obstacles:
		_build_sector_obstacle(obs, Color(mdef["accent"]))
	_build_map_vista(world)
	_sync_sector_visuals(world)


func clear_dynamic_entities() -> void:
	get_viewport().disable_3d = true
	_aim_reticle.hide()
	_aim_arrow.hide()
	_view_bounds = Rect2()
	_zones_dirty = true
	_trim_tutorial_callouts(0)
	for pid in _player_hp_bars.keys():
		_remove_player_hp_bar(str(pid))
	for dict_ref in [_player_nodes, _enemy_nodes, _summon_nodes]:
		for info in dict_ref.values():
			(info["root"] as Node3D).queue_free()
		dict_ref.clear()

	for dict_mesh in [_proj_nodes, _pickup_nodes, _crate_nodes, _feather_nodes]:
		for node in dict_mesh.values():
			(node as Node3D).queue_free()
		dict_mesh.clear()

	_proj_trails.clear()
	_proj_pos_interp.clear()
	_last_sim_tick = -1
	_cam_focus = Vector2.ZERO
	_zoom = 1.0
	_shake_intensity = 0.0
	_shake_timer = 0.0
	_hit_lane = 0
	_transient_fx.clear()
	_zones_im.clear_surfaces()
	_fx_im.clear_surfaces()

	for fl in _floating_labels:
		if is_instance_valid(fl["label"]):
			_release_floating_label(fl["label"])
	_floating_labels.clear()


func _ally_alpha_mul(owner_id: String, local_player_id: String) -> float:
	if owner_id == "" or owner_id == "enemy" or owner_id == local_player_id:
		return 1.0
	return 0.65


func ingest_fx_events(events: Array[Dictionary], on_banner: Callable, on_sfx: Callable) -> void:
	_zones_dirty = _zones_dirty or not events.is_empty()
	for ev in events:
		var etype: String = str(ev["type"])
		match etype:
			"banner":
				on_banner.call(ev)
			"sfx":
				on_sfx.call(str(ev["sound"]), int(ev.get("level", 1)))
			"screen_shake":
				_shake_intensity = maxf(_shake_intensity, float(ev["intensity"]))
				_shake_timer = maxf(_shake_timer, float(ev["duration"]))
				_shake_span = _shake_timer
			"damage_text":
				_spawn_floating_label(ev)
			"particles":
				_spawn_particle_burst(ev)
			_:
				# Includes all custom hero VFX: yasuo_thrust, yasuo_dash_streak, yasuo_omni_slash,
				# briar_claws, blood_orb, briar_scream_cone, xayah_recall_beam, xayah_wings,
				# jinx_muzzle, jinx_graffiti_star, riven_cleave, leona_shield_ram, leona_sunburst, etc.
				var copy: Dictionary = ev.duplicate(true)
				copy["age"] = 0.0
				if not copy.has("duration"):
					copy["duration"] = 0.28
				_transient_fx.append(copy)


func sync_from_world(world: SimWorld, local_player_id: String, dt: float, render_alpha: float = 1.0) -> void:
	if world == null:
		return

	var tick_changed: bool = (world.tick != _last_sim_tick)
	_last_sim_tick = world.tick
	var alpha: float = clampf(render_alpha, 0.0, 1.0)

	var local_p: Dictionary = world.get_player(local_player_id)
	var cam_target: Vector2 = _compute_interpolated_player_xz(local_p, tick_changed, alpha)
	_update_camera(world, local_p, dt, cam_target)
	_update_view_bounds()
	_update_sightlines(cam_target)
	_sync_players(world, local_player_id, dt, tick_changed, alpha)
	_sync_summons(world)
	if tick_changed or _zones_dirty:
		_sync_sector_visuals(world)
	_sync_crates(world, dt)
	_sync_feathers(world)
	_sync_enemies(world, dt, tick_changed, alpha)
	_sync_projectiles(world, local_player_id, dt, tick_changed, alpha)
	_sync_pickups(world)
	if tick_changed or _zones_dirty:
		_draw_ground_zones(world, local_player_id)
		_zones_dirty = false
	_update_aim_gizmos(local_p, cam_target)
	_draw_transient_fx(world, local_player_id, dt)
	_update_floating_labels(dt)
	if world.tutorial_director != null and is_instance_valid(floating_layer):
		_sync_tutorial_callouts(world.tutorial_director.get_world_callouts())


func _trim_tutorial_callouts(count: int) -> void:
	while _tutorial_callouts.size() > count:
		var panel: PanelContainer = _tutorial_callouts.pop_back()
		floating_layer.remove_child(panel)
		panel.queue_free()


func _sync_tutorial_callouts(markers: Array[Dictionary]) -> void:
	_trim_tutorial_callouts(markers.size())
	while _tutorial_callouts.size() < markers.size():
		var panel := PanelContainer.new()
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_theme_stylebox_override("panel",
			UiThemeHelper.make_panel_box(Color(0.06, 0.09, 0.16, 0.88), Color("#a9bad3"), 1, 8, 6))
		var content := VBoxContainer.new()
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_theme_constant_override("separation", 1)
		for font_size: int in [15, 12]:
			var label := Label.new()
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			label.add_theme_font_size_override("font_size", font_size)
			content.add_child(label)
		panel.add_child(content)
		floating_layer.add_child(panel)
		_tutorial_callouts.append(panel)

	var to_local: Transform2D = floating_layer.get_global_transform_with_canvas().affine_inverse()
	for i in range(markers.size()):
		var marker: Dictionary = markers[i]
		var panel: PanelContainer = _tutorial_callouts[i]
		var point := Vector3(float(marker["x"]), float(marker["y"]), float(marker["z"]))
		var projected: Vector2 = to_local * camera.unproject_position(point)
		panel.visible = not camera.is_position_behind(point) and Rect2(Vector2.ZERO, floating_layer.size).has_point(projected)
		if not panel.visible:
			continue
		var content: VBoxContainer = panel.get_child(0) as VBoxContainer
		var title: Label = content.get_child(0) as Label
		var detail: Label = content.get_child(1) as Label
		title.text = str(marker["title"])
		title.add_theme_color_override("font_color", Color(marker["color"]))
		detail.text = str(marker["desc"])
		panel.modulate.a = 1.0 if bool(marker["highlight"]) else 0.64
		panel.reset_size()
		var minimum: Vector2 = panel.get_combined_minimum_size()
		panel.position = projected - Vector2(minimum.x * 0.5, minimum.y + 6.0)


func _compute_interpolated_player_xz(player: Dictionary, tick_changed: bool, alpha: float) -> Vector2:
	var pid: String = str(player["id"])
	var curr := Vector2(float(player["x"]), float(player["z"]))
	if not _player_nodes.has(pid):
		return curr
	var vis: Dictionary = _player_nodes[pid]
	if not vis.has("curr_xz"):
		return curr
	var prev_xz: Vector2 = vis["curr_xz"] if tick_changed else vis.get("prev_xz", curr)
	if prev_xz.distance_squared_to(curr) > 20.25:
		return curr
	return prev_xz.lerp(curr, alpha)


func _update_camera(world: SimWorld, player: Dictionary, dt: float, target_xz: Vector2 = Vector2.INF) -> void:
	var tx: float = float(player["x"]) if target_xz == Vector2.INF else target_xz.x
	var tz: float = float(player["z"]) if target_xz == Vector2.INF else target_xz.y
	var smooth: float = 1.0 - exp(-11.0 * dt)
	_cam_focus.x = lerpf(_cam_focus.x, tx, smooth)
	_cam_focus.y = lerpf(_cam_focus.y, tz, smooth)

	# Ease out for large boss patterns instead of snapping the aim projection.
	_zoom = lerpf(_zoom, 1.15 if world.boss_spawned else 1.0, 1.0 - exp(-4.5 * dt))
	var sx: float = 0.0
	var sz: float = 0.0
	if _shake_timer > 0.0:
		_shake_timer -= dt
		var decay: float = maxf(_shake_timer, 0.0) / maxf(_shake_span, 0.001)
		var kick: float = minf(_shake_intensity, 0.78) * decay * decay
		sx = _stage_rng.randf_range(-1.0, 1.0) * kick
		sz = _stage_rng.randf_range(-1.0, 1.0) * kick
		if _shake_timer <= 0.0:
			_shake_intensity = 0.0

	# A small parallel displacement reads as impact even in the screen centre.
	camera.position = Vector3(_cam_focus.x + sx, 24.0 * _zoom, _cam_focus.y + 18.5 * _zoom + sz)
	camera.look_at(Vector3(_cam_focus.x + sx * 0.32, 0.0, _cam_focus.y + sz * 0.32), Vector3.UP)


func _update_aim_gizmos(player: Dictionary, render_xz: Vector2 = Vector2.INF) -> void:
	if bool(player["dead"]):
		_aim_reticle.visible = false
		_aim_arrow.visible = false
		return

	var px: float = float(player["x"]) if render_xz == Vector2.INF else render_xz.x
	var pz: float = float(player["z"]) if render_xz == Vector2.INF else render_xz.y
	var angle: float = atan2(float(player["facing_z"]), float(player["facing_x"]))

	_aim_arrow.visible = true
	_aim_arrow.position = Vector3(px + cos(angle) * 1.53, 0.125, pz + sin(angle) * 1.53)
	_aim_arrow.rotation = Vector3(PI * 0.5, PI * 0.5 - angle, 0.0)

	if str(player["aim_mode"]) == "manual":
		_aim_reticle.visible = true
		_aim_reticle.position = Vector3(float(player["aim_x"]), 0.05, float(player["aim_z"]))
	else:
		_aim_reticle.visible = false


func _sync_players(world: SimWorld, local_player_id: String, dt: float, tick_changed: bool = true, alpha: float = 1.0) -> void:
	var active: Dictionary = {}

	for p in world.players:
		var pid: String = str(p["id"])
		var cid: String = str(p["champion_id"])
		active[pid] = true
		if not _player_nodes.has(pid):
			_player_nodes[pid] = _create_player_visual(p)

		var vis: Dictionary = _player_nodes[pid]
		var root: Node3D = vis["root"]
		var sprite: Sprite3D = vis["sprite"]
		var shadow: MeshInstance3D = vis["shadow"]
		var shield_mesh: MeshInstance3D = vis["shield"]
		var rune_plates: Array = vis["rune_plates"]
		var blades: Array = vis["blades"]
		var base_y: float = float(vis["base_y"])

		var py: float = float(p["y"])
		var curr_xz := Vector2(float(p["x"]), float(p["z"]))
		if not vis.has("curr_xz"):
			vis["prev_xz"] = curr_xz
			vis["curr_xz"] = curr_xz
		elif tick_changed:
			var old_xz: Vector2 = vis["curr_xz"]
			vis["prev_xz"] = curr_xz if old_xz.distance_squared_to(curr_xz) > 20.25 else old_xz
			vis["curr_xz"] = curr_xz
		var interp_xz: Vector2 = (vis["prev_xz"] as Vector2).lerp(vis["curr_xz"] as Vector2, alpha)
		root.position = Vector3(interp_xz.x, 0.0, interp_xz.y)

		if is_instance_valid(floating_layer) and camera != null:
			_sync_player_hp_bar(world, p, pid == local_player_id, py, dt, interp_xz)

		var vx: float = float(p.get("vx", 0.0))
		var vz: float = float(p.get("vz", 0.0))
		var speed_sq: float = vx * vx + vz * vz
		var fx: float = float(p["facing_x"])
		if absf(vx) > 0.15:
			sprite.flip_h = vx < 0.0
		elif absf(fx) > 0.15:
			sprite.flip_h = fx < 0.0

		var powered_up: bool = float(p["ult_buff_timer"]) > 0.0 or float(p.get("frenzy_timer", 0.0)) > 0.0
		var target_sc: float = 1.16 if powered_up else 1.0

		if bool(p["dead"]):
			sprite.frame = 0
			sprite.rotation.z = PI * 0.45
			sprite.position.y = 0.42
			sprite.scale = Vector3.ONE * target_sc
			sprite.modulate = Color(0.45, 0.48, 0.58, 0.80)
		else:
			sprite.rotation.z = 0.0
			var step_bob: float = 0.0
			if speed_sq > 0.35:
				vis["anim_t"] = float(vis["anim_t"]) + dt * (9.5 if powered_up else 7.2)
				sprite.frame = int(vis["anim_t"]) % 2
				step_bob = absf(sin(float(vis["anim_t"]) * PI)) * 0.12
			else:
				sprite.frame = 0
			var breath: float = sin(world.elapsed_time * 3.8) * 0.027 if speed_sq <= 0.35 else -0.035
			var flinch: float = maxf(0.0, float(p["hurt_flash"]) * 2.0 - 1.0)
			var sq: float = 1.0 + step_bob * 0.68 + breath - 0.12 * flinch
			sprite.scale = Vector3(target_sc / sqrt(sq), target_sc * sq, target_sc)
			sprite.position.y = base_y * sprite.scale.y + py + step_bob

			if float(p.get("frenzy_timer", 0.0)) > 0.0:
				sprite.modulate = Color(1.35, 0.72, 0.78)
			elif float(p["hurt_flash"]) > 0.2:
				sprite.modulate = Color(1.45, 1.35, 1.28)
			elif powered_up:
				sprite.modulate = Color(1.22, 1.15, 0.88)
			else:
				sprite.modulate = Color.WHITE

		var sh_scale: float = maxf(0.45, 1.0 - py * 0.14)
		shadow.scale = Vector3(sh_scale * 0.95, 1.0, sh_scale * 0.85)

		# Distinct Shield Visuals: Riven gets 3 orbiting emerald rune plates; Leona golden aura; Yasuo wind sphere!
		var has_sh: bool = not bool(p["dead"]) and (float(p["shield"]) > 2.0 or bool(p["ice_armor_ready"]))
		if cid == "riven":
			shield_mesh.visible = bool(p["ice_armor_ready"])
			vis["rune_angle"] = float(vis["rune_angle"]) + dt * 3.8
			for r_idx in range(rune_plates.size()):
				var rp: MeshInstance3D = rune_plates[r_idx]
				rp.visible = has_sh
				if has_sh:
					var ra: float = float(vis["rune_angle"]) + (float(r_idx) / 3.0) * TAU
					rp.position = Vector3(cos(ra) * 1.15, 1.0 + py, sin(ra) * 1.15)
					rp.rotation.y = -ra
		else:
			for rp in rune_plates:
				(rp as Node3D).visible = false
			shield_mesh.visible = has_sh
			if has_sh:
				shield_mesh.position.y = 1.08 + py
				var smat: StandardMaterial3D = shield_mesh.material_override as StandardMaterial3D
				if bool(p["ice_armor_ready"]):
					smat.albedo_color = Color(0.45, 0.94, 0.87, 0.30)
				elif cid == "leona":
					smat.albedo_color = Color(1.0, 0.78, 0.22, 0.26)
				elif cid == "yasuo":
					smat.albedo_color = Color(0.22, 0.75, 0.98, 0.24)
				else:
					smat.albedo_color = Color(0.22, 0.95, 0.69, 0.22)

		var slicer_slot: Dictionary = {}
		for w in p["weapons"]:
			if w["id"] == "cyclonic_slicers":
				slicer_slot = w
				break

		if not slicer_slot.is_empty() and not bool(p["dead"]) and bool(slicer_slot.get("slicers_visible", true)):
			var evolved: bool = bool(slicer_slot["evolved"])
			var slicer_lv: int = 6 if evolved else int(slicer_slot["level"])
			var slicer_amul: float = _ally_alpha_mul(pid, local_player_id)
			var slicer_col: Color = Color("#3bf0ff") if slicer_lv >= 6 else (Color("#ffe066") if slicer_lv == 5 else (Color("#38f2af") if slicer_lv >= 3 else Color("#7bf1a8")))
			slicer_col.a = slicer_amul
			var count: int = (6 if evolved else 2 + int(int(slicer_slot["level"]) / 2)) + int(p["stats"]["extra_projectiles"])
			var orbit_r: float = (3.6 if evolved else 2.7) * float(p["stats"]["area_mul"])
			while blades.size() < count:
				var torus := TorusMesh.new()
				torus.inner_radius = 0.24
				torus.outer_radius = 0.60
				var bm := MeshInstance3D.new()
				bm.mesh = torus
				var bmat := StandardMaterial3D.new()
				bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				bmat.albedo_color = slicer_col
				bm.material_override = bmat
				root.add_child(bm)
				blades.append(bm)
			for idx in range(blades.size()):
				var bm: MeshInstance3D = blades[idx]
				if idx >= count:
					bm.visible = false
					continue
				bm.visible = true
				var a: float = float(slicer_slot["orbit_angle"]) + (float(idx) / float(count)) * TAU
				bm.position = Vector3(cos(a) * orbit_r, 0.55, sin(a) * orbit_r)
				var sc: float = (0.88 + float(slicer_lv) * 0.10) * float(p["stats"]["area_mul"])
				bm.scale = Vector3(sc, sc, sc)
				(bm.material_override as StandardMaterial3D).albedo_color = slicer_col
		else:
			for bm in blades:
				(bm as Node3D).visible = false

	for pid in _player_nodes.keys():
		if not active.has(pid):
			(_player_nodes[pid]["root"] as Node3D).queue_free()
			_player_nodes.erase(pid)
			_remove_player_hp_bar(str(pid))


func _sync_player_hp_bar(world: SimWorld, player: Dictionary, is_local: bool, height: float, dt: float, render_xz: Vector2 = Vector2.INF) -> void:
	var pid: String = str(player["id"])
	if not _player_hp_bars.has(pid):
		var widget := ChampionHealthBar.new()
		floating_layer.add_child(widget)
		floating_layer.move_child(widget, 0)
		_player_hp_bars[pid] = widget
	var bar: ChampionHealthBar = _player_hp_bars[pid]
	var player_name: String = str(player["name"])
	if not bool(player["dead"]) and not (player["modals"] as Array).is_empty():
		player_name += " · 选卡中"
	bar.update_state(player, {
		"is_local_player": is_local,
		"show_name": world.is_coop or world.players.size() > 1,
		"player_name": player_name,
		"resource": ChampionHealthBar.compute_hero_resource(world, player),
	}, dt)
	var hx: float = float(player["x"]) if render_xz == Vector2.INF else render_xz.x
	var hz: float = float(player["z"]) if render_xz == Vector2.INF else render_xz.y
	var head := Vector3(hx, 2.95 + height, hz)
	bar.visible = not camera.is_position_behind(head)
	if bar.visible:
		var projected: Vector2 = camera.unproject_position(head)
		var local_point: Vector2 = floating_layer.get_global_transform_with_canvas().affine_inverse() * projected
		bar.position = local_point - Vector2(bar.size.x * 0.5, bar.size.y)


func _remove_player_hp_bar(pid: String) -> void:
	if not _player_hp_bars.has(pid):
		return
	var bar: ChampionHealthBar = _player_hp_bars[pid]
	_player_hp_bars.erase(pid)
	if is_instance_valid(bar):
		if bar.get_parent() != null:
			bar.get_parent().remove_child(bar)
		bar.queue_free()


func _create_player_visual(p: Dictionary) -> Dictionary:
	var root := Node3D.new()
	add_child(root)

	var shadow := MeshInstance3D.new()
	shadow.mesh = _quad_shadow_mesh
	shadow.position.y = 0.02
	shadow.material_override = _shadow_mat
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(shadow)

	var cid: String = str(p["champion_id"])
	var cdef: Dictionary = GameCatalog.CHAMPIONS.get(cid, GameCatalog.CHAMPIONS["yasuo"])
	var tex: Texture2D = _get_tex(str(cdef["sprite_path"]))
	var world_h: float = 2.20
	var sprite := Sprite3D.new()
	sprite.texture = tex
	sprite.hframes = 2
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sprite.shaded = false
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sprite.pixel_size = world_h / float(maxi(16, tex.get_height())) if tex != null else 0.028
	var foot_anchor: float = _get_mob_foot_anchor(tex)
	var base_y: float = world_h * foot_anchor + 0.04
	sprite.position = Vector3(0.0, base_y, 0.0)
	root.add_child(sprite)

	var shield := MeshInstance3D.new()
	shield.mesh = _sphere_mesh
	shield.scale = Vector3.ONE * 1.3
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.albedo_color = Color(0.22, 0.95, 0.69, 0.22)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shield.material_override = smat
	shield.visible = false
	root.add_child(shield)

	# Riven's 3 floating emerald rune shield shards
	var rune_plates: Array = []
	var rp_mat := StandardMaterial3D.new()
	rp_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rp_mat.albedo_color = Color(0.22, 0.96, 0.68, 0.82)
	rp_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for _i in range(3):
		var rp := MeshInstance3D.new()
		rp.mesh = _prism_mesh
		rp.scale = Vector3(0.18, 0.68, 0.48)
		rp.material_override = rp_mat
		rp.visible = false
		root.add_child(rp)
		rune_plates.append(rp)

	return {
		"root": root,
		"sprite": sprite,
		"base_y": base_y,
		"anim_t": 0.0,
		"shadow": shadow,
		"shield": shield,
		"rune_plates": rune_plates,
		"rune_angle": 0.0,
		"blades": [],
	}


func _sync_summons(world: SimWorld) -> void:
	var active: Dictionary = {}
	for s in world.summons:
		var sid: int = int(s["id"])
		var evo: bool = bool(s["evolved"])
		active[sid] = true
		if not _summon_nodes.has(sid):
			var root := Node3D.new()
			add_child(root)
			var sh := MeshInstance3D.new()
			sh.mesh = _quad_shadow_mesh
			sh.position.y = 0.02
			sh.scale = Vector3(1.4, 1.0, 1.25)
			sh.material_override = _shadow_mat
			sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(sh)
			var tex: Texture2D = _get_tex("res://assets/sprites/tibbers.png")
			var sp := Sprite3D.new()
			sp.texture = tex
			sp.hframes = 2
			sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			sp.shaded = false
			sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
			var wh: float = 2.65 if evo else 2.25
			sp.pixel_size = wh / float(maxi(16, tex.get_height())) if tex != null else 0.032
			sp.position.y = wh * _get_mob_foot_anchor(tex) + 0.04
			root.add_child(sp)
			_summon_nodes[sid] = {"root": root, "sprite": sp, "evolved": evo}

		var vis: Dictionary = _summon_nodes[sid]
		var rnode: Node3D = vis["root"]
		var sp: Sprite3D = vis["sprite"]
		rnode.position = Vector3(float(s["x"]), 0.0, float(s["z"]))
		var svx: float = float(s.get("vx", 0.0))
		if absf(svx) > 0.15:
			sp.flip_h = svx < 0.0
		sp.frame = int(world.elapsed_time * 5.5) % 2
		if evo != bool(vis["evolved"]):
			vis["evolved"] = evo
			var height: float = 2.65 if evo else 2.25
			sp.pixel_size = height / float(sp.texture.get_height())
			sp.position.y = height * _get_mob_foot_anchor(sp.texture) + 0.04
		var hop: float = absf(sin(world.elapsed_time * 8.0)) * 0.075
		sp.scale = Vector3(1.04 - hop, 0.97 + hop, 1.0)

	for sid in _summon_nodes.keys():
		if not active.has(sid):
			(_summon_nodes[sid]["root"] as Node3D).queue_free()
			_summon_nodes.erase(sid)


func _sync_crates(world: SimWorld, dt: float) -> void:
	var active: Dictionary = {}
	for c in world.crates:
		var cid: int = int(c["id"])
		active[cid] = true
		if not _crate_nodes.has(cid):
			var node := Node3D.new()
			if str(c["kind"]) == "yuumi_vase":
				_sector_cylinder(node, Vector3(0.0, 0.55, 0.0), 0.44, 1.1, Color("#38bdf8"), 8)
				_sector_box(node, Vector3(0.0, 1.15, 0.0), Vector3(0.55, 0.18, 0.55), Color("#a5f3fc"), true)
				_sticker(node, "postcat", Vector3(0.0, 1.58, 0.0), 0.82)
			elif str(c["kind"]) in ["explosive_barrel", "cryo_canister"]:
				# Never dress a blast canister as a supply crate. Its icon and silhouette
				# stay readable independently of the red/cyan palette.
				var cryo: bool = str(c["kind"]) == "cryo_canister"
				var shell := Color("#58cef0") if cryo else Color("#ef546f")
				_sector_cylinder(node, Vector3(0, 0.59, 0), 0.53, 1.14, shell, 10)
				for y: float in [0.11, 1.12]:
					_sector_cylinder(node, Vector3(0, y, 0), 0.57, 0.18, Color("#493151"), 10)
				_sticker(node, "frost" if cryo else "pop", Vector3(0, 1.28, 0.32), 0.74)
			else:
				var crate_tex: String = "res://assets/sprites/maps/prop_crate.png"
				if _arena_style == 1:
					crate_tex = "res://assets/sprites/maps/prop_crate_market.png"
				elif _arena_style == 2:
					crate_tex = "res://assets/sprites/maps/prop_crate_lab.png"
				_pixel_box(node, Vector3(0.0, 0.52, 0.0), Vector3(1.05, 1.04, 1.05), crate_tex)
				_sector_box(node, Vector3(0, 0.54, 0), Vector3(0.22, 1.1, 1.08), Color("#ffb77b"))
				_sector_box(node, Vector3(0, 1.07, 0), Vector3(1.06, 0.1, 0.22), Color("#ffe5ac"))
			add_child(node)
			_crate_nodes[cid] = node

		var m: Node3D = _crate_nodes[cid]
		var bounce: float = 1.14 if float(c["hurt_flash"]) > 0.2 else 1.0
		m.position = Vector3(float(c["x"]), 0.0, float(c["z"]))
		if str(c["kind"]) == "yuumi_vase":
			m.rotation.y += dt * 1.2
		m.scale = Vector3(1.0, bounce, 1.0)

	for cid in _crate_nodes.keys():
		if not active.has(cid):
			(_crate_nodes[cid] as Node3D).queue_free()
			_crate_nodes.erase(cid)


func _sync_feathers(world: SimWorld) -> void:
	var active: Dictionary = {}
	for f in world.feathers:
		var fid: int = int(f["id"])
		active[fid] = true
		if not _feather_nodes.has(fid):
			var inst := MeshInstance3D.new()
			inst.mesh = _prism_mesh
			inst.scale = Vector3(0.28, 1.05, 0.14)
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.albedo_color = Color("#e0aaff")
			inst.material_override = mat
			add_child(inst)
			_feather_nodes[fid] = inst

		var m: MeshInstance3D = _feather_nodes[fid]
		var recalling: bool = bool(f["recalling"])
		m.position = Vector3(float(f["x"]), 0.80 if recalling else 0.52, float(f["z"]))
		m.rotation.y += 0.35 if recalling else 0.04
		m.rotation.z = 1.35 if recalling else 0.42
		(m.material_override as StandardMaterial3D).albedo_color = Color("#ffffff") if recalling else Color("#c77dff")

	for fid in _feather_nodes.keys():
		if not active.has(fid):
			(_feather_nodes[fid] as Node3D).queue_free()
			_feather_nodes.erase(fid)


func _sync_enemies(world: SimWorld, _dt: float, tick_changed: bool = true, alpha: float = 1.0) -> void:
	var active: Dictionary = {}

	for e in world.enemies:
		var eid: int = int(e["id"])
		active[eid] = true
		var curr_xz := Vector2(float(e["x"]), float(e["z"]))
		if _visual_quality < 2 and not _visible_world_xz(curr_xz):
			if _enemy_nodes.has(eid):
				var cached: Dictionary = _enemy_nodes[eid]
				(cached["root"] as Node3D).hide()
				cached.erase("curr_xz")
			continue
		if not _enemy_nodes.has(eid):
			_enemy_nodes[eid] = _create_enemy_visual(e)

		var vis: Dictionary = _enemy_nodes[eid]
		var root: Node3D = vis["root"]
		root.show()
		var sprite: Sprite3D = vis["sprite"]
		var pillar_node: Node3D = vis["pillar_node"]
		var shadow: MeshInstance3D = vis["shadow"]
		var hp_fill: MeshInstance3D = vis["hp_fill"]
		var hp_bg: MeshInstance3D = vis["hp_bg"]
		var base_h: float = float(vis["base_h"])
		var base_y: float = float(vis["base_y"])
		var phase: float = float(e["anim_seed"])

		var ey: float = float(e.get("y", 0.0))
		if not vis.has("curr_xz"):
			vis["prev_xz"] = curr_xz
			vis["curr_xz"] = curr_xz
		elif tick_changed:
			var old_xz: Vector2 = vis["curr_xz"]
			vis["prev_xz"] = curr_xz if old_xz.distance_squared_to(curr_xz) > 20.25 else old_xz
			vis["curr_xz"] = curr_xz
		var interp_xz: Vector2 = (vis["prev_xz"] as Vector2).lerp(vis["curr_xz"] as Vector2, alpha)
		root.position = Vector3(interp_xz.x, 0.0, interp_xz.y)
		shadow.visible = _visual_quality > 0 or bool(e["is_elite"])
		if shadow.visible:
			var sh_s: float = maxf(0.4, 1.0 - ey * 0.15) * float(e["radius"]) * 1.08
			shadow.scale = Vector3(sh_s, 1.0, sh_s * 0.88)

		if pillar_node != null:
			pillar_node.rotation.y = world.elapsed_time * 1.4 + phase
		elif sprite != null:
			var vx: float = float(e["vx"])
			if absf(vx) > 0.15:
				sprite.flip_h = vx < 0.0
			var is_p2_boss: bool = bool(e["is_boss"]) and int(e["boss_phase"]) == 2
			if is_p2_boss and not bool(vis["swapped_p2"]):
				var p2_tex: Texture2D = _get_tex(str(vis["p2_path"]))
				if p2_tex != null:
					sprite.texture = p2_tex
				vis["swapped_p2"] = true
			var frozen_or_stunned: bool = float(e["freeze_timer"]) > 0.0 or float(e["stun_timer"]) > 0.0
			if not frozen_or_stunned:
				sprite.frame = int(world.elapsed_time * 5.2 + phase) % 2
			var bob: float = absf(sin(world.elapsed_time * 6.0 + phase)) * 0.08 if not frozen_or_stunned else 0.0
			var hf: float = float(e["hurt_flash"])
			var impact: float = maxf(0.0, 2.0 * hf - 1.0)
			var squash: float = (0.055 if bool(e["is_boss"]) else 0.18) * impact
			var stretch: float = 1.0 + bob * 0.52 - squash
			sprite.scale = Vector3(1.0 / sqrt(stretch), stretch, 1.0)
			sprite.position.y = base_y * stretch + ey + bob

			if hf > 0.15:
				sprite.modulate = Color(1.45, 1.38, 1.32)
			elif float(e["freeze_timer"]) > 0.0:
				sprite.modulate = Color(0.65, 1.18, 1.35)
			elif float(e["stun_timer"]) > 0.0:
				sprite.modulate = Color(1.30, 1.18, 0.62)
			elif float(e.get("vulnerable_timer", 0.0)) > 0.0:
				sprite.modulate = Color(1.25, 0.78, 1.35)
			elif is_p2_boss:
				sprite.modulate = Color(1.20, 0.88, 0.85)
			elif _arena_style == 1 and str(e["kind"]) == "swarmling":
				sprite.modulate = Color(1.26, 1.20, 1.32)
			else:
				sprite.modulate = Color.WHITE

		var elite_ring: Node3D = vis["elite_ring"]
		if elite_ring != null:
			elite_ring.rotation.y = world.elapsed_time * 1.1 + phase

		var show_bar: bool = not bool(e["is_boss"]) and (bool(e["is_elite"]) or float(e["hp"]) < float(e["max_hp"]))
		hp_bg.visible = show_bar
		hp_fill.visible = show_bar
		if show_bar:
			hp_bg.position.y = base_h + 0.42 + ey
			hp_fill.position.y = base_h + 0.43 + ey
			var ratio: float = clampf(float(e["hp"]) / maxf(1.0, float(e["max_hp"])), 0.02, 1.0)
			hp_fill.scale.x = ratio
			hp_fill.position.x = -(1.0 - ratio) * float(vis["half_bar"])

	for eid in _enemy_nodes.keys():
		if not active.has(eid):
			(_enemy_nodes[eid]["root"] as Node3D).queue_free()
			_enemy_nodes.erase(eid)


func _create_enemy_visual(e: Dictionary) -> Dictionary:
	var root := Node3D.new()
	add_child(root)

	var r: float = float(e["radius"])
	var is_boss: bool = bool(e["is_boss"])
	var is_elite: bool = bool(e["is_elite"])
	var kind: String = str(e["kind"])

	var shadow := MeshInstance3D.new()
	shadow.mesh = _quad_shadow_mesh
	shadow.position.y = 0.018
	shadow.scale = Vector3(r * 1.08, 1.0, r * 0.95)
	shadow.material_override = _shadow_mat
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(shadow)

	var prof: Dictionary = GameCatalog.get_map_enemy_profile(_current_map_id, kind)
	var sprite: Sprite3D = null
	var pillar_node: Node3D = null
	var h_est: float = clampf(r * 2.15, 1.45, 4.4)
	if is_boss:
		h_est = 4.3
	elif is_elite:
		h_est = clampf(r * 2.15, 2.55, 3.35)
	elif kind == "swarmling" or kind == "split_ooze_mini":
		h_est = 1.42
	var base_y: float = h_est * 0.5

	if kind == "boss_pillar":
		pillar_node = Node3D.new()
		_pixel_box(pillar_node, Vector3(0.0, 2.0, 0.0), Vector3(1.5, 4.0, 1.5), "res://assets/sprites/maps/prop_shrine.png", Color("#ff758f"), 0.35)
		root.add_child(pillar_node)
		h_est = 4.2
	else:
		var tex_path: String = str(prof.get("sprite_path", "res://assets/sprites/swarmling.png"))
		var tex: Texture2D = _get_tex(tex_path)
		sprite = Sprite3D.new()
		sprite.texture = tex
		sprite.hframes = int(prof.get("hframes", 2))
		sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		sprite.shaded = false
		sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sprite.pixel_size = h_est / float(maxi(16, tex.get_height())) if tex != null else 0.025
		base_y = h_est * _get_mob_foot_anchor(tex) + 0.03
		sprite.position = Vector3(0.0, base_y, 0.0)
		root.add_child(sprite)

	var elite_ring: Node3D = null
	if is_elite and not is_boss and kind != "boss_pillar":
		elite_ring = Node3D.new()
		var ring_m: MeshInstance3D = _make_mob_part(elite_ring, "EliteRing", _mob_base_ring_mesh, Vector3(0.0, 0.05, 0.0),
			Vector3(r * 1.22, 0.45, r * 1.22), Color("#f5c25b"), true)
		ring_m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(elite_ring)

	var hp_bg := MeshInstance3D.new()
	hp_bg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hp_bg.mesh = _elite_hp_back_mesh if is_elite else _small_hp_back_mesh
	hp_bg.position = Vector3(0.0, h_est + 0.42, 0.0)
	hp_bg.material_override = _hp_back_mat
	root.add_child(hp_bg)

	var hp_fill := MeshInstance3D.new()
	hp_fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hp_fill.mesh = _elite_hp_mesh if is_elite else _small_hp_mesh
	hp_fill.position = Vector3(0.0, h_est + 0.43, 0.02)
	hp_fill.material_override = _elite_hp_mat if is_elite else _small_hp_mat
	root.add_child(hp_fill)

	return {
		"root": root,
		"sprite": sprite,
		"pillar_node": pillar_node,
		"p2_path": str(prof.get("sprite_p2_path", "")),
		"swapped_p2": false,
		"elite_ring": elite_ring,
		"shadow": shadow,
		"hp_bg": hp_bg,
		"hp_fill": hp_fill,
		"half_bar": 1.2 if is_elite else 0.6,
		"base_h": h_est,
		"base_y": base_y,
	}


func _sync_projectiles(world: SimWorld, local_player_id: String, dt: float, tick_changed: bool = true, alpha: float = 1.0) -> void:
	var active: Dictionary = {}
	for proj in world.projectiles:
		var pid: int = int(proj["id"])
		active[pid] = true
		var curr_v := Vector3(float(proj["x"]), float(proj["y"]), float(proj["z"]))
		if _visual_quality < 2 and not _visible_world_xz(Vector2(curr_v.x, curr_v.z), 5.0):
			if _proj_nodes.has(pid):
				(_proj_nodes[pid] as Node3D).hide()
				_proj_pos_interp.erase(pid)
				_proj_trails.erase(pid)
			continue
		if not _proj_nodes.has(pid):
			_proj_nodes[pid] = _create_proj_node(proj, local_player_id)
		var node: Node3D = _proj_nodes[pid]
		node.show()
		if not _proj_pos_interp.has(pid):
			_proj_pos_interp[pid] = {"prev": curr_v, "curr": curr_v}
		elif tick_changed:
			var rec: Dictionary = _proj_pos_interp[pid]
			var old_v: Vector3 = rec["curr"]
			rec["prev"] = curr_v if old_v.distance_squared_to(curr_v) > 36.0 else old_v
			rec["curr"] = curr_v
		var irec: Dictionary = _proj_pos_interp[pid]
		var pos_v: Vector3 = (irec["prev"] as Vector3).lerp(irec["curr"] as Vector3, alpha)
		node.position = pos_v
		var style: String = str(proj["style"])
		if style == "boomerang" or style == "batblade":
			node.rotation.y += dt * 24.0
		elif style == "tornado":
			node.rotation.y += dt * 15.0
		else:
			node.rotation.y = -atan2(float(proj["vz"]), float(proj["vx"]))

		var owner_id: String = str(proj.get("owner_id", ""))
		if owner_id != "enemy" or style == "boss_sword":
			var p_lv: int = int(proj.get("level", 6 if bool(proj.get("evolved", false)) else 1))
			var point_cap: int = 4 if _visual_quality == 0 else (6 if _visual_quality == 1 else 8)
			var max_pts: int = clampi(2 + p_lv, 3, point_cap)
			if not _proj_trails.has(pid):
				var init_pts: Array[Vector3] = []
				init_pts.append(pos_v)
				_proj_trails[pid] = {
					"pts": init_pts,
					"color": proj["color"],
					"radius": float(proj["radius"]),
					"level": p_lv,
					"owner_id": owner_id,
					"style": style,
				}
			else:
				var tr_d: Dictionary = _proj_trails[pid]
				var pts: Array[Vector3] = tr_d["pts"]
				if pts.is_empty() or pts[0].distance_squared_to(pos_v) >= 0.0324:
					pts.push_front(pos_v)
				while pts.size() > max_pts:
					pts.pop_back()

	for pid in _proj_nodes.keys():
		if not active.has(pid):
			(_proj_nodes[pid] as Node3D).queue_free()
			_proj_nodes.erase(pid)
			_proj_trails.erase(pid)
			_proj_pos_interp.erase(pid)


func _create_proj_node(proj: Dictionary, local_player_id: String) -> Node3D:
	var style: String = str(proj["style"])
	var r: float = float(proj["radius"])
	var col: Color = proj["color"]
	var owner_id: String = str(proj.get("owner_id", ""))
	var is_enemy: bool = (owner_id == "enemy")
	var lv: int = int(proj.get("level", 6 if bool(proj.get("evolved", false)) else 1))
	var lv_sc: float = 1.0 if is_enemy else (0.88 + float(lv) * 0.13)
	var a_mul: float = _ally_alpha_mul(owner_id, local_player_id)

	if style == "tornado":
		# Yasuo Signature: Stacked spiral wind rings scaling Lv.1..6!
		var grp := Node3D.new()
		var rings: int = clampi(1 + int((lv + 1) / 2), 2, 5)
		var t_mat := StandardMaterial3D.new()
		t_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		t_mat.albedo_color = Color(0.55, 0.90, 1.0, 0.80 * a_mul)
		t_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var evo_mat: StandardMaterial3D = null
		if lv == 6:
			evo_mat = StandardMaterial3D.new()
			evo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			evo_mat.albedo_color = Color(1.0, 0.90, 0.45, 0.86 * a_mul)
			evo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		for tier in range(rings):
			var tr_r: float = r * (0.42 + float(tier) * 0.28) * (0.90 + float(lv) * 0.04)
			var tr := _make_torus(tr_r * 0.72, tr_r)
			var mi := MeshInstance3D.new()
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.mesh = tr
			mi.position = Vector3(0.0, float(tier) * 0.62 - 0.3, 0.0)
			mi.rotation.z = 0.16 * (1.0 if tier % 2 == 0 else -1.0)
			mi.material_override = evo_mat if (lv == 6 and tier == rings - 1) else t_mat
			grp.add_child(mi)
		if lv >= 5:
			var core := MeshInstance3D.new()
			core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			core.mesh = _cyl_mesh
			core.scale = Vector3(r * 0.28, float(rings) * 0.45, r * 0.28)
			core.position = Vector3(0.0, float(rings) * 0.24, 0.0)
			var cmat := StandardMaterial3D.new()
			cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			cmat.albedo_color = Color(1.0, 1.0, 1.0, 0.86 * a_mul)
			cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			core.material_override = cmat
			grp.add_child(core)
		add_child(grp)
		return grp

	if style == "riven_crescent":
		# Riven R Signature: Wide emerald crescent blade wave!
		var grp := Node3D.new()
		var w_mat := StandardMaterial3D.new()
		w_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		w_mat.albedo_color = Color(0.22, 0.98, 0.68, 0.88 * a_mul)
		w_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		for seg in [-1, 0, 1]:
			var bm := MeshInstance3D.new()
			bm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			bm.mesh = _prism_mesh
			bm.scale = Vector3(0.7, 0.22, r * 1.15)
			bm.position = Vector3(-absf(float(seg)) * 0.45, 0.0, float(seg) * r * 0.55)
			bm.rotation.y = float(seg) * 0.32
			bm.material_override = w_mat
			grp.add_child(bm)
		add_child(grp)
		return grp

	if style == "train_car":
		var grp := Node3D.new()
		var body := MeshInstance3D.new()
		body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.mesh = _box_mesh
		var body_w: float = r * (2.15 if lv == 6 else 1.8)
		var body_l: float = 7.2 if lv == 6 else 6.4
		body.scale = Vector3(body_l, 2.3 if lv == 6 else 2.1, body_w)
		var b_mat := StandardMaterial3D.new()
		b_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var base_c: Color = Color("#c77dff") if lv == 6 else col
		b_mat.albedo_color = Color(base_c.r, base_c.g, base_c.b, a_mul)
		if a_mul < 0.99:
			b_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		body.material_override = b_mat
		grp.add_child(body)
		if lv >= 3:
			var roof := MeshInstance3D.new()
			roof.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			roof.mesh = _box_mesh
			roof.scale = Vector3(body_l * 0.78, 0.38, body_w * 0.72)
			roof.position = Vector3(-0.2, 1.24, 0.0)
			var r_mat := StandardMaterial3D.new()
			r_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			var rc: Color = Color("#ffe066") if lv == 6 else Color("#3bf0ff")
			r_mat.albedo_color = Color(rc.r, rc.g, rc.b, 0.90 * a_mul)
			r_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			roof.material_override = r_mat
			grp.add_child(roof)

			var beam := MeshInstance3D.new()
			beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			beam.mesh = _box_mesh
			beam.scale = Vector3(4.2, 0.18, body_w * 0.92)
			beam.position = Vector3(body_l * 0.5 + 2.0, -0.35, 0.0)
			var bm_mat := StandardMaterial3D.new()
			bm_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			bm_mat.albedo_color = Color(1.0, 0.96, 0.72, 0.45 * a_mul)
			bm_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			beam.material_override = bm_mat
			grp.add_child(beam)
		if lv == 6:
			var trim := MeshInstance3D.new()
			trim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			trim.mesh = _box_mesh
			trim.scale = Vector3(body_l * 1.02, 0.34, body_w * 1.06)
			trim.position = Vector3(0.0, 0.0, 0.0)
			var tr_mat := StandardMaterial3D.new()
			tr_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			tr_mat.albedo_color = Color(1.0, 0.84, 0.28, 0.92 * a_mul)
			tr_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			trim.material_override = tr_mat
			grp.add_child(trim)
		add_child(grp)
		return grp

	if style == "batblade":
		# Ricochet Bat-Shuriken: crossed violet twin-wing glaive scaling Lv.1..6!
		var grp := Node3D.new()
		var b_mat := StandardMaterial3D.new()
		b_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var bc: Color = Color("#e0aaff") if not bool(proj["evolved"]) else Color("#ff5ae2")
		b_mat.albedo_color = Color(bc.r, bc.g, bc.b, a_mul)
		if a_mul < 0.99:
			b_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		for k in range(2):
			var wing := MeshInstance3D.new()
			wing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			wing.mesh = _prism_mesh
			wing.scale = Vector3(1.55, 0.12, 0.42) * lv_sc
			wing.rotation.y = float(k) * PI * 0.5
			wing.material_override = b_mat
			grp.add_child(wing)
		if lv >= 3:
			var core := MeshInstance3D.new()
			core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			core.mesh = _sphere_mesh
			core.scale = Vector3(0.32, 0.16, 0.32) * lv_sc
			var cmat := StandardMaterial3D.new()
			cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			cmat.albedo_color = Color(1.0, 1.0, 1.0, 0.94 * a_mul)
			cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			core.material_override = cmat
			grp.add_child(core)
		if lv >= 5:
			var halo_mesh := _make_torus(0.46 * lv_sc, 0.62 * lv_sc)
			var halo := MeshInstance3D.new()
			halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			halo.mesh = halo_mesh
			var hmat := StandardMaterial3D.new()
			hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			hmat.albedo_color = Color(1.0, 0.45, 0.92, 0.78 * a_mul) if lv == 6 else Color(0.88, 0.68, 1.0, 0.72 * a_mul)
			hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			halo.material_override = hmat
			grp.add_child(halo)
		add_child(grp)
		return grp

	var inst := MeshInstance3D.new()
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(col.r, col.g, col.b, col.a * a_mul)
	if a_mul < 0.99:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	inst.material_override = mat

	var is_upgradable_player_proj: bool = false
	var base_scale: Vector3 = Vector3.ONE * r

	if style == "jinx_tracer":
		is_upgradable_player_proj = true
		inst.mesh = _box_mesh
		base_scale = Vector3(2.35, 0.14, 0.22 if not bool(proj["evolved"]) else 0.38) * lv_sc
		inst.scale = base_scale
	elif style == "feather_shot":
		is_upgradable_player_proj = true
		inst.mesh = _prism_mesh
		base_scale = Vector3(1.45, 0.10, 0.48) * lv_sc
		inst.scale = base_scale
		inst.rotation.z = PI * 0.5
	elif style == "crossbow_bolt":
		is_upgradable_player_proj = true
		inst.mesh = _prism_mesh
		base_scale = Vector3(1.2, 0.16, 0.32) * lv_sc
		inst.scale = base_scale
	elif style == "jinx_rocket":
		is_upgradable_player_proj = true
		inst.mesh = _box_mesh
		base_scale = Vector3(2.6, 0.90, 0.90) * lv_sc
		inst.scale = base_scale
	elif style == "boomerang":
		is_upgradable_player_proj = true
		inst.mesh = _make_torus(r * 0.45 * lv_sc, r * lv_sc)
		base_scale = Vector3.ONE
		inst.scale = base_scale
	elif style == "phantom_slash":
		is_upgradable_player_proj = true
		inst.mesh = _prism_mesh
		base_scale = Vector3(0.55, 0.16, r * 1.9) * lv_sc
		inst.scale = base_scale
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.50, 0.86, 1.0, 0.85 * a_mul)
	elif style == "rpg_shell":
		is_upgradable_player_proj = true
		inst.mesh = _box_mesh
		base_scale = Vector3(1.9, 0.58, 0.58) * lv_sc
		inst.scale = base_scale
	elif style == "tesla_bolt":
		is_upgradable_player_proj = true
		inst.mesh = _box_mesh
		base_scale = Vector3(2.1, 0.18, 0.28) * lv_sc
		inst.scale = base_scale
	elif style == "boss_sword":
		# Aatrox Phase 2 Giant Sweeping Abyssal Greatsword!
		inst.mesh = _prism_mesh
		inst.scale = Vector3(4.2, 0.35, r * 1.9)
		inst.rotation.z = PI * 0.5
		mat.albedo_color = Color("#ff2a55")
	elif style == "stampede_boar":
		inst.mesh = _prism_mesh
		inst.scale = Vector3(2.8, 1.3, r * 1.8)
		mat.albedo_color = Color("#ff6b35")
	elif style == "uwu_laser":
		is_upgradable_player_proj = true
		inst.mesh = _box_mesh
		base_scale = Vector3(1.3, 0.20, 0.22) * lv_sc
		inst.scale = base_scale
	else:
		inst.mesh = _sphere_mesh
		inst.scale = Vector3.ONE * r

	if is_upgradable_player_proj and lv >= 3:
		var root := Node3D.new()
		root.add_child(inst)

		var core := MeshInstance3D.new()
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		core.mesh = inst.mesh
		core.scale = base_scale * 0.55
		core.rotation = inst.rotation
		var core_mat := StandardMaterial3D.new()
		core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		core_mat.albedo_color = Color(1.0, 1.0, 1.0, 0.94 * a_mul)
		core_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		core.material_override = core_mat
		root.add_child(core)

		if lv >= 5:
			var ring_rad: float = maxf(0.32, r * 0.72) * lv_sc
			var ring_m := _make_torus(ring_rad * 0.70, ring_rad)
			var ring_inst := MeshInstance3D.new()
			ring_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ring_inst.mesh = ring_m
			if style != "boomerang":
				ring_inst.rotation.z = PI * 0.5
			var rmat := StandardMaterial3D.new()
			rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			rmat.albedo_color = Color(1.0, 0.92, 0.45, 0.85 * a_mul) if lv == 6 else Color(col.r, col.g, col.b, 0.78 * a_mul)
			rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			ring_inst.material_override = rmat
			root.add_child(ring_inst)

		add_child(root)
		return root

	add_child(inst)
	return inst


func _sync_pickups(world: SimWorld) -> void:
	var active: Dictionary = {}
	for pk in world.pickups:
		var id: int = int(pk["id"])
		var kind: String = str(pk["kind"])
		active[id] = true
		var xz := Vector2(float(pk["x"]), float(pk["z"]))
		if _visual_quality < 2 and not _visible_world_xz(xz):
			if _pickup_nodes.has(id):
				(_pickup_nodes[id] as Sprite3D).hide()
			continue
		var height: float = float(PICKUP_HEIGHTS.get(kind, 0.4))
		if not _pickup_nodes.has(id):
			_pickup_nodes[id] = _sticker(self, kind, Vector3.ZERO, height)
		var icon: Sprite3D = _pickup_nodes[id]
		icon.show()
		# Stacked experience can be promoted in place while keeping its original ID.
		var texture: Texture2D = _sticker_texture(kind)
		if icon.texture != texture:
			icon.texture = texture
			icon.pixel_size = height / float(icon.texture.get_height())
		var age: float = float(pk["age"])
		var bob: float = sin(age * 4.1 + float(id)) * minf(height * 0.13, 0.105)
		var pop: float = maxf(0.0, 1.0 - age * 3.2)
		var bounce: float = sin(PI * pop) if pop > 0.0 else 0.0
		var base_y: float = 0.92 if kind == "access_card" else height * 0.56 + 0.08
		icon.position = Vector3(xz.x, base_y + bob + bounce * 0.50, xz.y)
		icon.scale = Vector3.ONE * (1.0 + 0.26 * bounce)

	for id in _pickup_nodes.keys():
		if not active.has(id):
			(_pickup_nodes[id] as Node3D).queue_free()
			_pickup_nodes.erase(id)


func _draw_tutorial_guide(tris: Array, objective: Dictionary, player: Dictionary, elapsed: float) -> void:
	if not bool(objective["has_target"]):
		return
	var target := Vector2(float(objective["target_x"]), float(objective["target_z"]))
	var position := Vector2(float(player["x"]), float(player["z"]))
	var radius: float = 1.3 + 0.22 * sin(elapsed * 5.0)
	var gold := Color(1.0, 0.79, 0.22, 0.84)
	_append_ring(tris, target.x, target.y, radius - 0.15, radius, 0.13, gold)
	if position.distance_to(target) <= 3.5:
		return
	var direction: Vector2 = position.direction_to(target)
	var shaft: Vector2 = position + direction * 2.0
	var tip: Vector2 = position + direction * 3.15
	_append_oriented_rect(tris, shaft.x, shaft.y, 2.2, 0.36, direction.angle(), 0.14, gold)
	for angle: float in [-0.65, 0.65]:
		var wing: Vector2 = direction.rotated(angle)
		var center: Vector2 = tip - wing * 0.62
		_append_oriented_rect(tris, center.x, center.y, 1.24, 0.36, wing.angle(), 0.15, gold)


# Fill one existing mesh with a few paper flakes; no per-flake scene nodes.
# Stable cell positions and the simulation clock keep them still while paused.
func _append_paper_flurry(tris: Array, elapsed: float) -> void:
	var origin := Vector2i(floori(_cam_focus.x / 7.0), floori(_cam_focus.y / 7.0))
	var tint := Color(ICING_COLOURS[_arena_style])
	for x in range(origin.x - 4, origin.x + 5):
		for z in range(origin.y - 3, origin.y + 3):
			if _visual_quality == 1 and (x + z) % 2 != 0:
				continue
			var phase: float = float(x * 143 + z * 237) * 0.719
			var t: float = fposmod(elapsed * 0.21 + phase, 1.0)
			var px: float = float(x) * 7.0 + sin(phase * 0.71) * 2.5 + t * 1.7
			var pz: float = float(z) * 7.0 + cos(phase * 0.34) * 2.5 + t * 0.45
			var sway: float = sin(phase + t * 9.0)
			var size: float = 0.14 + 0.08 * absf(sway)
			var col: Color = tint if (x + z) % 2 == 0 else Color("#ffe9b0")
			col.a = sin(PI * t) * 0.42
			_append_oriented_rect(tris, px + sway * 0.6, pz, size, size * 0.48, sway, 0.18 + (1.0 - t) * 2.3, col)


func _append_warning_mark(tris: Array, zx: float, zz: float, prog: float) -> void:
	# The exclamation is a second cue, independent of the red/green palette.
	var col := Color("#fff0bd")
	col.a = 0.60 + prog * 0.40
	_append_oriented_rect(tris, zx, zz - 0.24, 0.48, 1.0, 0.0, 0.074, Color("#99254f"))
	_append_oriented_rect(tris, zx, zz - 0.24, 0.27, 0.82, 0.0, 0.076, col)
	_append_oriented_rect(tris, zx, zz + 0.55, 0.49, 0.48, 0.0, 0.074, Color("#99254f"))
	_append_oriented_rect(tris, zx, zz + 0.55, 0.28, 0.28, 0.0, 0.076, col)


func _draw_ground_zones(world: SimWorld, local_player_id: String = "p1") -> void:
	_zones_im.clear_surfaces()
	var tris: Array = []
	var lines: Array = []
	if _visual_quality > 0 and not world.boss_arena_active:
		_append_paper_flurry(tris, world.elapsed_time)
	if world.tutorial_director != null:
		_draw_tutorial_guide(tris, world.get_active_objective(), world.get_player(local_player_id), world.elapsed_time)

	# 1. Boss Locked 20.5m Primordian Flame Ring & Interactive Yuumi Yarn-Ball!
	if world.boss_arena_active:
		var bax: float = world.boss_arena_x
		var baz: float = world.boss_arena_z
		var bar: float = world.boss_arena_radius
		_append_ring(tris, bax, baz, bar - 0.35, bar + 0.35, 0.06, Color(1.0, 0.12, 0.28, 0.88))
		_append_ring(tris, bax, baz, bar + 0.35, bar + 2.5, 0.03, Color(0.85, 0.05, 0.18, 0.32))
		# The solid danger ring remains full-size; only the flame wall detail varies.
		var flame_count: int = 8 if _visual_quality == 0 else 16
		for seg_k in range(flame_count):
			var sa_w: float = (float(seg_k) / float(flame_count)) * TAU + world.elapsed_time * 0.35
			_append_vertical_wall(tris, bax + cos(sa_w) * bar, baz + sin(sa_w) * bar, 4.2, 2.2, sa_w + PI * 0.5, Color(1.0, 0.16, 0.32, 0.42))

	if not world.active_yuumi_quest.is_empty() and str(world.active_yuumi_quest["kind"]) == "yarn_ball":
		var q: Dictionary = world.active_yuumi_quest
		var bx_y: float = float(q["ball_x"])
		var bz_y: float = float(q["ball_z"])
		var gx_y: float = float(q["goal_x"])
		var gz_y: float = float(q["goal_z"])
		var gr_y: float = float(q["goal_r"])
		_append_star8(tris, bx_y, bz_y, 1.35, 0.55, Color("#00f5d4"))
		_append_ring(tris, gx_y, gz_y, gr_y * 0.78, gr_y, 0.05, Color("#ffe066"))
		_append_sector(tris, gx_y, gz_y, gr_y * 0.78, 0.0, TAU, 0.03, Color(0.30, 0.95, 1.0, 0.28))
		lines.append(Vector3(bx_y, 0.35, bz_y)); lines.append(Color("#00f5d4"))
		lines.append(Vector3(gx_y, 0.35, gz_y)); lines.append(Color("#ffe066"))

	# 1b. Co-op 3.2m Downed Teammate Rescue Circle + Xayah Feather Threads + Yasuo Wind Wall!
	for p in world.players:
		var px: float = float(p["x"])
		var pz: float = float(p["z"])
		if bool(p["dead"]):
			if world.players.size() > 1:
				var r_prog: float = clampf(float(p["revive_progress"]), 0.0, 1.0)
				var pulse_a: float = 0.65 + 0.28 * sin(world.elapsed_time * 6.0)
				_append_ring(tris, px, pz, 2.95, 3.22, 0.045, Color(0.22, 0.96, 0.68, pulse_a))
				_append_star8(tris, px, pz, 1.35, 0.04, Color(1.0, 0.80, 0.22, 0.65))
				if r_prog > 0.01:
					_append_sector(tris, px, pz, 3.05 * r_prog, 0.0, TAU, 0.042, Color(0.22, 0.98, 0.68, 0.45))
				_append_vertical_wall(tris, px, pz, 0.45, 3.6, world.elapsed_time * 2.0, Color(0.22, 0.96, 0.68, 0.42))
			continue
		if world.players.size() > 1:
			var ring_col: Color = Color(0.30, 0.93, 0.92, 0.42) if str(p["id"]) == local_player_id else Color(0.22, 0.95, 0.68, 0.35)
			_append_ring(tris, px, pz, 0.82, 0.98, 0.025, ring_col)
		if str(p["champion_id"]) == "xayah":
			for f in world.feathers:
				if f["owner_id"] == p["id"]:
					lines.append(Vector3(px, 0.12, pz)); lines.append(Color(0.78, 0.49, 1.0, 0.25))
					lines.append(Vector3(float(f["x"]), 0.12, float(f["z"]))); lines.append(Color(0.78, 0.49, 1.0, 0.55))
		if float(p["windwall_timer"]) > 0.0:
			var wa: float = float(p["windwall_angle"])
			var wx: float = px + cos(wa) * 2.6
			var wz: float = pz + sin(wa) * 2.6
			_append_vertical_wall(tris, wx, wz, 5.2, 2.5, wa + PI * 0.5, Color(0.35, 0.88, 1.0, 0.52))
		for w_s in p["weapons"]:
			if str(w_s["id"]) == "cyclonic_slicers" and bool(w_s.get("slicers_visible", true)):
				var s_evo: bool = bool(w_s["evolved"])
				var s_lv: int = 6 if s_evo else int(w_s["level"])
				if s_lv >= 3:
					var p_amul: float = _ally_alpha_mul(str(p["id"]), local_player_id)
					var s_r: float = (3.6 if s_evo else 2.7) * float(p["stats"]["area_mul"])
					var s_col: Color = Color("#3bf0ff") if s_lv >= 6 else (Color("#ffe066") if s_lv == 5 else Color("#38f2af"))
					_append_ring(tris, px, pz, maxf(0.1, s_r - 0.16), s_r + 0.16, 0.05, Color(s_col.r, s_col.g, s_col.b, 0.36 * p_amul))
					if s_lv >= 5:
						_append_ring(tris, px, pz, maxf(0.1, s_r * 0.82 - 0.10), s_r * 0.82 + 0.10, 0.052, Color(1.0, 1.0, 1.0, 0.28 * p_amul))
						var oa_s: float = float(w_s["orbit_angle"])
						for q_k in range(4):
							var qa: float = oa_s + float(q_k) * PI * 0.5
							var qx: float = px + cos(qa) * s_r
							var qz: float = pz + sin(qa) * s_r
							_append_oriented_rect(tris, qx, qz, 1.15, 0.18, qa, 0.07, Color(s_col.r, s_col.g, s_col.b, 0.62 * p_amul))
							_append_oriented_rect(tris, qx, qz, 1.15, 0.18, qa + PI * 0.5, 0.072, Color(1.0, 1.0, 1.0, 0.58 * p_amul))
				break

	var tether_targets: Dictionary = {}
	for enemy in world.enemies:
		tether_targets[int(enemy["id"])] = enemy
	for enemy in world.enemies:
		var point := Vector2(float(enemy["x"]), float(enemy["z"]))
		var radius: float = float(enemy["radius"])
		if int(enemy.get("stolen_credits", 0)) > 0:
			var flash: float = 0.63 + sin(world.elapsed_time * 11.0) * 0.28
			_append_ring(tris, point.x, point.y, radius * 1.45, radius * 1.72, 0.075, Color(1.0, 0.82, 0.17, flash))
			_append_star8(tris, point.x, point.y, 0.46, 2.3, Color(1.0, 0.87, 0.33, flash))
		if float(enemy.get("enforcer_shield_timer", 0.0)) > 0.0:
			_append_ring(tris, point.x, point.y, radius * 1.18, radius * 1.47, 0.095, Color("#61e7ff"))
			for i in range(6):
				var angle: float = float(i) * TAU / 6.0
				var side: Vector2 = point + Vector2.from_angle(angle) * radius * 1.25
				_append_vertical_wall(tris, side.x, side.y, radius * 1.45, 2.95, angle + PI * 0.5, Color(0.25, 0.76, 1.0, 0.24))
		var target_id: int = int(enemy.get("tether_target_id", 0))
		if tether_targets.has(target_id):
			var target: Dictionary = tether_targets[target_id]
			var endpoint := Vector2(float(target["x"]), float(target["z"]))
			var center: Vector2 = point.lerp(endpoint, 0.5)
			var delta: Vector2 = endpoint - point
			var tint := Color("#38f2af")
			_append_vertical_wall(tris, center.x, center.y, delta.length(), 0.17, delta.angle(), Color(tint, 0.68))
			_append_oriented_rect(tris, center.x, center.y, delta.length(), 0.18, delta.angle(), 0.11, tint)
			_append_ring(tris, endpoint.x, endpoint.y, 0.38, 0.56, 0.07, Color(tint, 0.62))

	# 2. Jinx E Electric Trap Fence lines
	var jinx_traps: Array[Dictionary] = []
	for z in world.zones:
		var kind: String = str(z["kind"])
		var zx: float = float(z["x"])
		var zz: float = float(z["z"])
		var col: Color = z["color"]
		var prog: float = clampf(float(z["progress"]), 0.0, 1.0)
		var z_lv: int = int(z.get("level", 6 if bool(z.get("evolved", false)) else 1))
		var z_amul: float = _ally_alpha_mul(str(z.get("owner_id", "")), local_player_id)
		if world.map_id == "lab" or kind in ["boss_circle", "boss_line", "boss_cone", "stampede_lane", "sword_wall_lane", "hopper_leap", "mortar_shell"]:
			_append_zone_outline(tris, z, kind, Vector2(zx, zz))

		if kind == "acid_puddle" or kind == "mortar_shell":
			var radius: float = float(z["radius"])
			_append_sector(tris, zx, zz, radius, 0.0, TAU, 0.04, Color(col, 0.28))
			_append_ring(tris, zx, zz, radius * 0.88, radius, 0.052, Color(col, 0.70))
			if kind == "mortar_shell":
				_append_sector(tris, zx, zz, maxf(0.15, radius * prog), 0.0, TAU, 0.059, Color(col, 0.51))
				_append_warning_mark(tris, zx, zz, prog)
			continue

		if kind in ["boss_circle", "hopper_leap"]:
			var radius: float = float(z["radius"])
			_append_sector(tris, zx, zz, radius, 0.0, TAU, 0.032, Color(col, 0.20))
			_append_sector(tris, zx, zz, maxf(0.05, radius * prog), 0.0, TAU, 0.04, Color(col, 0.56))
			_append_ring(tris, zx, zz, maxf(0.05, radius - 0.22), radius, 0.05, Color(col, 0.95))
			_append_warning_mark(tris, zx, zz, prog)
			continue

		if kind == "healing_beacon":
			var ready: bool = prog >= 1.0
			var symbol := Color("#bdffe0") if ready else Color(0.63, 0.82, 0.76, 0.42)
			_append_oriented_rect(tris, zx, zz, 1.76, 0.51, 0.0, 0.073, symbol)
			_append_oriented_rect(tris, zx, zz, 0.51, 1.76, 0.0, 0.074, symbol)

		if kind in ["auto_turret", "vip_gamble_slot", "gene_pod", "jump_pad"]:
			var radius: float = float(z["radius"])
			var power: float = 0.68 + 0.20 * sin(world.elapsed_time * 4.0)
			_append_ring(tris, zx, zz, radius - 0.16, radius, 0.035, Color(col, power))
			_append_ring(tris, zx, zz, radius * 0.59, radius * 0.66, 0.045, Color(col, 0.55))
			if prog > 0.0:
				_append_sector(tris, zx, zz, radius * 0.79, 0.0, TAU * prog, 0.04, Color(col, 0.33))
			continue

		if kind == "jinx_trap":
			jinx_traps.append(z)
			_append_ring(tris, zx, zz, 0.5, 0.9, 0.05, Color(1.0, 0.31, 0.85, 0.92 * z_amul))
			continue

		if kind == "leona_solar":
			var r: float = float(z["radius"])
			_append_star8(tris, zx, zz, r, 0.04, Color(1.0, 0.78, 0.25, 0.42 * z_amul))
			if prog >= 1.0:
				# Towering 24m Vertical Celestial Sun Pillar!
				var beam_alpha: float = clampf(float(z["timer"]) / 3.6, 0.15, 0.72) * z_amul
				_append_vertical_wall(tris, zx, zz, r * 1.1, 22.0, 0.0, Color(1.0, 0.88, 0.35, beam_alpha * 0.55))
				_append_vertical_wall(tris, zx, zz, r * 1.1, 22.0, PI * 0.5, Color(1.0, 0.95, 0.65, beam_alpha * 0.55))
			else:
				_append_sector(tris, zx, zz, r * prog, 0.0, TAU, 0.035, Color(1.0, 0.85, 0.30, 0.38 * z_amul))
			continue

		if kind == "cursed_shrine":
			var r: float = float(z["radius"])
			_append_ring(tris, zx, zz, r - 0.14, r, 0.04, Color(1.0, 0.24, 0.40, 0.56))
			if prog > 0.02:
				_append_sector(tris, zx, zz, r * prog, 0.0, TAU, 0.045, Color(1.0, 0.15, 0.28, 0.38))
			continue

		if kind == "gamble_slot":
			var r: float = float(z["radius"])
			var avail: bool = float(z["timer"]) <= 0.0
			_append_ring(tris, zx, zz, r - 0.14, r, 0.04, Color(1.0, 0.85, 0.28, 0.58 if avail else 0.18))
			if prog > 0.02:
				_append_sector(tris, zx, zz, r * prog, 0.0, TAU, 0.045, Color(1.0, 0.9, 0.3, 0.40))
			continue

		if kind == "map_device":
			var r: float = float(z["radius"])
			var ready: bool = prog >= 1.0 or float(z["timer"]) > 0.0
			_append_ring(tris, zx, zz, r - 0.25, r, 0.04, Color(col.r, col.g, col.b, 0.85 if ready else 0.22))
			if float(z["timer"]) > 0.0:
				var b_ang: float = float(z["angle"])
				_append_oriented_rect(tris, zx + cos(b_ang) * 13.0, zz + sin(b_ang) * 13.0, 26.0, 2.2, b_ang, 0.15, Color(0.30, 0.95, 1.0, 0.82))
				_append_oriented_rect(tris, zx + cos(b_ang) * 13.0, zz + sin(b_ang) * 13.0, 26.0, 0.8, b_ang, 0.18, Color(1.0, 1.0, 1.0, 0.95))
		elif kind == "train_track":
			var length: float = float(z["length"])
			var width: float = float(z["width"])
			var angle: float = float(z["angle"])
			_append_oriented_rect(tris, zx, zz, length, width, angle, 0.03, Color(col.r, col.g, col.b, 0.22 * z_amul))
			_append_oriented_rect(tris, zx, zz, length, maxf(0.08, width * prog), angle, 0.036, Color(col.r, col.g, col.b, 0.56 * z_amul))
			var perp_x: float = -sin(angle)
			var perp_z: float = cos(angle)
			var rail_off: float = width * 0.42
			var rail_col := Color(0.30, 0.94, 1.0, 0.86 * z_amul) if z_lv >= 5 else Color(0.76, 0.56, 1.0, 0.80 * z_amul)
			_append_oriented_rect(tris, zx + perp_x * rail_off, zz + perp_z * rail_off, length, 0.16, angle, 0.044, rail_col)
			_append_oriented_rect(tris, zx - perp_x * rail_off, zz - perp_z * rail_off, length, 0.16, angle, 0.044, rail_col)
			var tie_count: int = 15
			var fwd_x: float = cos(angle)
			var fwd_z: float = sin(angle)
			for tk in range(tie_count):
				var off_d: float = (float(tk) / float(tie_count - 1) - 0.5) * (length * 0.92)
				_append_oriented_rect(tris, zx + fwd_x * off_d, zz + fwd_z * off_d, 0.24, width * 0.92, angle, 0.040, Color(0.88, 0.72, 1.0, 0.52 * z_amul))
		elif kind == "boss_line" or kind == "stampede_lane" or kind == "sword_wall_lane":
			var length: float = float(z["length"])
			var width: float = float(z["width"])
			var angle: float = float(z["angle"])
			_append_oriented_rect(tris, zx, zz, length, width, angle, 0.03, Color(col.r, col.g, col.b, 0.22))
			_append_oriented_rect(tris, zx, zz, length, maxf(0.08, width * prog), angle, 0.036, Color(col.r, col.g, col.b, 0.60))
			# A crisp double rail is visible before the telegraph fills out.
			var edge: Vector2 = Vector2.from_angle(angle).orthogonal() * maxf(0.05, width * 0.5 - 0.11)
			for sign_x in [-1.0, 1.0]:
				var side: Vector2 = Vector2(zx, zz) + edge * sign_x
				_append_oriented_rect(tris, side.x, side.y, length, 0.14, angle, 0.061, Color(col, 0.94))
		elif kind == "boss_cone":
			var r: float = float(z["radius"])
			var angle: float = float(z["angle"])
			var arc: float = float(z["arc"])
			_append_sector(tris, zx, zz, r, angle, arc, 0.03, Color(col.r, col.g, col.b, 0.24))
			_append_sector(tris, zx, zz, maxf(0.2, r * prog), angle, arc, 0.036, Color(col.r, col.g, col.b, 0.58))
		elif kind == "radiant_aura":
			var r: float = float(z["radius"])
			_append_ring(tris, zx, zz, r * 0.90, r, 0.025, Color(col.r, col.g, col.b, 0.48 * z_amul))
			if z_lv >= 3:
				var rot1: float = world.elapsed_time * 1.15
				_append_oriented_rect(tris, zx, zz, r * 1.12, r * 1.12, rot1, 0.026, Color(col.r, col.g, col.b, 0.16 * z_amul))
				_append_oriented_rect(tris, zx, zz, r * 1.12, r * 1.12, rot1 + PI * 0.25, 0.027, Color(col.r, col.g, col.b, 0.22 * z_amul))
			if z_lv >= 5:
				_append_ring(tris, zx, zz, r * 0.60, r * 0.68, 0.029, Color(1.0, 0.95, 0.62, 0.44 * z_amul))
				var rot2: float = -world.elapsed_time * 1.65
				_append_oriented_rect(tris, zx, zz, r * 0.88, r * 0.88, rot2, 0.030, Color(1.0, 0.98, 0.78, 0.24 * z_amul))
				_append_oriented_rect(tris, zx, zz, r * 0.88, r * 0.88, rot2 + PI * 0.25, 0.031, Color(1.0, 0.98, 0.78, 0.28 * z_amul))
		elif kind == "poison_pool":
			var r: float = float(z["radius"])
			_append_sector(tris, zx, zz, r, 0.0, TAU, 0.026, Color(1.0, 0.25, 0.42, 0.30 * z_amul))
			if z_lv >= 3:
				var boil_r: float = r * (0.52 + 0.08 * sin(world.elapsed_time * 7.5 + zx))
				_append_ring(tris, zx, zz, boil_r * 0.76, boil_r, 0.032, Color(1.0, 0.42, 0.62, 0.52 * z_amul))
			if z_lv >= 5:
				for fk in range(5):
					var fa: float = (float(fk) / 5.0) * TAU + world.elapsed_time * 0.9
					var fx_p: float = zx + cos(fa) * r * 0.76
					var fz_p: float = zz + sin(fa) * r * 0.76
					var fh: float = 0.75 + 0.45 * sin(world.elapsed_time * 6.5 + float(fk) * 1.3)
					_append_vertical_wall(tris, fx_p, fz_p, 0.58, fh, fa + PI * 0.5, Color(1.0, 0.28, 0.52, 0.50 * z_amul))
		elif kind == "fire_pool":
			var r: float = float(z["radius"])
			_append_sector(tris, zx, zz, r, 0.0, TAU, 0.028, Color(1.0, 0.42, 0.14, 0.34 * z_amul))
			_append_ring(tris, zx, zz, r * 0.82, r, 0.032, Color(1.0, 0.78, 0.22, 0.55 * z_amul))
			if z_lv >= 3:
				var boil_r: float = r * (0.50 + 0.08 * sin(world.elapsed_time * 8.0 + zz))
				_append_ring(tris, zx, zz, boil_r * 0.74, boil_r, 0.036, Color(1.0, 0.92, 0.45, 0.58 * z_amul))
			if z_lv >= 5:
				for fk in range(5):
					var fa: float = (float(fk) / 5.0) * TAU + world.elapsed_time * 1.1
					var fx_p: float = zx + cos(fa) * r * 0.78
					var fz_p: float = zz + sin(fa) * r * 0.78
					var fh: float = 0.85 + 0.55 * sin(world.elapsed_time * 7.2 + float(fk) * 1.35)
					_append_vertical_wall(tris, fx_p, fz_p, 0.55, fh, fa + PI * 0.5, Color(1.0, 0.62, 0.16, 0.58 * z_amul))
		elif kind == "annihilator_beam":
			var r: float = float(z["radius"])
			_append_ring(tris, zx, zz, maxf(0.1, r - 0.22), r, 0.032, Color(col.r, col.g, col.b, 0.74 * z_amul))
			if prog > 0.02:
				_append_sector(tris, zx, zz, r * prog, 0.0, TAU, 0.028, Color(col.r, col.g, col.b, 0.28 * z_amul))
			if z_lv >= 3:
				_append_oriented_rect(tris, zx, zz, r * 2.1, 0.14, 0.0, 0.038, Color(1.0, 0.65, 0.72, 0.65 * z_amul))
				_append_oriented_rect(tris, zx, zz, r * 2.1, 0.14, PI * 0.5, 0.038, Color(1.0, 0.65, 0.72, 0.65 * z_amul))
			if z_lv >= 5:
				var lock_rot: float = world.elapsed_time * 2.4
				_append_oriented_rect(tris, zx, zz, r * 1.15, r * 1.15, lock_rot, 0.040, Color(1.0, 0.35, 0.55, 0.26 * z_amul))
				_append_oriented_rect(tris, zx, zz, r * 1.15, r * 1.15, lock_rot + PI * 0.25, 0.041, Color(1.0, 0.78, 0.82, 0.34 * z_amul))
				_append_vertical_wall(tris, zx, zz, 0.26, 16.0, 0.0, Color(1.0, 0.48, 0.62, 0.45 * z_amul))
				_append_vertical_wall(tris, zx, zz, 0.26, 16.0, PI * 0.5, Color(1.0, 0.92, 0.95, 0.45 * z_amul))
		else:
			var r: float = float(z["radius"])
			var ready_alpha: float = (0.68 if (kind != "healing_beacon" or prog >= 1.0) else 0.18) * z_amul
			_append_ring(tris, zx, zz, maxf(0.1, r - 0.20), r, 0.03, Color(col.r, col.g, col.b, ready_alpha))
			if prog > 0.02:
				_append_sector(tris, zx, zz, r * prog, 0.0, TAU, 0.028, Color(col.r, col.g, col.b, 0.28 * z_amul))

	for idx in range(jinx_traps.size() - 1):
		var t0: Dictionary = jinx_traps[idx]
		var t1: Dictionary = jinx_traps[idx + 1]
		if t0.get("group_id", -1) == t1.get("group_id", -2):
			lines.append(Vector3(float(t0["x"]), 0.45, float(t0["z"]))); lines.append(Color("#3bf0ff"))
			lines.append(Vector3(float(t1["x"]), 0.45, float(t1["z"]))); lines.append(Color("#ff4fd8"))

	if tris.size() >= 6:
		_zones_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		var idx: int = 0
		while idx < tris.size():
			_zones_im.surface_set_color(tris[idx + 1])
			_zones_im.surface_add_vertex(tris[idx])
			idx += 2
		_zones_im.surface_end()

	if lines.size() >= 4:
		_zones_im.surface_begin(Mesh.PRIMITIVE_LINES)
		var l_idx: int = 0
		while l_idx < lines.size():
			_zones_im.surface_set_color(lines[l_idx + 1])
			_zones_im.surface_add_vertex(lines[l_idx])
			l_idx += 2
		_zones_im.surface_end()


func _draw_transient_fx(world: SimWorld, local_player_id: String, dt: float) -> void:
	_fx_im.clear_surfaces()
	if _transient_fx.is_empty() and _proj_trails.is_empty():
		return

	var tris: Array = []
	var lines: Array = []

	# 0. 3D Projectile Ribbon Trails (Lv.1 short -> Lv.6 rainbow/bright-core ribbon!)
	for tr_d in _proj_trails.values():
		var pts: Array[Vector3] = tr_d["pts"]
		if pts.size() < 2:
			continue
		var tr_col: Color = tr_d["color"]
		var tr_lv: int = int(tr_d["level"])
		var tr_r: float = float(tr_d["radius"])
		var tr_amul: float = _ally_alpha_mul(str(tr_d["owner_id"]), local_player_id)
		var base_w: float = clampf(tr_r * (1.05 + float(tr_lv) * 0.12), 0.20, 1.45)
		var seg_count: int = pts.size() - 1
		for s_i in range(seg_count):
			var pa: Vector3 = pts[s_i]
			var pb: Vector3 = pts[s_i + 1]
			var seg_len: float = SimWorld.hypot_xz(pb.x - pa.x, pb.z - pa.z)
			if seg_len < 0.02:
				continue
			var frac: float = 1.0 - (float(s_i) / float(seg_count))
			var seg_w: float = base_w * (0.28 + 0.72 * frac)
			var seg_a: float = 0.62 * frac * tr_amul
			var seg_ang: float = atan2(pb.z - pa.z, pb.x - pa.x)
			var mid_x: float = (pa.x + pb.x) * 0.5
			var mid_z: float = (pa.z + pb.z) * 0.5
			var mid_y: float = (pa.y + pb.y) * 0.5
			_append_oriented_rect(tris, mid_x, mid_z, seg_len * 1.08, seg_w, seg_ang, mid_y, Color(tr_col.r, tr_col.g, tr_col.b, seg_a))
			if tr_lv >= (5 if _visual_quality == 0 else 3):
				_append_oriented_rect(tris, mid_x, mid_z, seg_len * 1.05, seg_w * 0.36, seg_ang, mid_y + 0.02, Color(1.0, 1.0, 1.0, minf(0.95, seg_a * 1.18)))

	for i in range(_transient_fx.size() - 1, -1, -1):
		var fx: Dictionary = _transient_fx[i]
		fx["age"] = float(fx["age"]) + dt
		var dur: float = maxf(0.05, float(fx["duration"]))
		var t: float = clampf(float(fx["age"]) / dur, 0.0, 1.0)
		var lv: int = int(fx.get("level", 6 if bool(fx.get("evolved", false)) else 1))
		var a_mul: float = _ally_alpha_mul(str(fx.get("owner_id", "")), local_player_id)
		var alpha: float = (1.0 - t) * 0.92 * a_mul

		match str(fx["type"]):
			"yasuo_thrust":
				# Narrow piercing katana lance evolving Lv.1 -> Lv.6!
				var a: float = float(fx["angle"])
				var l: float = float(fx["length"])
				var sx_y: float = float(fx["x"])
				var sz_y: float = float(fx["z"])
				var cx: float = sx_y + cos(a) * (l * 0.5)
				var cz: float = sz_y + sin(a) * (l * 0.5)
				var blade_w: float = (1.05 if lv >= 6 else 0.72) * (1.0 - t * 0.5)
				var blade_col := Color(1.0, 0.88, 0.35, alpha * 0.72) if lv >= 6 else Color(0.35, 0.85, 1.0, alpha * 0.65)
				_append_oriented_rect(tris, cx, cz, l, blade_w, a, 0.75, blade_col)
				if lv >= 6:
					_append_oriented_rect(tris, cx, cz, l * 1.04, 0.58 * (1.0 - t * 0.45), a, 0.77, Color(0.28, 0.94, 1.0, alpha * 0.82))
				_append_oriented_rect(tris, cx, cz, l * 1.05, 0.28 if lv >= 6 else 0.24, a, 0.79, Color(1.0, 1.0, 1.0, alpha))
				if lv >= 3:
					var tip_x: float = sx_y + cos(a) * l
					var tip_z: float = sz_y + sin(a) * l
					_append_star8(tris, tip_x, tip_z, 0.95 * (1.0 - t * 0.4), 0.80, Color(0.82, 0.98, 1.0, alpha))
					var wing_l: float = l * 0.42
					var wx_b: float = sx_y + cos(a) * (l * 0.38)
					var wz_b: float = sz_y + sin(a) * (l * 0.38)
					_append_oriented_rect(tris, wx_b, wz_b, wing_l, 0.24 * (1.0 - t * 0.5), a + 0.40, 0.72, Color(0.38, 0.90, 1.0, alpha * 0.68))
					_append_oriented_rect(tris, wx_b, wz_b, wing_l, 0.24 * (1.0 - t * 0.5), a - 0.40, 0.72, Color(0.38, 0.90, 1.0, alpha * 0.68))
				if lv >= 5:
					for rk in range(3):
						var rf: float = 0.28 + float(rk) * 0.26
						var rx_w: float = sx_y + cos(a) * (l * rf)
						var rz_w: float = sz_y + sin(a) * (l * rf)
						_append_oriented_rect(tris, rx_w, rz_w, 0.22, (1.45 - float(rk) * 0.20) * (1.0 - t * 0.4), a, 0.76, Color(0.92, 0.98, 1.0, alpha * 0.75))
				if lv >= 6:
					var wx_b2: float = sx_y + cos(a) * (l * 0.62)
					var wz_b2: float = sz_y + sin(a) * (l * 0.62)
					_append_oriented_rect(tris, wx_b2, wz_b2, l * 0.36, 0.26 * (1.0 - t * 0.5), a + 0.48, 0.74, Color(1.0, 0.86, 0.35, alpha * 0.74))
					_append_oriented_rect(tris, wx_b2, wz_b2, l * 0.36, 0.26 * (1.0 - t * 0.5), a - 0.48, 0.74, Color(1.0, 0.86, 0.35, alpha * 0.74))
					_append_oriented_rect(tris, cx, cz, l * 1.08, 0.32 * (1.0 - t), a, 0.06, Color(0.35, 0.95, 1.0, alpha * 0.65))

			"yasuo_dash_streak":
				var p0 := Vector3(float(fx["x0"]), 0.8, float(fx["z0"]))
				var p1 := Vector3(float(fx["x1"]), 0.8, float(fx["z1"]))
				var ang: float = atan2(p1.z - p0.z, p1.x - p0.x)
				var dist: float = p0.distance_to(p1)
				_append_oriented_rect(tris, (p0.x + p1.x) * 0.5, (p0.z + p1.z) * 0.5, dist, 0.9 * (1.0 - t), ang, 0.65, Color(0.22, 0.78, 1.0, alpha * 0.7))

			"yasuo_omni_slash":
				# 6 criss-crossing anime katana slash beams!
				var cx: float = float(fx["x"])
				var cz: float = float(fx["z"])
				var r: float = float(fx["radius"])
				for k in range(6):
					var sa: float = float(k) * 0.52 + t * 0.4
					_append_oriented_rect(tris, cx, cz, r * 2.0, 0.28 * (1.0 - t * 0.6), sa, 1.1 + float(k % 3) * 0.4, Color(0.82, 0.96, 1.0, alpha))

			"briar_claws":
				# Lv.1-2: 3 crimson claws; Lv.3-4: 5 twin-layer jagged fan claws; Lv.5: blood wave arc; Lv.6: Giant X guillotine + blood star!
				var bx: float = float(fx["x"])
				var bz: float = float(fx["z"])
				var ba: float = float(fx["angle"])
				var br: float = float(fx["radius"])
				var fwd_x: float = bx + cos(ba) * (br * 0.55)
				var fwd_z: float = bz + sin(ba) * (br * 0.55)
				if lv >= 6 or bool(fx.get("evolved", false)):
					_append_oriented_rect(tris, fwd_x, fwd_z, br * 1.75, 0.86 * (1.0 - t * 0.35), ba + 0.68, 0.84, Color(0.32, 0.02, 0.08, alpha * 0.92))
					_append_oriented_rect(tris, fwd_x, fwd_z, br * 1.75, 0.86 * (1.0 - t * 0.35), ba - 0.68, 0.86, Color(0.32, 0.02, 0.08, alpha * 0.92))
					_append_oriented_rect(tris, fwd_x, fwd_z, br * 1.65, 0.48 * (1.0 - t * 0.4), ba + 0.68, 0.88, Color(1.0, 0.12, 0.28, alpha))
					_append_oriented_rect(tris, fwd_x, fwd_z, br * 1.65, 0.48 * (1.0 - t * 0.4), ba - 0.68, 0.90, Color(1.0, 0.12, 0.28, alpha))
					_append_oriented_rect(tris, fwd_x, fwd_z, br * 1.55, 0.16 * (1.0 - t * 0.4), ba + 0.68, 0.92, Color(1.0, 0.82, 0.86, alpha))
					_append_oriented_rect(tris, fwd_x, fwd_z, br * 1.55, 0.16 * (1.0 - t * 0.4), ba - 0.68, 0.93, Color(1.0, 0.82, 0.86, alpha))
					_append_star8(tris, fwd_x, fwd_z, br * (0.45 + 0.45 * t), 0.08, Color(0.95, 0.08, 0.24, alpha * 0.72))
					_append_ring(tris, fwd_x, fwd_z, br * (0.35 + 0.55 * t) * 0.82, br * (0.35 + 0.55 * t), 0.09, Color(1.0, 0.18, 0.34, alpha * 0.80))
				elif lv >= 3:
					var perp_x: float = -sin(ba)
					var perp_z: float = cos(ba)
					for c_i in [-2, -1, 0, 1, 2]:
						var ox: float = fwd_x + perp_x * float(c_i) * 0.62
						var oz: float = fwd_z + perp_z * float(c_i) * 0.62
						var fan_a: float = ba + float(c_i) * 0.14 + 0.18
						var c_len: float = br * (1.22 - absf(float(c_i)) * 0.08)
						_append_oriented_rect(tris, ox, oz, c_len * 1.06, 0.46 * (1.0 - t * 0.35), fan_a, 0.80, Color(0.28, 0.02, 0.08, alpha * 0.88))
						_append_oriented_rect(tris, ox, oz, c_len, 0.24 * (1.0 - t * 0.4), fan_a, 0.84, Color(1.0, 0.16, 0.34, alpha))
					if lv >= 5:
						_append_sector(tris, bx, bz, br * (0.85 + 0.20 * t), ba, PI * 0.88, 0.76, Color(1.0, 0.10, 0.26, alpha * 0.45))
				else:
					var perp_x: float = -sin(ba)
					var perp_z: float = cos(ba)
					for c_i in [-1, 0, 1]:
						var ox: float = fwd_x + perp_x * float(c_i) * 0.85
						var oz: float = fwd_z + perp_z * float(c_i) * 0.85
						_append_oriented_rect(tris, ox, oz, br * 1.15, 0.30 * (1.0 - t * 0.4), ba + 0.25, 0.82, Color(1.0, 0.15, 0.32, alpha))

			"blood_orb":
				# Homing crimson blood droplet arcing back into Briar!
				var owner_b: Dictionary = world.get_player(str(fx["player_id"]))
				var x: float = lerpf(float(fx["x0"]), float(owner_b["x"]), t)
				var z: float = lerpf(float(fx["z0"]), float(owner_b["z"]), t)
				var arc_y: float = 0.8 + sin(t * PI) * 1.8
				_append_oriented_rect(tris, x, z, 0.42, 0.42, t * 6.0, arc_y, Color(1.0, 0.10, 0.25, 0.95 * a_mul))

			"briar_scream_cone":
				# Multi-wave jagged sonic scream chevrons!
				var sx: float = float(fx["x"])
				var sz: float = float(fx["z"])
				var sa: float = float(fx["angle"])
				var sr: float = float(fx["radius"])
				for w_i in range(3):
					var d_wave: float = sr * clampf(t * 0.8 + float(w_i) * 0.28, 0.1, 1.0)
					var wx: float = sx + cos(sa) * d_wave
					var wz: float = sz + sin(sa) * d_wave
					_append_oriented_rect(tris, wx, wz, d_wave * 0.9, 0.26, sa + PI * 0.36, 0.7, Color(1.0, 0.18, 0.35, alpha))
					_append_oriented_rect(tris, wx, wz, d_wave * 0.9, 0.26, sa - PI * 0.36, 0.7, Color(1.0, 0.18, 0.35, alpha))

			"xayah_recall_beam":
				# Razor laser recall / fire-bow arc streak with custom color & level width!
				var x0: float = float(fx["x0"])
				var z0: float = float(fx["z0"])
				var x1: float = float(fx["x1"])
				var z1: float = float(fx["z1"])
				var mx: float = (x0 + x1) * 0.5
				var mz: float = (z0 + z1) * 0.5
				var d_len: float = SimWorld.hypot_xz(x1 - x0, z1 - z0)
				var ba: float = atan2(z1 - z0, x1 - x0)
				var bcol: Color = fx.get("color", Color(0.85, 0.40, 1.0))
				var out_w: float = (0.36 + float(lv) * 0.06) * (1.0 - t)
				var in_w: float = (0.12 + float(lv) * 0.03) * (1.0 - t)
				_append_oriented_rect(tris, mx, mz, d_len, out_w, ba, 0.65, Color(bcol.r, bcol.g, bcol.b, alpha * 0.82))
				_append_oriented_rect(tris, mx, mz, d_len, in_w, ba, 0.68, Color(1.0, 1.0, 1.0, alpha))

			"xayah_wings":
				var xp: Dictionary = world.get_player(str(fx["player_id"]))
				var wx: float = float(xp["x"])
				var wz: float = float(xp["z"])
				var wy: float = 1.3 + float(xp["y"])
				_append_vertical_wall(tris, wx - 1.3, wz - 0.4, 2.4, 1.6, 0.45, Color(0.82, 0.38, 1.0, alpha * 0.75))
				_append_vertical_wall(tris, wx + 1.3, wz - 0.4, 2.4, 1.6, -0.45, Color(0.82, 0.38, 1.0, alpha * 0.75))
				lines.append(Vector3(wx, wy, wz)); lines.append(Color(1.0, 1.0, 1.0, alpha))
				lines.append(Vector3(wx, wy + 0.5, wz)); lines.append(Color(0.78, 0.49, 1.0, alpha))

			"jinx_muzzle":
				var jx: float = float(fx["x"])
				var jz: float = float(fx["z"])
				var jc: Color = fx["color"]
				var m_r: float = (0.78 + float(lv) * 0.14) * (1.0 - t * 0.5)
				_append_star8(tris, jx, jz, m_r, 0.78, Color(jc.r, jc.g, jc.b, alpha))
				if lv >= 4:
					_append_star8(tris, jx, jz, m_r * 0.56, 0.81, Color(1.0, 1.0, 1.0, alpha))

			"jinx_graffiti_star":
				# Neon Pink + Cyan 8-point cross graffiti burst!
				var gx: float = float(fx["x"])
				var gz: float = float(fx["z"])
				var gr: float = float(fx["radius"]) * (0.35 + 0.65 * t)
				_append_oriented_rect(tris, gx, gz, gr * 2.1, 0.55 * (1.0 - t), 0.35, 0.18, Color(1.0, 0.31, 0.85, alpha))
				_append_oriented_rect(tris, gx, gz, gr * 2.1, 0.55 * (1.0 - t), 0.35 + PI * 0.5, 0.20, Color(0.23, 0.94, 1.0, alpha))

			"riven_cleave":
				# Lv.1-2: vertical arc + 4 cracks; Lv.3-4: dual rings + 6 cracks; Lv.5: 3 emerald rune pillars; Lv.6: gold-orange + emerald crater + 8 lava cracks + giant sword wall!
				var rx: float = float(fx["x"])
				var rz: float = float(fx["z"])
				var ra: float = float(fx["angle"])
				var rr: float = float(fx["radius"])
				var is_evo_r: bool = lv >= 6 or bool(fx.get("evolved", false))
				var rcol: Color = Color("#ff9f1c") if is_evo_r else Color("#38f2af")
				var wall_h: float = (4.6 if is_evo_r else 2.6) * (1.0 - t * 0.4)
				_append_vertical_wall(tris, rx, rz, rr * (1.65 if is_evo_r else 1.4), wall_h, ra, Color(rcol.r, rcol.g, rcol.b, alpha * 0.82))
				if is_evo_r:
					_append_vertical_wall(tris, rx, rz, rr * 1.15, wall_h * 1.15, ra, Color(0.22, 0.96, 0.68, alpha * 0.72))
				var crack_n: int = 8 if is_evo_r else (6 if lv >= 3 else 4)
				for k in range(crack_n):
					var ca: float = ra + (float(k) / float(crack_n)) * TAU
					var clen: float = rr * (0.4 + 0.6 * t)
					var c_col: Color = Color(1.0, 0.52, 0.14, alpha) if is_evo_r else Color(rcol.r, rcol.g, rcol.b, alpha)
					_append_oriented_rect(tris, rx + cos(ca) * clen * 0.5, rz + sin(ca) * clen * 0.5, clen, (0.30 if is_evo_r else 0.24) * (1.0 - t), ca, 0.06, c_col)
				if lv >= 3:
					var out_r: float = rr * (0.30 + 0.72 * t)
					var in_r: float = rr * (0.18 + 0.52 * t)
					_append_ring(tris, rx, rz, maxf(0.1, out_r * 0.82), out_r, 0.07, Color(rcol.r, rcol.g, rcol.b, alpha * 0.85))
					_append_ring(tris, rx, rz, maxf(0.1, in_r * 0.76), in_r, 0.08, Color(0.22, 0.96, 0.68, alpha * 0.78) if is_evo_r else Color(1.0, 1.0, 1.0, alpha * 0.65))
				if lv >= 5:
					var p_h: float = 2.4 * (1.0 - t * 0.45)
					for pk in range(3):
						var pa: float = ra + (float(pk) / 3.0) * TAU
						var px_c: float = rx + cos(pa) * rr * 0.74
						var pz_c: float = rz + sin(pa) * rr * 0.74
						_append_vertical_wall(tris, px_c, pz_c, 0.55, p_h, pa, Color(0.22, 0.96, 0.68, alpha * 0.84))
						_append_vertical_wall(tris, px_c, pz_c, 0.55, p_h, pa + PI * 0.5, Color(0.75, 1.0, 0.90, alpha * 0.80))

			"leona_shield_ram":
				# Lv.1-2: 1 golden wall; Lv.3-4: 3 progressive phantom shields; Lv.5+: cross flare + ground holy sector!
				var lx: float = float(fx["x"])
				var lz: float = float(fx["z"])
				var la: float = float(fx["angle"])
				var lr: float = float(fx["radius"])
				var dist_push: float = lr * (0.25 + 0.65 * t)
				var sx_p: float = lx + cos(la) * dist_push
				var sz_p: float = lz + sin(la) * dist_push
				if lv >= 3:
					for s_idx in range(3):
						var s_d: float = dist_push * (0.42 + float(s_idx) * 0.29)
						var sh_x: float = lx + cos(la) * s_d
						var sh_z: float = lz + sin(la) * s_d
						var sh_a: float = alpha * (0.42 + float(s_idx) * 0.22)
						_append_vertical_wall(tris, sh_x, sh_z, 2.8 + float(s_idx) * 0.55, 2.0 + float(s_idx) * 0.30, la + PI * 0.5, Color(1.0, 0.82 + float(s_idx) * 0.06, 0.25, sh_a))
				else:
					_append_vertical_wall(tris, sx_p, sz_p, 3.6, 2.4, la + PI * 0.5, Color(1.0, 0.82, 0.25, alpha * 0.85))
				_append_oriented_rect(tris, (lx + sx_p) * 0.5, (lz + sz_p) * 0.5, dist_push, 3.2, la, 0.06, Color(1.0, 0.78, 0.22, alpha * 0.38))
				if lv >= 5:
					_append_oriented_rect(tris, sx_p, sz_p, 2.8 * (1.0 - t * 0.3), 0.34, la, 1.15, Color(1.0, 0.96, 0.72, alpha))
					_append_oriented_rect(tris, sx_p, sz_p, 2.8 * (1.0 - t * 0.3), 0.34, la + PI * 0.5, 1.15, Color(1.0, 0.96, 0.72, alpha))
					_append_sector(tris, lx, lz, lr * (0.65 + 0.35 * t), la, PI * 0.78, 0.07, Color(1.0, 0.86, 0.32, alpha * 0.36))

			"leona_sunburst":
				var sbx: float = float(fx["x"])
				var sbz: float = float(fx["z"])
				var sbr: float = float(fx["radius"]) * (0.4 + 0.6 * t)
				var rot_a: float = t * 1.4
				var rot_b: float = -t * 1.8
				_append_oriented_rect(tris, sbx, sbz, sbr * 1.42, sbr * 1.42, rot_a, 0.07, Color(1.0, 0.76, 0.20, alpha * 0.60))
				_append_oriented_rect(tris, sbx, sbz, sbr * 1.42, sbr * 1.42, rot_a + PI * 0.25, 0.08, Color(1.0, 0.85, 0.30, alpha * 0.82))
				_append_oriented_rect(tris, sbx, sbz, sbr * 0.92, sbr * 0.92, rot_b, 0.09, Color(1.0, 0.95, 0.68, alpha * 0.75))
				_append_oriented_rect(tris, sbx, sbz, sbr * 0.92, sbr * 0.92, rot_b + PI * 0.25, 0.10, Color(1.0, 1.0, 0.92, alpha * 0.88))
				_append_ring(tris, sbx, sbz, maxf(0.1, sbr * 0.84), sbr * 1.04, 0.09, Color(1.0, 0.90, 0.42, alpha * 0.85))

			"iaido_flash":
				# Lv.1-2: snow-white cut; Lv.3-4: ice-blue +0.28rad echo + center star; Lv.5: X spatial rift + vacuum ring; Lv.6: 6-way violet/cyan/white dimensional cage!
				var ix: float = float(fx["x"])
				var iz: float = float(fx["z"])
				var ia: float = float(fx["angle"])
				var ir: float = float(fx["radius"])
				_append_oriented_rect(tris, ix, iz, ir * 2.5, 0.46 * (1.0 - t * 0.6), ia, 0.92, Color(0.55, 0.90, 1.0, alpha * 0.78))
				_append_oriented_rect(tris, ix, iz, ir * 2.7, 0.16, ia, 0.96, Color(1.0, 1.0, 1.0, alpha))
				if lv >= 3:
					_append_oriented_rect(tris, ix, iz, ir * 2.3, 0.32 * (1.0 - t * 0.55), ia + 0.28, 0.93, Color(0.32, 0.86, 1.0, alpha * 0.74))
					_append_oriented_rect(tris, ix, iz, 1.5 * (1.0 - t * 0.4), 0.22, ia, 0.98, Color(1.0, 1.0, 1.0, alpha))
					_append_oriented_rect(tris, ix, iz, 1.5 * (1.0 - t * 0.4), 0.22, ia + PI * 0.5, 0.98, Color(0.75, 0.96, 1.0, alpha))
				if lv >= 5:
					_append_oriented_rect(tris, ix, iz, ir * 2.4, 0.38 * (1.0 - t * 0.5), ia + PI * 0.5, 0.94, Color(0.75, 0.95, 1.0, alpha * 0.88))
					_append_oriented_rect(tris, ix, iz, ir * 2.5, 0.14, ia + PI * 0.5, 0.97, Color(1.0, 1.0, 1.0, alpha))
					var vac_r: float = ir * (0.35 + 0.70 * t)
					_append_ring(tris, ix, iz, maxf(0.1, vac_r * 0.86), vac_r, 0.90, Color(1.0, 1.0, 1.0, alpha * 0.82))
				if lv >= 6 or bool(fx.get("evolved", false)):
					var tri_cols: Array[Color] = [Color(0.78, 0.42, 1.0, alpha * 0.86), Color(0.28, 0.94, 1.0, alpha * 0.86), Color(1.0, 1.0, 1.0, alpha * 0.92)]
					for dk in range(6):
						var da: float = ia + (float(dk) / 6.0) * PI + t * 0.25
						var dc: Color = tri_cols[dk % 3]
						_append_oriented_rect(tris, ix, iz, ir * 2.6, 0.24 * (1.0 - t * 0.5), da, 0.95 + float(dk % 2) * 0.04, dc)

			"shark_jaws":
				# Lv.1-2: dual crimson arcs; Lv.3-4: 4 interlocking fangs per jaw + dark whirlpool; Lv.5-6: 3D blood geyser pillar + blood shockwave!
				var sx: float = float(fx["x"])
				var sz: float = float(fx["z"])
				var sa: float = float(fx["angle"])
				var sr: float = float(fx["radius"])
				var snap_off: float = (1.0 - t) * 1.15
				var px_n: float = -sin(sa)
				var pz_n: float = cos(sa)
				var fx_n: float = cos(sa)
				var fz_n: float = sin(sa)
				_append_sector(tris, sx, sz, sr * (1.0 - t * 0.15), sa, PI * 0.85, 0.10, Color(0.85, 0.06, 0.20, alpha * 0.40))
				if lv >= 3:
					_append_ring(tris, sx, sz, sr * 0.45, sr * 0.92, 0.07, Color(0.42, 0.02, 0.10, alpha * 0.58))
				for side in [-1.0, 1.0]:
					var jx: float = sx + px_n * side * snap_off
					var jz: float = sz + pz_n * side * snap_off
					_append_oriented_rect(tris, jx, jz, sr * 1.5, 0.42, sa - side * 0.22 * (1.0 - t), 0.75, Color(1.0, 0.12, 0.28, alpha))
					if lv >= 3:
						for fang_i in range(4):
							var along: float = (float(fang_i) - 1.5) * (sr * 0.34)
							var fnx: float = jx + fx_n * along - px_n * side * 0.34
							var fnz: float = jz + fz_n * along - pz_n * side * 0.34
							_append_vertical_wall(tris, fnx, fnz, 0.36, 0.95 * (1.0 - t * 0.3), sa, Color(1.0, 0.92, 0.94, alpha * 0.92))
				if lv >= 5:
					var g_h: float = 5.4 * (1.0 - t * 0.35)
					_append_vertical_wall(tris, sx, sz, sr * 0.65, g_h, sa, Color(0.95, 0.06, 0.22, alpha * 0.82))
					_append_vertical_wall(tris, sx, sz, sr * 0.65, g_h, sa + PI * 0.5, Color(1.0, 0.22, 0.36, alpha * 0.78))
					var b_ring: float = sr * (0.45 + 0.65 * t)
					_append_ring(tris, sx, sz, maxf(0.1, b_ring * 0.78), b_ring, 0.11, Color(1.0, 0.12, 0.28, alpha * 0.88))

			"hammer_quake":
				# Lv.1-2: 1 amber ring + 4 cracks; Lv.3-4: dual staggered seismic rings + 6 lava cracks; Lv.5-6: 3D magma fire pillar + 8-way shatter star!
				var hx: float = float(fx["x"])
				var hz: float = float(fx["z"])
				var hr: float = float(fx["radius"])
				var cur_r: float = hr * (0.35 + 0.65 * t)
				_append_ring(tris, hx, hz, cur_r * 0.78, cur_r, 0.07, Color(1.0, 0.65, 0.12, alpha * 0.88))
				if lv >= 3:
					var cur_r2: float = hr * clampf(0.15 + 0.85 * t * t, 0.15, 1.0)
					_append_ring(tris, hx, hz, maxf(0.1, cur_r2 * 0.76), cur_r2, 0.08, Color(1.0, 0.36, 0.08, alpha * 0.82))
				var h_cracks: int = 8 if lv >= 5 else (6 if lv >= 3 else 4)
				for k in range(h_cracks):
					var ka: float = float(fx["angle"]) + (float(k) / float(h_cracks)) * TAU
					var cr_col := Color(1.0, 0.45, 0.10, alpha) if lv >= 3 else Color(1.0, 0.85, 0.30, alpha)
					_append_oriented_rect(tris, hx + cos(ka) * cur_r * 0.5, hz + sin(ka) * cur_r * 0.5, cur_r, 0.28 * (1.0 - t), ka, 0.09, cr_col)
				if lv >= 5:
					var m_h: float = 6.2 * (1.0 - t * 0.35)
					_append_vertical_wall(tris, hx, hz, hr * 0.58, m_h, 0.0, Color(1.0, 0.48, 0.10, alpha * 0.84))
					_append_vertical_wall(tris, hx, hz, hr * 0.58, m_h, PI * 0.5, Color(1.0, 0.86, 0.30, alpha * 0.82))
					_append_star8(tris, hx, hz, hr * (0.50 + 0.50 * t), 0.10, Color(1.0, 0.78, 0.22, alpha * 0.75))

			"ring_pulse":
				var col: Color = fx["color"]
				var ease: float = 1.0 - (1.0 - t) * (1.0 - t)
				var r: float = float(fx["radius"]) * (0.17 + 0.83 * ease)
				_append_ring(tris, float(fx["x"]), float(fx["z"]), maxf(0.05, r * (0.68 + 0.27 * ease)), r, 0.08, Color(col, alpha))
				if t < 0.36:
					_append_ring(tris, float(fx["x"]), float(fx["z"]), r * 0.91, r * 0.97, 0.09, Color(1, 0.98, 0.89, 0.85 - 2.3 * t))

			"slash_arc":
				var col: Color = fx["color"]
				_append_sector(tris, float(fx["x"]), float(fx["z"]), float(fx["radius"]), float(fx["angle"]), float(fx["arc"]), 0.12, Color(col.r, col.g, col.b, alpha * 0.85))

			"chain_lightning":
				var col: Color = fx["color"]
				var pts: Array = fx["points"]
				for p_idx in range(pts.size() - 1):
					var p0: Vector3 = pts[p_idx]
					var p1: Vector3 = pts[p_idx + 1]
					var mid: Vector3 = (p0 + p1) * 0.5 + Vector3(_stage_rng.randf_range(-0.35, 0.35), 0.2, _stage_rng.randf_range(-0.35, 0.35))
					var c_line := Color(col.r, col.g, col.b, alpha)
					lines.append(p0); lines.append(c_line)
					lines.append(mid); lines.append(c_line)
					lines.append(mid); lines.append(c_line)
					lines.append(p1); lines.append(c_line)
					if lv >= 3:
						var mid2: Vector3 = (p0 + p1) * 0.5 + Vector3(_stage_rng.randf_range(-0.28, 0.28), 0.26, _stage_rng.randf_range(-0.28, 0.28))
						var c_core := Color(1.0, 1.0, 1.0, alpha)
						lines.append(p0); lines.append(c_core)
						lines.append(mid2); lines.append(c_core)
						lines.append(mid2); lines.append(c_core)
						lines.append(p1); lines.append(c_core)
					if lv >= 5:
						var seg_l: float = SimWorld.hypot_xz(p1.x - p0.x, p1.z - p0.z)
						var seg_a: float = atan2(p1.z - p0.z, p1.x - p0.x)
						var smx: float = (p0.x + p1.x) * 0.5
						var smz: float = (p0.z + p1.z) * 0.5
						_append_oriented_rect(tris, smx, smz, seg_l, 0.42 * (1.0 - t * 0.5), seg_a, 0.90, Color(col.r, col.g, col.b, alpha * 0.65))
						_append_oriented_rect(tris, smx, smz, seg_l, 0.14 * (1.0 - t * 0.4), seg_a, 0.93, Color(1.0, 1.0, 1.0, alpha))
				if lv >= 3:
					for n_idx in range(pts.size()):
						var np: Vector3 = pts[n_idx]
						if lv >= 5:
							_append_star8(tris, np.x, np.z, 0.72 * (1.0 - t * 0.35), 0.92, Color(1.0, 1.0, 1.0, alpha * 0.90))
						else:
							_append_ring(tris, np.x, np.z, 0.18, 0.42 * (1.0 - t * 0.3), 0.90, Color(col.r, col.g, col.b, alpha * 0.85))

			"orbital_sky_beam":
				# Annihilator 20m Orthogonal Sky-to-Ground Orbital Laser Pillar + Dual Blast Rings!
				var ox: float = float(fx["x"])
				var oz: float = float(fx["z"])
				var orad: float = float(fx["radius"])
				var is_evo_o: bool = lv >= 6 or bool(fx.get("evolved", false))
				var outer_c := Color(1.0, 0.56, 0.22, alpha * 0.86) if is_evo_o else Color(1.0, 0.28, 0.48, alpha * 0.84)
				var beam_w: float = orad * (0.95 + float(lv) * 0.06) * (1.0 - t * 0.65)
				var core_w: float = orad * 0.34 * (1.0 - t * 0.72)
				_append_vertical_wall(tris, ox, oz, beam_w, 20.0, 0.0, outer_c)
				_append_vertical_wall(tris, ox, oz, beam_w, 20.0, PI * 0.5, outer_c)
				_append_vertical_wall(tris, ox, oz, core_w, 20.0, 0.0, Color(1.0, 1.0, 1.0, alpha))
				_append_vertical_wall(tris, ox, oz, core_w, 20.0, PI * 0.5, Color(1.0, 1.0, 1.0, alpha))
				var r1: float = orad * (0.28 + 0.82 * t)
				var r2: float = orad * (0.16 + 0.62 * t)
				_append_ring(tris, ox, oz, maxf(0.1, r1 * 0.80), r1, 0.09, outer_c)
				_append_ring(tris, ox, oz, maxf(0.1, r2 * 0.76), r2, 0.11, Color(1.0, 0.94, 0.96, alpha * 0.90))
				if lv >= 5:
					_append_star8(tris, ox, oz, orad * (0.55 + 0.45 * t), 0.10, Color(1.0, 0.86, 0.55, alpha * 0.78))

			"radiant_pulse_fx":
				# Soft golden pulse wave for Radiant Field (inner star flicker at Lv.4+)
				var rpx: float = float(fx["x"])
				var rpz: float = float(fx["z"])
				var rpr: float = float(fx["radius"]) * (0.32 + 0.68 * t)
				var rp_col := Color(1.0, 0.68, 0.18, alpha * 0.36) if lv >= 6 else Color(1.0, 0.90, 0.42, alpha * 0.36)
				_append_ring(tris, rpx, rpz, maxf(0.1, rpr * 0.82), rpr, 0.06, rp_col)
				if lv >= 4:
					_append_star8(tris, rpx, rpz, rpr * 0.52, 0.07, Color(1.0, 0.96, 0.72, alpha * 0.28))

			"crit_glint":
				var origin: Vector3 = fx["pos"]
				var reach: float = 0.28 + 0.72 * (1.0 - (1.0 - t) * (1.0 - t))
				for k in range(4):
					var dir := Vector2.from_angle(PI * 0.25 + float(k) * PI * 0.5)
					var q := Vector2(origin.x, origin.z) + dir * reach
					_append_oriented_rect(tris, q.x, q.y, 0.87 * (1.0 - t), 0.16, dir.angle(), origin.y, Color(1.0, 0.83, 0.31, alpha))
					if _visual_quality > 0:
						_append_oriented_rect(tris, q.x, q.y, 0.64 * (1.0 - t), 0.08, dir.angle(), origin.y + 0.01, Color(1, 1, 1, alpha))

			"particle":
				var col: Color = fx["color"]
				var pos: Vector3 = fx["pos"]
				var vel: Vector3 = fx["vel"]
				pos += vel * dt
				vel.y -= 15.0 * dt
				fx["pos"] = pos
				fx["vel"] = vel
				var size: float = (1.0 - t * t) * 0.36
				var spin: float = float(fx["spin"]) + t * 3.8
				_append_oriented_rect(tris, pos.x, pos.z, size, size * 0.50, spin, maxf(0.05, pos.y), Color(col, alpha))
				if bool(fx["glint"]) and _visual_quality > 0:
					var cream := Color(1, 0.96, 0.77, alpha)
					_append_oriented_rect(tris, pos.x, pos.z, size * 1.70, size * 0.28, spin, maxf(0.06, pos.y + 0.01), cream)
					_append_oriented_rect(tris, pos.x, pos.z, size * 1.60, size * 0.28, spin + PI * 0.5, maxf(0.06, pos.y + 0.01), cream)

		if float(fx["age"]) >= dur:
			_transient_fx.remove_at(i)

	if tris.size() >= 6:
		_fx_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		var idx: int = 0
		while idx < tris.size():
			_fx_im.surface_set_color(tris[idx + 1])
			_fx_im.surface_add_vertex(tris[idx])
			idx += 2
		_fx_im.surface_end()

	if lines.size() >= 4:
		_fx_im.surface_begin(Mesh.PRIMITIVE_LINES)
		var l_idx: int = 0
		while l_idx < lines.size():
			_fx_im.surface_set_color(lines[l_idx + 1])
			_fx_im.surface_add_vertex(lines[l_idx])
			l_idx += 2
		_fx_im.surface_end()


func _spawn_particle_burst(ev: Dictionary) -> void:
	# Bound decorative debris only. Never discard a gameplay telegraph on a busy frame.
	var origin := Vector3(float(ev["x"]), float(ev["y"]), float(ev["z"]))
	if not _visible_world_xz(Vector2(origin.x, origin.z), 5.0):
		return
	var burst_max: int = 7 if _visual_quality == 0 else (11 if _visual_quality == 1 else 16)
	var total_max: int = 68 if _visual_quality == 0 else (112 if _visual_quality == 1 else 175)
	var count: int = mini(burst_max, mini(int(ev["count"]), total_max - _transient_fx.size()))
	if count <= 0:
		return
	var spd: float = float(ev["speed"])
	var offset: float = _stage_rng.randf() * TAU
	for i in range(count):
		var a: float = offset + TAU * float(i) / float(count) + _stage_rng.randf_range(-0.16, 0.16)
		var s: float = spd * _stage_rng.randf_range(0.5, 1.0)
		_transient_fx.append({
			"type": "particle",
			"pos": origin,
			"vel": Vector3(cos(a) * s, _stage_rng.randf_range(2.2, 6.0), sin(a) * s),
			"spin": a,
			"glint": i % 3 == 0,
			"color": ev["color"],
			"age": 0.0,
			"duration": 0.36,
		})


func _append_vertical_wall(out: Array, cx: float, cz: float, width: float, height: float, angle: float, col: Color) -> void:
	var dx: float = cos(angle) * width * 0.5
	var dz: float = sin(angle) * width * 0.5
	var b0 := Vector3(cx - dx, 0.05, cz - dz)
	var b1 := Vector3(cx + dx, 0.05, cz + dz)
	var t1 := Vector3(cx + dx, height, cz + dz)
	var t0 := Vector3(cx - dx, height, cz - dz)
	out.append(b0); out.append(col)
	out.append(b1); out.append(col)
	out.append(t1); out.append(col)
	out.append(b0); out.append(col)
	out.append(t1); out.append(col)
	out.append(t0); out.append(col)


func _append_star8(out: Array, cx: float, cz: float, r: float, y: float, col: Color) -> void:
	_append_oriented_rect(out, cx, cz, r * 1.4, r * 1.4, 0.0, y, Color(col.r, col.g, col.b, col.a * 0.55))
	_append_oriented_rect(out, cx, cz, r * 1.4, r * 1.4, PI * 0.25, y + 0.01, col)


func _append_sector(out: Array, cx: float, cz: float, r: float, angle: float, arc: float, y: float, col: Color) -> void:
	var segs: int = maxi(8, int(ceil(22.0 * (arc / TAU))))
	var start_a: float = angle - arc * 0.5
	var step_a: float = arc / float(segs)
	var center := Vector3(cx, y, cz)
	var prev := Vector3(cx + cos(start_a) * r, y, cz + sin(start_a) * r)
	for i in range(1, segs + 1):
		var a: float = start_a + float(i) * step_a
		var next := Vector3(cx + cos(a) * r, y, cz + sin(a) * r)
		out.append(center); out.append(col)
		out.append(prev); out.append(col)
		out.append(next); out.append(col)
		prev = next


func _append_ring(out: Array, cx: float, cz: float, r_in: float, r_out: float, y: float, col: Color) -> void:
	var segs: int = 24
	if _visual_quality < 2 and r_out <= 4.0:
		segs = 12 if _visual_quality == 0 and r_out <= 2.0 else 16
	var dirs: Array[Vector2] = _ring_directions[segs]
	var center := Vector3(cx, y, cz)
	var i0 := center + Vector3(r_in, 0.0, 0.0)
	var o0 := center + Vector3(r_out, 0.0, 0.0)
	for i in range(1, segs + 1):
		var d: Vector2 = dirs[i % segs]
		var i1 := center + Vector3(d.x * r_in, 0.0, d.y * r_in)
		var o1 := center + Vector3(d.x * r_out, 0.0, d.y * r_out)
		out.append(i0); out.append(col)
		out.append(o0); out.append(col)
		out.append(o1); out.append(col)
		out.append(i0); out.append(col)
		out.append(o1); out.append(col)
		out.append(i1); out.append(col)
		i0 = i1
		o0 = o1

func _append_oriented_rect(out: Array, cx: float, cz: float, length: float, width: float, angle: float, y: float, col: Color) -> void:
	var c := cos(angle)
	var s := sin(angle)
	var fx := c * length * 0.5
	var fz := s * length * 0.5
	var rx := -s * width * 0.5
	var rz := c * width * 0.5
	var p0 := Vector3(cx - fx - rx, y, cz - fz - rz)
	var p1 := Vector3(cx + fx - rx, y, cz + fz - rz)
	var p2 := Vector3(cx + fx + rx, y, cz + fz + rz)
	var p3 := Vector3(cx - fx + rx, y, cz - fz + rz)
	out.append(p0); out.append(col)
	out.append(p1); out.append(col)
	out.append(p2); out.append(col)
	out.append(p0); out.append(col)
	out.append(p2); out.append(col)
	out.append(p3); out.append(col)


func _spawn_floating_label(ev: Dictionary) -> void:
	if floating_layer == null:
		return
	var is_crit: bool = bool(ev["is_crit"])
	var is_hurt: bool = bool(ev["is_hurt"])
	var is_heal: bool = bool(ev["is_heal"])
	var label_txt: String = str(ev.get("label", ""))

	var emphasis: bool = is_crit or is_hurt or is_heal or label_txt != ""
	var cap: int = 60 if is_hurt or is_heal or label_txt != "" else (46 if is_crit else 32)
	if _visual_quality == 0:
		cap = 38 if is_hurt or is_heal or label_txt != "" else (24 if is_crit else 16)
	if _floating_labels.size() >= cap:
		return
	var origin := Vector3(float(ev["x"]), float(ev["y"]), float(ev["z"]))
	if not _visible_world_xz(Vector2(origin.x, origin.z)):
		return
	if is_crit and _transient_fx.size() < (52 if _visual_quality == 0 else 145):
		_transient_fx.append({"type": "crit_glint", "pos": origin - Vector3.UP * 0.32, "duration": 0.20, "age": 0.0})

	var lbl: Label
	if _label_pool.is_empty():
		lbl = Label.new()
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lbl.add_theme_color_override("font_outline_color", Color("#342140"))
		floating_layer.add_child(lbl)
	else:
		lbl = _label_pool.pop_back()
	lbl.modulate = Color.WHITE
	lbl.show()
	if label_txt != "":
		lbl.text = label_txt
		lbl.add_theme_color_override("font_color", Color("#ff4d6d") if is_hurt else Color("#72efdd"))
		lbl.add_theme_font_size_override("font_size", 18)
	elif is_heal:
		lbl.text = "+%d" % int(ev["amount"])
		lbl.add_theme_color_override("font_color", Color("#38f2af"))
		lbl.add_theme_font_size_override("font_size", 20)
	elif is_hurt:
		lbl.text = "-%d" % int(ev["amount"])
		lbl.add_theme_color_override("font_color", Color("#ff8d9c"))
		lbl.add_theme_font_size_override("font_size", 22)
	elif is_crit:
		lbl.text = "%d!" % int(ev["amount"])
		lbl.add_theme_color_override("font_color", Color("#ffe066"))
		lbl.add_theme_font_size_override("font_size", 25)
	else:
		lbl.text = str(int(ev["amount"]))
		lbl.add_theme_color_override("font_color", Color("#f8fafc"))
		lbl.add_theme_font_size_override("font_size", 17)

	lbl.add_theme_constant_override("outline_size", 6 if emphasis else 5)

	# Stagger the path of simultaneous hits, independent of frame rate.
	_hit_lane = (_hit_lane + 1) % 5
	var lane: float = [0.0, 1.0, -1.0, 0.5, -0.5][_hit_lane]
	lbl.reset_size()
	lbl.pivot_offset = lbl.get_combined_minimum_size() * 0.5
	_floating_labels.append({
		"label": lbl,
		"pos": origin,
		"emphasis": emphasis,
		"lane": lane,
		"age": 0.0,
		"dur": 0.69 if emphasis else 0.51,
	})


func _release_floating_label(label: Label) -> void:
	label.hide()
	if _label_pool.size() < 60:
		_label_pool.append(label)
	else:
		label.queue_free()


func _update_floating_labels(dt: float) -> void:
	if camera == null or _floating_labels.is_empty() or not is_instance_valid(floating_layer):
		return
	var canvas_inverse := floating_layer.get_global_transform_with_canvas().affine_inverse()
	for i in range(_floating_labels.size() - 1, -1, -1):
		var item: Dictionary = _floating_labels[i]
		var lbl: Label = item["label"]
		if not is_instance_valid(lbl):
			_floating_labels.remove_at(i)
			continue
		var age: float = float(item["age"]) + dt
		var dur: float = float(item["dur"])
		if age >= dur:
			_release_floating_label(lbl)
			_floating_labels.remove_at(i)
			continue
		item["age"] = age
		var wpos: Vector3 = item["pos"]

		if camera.is_position_behind(wpos):
			lbl.visible = false
		else:
			lbl.visible = true
			var t: float = age / dur
			var ease: float = 1.0 - (1.0 - t) * (1.0 - t)
			var lane: float = float(item["lane"])
			var accent: bool = bool(item["emphasis"])
			var drift := Vector2(lane * (8.0 + 22.0 * ease), -ease * (68.0 if accent else 46.0) - absf(lane) * 9.0)
			var spos: Vector2 = canvas_inverse * camera.unproject_position(wpos)
			lbl.position = spos + drift - lbl.pivot_offset
			lbl.scale = Vector2.ONE * (1.0 + (0.32 if accent else 0.14) * maxf(0.0, 1.0 - t * 3.6))
			lbl.modulate.a = 1.0 - smoothstep(0.55, 1.0, t)


func _sector_material(color: Color, glow: bool) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.55
	material.metallic = 0.25
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if glow:
		material.emission_enabled = true
		material.emission = Color(color, 1.0)
		material.emission_energy_multiplier = 0.85
	return material


func _sector_box(parent: Node3D, pos: Vector3, dimensions: Vector3, color: Color, glow: bool = false) -> MeshInstance3D:
	var component := MeshInstance3D.new()
	component.mesh = _box_mesh
	component.scale = dimensions
	component.position = pos
	component.material_override = _sector_material(color, glow)
	parent.add_child(component)
	return component


func _sector_cylinder(parent: Node3D, pos: Vector3, radius: float, height: float, color: Color, sides: int = 12) -> void:
	var shape := CylinderMesh.new()
	shape.top_radius = radius
	shape.bottom_radius = radius
	shape.height = height
	shape.radial_segments = sides
	var component := MeshInstance3D.new()
	component.mesh = shape
	component.position = pos
	component.material_override = _sector_material(color, false)
	parent.add_child(component)


func _pixel_mat(tex_path: String, tint: Color = Color.WHITE, glow_energy: float = 0.0, uv_scale: Vector3 = Vector3.ONE) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	var tex: Texture2D = _get_tex(tex_path)
	mat.albedo_texture = tex
	mat.albedo_color = tint
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.roughness = 0.86
	mat.metallic = 0.05
	mat.uv1_scale = uv_scale
	if glow_energy > 0.01 and tex != null:
		mat.emission_enabled = true
		mat.emission_texture = tex
		mat.emission = tint
		mat.emission_energy_multiplier = glow_energy
	return mat


func _pixel_box(parent: Node3D, pos: Vector3, dimensions: Vector3, tex_path: String, tint: Color = Color.WHITE, glow_energy: float = 0.0, uv_scale: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var inst := MeshInstance3D.new()
	inst.mesh = _box_mesh
	inst.position = pos
	inst.scale = dimensions
	inst.material_override = _pixel_mat(tex_path, tint, glow_energy, uv_scale)
	parent.add_child(inst)
	return inst


# The pitch is fixed at a 24:18.5 rise/run. Fade only obstacles that would
# cover the local hero, even on Compatibility where instance transparency is
# unsupported. Every participating mesh owns its material; gates never fade.
func _update_sightlines(hero: Vector2) -> void:
	for building in _sightlines:
		var behind: bool = (building["shadow"] as Rect2).has_point(hero)
		if behind == bool(building["dimmed"]):
			continue
		building["dimmed"] = behind
		var root: Node3D = building["structure"]
		for child in root.get_children():
			if child is Sprite3D:
				child.visible = not behind
			elif child is MeshInstance3D:
				var mat: StandardMaterial3D = child.material_override
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if behind else BaseMaterial3D.TRANSPARENCY_DISABLED
				mat.albedo_color.a = 0.17 if behind else 1.0
				if mat.emission_enabled:
					mat.emission_energy_multiplier = 0.0 if behind else float(mat.get_meta("power", 0.85))


func _paint_roof(parent: Node3D, height: float, size: float) -> void:
	var stamp := _sticker(parent, MAP_SIGNS[_arena_style], Vector3(0, height, 0), size)
	stamp.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	stamp.rotation.x = -PI * 0.5
	stamp.modulate = Color("#e9dfff")


func _build_sector_obstacle(obs: Dictionary, accent: Color) -> void:
	var structure := Node3D.new()
	_arena_root.add_child(structure)
	structure.position = Vector3(float(obs["x"]), 0, float(obs["z"]))
	var w: float = float(obs["half_w"]) * 2.0
	var d: float = float(obs["half_d"]) * 2.0
	var h: float = float(obs["height"])
	var metal := Color("#26334c")
	var theme_name: String = str(obs["theme"])
	var seed_i: int = absi(int(roundf(float(obs["x"]) * 3.0 + float(obs["z"]) * 7.0)))
	if not str(obs["gate_id"]).is_empty():
		var tint := Color("#c77dff") if theme_name == "laser_gate_sanctum" else Color("#ff2a55")
		if d > w:
			structure.rotation.y = PI * 0.5
		var span: float = maxf(w, d)
		var gate_energy := Node3D.new()
		structure.add_child(gate_energy)
		var lamps: Array[StandardMaterial3D] = []
		for side: float in [-1.0, 1.0]:
			var post_x: float = side * (span * 0.5 + 0.35)
			_sector_box(structure, Vector3(post_x, h * 0.5, 0), Vector3(0.9, h, 1.9), metal)
			_sector_box(structure, Vector3(post_x, 0.18, 0), Vector3(1.35, 0.36, 2.2), Color("#121827"))
			var lamp: MeshInstance3D = _sector_box(structure, Vector3(post_x, h + 0.10, 0), Vector3(0.82, 0.28, 0.85), tint, true)
			lamps.append(lamp.material_override as StandardMaterial3D)
		for level in range(1, 4):
			_sector_box(gate_energy, Vector3(0, float(level) * h * 0.24, 0), Vector3(span, 0.14, 0.19), tint, true)
		var sheet: MeshInstance3D = _sector_box(gate_energy, Vector3(0, h * 0.48, 0), Vector3(span, h * 0.88, 0.05), Color(tint, 0.27), true)
		_gate_visuals[int(obs["id"])] = {"energy": gate_energy, "sheet": sheet.material_override, "lamps": lamps, "color": tint}
		return

	var depth: float = h * (18.5 / 24.0) + 1.1
	_sightlines.append({
		"structure": structure, "dimmed": false,
		"shadow": Rect2(structure.position.x - w * 0.5 - 1.0, structure.position.z - d * 0.5 - depth, w + 2.0, d + depth),
	})
	match theme_name:
		"crane_pylon":
			# Striped postal beacon, with a cat postmark on the cap.
			_sector_cylinder(structure, Vector3(0, 0.24, 0), w * 0.62, 0.48, Color("#4c405a"), 8)
			_sector_cylinder(structure, Vector3(0, h * 0.5, 0), w * 0.44, h, Color("#f09d81"), 8)
			for k in [0.23, 0.60]:
				_sector_cylinder(structure, Vector3(0, h * k, 0), w * 0.46, h * 0.17, Color("#ffe8c6"), 8)
			_sector_cylinder(structure, Vector3(0, h * 0.86, 0), w * 0.48, 0.40, Color("#ffd47f"), 8)
			_sector_cylinder(structure, Vector3(0, h + 0.08, 0), w * 0.60, 0.32, Color("#714969"), 8)
			_paint_roof(structure, h + 0.28, 2.12)
		"shipping_container":
			var c_texs: Array[String] = [
				"res://assets/sprites/maps/obs_container_teal.png",
				"res://assets/sprites/maps/obs_container_amber.png",
				"res://assets/sprites/maps/obs_container_red.png",
			]
			_sector_box(structure, Vector3(0, 0.12, 0), Vector3(w + 0.3, 0.24, d + 0.3), Color("#2c3442"))
			_pixel_box(structure, Vector3(0, h * 0.5 + 0.12, 0), Vector3(w, h, d), c_texs[seed_i % c_texs.size()])
			_sector_box(structure, Vector3(0, h + 0.18, 0), Vector3(w + 0.12, 0.18, d + 0.12), Color("#69465d"))
			for side in [-1.0, 1.0]:
				var band := Vector3(0.48, h + 0.18, d + 0.16) if w > d else Vector3(w + 0.16, h + 0.18, 0.48)
				var loc := Vector3(w * side * 0.33, h * 0.5 + 0.21, 0) if w > d else Vector3(0, h * 0.5 + 0.21, d * side * 0.33)
				_sector_box(structure, loc, band, Color("#ffcf84"))
			_paint_roof(structure, h + 0.32, 2.50)
		"neon_shop":
			var s_tex: String = "res://assets/sprites/maps/obs_shop_a.png" if seed_i % 2 == 0 else "res://assets/sprites/maps/obs_shop_b.png"
			_sector_box(structure, Vector3(0, 0.14, 0), Vector3(w + 0.35, 0.28, d + 0.35), Color("#282c42"))
			_pixel_box(structure, Vector3(0, h * 0.52 + 0.14, 0), Vector3(w, h * 1.04, d), s_tex, Color("#e4e2f0"), 0.0)
			var awning_y: float = h * 1.06 + 0.18
			_sector_box(structure, Vector3(0, awning_y, 0), Vector3(w + 0.45, 0.26, d + 0.45), Color("#543465"))
			_sector_box(structure, Vector3(0, awning_y + 0.14, 0), Vector3(w + 0.1, 0.12, d + 0.12), Color("#905180"))
			var panel: float = (w + 0.40) / 9.0
			for k in range(9):
				var stripe := Color("#ffacc6") if k % 2 == 0 else Color("#ffefd2")
				var valance := _sector_box(structure, Vector3((k - 4) * panel, awning_y - 0.27, d * 0.5 + 0.12),
					Vector3(panel, 0.38, 1.18), stripe)
				valance.rotation.x = 0.38
			_paint_roof(structure, awning_y + 0.24, 3.8)
		"holo_billboard":
			var bw: float = maxf(w, 3.2)
			var bd: float = maxf(d, 0.65)
			for sx: float in [-1.0, 1.0]:
				_sector_box(structure, Vector3(sx * (bw * 0.38), h * 0.42, 0), Vector3(0.32, h * 0.84, 0.32), Color("#333b54"))
			_pixel_box(structure, Vector3(0, h * 0.72, 0), Vector3(bw, h * 0.62, bd), "res://assets/sprites/maps/obs_billboard.png", Color("#dcdcf0"), 0.08)
			var decal := _sticker(structure, "moonbun", Vector3(0, h * 0.84, bd * 0.5 + 0.025), 2.85)
			decal.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		"cryo_vat":
			_sector_box(structure, Vector3(0, 0.16, 0), Vector3(w + 0.3, 0.32, d + 0.3), Color("#2c3e4d"))
			_pixel_box(structure, Vector3(0, h * 0.52 + 0.16, 0), Vector3(w * 0.92, h * 1.04, d * 0.92), "res://assets/sprites/maps/obs_lab_cryo.png", Color("#dce8f0"), 0.0)
			var lid: float = h * 1.06 + 0.22
			_sector_box(structure, Vector3(0, lid, 0), Vector3(w + 0.18, 0.24, d + 0.18), Color("#50658a"))
			_sector_cylinder(structure, Vector3(0, lid + 0.13, 0), w * 0.48, 0.21, Color("#afe8df"))
			_sector_cylinder(structure, Vector3(0, lid + 0.23, 0), w * 0.41, 0.16, Color("#327589"))
			_paint_roof(structure, lid + 0.37, 2.6)
		"lab_bulkhead":
			var rep: float = maxf(1.0, roundf(maxf(w, d) / 4.5))
			_pixel_box(structure, Vector3(0, h * 0.5 + 0.10, 0), Vector3(w, h, d), "res://assets/sprites/maps/obs_lab_bulkhead.png", Color("#dce8f0"), 0.0, Vector3(rep, 1.0, 1.0))
			_sector_box(structure, Vector3(0, h + 0.16, 0), Vector3(w + 0.14, 0.20, d + 0.14), Color("#688399"))
		_:
			var rep_w: float = maxf(1.0, roundf(maxf(w, d) / 5.5))
			var tint_w: Color = Color("#9aa9bf") if _arena_style == 0 else (Color("#8d8ab0") if _arena_style == 1 else Color("#9fc0d4"))
			_pixel_box(structure, Vector3(0, h * 0.5 + 0.10, 0), Vector3(w, h, d), "res://assets/sprites/maps/obs_sector_wall.png", tint_w, 0.0, Vector3(rep_w, 1.0, 1.0))
			_sector_box(structure, Vector3(0, h + 0.16, 0), Vector3(w + 0.14, 0.22, d + 0.14), tint_w.darkened(0.25))
			_sector_box(structure, Vector3(0, h * 0.78, 0), Vector3(w + 0.06, 0.10, d + 0.06), accent, true)
	for part in structure.get_children():
		if part is MeshInstance3D:
			var mat: StandardMaterial3D = part.material_override
			if mat.emission_enabled:
				mat.set_meta("power", mat.emission_energy_multiplier)


func _build_pixel_device(parent: Node3D, kind: String, tint: Color) -> void:
	match kind:
		"cursed_shrine":
			_sector_box(parent, Vector3(0, 0.16, 0), Vector3(2.0, 0.32, 2.0), Color("#2b1c2e"))
			_pixel_box(parent, Vector3(0, 1.38, 0), Vector3(1.45, 2.25, 1.45), "res://assets/sprites/maps/prop_shrine.png", Color("#e6d8e4"), 0.0)
			_sector_box(parent, Vector3(0, 2.56, 0), Vector3(0.75, 0.14, 0.75), Color("#ff3b6b"), true)
		"gamble_slot", "vip_gamble_slot":
			_sector_box(parent, Vector3(0, 0.16, 0), Vector3(2.0, 0.32, 1.8), Color("#2c2440"))
			_pixel_box(parent, Vector3(0, 1.35, 0), Vector3(1.65, 2.20, 1.35), "res://assets/sprites/maps/prop_slot.png", Color("#e8e0f0"), 0.0)
			_sector_box(parent, Vector3(0, 2.52, 0), Vector3(1.15, 0.16, 0.75), Color("#ffd166"), true)
			_sticker(parent, "gold_coin", Vector3(0, 3.04, 0.32), 1.02)
		"auto_turret":
			_sector_box(parent, Vector3(0, 0.35, 0), Vector3(1.6, 0.7, 1.6), Color("#3a4659"))
			_pixel_box(parent, Vector3(0, 1.25, 0), Vector3(1.2, 1.1, 1.2), "res://assets/sprites/maps/obs_lab_bulkhead.png", Color("#e5b85c"), 0.0)
			_sector_box(parent, Vector3(0, 1.95, 0), Vector3(0.7, 0.32, 1.6), Color("#ffbe5c"), true)
		"gene_pod":
			_sector_box(parent, Vector3(0, 0.18, 0), Vector3(2.1, 0.36, 2.1), Color("#2c3e4d"))
			_pixel_box(parent, Vector3(0, 1.45, 0), Vector3(1.6, 2.35, 1.6), "res://assets/sprites/maps/obs_lab_cryo.png", Color("#dce8f0"), 0.0)
			_sector_box(parent, Vector3(0, 2.68, 0), Vector3(1.0, 0.14, 1.0), Color("#34d399"), true)
			_sticker(parent, "seedling", Vector3(0, 3.25, 0.18), 1.08)
		"jump_pad":
			_sector_cylinder(parent, Vector3(0, 0.14, 0), 1.65, 0.28, Color("#334155"), 8)
			_sector_box(parent, Vector3(0, 0.32, 0), Vector3(1.8, 0.12, 1.8), tint, true)
		_:
			_sector_box(parent, Vector3(0, 0.20, 0), Vector3(1.8, 0.40, 1.8), Color("#2e3b4e"))
			_pixel_box(parent, Vector3(0, 1.15, 0), Vector3(1.3, 1.55, 1.3), "res://assets/sprites/maps/obs_lab_bulkhead.png", tint.darkened(0.15), 0.0)
			_sticker(parent, MAP_SIGNS[_arena_style], Vector3(0, 2.44, 0.23), 1.14)


func _sync_sector_visuals(world: SimWorld) -> void:
	if _ground_shader_mat != null:
		if _visual_quality > 0:
			_ground_shader_mat.set_shader_parameter("stage_clock", world.elapsed_time)
		var north: float = 1.0 if bool(world.unlocked_gates.get("gate_tier2", false)) else 0.0
		var east: float = 1.0 if bool(world.unlocked_gates.get("gate_tier3", false)) else 0.0
		if north != _north_gate_state or east != _east_gate_state:
			for material: ShaderMaterial in [_ground_shader_mat, _ground_lite_mat]:
				material.set_shader_parameter("north_open", north)
				material.set_shader_parameter("east_open", east)
			_north_gate_state = north
			_east_gate_state = east
	for obs in world.obstacles:
		var id: int = int(obs["id"])
		if not _gate_visuals.has(id):
			continue
		var visual: Dictionary = _gate_visuals[id]
		var blocked: bool = bool(obs["active"])
		var energy: Node3D = visual["energy"]
		var tint: Color = Color(visual["color"])
		energy.visible = blocked
		var sheet: StandardMaterial3D = visual["sheet"]
		sheet.albedo_color = Color(tint, 0.20 + 0.10 * sin(world.elapsed_time * 5.0))
		for lamp: StandardMaterial3D in visual["lamps"]:
			lamp.albedo_color = tint if blocked else Color("#38f2af")
			lamp.emission = lamp.albedo_color

	var visible_devices: Dictionary = {}
	for z in world.zones:
		var kind: String = str(z["kind"])
		if kind not in ["auto_turret", "vip_gamble_slot", "gene_pod", "jump_pad", "cursed_shrine", "gamble_slot", "map_device"]:
			continue
		var id: int = int(z["id"])
		visible_devices[id] = true
		if not _sector_device_visuals.has(id):
			var device := Node3D.new()
			_arena_root.add_child(device)
			device.position = Vector3(float(z["x"]), 0, float(z["z"]))
			_build_pixel_device(device, kind, Color(z["color"]))
			_sector_device_visuals[id] = device
	for id in _sector_device_visuals.keys():
		if not visible_devices.has(id):
			(_sector_device_visuals[id] as Node3D).queue_free()
			_sector_device_visuals.erase(id)


func _apply_arena_lighting(bg: Color) -> void:
	var env: Environment = world_env.environment
	env.background_color = bg
	match _arena_style:
		0:
			env.tonemap_exposure = 1.02
			_main_light.light_color = Color("#ffd594")
			_main_light.light_energy = 1.34
			_main_light.rotation_degrees = Vector3(-40, -34, 0)
			_main_light.shadow_opacity = 0.42
			env.ambient_light_color = Color("#8c87a3")
			env.ambient_light_energy = 0.56
			_rim_light.light_color = Color("#ffaa64")
			_rim_light.light_energy = 0.26
			env.fog_light_color = Color("#283047")
			env.fog_density = 0.0016
		1:
			env.tonemap_exposure = 1.06
			_main_light.light_color = Color("#ffdcb8")
			_main_light.light_energy = 0.96
			_main_light.rotation_degrees = Vector3(-48, 28, 0)
			_main_light.shadow_opacity = 0.36
			env.ambient_light_color = Color("#6f7ca6")
			env.ambient_light_energy = 0.78
			_rim_light.light_color = Color("#f472b6")
			_rim_light.light_energy = 0.24
			env.fog_light_color = Color("#1c223b")
			env.fog_density = 0.0018
		2:
			env.tonemap_exposure = 0.96
			_main_light.light_color = Color("#e8f4fc")
			_main_light.light_energy = 1.06
			_main_light.rotation_degrees = Vector3(-52, 34, 0)
			_main_light.shadow_opacity = 0.36
			env.ambient_light_color = Color("#88a8bf")
			env.ambient_light_energy = 0.68
			_rim_light.light_color = Color("#34d399")
			_rim_light.light_energy = 0.24
			env.fog_light_color = Color("#143145")
			env.fog_density = 0.0014


func _add_arena_plane(parent: Node3D, pos: Vector3, dimensions: Vector2, material: Material) -> MeshInstance3D:
	var plane := PlaneMesh.new()
	plane.size = dimensions
	var inst := MeshInstance3D.new()
	inst.mesh = plane
	inst.material_override = material
	inst.position = pos
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(inst)
	return inst


func _build_map_vista(world: SimWorld) -> void:
	var vista := Node3D.new()
	vista.name = "MapVista"
	_arena_root.add_child(vista)

	if _arena_style == 0:
		# Sunset Harbor: crisp pixel ocean + dock hull + harbor lamps + distant cranes
		var water_mat: StandardMaterial3D = _pixel_mat("res://assets/sprites/maps/water_harbor.png", Color.WHITE, 0.08, Vector3(24.0, 24.0, 1.0))
		_add_arena_plane(vista, Vector3(0.0, -0.65, 0.0), Vector2(300.0, 300.0), water_mat)
		_sector_box(vista, Vector3(0.0, -0.64, 0.0), Vector3(93.2, 1.2, 93.2), Color("#3a4659"))
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-28.0, 28.0]:
				_build_walkway_prop(vista, Vector2(sx * 7.4, sz))
		for i in range(8):
			var a: float = float(i) * TAU / 8.0 + 0.35
			_build_distant_crane(vista, _vista_point(world, a, 62.0 + float(i % 2) * 10.0), a)
	elif _arena_style == 1:
		# Rain-Lit Night Market: warm lantern streetlamps + pixel skyscraper skyline
		_add_arena_plane(vista, Vector3(0.0, -2.2, 0.0), Vector2(280.0, 280.0), _sector_material(Color("#1a1e33"), false))
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-32.0, -14.0, 14.0, 32.0]:
				_build_walkway_prop(vista, Vector2(sx * 10.8, sz))
		for i in range(20):
			var a: float = float(i) * TAU / 20.0
			var pt: Vector2 = _vista_point(world, a, 58.0 + float(i % 4) * 7.0)
			var h: float = 11.0 + float((i * 7) % 10) * 1.4
			var w: float = 5.5 + float(i % 3) * 1.4
			var tw := Node3D.new()
			tw.position = Vector3(pt.x, -2.2, pt.y)
			tw.rotation.y = atan2(-pt.x, -pt.y)
			vista.add_child(tw)
			_pixel_box(tw, Vector3(0.0, h * 0.5, 0.0), Vector3(w, h, 4.8), "res://assets/sprites/maps/vista_skyline.png", Color("#c6cee8"), 0.22)
	else:
		# Emerald Bio-Lab: elevated island deck + abyssal sea + glowing emerald crystal spires
		_sector_box(vista, Vector3(0.0, -1.12, 0.0), Vector3(93.2, 2.2, 93.2), Color("#465c70"))
		_add_arena_plane(vista, Vector3(0.0, -2.4, 0.0), Vector2(280.0, 280.0), _sector_material(Color("#122e40"), false))
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-28.0, 28.0]:
				_build_walkway_prop(vista, Vector2(sx * 11.5, sz))
		for i in range(14):
			var a: float = float(i) * TAU / 14.0
			var pt: Vector2 = _vista_point(world, a, 58.0 + float(i % 3) * 8.0)
			var ch: float = 6.5 + float(i % 4) * 2.4
			var col := Color("#2dd4bf") if i % 2 == 0 else Color("#38bdf8")
			var spire: MeshInstance3D = _sector_box(vista, Vector3(pt.x, ch * 0.35 - 2.2, pt.y), Vector3(2.4, ch, 2.4), col, true)
			spire.rotation = Vector3(0.12, a, -0.10)


func _vista_point(world: SimWorld, angle: float, distance: float) -> Vector2:
	var direction: Vector2 = Vector2.from_angle(angle)
	var point: Vector2 = direction * distance
	while absf(point.x) < 54.0 and absf(point.y) < 54.0 \
			or (world.map_tier >= 2 and absf(point.x) < 54.0 and point.y < 0.0 and point.y > -84.0) \
			or (world.map_tier == 3 and point.x > 0.0 and point.x < 84.0 and absf(point.y) < 54.0):
		point += direction * 4.0
	return point


func _build_distant_crane(parent: Node3D, point: Vector2, angle: float) -> void:
	var crane := Node3D.new()
	parent.add_child(crane)
	crane.position = Vector3(point.x, -6.0, point.y)
	crane.rotation.y = angle
	var tint := Color("#414a60")
	for side: float in [-1.0, 1.0]:
		_sector_box(crane, Vector3(side * 6.0, 3.8, 0), Vector3(1.2, 9.0, 2.6), tint)
		_sector_box(crane, Vector3(side * 3.9, 7.0, 0), Vector3(5.7, 0.5, 0.8), tint).rotation.z = side * 0.48
	_sector_box(crane, Vector3(0, 8.35, 0), Vector3(17.8, 1.05, 1.3), tint)
	_sector_box(crane, Vector3(4.3, 6.6, 0), Vector3(0.19, 2.8, 0.19), Color("#5e6572"))


func _build_skyline_tower(parent: Node3D, point: Vector2, index: int) -> void:
	var tower := Node3D.new()
	parent.add_child(tower)
	tower.position = Vector3(point.x, -8.1, point.y)
	tower.rotation.y = atan2(-point.x, -point.y)
	var height: float = 8.1 + float((index * 11) % 13) * 0.95
	var width: float = 5.5 + float(index % 4) * 1.1
	var tint := Color("#2b3045") if index % 2 == 0 else Color("#29263b")
	_sector_box(tower, Vector3(0, height * 0.5, 0), Vector3(width, height, 4.6), tint)
	_sector_box(tower, Vector3(0, height + 0.45, 0), Vector3(width * 0.68, 0.9, 3.75), tint.lightened(0.14))
	var window := Color("#c38e55") if index % 3 == 0 else (Color("#826693") if index % 3 == 1 else Color("#4e8d99"))
	for i in range(2, floori(height), 2):
		for wing: float in [-1.0, 1.0]:
			if (index + i + int(wing)) % 4 != 0:
				_sector_box(tower, Vector3(wing * width * 0.25, float(i), 2.33), Vector3(width * 0.38, 0.32, 0.055), window, true)


func _build_walkway_prop(parent: Node3D, point: Vector2) -> void:
	var fixture := Node3D.new()
	parent.add_child(fixture)
	fixture.position = Vector3(point.x, 0.0, point.y)
	if _arena_style == 2:
		for i in range(3):
			var tube: MeshInstance3D = _sector_box(fixture, Vector3(0.25 * float(i - 1), 0.28 + 0.14 * float(i), 0),
				Vector3(0.14, 0.16, 2.65), Color("#618da1"))
			tube.rotation.y = 0.1 * float(i)
		_sector_box(fixture, Vector3(0, 0.3, 1.15), Vector3(0.9, 0.55, 0.25), Color("#dce6f0"))
		return

	var arm: float = -1.0 if point.x > 0.0 else 1.0
	_sector_cylinder(fixture, Vector3(0, 0.16, 0), 0.36, 0.32, Color("#3c4558"))
	_sector_cylinder(fixture, Vector3(0, 2.02, 0), 0.09, 3.8, Color("#46485a"))
	if _arena_style == 1:
		_sector_box(fixture, Vector3(0, 3.8, 0), Vector3(2.35, 0.13, 0.15), Color("#46485a"))
		for side: float in [-1.0, 1.0]:
			_sector_box(fixture, Vector3(side * 1.05, 3.55, 0), Vector3(0.33, 0.49, 0.33), Color("#efb16a"), true)
		var lamp := OmniLight3D.new()
		lamp.name = "AmberStreetLight"
		lamp.position = Vector3(0, 3.30, 0)
		lamp.light_color = Color("#ffb347")
		lamp.light_energy = 1.55
		lamp.omni_range = 14.5
		lamp.shadow_enabled = false
		lamp.visible = _visual_quality > 0
		_ambient_lamps.append(lamp)
		fixture.add_child(lamp)
	else:
		_sector_box(fixture, Vector3(arm * 0.41, 3.91, 0), Vector3(1.05, 0.14, 0.15), Color("#5f6877"))
		_sector_box(fixture, Vector3(arm * 0.87, 3.81, 0), Vector3(0.43, 0.18, 0.29), Color("#ebc18e"), true)


func _append_zone_outline(tris: Array, zone: Dictionary, kind: String, center: Vector2) -> void:
	var outline := Color("#263b54")
	var radius: float = float(zone["radius"])
	match kind:
		"boss_circle", "hopper_leap", "mortar_shell", "yuumi_zone", "belveth_trial", "healing_beacon", "map_device", "jump_pad", "gene_pod":
			if radius > 0.2:
				_append_ring(tris, center.x, center.y, radius - 0.10, radius + 0.17, 0.019, Color(outline, 0.75))
		"boss_line", "stampede_lane", "sword_wall_lane":
			var width: float = float(zone["width"])
			var length: float = float(zone["length"])
			var angle: float = float(zone["angle"])
			var edge: Vector2 = Vector2.from_angle(angle).orthogonal() * width * 0.5
			for side: float in [-1.0, 1.0]:
				var point: Vector2 = center + edge * side
				_append_oriented_rect(tris, point.x, point.y, length + 0.17, 0.15, angle, 0.022, Color(outline, 0.76))
		"boss_cone":
			var heading: float = float(zone["angle"])
			var arc: float = float(zone["arc"])
			var start: float = heading - arc * 0.5
			var last: Vector2 = center + Vector2.from_angle(start) * radius
			_append_oriented_rect(tris, (center.x + last.x) * 0.5, (center.y + last.y) * 0.5, radius, 0.16, start, 0.022, outline)
			for i in range(1, 13):
				var next: Vector2 = center + Vector2.from_angle(start + arc * float(i) / 12.0) * radius
				var delta: Vector2 = next - last
				var mid: Vector2 = last.lerp(next, 0.5)
				_append_oriented_rect(tris, mid.x, mid.y, delta.length() + 0.13, 0.16, delta.angle(), 0.022, outline)
				last = next
			_append_oriented_rect(tris, (center.x + last.x) * 0.5, (center.y + last.y) * 0.5, radius, 0.16, start + arc, 0.022, outline)


func _get_mob_foot_anchor(texture: Texture2D) -> float:
	if texture == null:
		return 0.48
	var key: String = texture.resource_path
	if _mob_foot_anchor_cache.has(key):
		return float(_mob_foot_anchor_cache[key])
	var image: Image = texture.get_image()
	if image != null:
		for row in range(image.get_height() - 1, -1, -1):
			for col in range(image.get_width()):
				if image.get_pixel(col, row).a >= 0.5:
					var anchor: float = float(row + 1) / float(image.get_height()) - 0.5
					_mob_foot_anchor_cache[key] = anchor
					return anchor
	_mob_foot_anchor_cache[key] = 0.48
	return 0.48


func _mob_part_material(tint: Color, glow: bool) -> StandardMaterial3D:
	var key := Vector2i(tint.to_rgba32(), int(glow))
	if not _mob_part_mat_cache.has(key):
		var material: StandardMaterial3D = _sector_material(tint, glow)
		material.emission_energy_multiplier = 0.43 if glow else 0.0
		_mob_part_mat_cache[key] = material
	return _mob_part_mat_cache[key]


func _make_mob_part(parent: Node3D, part_name: String, mesh: Mesh, pos: Vector3, dimensions: Vector3, tint: Color, glow: bool = false) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.name = part_name
	part.mesh = mesh
	part.material_override = _mob_part_material(tint, glow)
	part.position = pos
	part.scale = dimensions
	parent.add_child(part)
	return part


func _build_mob_rig(root: Node3D, kind: String, radius: float, height: float, elite: bool, accent: Color) -> Dictionary:
	var rig := Node3D.new()
	rig.name = "MobRig"
	root.add_child(rig)

	var biome_tint: Color = Color(GameCatalog.MAPS[_current_map_id]["accent"])
	var ring: MeshInstance3D = _make_mob_part(root, "BaseRing", _mob_base_ring_mesh, Vector3(0, 0.048, 0),
		Vector3(radius * 1.12, 0.30, radius * 1.12), Color(biome_tint, 0.43))
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var frame: Color = Color("#536a7f")
	if _arena_style == 1:
		frame = Color("#3d2e56")
	elif _arena_style == 2:
		frame = Color("#7cabc2")

	var parts: Dictionary = {"rig": rig}
	match kind:
		"shellback", "cargo_bulldozer":
			_build_mob_shield(rig, radius, height, accent, frame)
		"baneling":
			var core_mesh: Mesh = _mob_cannon_mesh if _arena_style == 0 else _mob_volatile_orb_mesh
			var core_scale := Vector3(0.92, 0.86, 0.91) * radius
			var pos := Vector3(-radius * 0.46, height * 0.84, 0.0)
			var core: MeshInstance3D = _make_mob_part(rig, "VolatileCore", core_mesh, pos, core_scale, accent, true)
			var brace: MeshInstance3D = _make_mob_part(rig, "CoreBrace", _mob_cannon_mesh, pos - Vector3(0, core_scale.y * 0.35, 0),
				Vector3(core_scale.x * 1.09, 0.09, core_scale.z * 1.09), frame)
			brace.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parts["volatile_core"] = core
			parts["volatile_scale"] = core_scale
		"spitter", "mortar_crab":
			_build_mob_cannon(rig, radius, height, accent, frame)
		"abyss_hopper", "neon_stalker":
			for side: float in [-1.0, 1.0]:
				var wing: MeshInstance3D = _make_mob_part(rig, "Thruster", _mob_fin_mesh,
					Vector3(-radius * 0.19, height * 0.56, side * radius * 0.98),
					Vector3(radius * 0.85, height * 0.22, radius * 0.33), accent, true)
				wing.rotation.y = side * 0.26
				wing.rotation.z = -0.16

	if elite:
		var insignia := Node3D.new()
		insignia.name = "EliteBase"
		root.add_child(insignia)
		var elite_ring: MeshInstance3D = _make_mob_part(insignia, "EliteRing", _mob_base_ring_mesh, Vector3(0, 0.10, 0),
			Vector3(radius * 1.33, 0.80, radius * 1.33), Color("#e4b967"), true)
		elite_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for i in range(4):
			var point: Vector2 = Vector2.from_angle(float(i) * PI * 0.5) * radius * 1.32
			var stud: MeshInstance3D = _make_mob_part(insignia, "EliteStud", _mob_fin_mesh, Vector3(point.x, 0.14, point.y),
				Vector3(0.18, 0.20, 0.18), Color("#e4b967"), true)
			stud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for side: float in [-1.0, 1.0]:
			var armor: MeshInstance3D = _make_mob_part(rig, "ShoulderPlate", _mob_fin_mesh,
				Vector3(-radius * 0.14, height * 0.69, side * radius * 0.84),
				Vector3(radius * 0.55, height * 0.25, radius * 0.52), frame)
			armor.rotation.z = -0.33
		parts["elite_ring"] = insignia

	return parts


func _build_mob_shield(rig: Node3D, radius: float, height: float, accent: Color, frame: Color) -> void:
	var pos := Vector3(radius * 0.93, height * 0.37, 0)
	if _arena_style == 2:
		var shield: MeshInstance3D = _make_mob_part(rig, "FrontShield", _mob_hex_mesh, pos,
			Vector3(height * 0.72, 0.16, radius * 1.76), Color(accent, 0.63), true)
		shield.rotation.z = PI * 0.5
		return

	var shield: MeshInstance3D = _make_mob_part(rig, "FrontShield", _mob_shield_mesh, pos,
		Vector3(0.15, height * 0.48, radius * 1.73), frame)
	shield.rotation.z = -0.16
	if _arena_style == 0:
		for side: float in [-1.0, 0.0, 1.0]:
			_make_mob_part(shield, "ShieldRivet", _mob_volatile_orb_mesh, Vector3(0.61, 0.28, side * 0.36),
				Vector3(0.22, 0.16, 0.12), Color("#f4b55c"))
	else:
		_make_mob_part(shield, "ShieldTrim", _mob_shield_mesh, Vector3(0.54, 0.30, 0), Vector3(0.12, 0.11, 0.85), accent, true)


func _build_mob_cannon(rig: Node3D, radius: float, height: float, accent: Color, frame: Color) -> void:
	var pos := Vector3(radius * 0.11, height * 0.89, -radius * 0.44)
	if _arena_style == 2:
		var lens: MeshInstance3D = _make_mob_part(rig, "CannonLens", _mob_base_ring_mesh, pos,
			Vector3(radius * 0.48, 0.65, radius * 0.48), accent, true)
		lens.rotation.z = PI * 0.5
		return

	var barrel: MeshInstance3D = _make_mob_part(rig, "CannonBarrel", _mob_cannon_mesh, pos,
		Vector3(radius * 0.43, radius * 1.04, radius * 0.43), frame)
	barrel.rotation.z = -PI * 0.38
	var rim_pos: Vector3 = pos + Vector3(radius * 0.42, radius * 0.17, 0)
	var rim: MeshInstance3D = _make_mob_part(rig, "CannonMuzzle", _mob_cannon_mesh, rim_pos,
		Vector3(radius * 0.52, radius * 0.14, radius * 0.52), accent, true)
	rim.rotation.z = barrel.rotation.z


func _sync_mob_rig(visual: Dictionary, enemy: Dictionary, elapsed: float, height: float, dt: float) -> void:
	var rig: Node3D = visual["rig"]
	if rig == null:
		return
	rig.position.y = height
	var velocity := Vector2(float(enemy["vx"]), float(enemy["vz"]))
	if velocity.length_squared() > 0.01:
		var heading: float = atan2(-velocity.y, velocity.x)
		var kind: String = str(enemy["kind"])
		if kind == "cargo_bulldozer" or kind == "shellback":
			rig.rotation.y = heading
		else:
			rig.rotation.y = lerp_angle(rig.rotation.y, heading, minf(1.0, dt * 14.0))
	var phase: float = float(enemy["anim_seed"])
	var core: MeshInstance3D = visual["volatile_core"]
	if core != null:
		var base_scale: Vector3 = visual["volatile_scale"]
		core.scale = base_scale * (1.0 + 0.11 * sin(elapsed * 10.0 + phase))
	var elite_ring: Node3D = visual["elite_ring"]
	if elite_ring != null:
		elite_ring.rotation.y = elapsed * 1.2 + phase
