@tool
extends RefCounted

const Geometry = preload("geometry.gd")
const CABIN := Vector3(10.7, 15.4, -31.0)
const STONE := Color("#423048")
var rng := RandomNumberGenerator.new()
var noise := FastNoiseLite.new()
var ground := Geometry.new()
var trees: Array[Transform3D] = []
var nearby: Array[Transform3D] = []

func build(parent: Node3D, seed_value: int, terrain: Material, forest: Material) -> void:
	rng.seed = seed_value
	noise.seed = seed_value
	noise.frequency = 0.042
	noise.fractal_octaves = 3
	for i in 5:
		_range(i)
	for side in [-1, 1]:
		_bank(side)
	_headland()
	ground.place(parent, "Valley", terrain)
	_pines(parent, forest)

# Each band has a crest, broken buttresses, a front slope and a rear slope.
func _range(index: int) -> void:
	var depth: float = [404, 324, 254, 194, 161][index]
	var center: float = [-0.14, -0.10, -0.22, -0.06, -0.12][index]
	var floor_height: float = [0.064, 0.056, 0.038, 0.030, 0.011][index]
	var previous := PackedVector3Array()
	var peak := 0.0
	for i in range(-32, 33):
		var x := depth * (float(i) + rng.randf_range(-0.31, 0.31)) * 0.043
		var slope := clampf(absf(x / depth - center) * 1.85, 0.0, 1.0)
		var roughness := noise.get_noise_2d(x * 0.46, depth) * 0.097 + rng.randf_range(-0.009, 0.009)
		peak = floor_height + slope * (0.174 - index * 0.011) + roughness * (0.28 + slope)
		var h := maxf(1.5, peak * depth)
		var z := -depth * rng.randf_range(0.975, 1.025)
		var row := PackedVector3Array()
		for k in 5:
			var dz: float = [-0.083, 0, 0.042, 0.096, 0.17][k]
			var y: float = [-4.0, h, h * rng.randf_range(0.51,0.94), h * rng.randf_range(0.20,0.60), -4.0][k]
			row.append(Vector3(x + rng.randf_range(-0.017,0.017) * depth, y, z + depth * dz))
		if i > -32:
			for k in 4:
				ground.quad(previous[k], previous[k+1], row[k+1], row[k], Color("#62364a").darkened(index * 0.055))
		previous = row

func _shore(side: int, d: float) -> float:
	var bend := sin(d * 0.119 + side * 0.7) * 0.14 + sin(d * 0.047 + 0.6) * 0.09
	var half := 0.43 - 0.00152 * d + bend + noise.get_noise_2d(d, side * 16) * 0.13
	return d * (-0.097 + side * half)

func _bank(side: int) -> void:
	var previous := PackedVector3Array()
	for j in 80:
		var d := 3.0 + j * 2.24
		var x := _shore(side, d)
		var row := PackedVector3Array()
		for k in 20:
			var distance := k * (1.6 + d * 0.016)
			var p := Vector3(x + side * distance, 0.0, -d)
			p.z += rng.randf_range(-1.05, 1.05)
			var rise := 0.36 + noise.get_noise_2d(p.x, p.z) * 0.39
			if side > 0:
				rise *= 0.79
			p.y = -1.6 if k == 0 else distance * rise + rng.randf_range(-0.5, 0.3)
			row.append(p)
			if j == 0 or k == 0:
				continue
			var a := previous[k-1]
			var b := row[k-1]
			var c := row[k]
			var e := previous[k]
			var rock := STONE.darkened(rng.randf_range(0.06, 0.34))
			if side > 0:
				ground.quad(a, b, c, e, rock)
			else:
				ground.quad(e, c, b, a, rock)
			if distance > d * 0.66 + 5.0 or d < 15.0:
				continue
			var amount := 3 if d > 70 else 2
			for n in amount:
				var third := b if rng.randf() < 0.5 else e
				var anchor := a.lerp(c, rng.randf()).lerp(third, rng.randf() * 0.85)
				if anchor.y < 0.95 or anchor.y > 31.0 or anchor.distance_to(CABIN) < 5.0:
					continue
				_tree(anchor, rng.randf_range(1.2, 4.5) + minf(1.7, anchor.y * 0.09))
		previous = row

func _tree(position: Vector3, height: float) -> void:
	var width := rng.randf_range(0.29, 0.45) * height
	var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(width, height, width))
	var batch := nearby if position.z > -45.0 and height > 2.8 else trees
	batch.append(Transform3D(basis, position - Vector3.UP * 0.6))

