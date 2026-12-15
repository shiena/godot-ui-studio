@tool
extends SubViewport

const Geometry = preload("geometry.gd")
const Terrain = preload("terrain.gd")
const Lookout = preload("lookout.gd")
const Facets = preload("facets.gdshader")
const SkyShader = preload("sky.gdshader")
const WaterShader = preload("water.gdshader")
const Decoration = preload("panel.gd")

var sun := DirectionalLight3D.new()
var camera := Camera3D.new()
var mirror := SubViewport.new()
var reflection_camera := Camera3D.new()
var land := Node3D.new()
var flock := Node3D.new()
var clouds := Node3D.new()
var materials: Array[ShaderMaterial] = []
var water: ShaderMaterial
var solid: ShaderMaterial
var trees: ShaderMaterial
var state: Node
var clock: Label
var elapsed := 0.0
var drift := 0.0
var heading := 0.0
var wind := 0.0
var cloud_offset := 0.0
var terrain_seed := -1

func _ready() -> void:
	var root := get_parent().get_parent()
	state = root.get_node("UIState")
	clock = root.find_child("Clock",true,false) as Label
	Decoration.decorate(root)
	world_3d = World3D.new()
	render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	positional_shadow_atlas_size = 0
	msaa_3d = Viewport.MSAA_4X
	add_child(camera)
	camera.far = 1200
	camera.current = true
	mirror.name = "LakeReflection"
	mirror.world_3d = world_3d
	mirror.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	mirror.positional_shadow_atlas_size = 0
	add_child(mirror)
	mirror.add_child(reflection_camera)
	reflection_camera.far = camera.far
	reflection_camera.cull_mask = 1
	reflection_camera.current = true
	size_changed.connect(_resize)
	_resize()
	_sky_and_lake()
	add_child(sun)
	sun.name = "Sunlight"
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 82.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	solid = _material(Facets)
	trees = _material(Facets)
	trees.set_shader_parameter("forest", true)
	add_child(land)
	Lookout.new().build(self, Terrain.CABIN, solid)
	_create_clouds()
	_create_birds()
	state.changed.connect(_adjust)
	_adjust()
	_animate()

func _resize() -> void:
	mirror.size = Vector2i(maxi(2, size.x / 2), maxi(2, size.y / 2))

func _material(shader: Shader) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = shader
	materials.append(mat)
	return mat

func _sky_and_lake() -> void:
	var sky := MeshInstance3D.new()
	sky.name = "SkyDome"
	var sphere := SphereMesh.new()
	sphere.radius = 850.0
	sphere.height = 1700.0
	sky.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sky.mesh = sphere
	sky.material_override = _material(SkyShader)
	add_child(sky)
	var lake := MeshInstance3D.new()
	lake.name = "Lake"
	var surface := PlaneMesh.new()
	surface.size = Vector2(480, 400)
	lake.mesh = surface
	lake.position.z = -160.0
	# The mirrored camera only sees layer 1, never its own texture.
	lake.layers = 2
	lake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water = _material(WaterShader)
	water.set_shader_parameter("mirror", mirror.get_texture())
	lake.material_override = water
	add_child(lake)