# A fixed ledge keeps the lookout accessible across all terrain seeds.
func _headland() -> void:
	var previous := PackedVector3Array()
	for i in 45:
		var angle := TAU * (i % 44) / 44.0
		var out := Vector3(cos(angle), 0, sin(angle))
		var row := PackedVector3Array()
		row.append(CABIN + Vector3.UP * 0.05)
		for k in 5:
			var radius: float = [3.8, 4.7, 5.7, 7.3, 9.4][k]
			var drop: float = [0, 0.45, 3.7, 10.0, 17.5][k]
			var pt := CABIN + out * radius * (1.0 if i % 44 == 0 else rng.randf_range(0.91, 1.08))
			pt.y -= drop * (1.0 if i % 44 == 0 else rng.randf_range(0.90, 1.1))
			row.append(pt)
			if k in [1, 2] and (out.x > 0.42 or out.z < -0.4):
				var height := rng.randf_range(2.4, 6.1)
				_tree(pt, height * (0.43 if out.z < -0.4 else 1.0))
			if k in [2, 3, 4] and out.z > 0.11 and rng.randf() > 0.17:
				for n in 4:
					var sapling := pt.lerp(row[k], rng.randf())
					_tree(sapling, rng.randf_range(1.8, 5.8) * (0.66 if k == 2 else 1.2))
			if k == 1 and out.z > 0.07 and out.x < 0.16:
				_tree(pt, rng.randf_range(0.9, 2.5))
		if i:
			ground.tri(CABIN, row[1], previous[1], STONE)
			for k in range(1, 5):
				ground.quad(previous[k], row[k], row[k+1], previous[k+1], STONE.darkened(rng.randf_range(0.14, 0.45)))
		previous = row
	for side in [-1, 1]:
		for i in 45:
			var d := rng.randf_range(10.0, 24.0)
			var pos := Vector3(side * d * rng.randf_range(0.38, 0.75), rng.randf_range(-0.3, 1.8), -d)
			var height := rng.randf_range(8.5, 14.2)
			if side == 1 and pos.x < d * 0.5:
				height *= 0.73
			_tree(pos, height)

	# A near wooded crest frames the lake. These trees have the strongest parallax.
	for i in 150:
		var d := rng.randf_range(12.0, 18.0)
		var x := rng.randf_range(-0.94, 0.99)
		var height := 22.0 - d * (0.527 - 0.23 * absf(x) - 0.035 * x + rng.randf_range(-0.051, 0.06))
		_tree(Vector3(d*x, 0.0, -d), height)
	for x: float in [-0.68,-0.619,-0.566,-0.533,0.491,0.555,0.65]:
		_tree(Vector3(15 * x, 0, -15), rng.randf_range(17.3, 20.2))

func _pines(parent: Node3D, material: Material) -> void:
	var pine := Geometry.new()
	var bark := Color("#10182b")
	pine.beam(Vector3.ZERO, Vector3.UP * 0.92, 0.064, bark)
	for level in 6:
		var base := level * 0.13 + 0.095
		var radius := 0.505 - 0.068 * level
		var tip := Vector3.UP * minf(1.0, base + 0.285 - 0.006 * level)
		for j in 7:
			var a := TAU * j / 7 + level
			var b := TAU * (j + 1) / 7 + level
			var edge := Vector3(cos(a) * radius, base, sin(a) * radius)
			var next := Vector3(cos(b) * radius, base, sin(b) * radius)
			var middle := edge.lerp(next, 0.5) + Vector3.UP * 0.068
			pine.tri(tip, middle, edge, bark)
			pine.tri(tip, next, middle, Color("#12192e"))
	_scatter(parent, material, "FirGrove", pine.mesh(), trees)
	_scatter(parent, material, "NearBoughs", _detailed_pine(), nearby)

# Drooping fans overlap the central crown. Outer vertices respond most to gusts.
func _detailed_pine() -> ArrayMesh:
	var fir := Geometry.new()
	var trunk := Color("#10182b")
	var dark := Color("#0d1626")
	var tip_color := Color("#1d2642")
	for j in 5:
		fir.beam(Vector3.UP * (0.18 * j), Vector3.UP * (0.18 * (j + 1)), 0.058 - j * 0.009, trunk)
	for tier in 10:
		var y := 0.14 + tier * 0.078
		var width := 0.47 - tier * 0.034
		var top := Vector3.UP * minf(y + 0.149, 1.0)
		for j in 10:
			var angle := (j + tier * 0.39) * TAU / 10
			var out := Vector3(cos(angle), 0, sin(angle))
			var across := Vector3(-out.z,0,out.x)
			var reach := width * (0.99 + 0.16 * sin(j * 33.0 + tier * 4.3))
			var base := Vector3.UP * y
			var v := out * reach
			var left := base + v * 0.56 - across * width * 0.25
			var right := base + v * 0.56 + across * width * 0.25
			var spine := base + v * 0.54 + Vector3.UP * 0.035
			var end := base + v - Vector3.UP * (0.024 + 0.019 * sin(angle * 3.0))
			fir.tri(top,left,spine,dark)
			fir.tri(top,spine,right,tip_color)
			fir.tri(spine,left,end,trunk)
			fir.tri(right,spine,end,tip_color)
			fir.tri(left,spine, end.lerp(left, 0.42) - Vector3.UP * 0.024,dark)
			fir.tri(spine,right, end.lerp(right, 0.42) - Vector3.UP * 0.024,trunk)
	# A short leader and smaller, offset whorls break up the pointed silhouette.
	for i in 4:
		var y := 0.87 + i * 0.033
		var radius := 0.128 - 0.027 * i
		for j in 7:
			var angle := (j + i * 0.4) * TAU / 7.0
			var edge := Vector3(cos(angle) * radius, y - 0.014, sin(angle) * radius)
			var mid := Vector3(cos(angle + 0.45) * radius * 0.55, y, sin(angle + 0.45) * radius * 0.55)
			var next := Vector3(cos(angle + TAU / 7) * radius, y - 0.014, sin(angle + TAU / 7) * radius)
			var apex := Vector3.UP * minf(y + 0.068, 1.02)
			fir.tri(apex,mid,edge,dark)
			fir.tri(apex,next,mid,trunk)
	return fir.mesh()

func _scatter(parent: Node3D, material: Material, label: String, mesh: ArrayMesh, transforms: Array[Transform3D]) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = transforms.size()
	for i in transforms.size():
		batch.set_instance_transform(i, transforms[i])
	var grove := MultiMeshInstance3D.new()
	grove.name = label
	grove.multimesh = batch
	grove.material_override = material
	parent.add_child(grove)