func _create_clouds() -> void:
	clouds.name = "Clouds"
	add_child(clouds)
	var cloud := _material(Facets)
	cloud.set_shader_parameter("cloud", true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 431
	for i in 24:
		var geo := Geometry.new()
		var length := rng.randf_range(78, 215)
		var height := rng.randf_range(3.0, 14.0)
		var a := Vector3.ZERO
		var b := Vector3.ZERO
		var c := Vector3.ZERO
		for j in 15:
			var t := j / 14.0
			var x := (t - 0.5) * length
			var w := sin(t * PI) * (0.76 + sin(t * 9.0 + i) * 0.35)
			var base := Vector3(x, -height * w * 0.08, -length * 0.055 * w)
			var peak := Vector3(x, w * height * rng.randf_range(0.64, 1.23), 0)
			var lip := Vector3(x, w * height * rng.randf_range(0.03, 0.15), length * 0.10 * w)
			if j:
				geo.quad(a, b, peak, base, Color.WHITE)
				geo.quad(b, c, lip, peak, Color.WHITE)
				geo.quad(c, a, base, lip, Color.WHITE)
			a = base
			b = peak
			c = lip
		var puff := geo.place(clouds, "Wisp%d" % i, cloud)
		puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		puff.position = Vector3(rng.randf_range(-600, 600), rng.randf_range(78.0, 231.0), -rng.randf_range(515, 590))
		if i == 1:
			puff.position = Vector3(190, 169, -520)
			puff.scale = Vector3(2.1,2.5,0.32)
		if i == 2:
			puff.position = Vector3(-300, 138, -530)
			puff.scale = Vector3(1.7,2.9,0.31)
		puff.set_meta("origin", puff.position.x)

func _create_birds() -> void:
	flock.name = "Swallows"
	add_child(flock)
	var bird := _material(Facets)
	bird.set_shader_parameter("bird", true)
	var geo := Geometry.new()
	for side in [-1, 1]:
		var elbow := Vector3(side * 0.41, 0.31, 0)
		var tip := Vector3(side * 1.16, 0.23, -0.14)
		var tail := Vector3(0, -0.13, 0.26)
		geo.tri(Vector3.FORWARD * 0.22, elbow, tail, Color.WHITE)
		geo.tri(elbow, tip, tail, Color.WHITE)
	for i in 9:
		var wing := geo.place(flock, "Swallow%d" % i, bird)
		wing.position = Vector3(i * 2.6, sin(i * 3.86) * 1.86 - absf(i - 4) * 0.36, -67 + sin(1.8 * i) * 7.0)
		wing.rotation.y = -0.45
		wing.scale = Vector3.ONE * (0.75 + (i % 3) * 0.22)

func _value(key: String, fallback: float) -> float:
	var value = state.get_value(key)
	return float(value) if value is float or value is int else fallback

func _adjust(_key := "", _value_changed: Variant = null) -> void:
	var hour := clampf(_value("time_of_day", 18), 8, 21)
	if clock:
		clock.text = "%02d:%02d" % [int(hour),roundi(fmod(hour,1.0) * 60)]
	var h := (_value("sun_height", 52) - 52.0) * 0.00293
	var elevation := 0.129 + h + (0.21 * sin((18.0 - hour) * PI / 12.0) if hour < 18.0 else (18.0 - hour) * 0.168)
	var azimuth := -0.102 + maxf(18.0 - hour, 0.0) * 0.029
	var direction := Vector3(azimuth, elevation, -1.0).normalized()
	sun.look_at(-Vector3(azimuth, maxf(elevation, 0.045), -1.0), Vector3.UP)
	var day := 1.0 - smoothstep(15.2, 18.1, hour)
	var night := smoothstep(18.6, 20.5, hour)
	wind = clampf(_value("wind", 42) / 100.0, 0.0, 1.0)
	for mat in materials:
		mat.set_shader_parameter("sun_dir", direction)
		mat.set_shader_parameter("daylight", day)
		mat.set_shader_parameter("night", night)
		mat.set_shader_parameter("mist", _value("fog",48) / 100.0)
		mat.set_shader_parameter("breeze", wind)
	water.set_shader_parameter("reflection", _value("reflection", 84) / 100.0)
	camera.fov = clampf(_value("fov", 55), 43, 68)
	reflection_camera.fov = camera.fov
	heading = deg_to_rad(_value("angle", 0))
	flock.visible = state.get_value("show_birds") != false
	cloud_offset = (_value("cloud_position", 34) - 34) * 3.9
	var coverage := _value("cloud_cover", 52) * 0.01
	for i in clouds.get_child_count():
		clouds.get_child(i).visible = i < coverage * clouds.get_child_count()
	var next_seed := clampi(int(_value("landscape_seed", 17)), 1, 99)
	if next_seed != terrain_seed:
		terrain_seed = next_seed
		for node in land.get_children():
			node.free()
		Terrain.new().build(land, terrain_seed, solid, trees)

func _process(delta: float) -> void:
	elapsed += delta
	drift += delta * sqrt(wind)
	trees.set_shader_parameter("wind_clock", drift * 2.64)
	water.set_shader_parameter("wind_clock", drift)
	_animate()

func _animate() -> void:
	camera.position = Vector3(sin(elapsed * 0.14) * 0.66, 22.0 + sin(elapsed * 0.22) * 0.13, 0)
	camera.rotation = Vector3(-0.059, -heading - camera.position.x * 0.005, 0)
	reflection_camera.position = camera.position * Vector3(1, -1, 1)
	reflection_camera.rotation = camera.rotation * Vector3(-1, 1, 1)
	for puff in clouds.get_children():
		puff.position.x = wrapf(float(puff.get_meta("origin")) + cloud_offset + drift * 5.4, -600.0, 600.0)
	flock.position = Vector3(-32 + sin(elapsed * 0.17) * 17.0, 32.5 + sin(elapsed * 0.36) * 2.0, sin(elapsed * 0.26) * 4)
