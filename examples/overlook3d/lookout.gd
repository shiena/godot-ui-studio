@tool
extends RefCounted

const Geometry = preload("geometry.gd")
const WOOD := Color("#1c1b30")
const LIGHT := Color("#ffbc52")
const TRIM := Color("#894334")
const STEEL := Color("#111529")
var parts := Geometry.new()

func build(parent: Node, anchor: Vector3, material: Material) -> void:
	# Four braced trestles, a wraparound gallery, and a glazed lantern room.
	for i in 4:
		var turn := Basis(Vector3.UP, i * PI / 2.0)
		var a := turn * Vector3(-1.62, -0.27, 1.62)
		var b := turn * Vector3(-1.21, 6.4, 1.21)
		var c := turn * Vector3(1.62, -0.27, 1.62)
		var d := turn * Vector3(1.21, 6.4, 1.21)
		parts.beam(a, b, 0.28, WOOD)
		for j in 2:
			var low := 0.09 + 0.43 * j
			var high := low + 0.43
			parts.beam(a.lerp(b,low), c.lerp(d,low), 0.17, WOOD)
			parts.beam(a.lerp(b,low), c.lerp(d,high), 0.13, STEEL)
			parts.beam(a.lerp(b,high), c.lerp(d,low), 0.13, STEEL)
		side(turn, 6.28, 2.45, 0.18, TRIM)
		side(turn, 6.38, 2.45, 0.19, STEEL)
		side(turn, 7.29, 2.40, 0.063, STEEL)
		side(turn, 6.86, 2.40, 0.034, STEEL)
		for j in 8:
			var rail := turn * Vector3(-2.4 + j * 0.6, 6.38, 2.4)
			parts.beam(rail, rail + Vector3.UP * 0.92, 0.048, STEEL)
		side(turn, 7.39, 1.60, 0.10, TRIM)
		side(turn, 8.52, 2.01, 0.14, WOOD)
		for j in 6:
			var x := -1.57 + 0.628 * j
			var bottom := turn * Vector3(x, 7.32, 1.60)
			parts.beam(bottom, bottom + Vector3.UP * 1.2, 0.069, STEEL)
		var corner := turn * Vector3(-2.1,8.57,2.1)
		var end := turn * Vector3(2.1,8.57,2.1)
		parts.tri(corner, end, Vector3.UP * 9.65, TRIM if i == 3 else WOOD)
	parts.beam(Vector3.UP * 6.29, Vector3.UP * 6.45, 4.86, WOOD)
	parts.beam(Vector3.UP * 6.42, Vector3.UP * 7.48, 3.16, WOOD)
	parts.beam(Vector3.UP * 7.48, Vector3.UP * 8.52, 3.16, LIGHT)
	parts.beam(Vector3(-0.92, 8.31, 0.43),Vector3(-0.92, 11.45, 0.43),0.055,STEEL)
	parts.beam(Vector3(-0.92, 10.9, 0.43), Vector3(-0.23, 10.9, 0.43),0.048,STEEL)
	parts.beam(Vector3(-0.88, 10.9, 0.43), Vector3(-0.88, 10.52, 0.43),0.54,TRIM,0.055)
	_stairs(Vector3(1.85, 0.16, 2.48), Vector3(-2.04, 3.16, 2.48))
	_stairs(Vector3(-2.04, 3.16, 2.48), Vector3(1.85, 6.44, 2.48))
	parts.beam(Vector3(-2.50,3.14,2.48), Vector3(-1.64,3.14,2.48),0.92,WOOD,0.15)
	var tower := parts.place(parent, "Lookout", material)
	tower.position = anchor
	tower.rotation.y = -0.17
	_wires(parent, anchor, material)

func side(turn: Basis, y: float, r: float, size: float, color: Color) -> void:
	parts.beam(turn * Vector3(-r,y,r), turn * Vector3(r,y,r), size, color)

func _stairs(a: Vector3, b: Vector3) -> void:
	for side_index: int in [-1, 1]:
		var delta := Vector3.BACK * 0.37 * side_index
		parts.beam(a + delta, b + delta, 0.15, WOOD)
		parts.beam(a + delta + Vector3.UP, b + delta + Vector3.UP, 0.053, STEEL)
		for j in 5:
			var post := a.lerp(b,j * 0.25) + delta
			parts.beam(post, post + Vector3.UP, 0.061, STEEL)
	for j in 16:
		var step := a.lerp(b, j / 16.0)
		parts.beam(step - Vector3.BACK * 0.4, step + Vector3.BACK * 0.4, 0.26, WOOD, 0.07)

func _wires(parent: Node, anchor: Vector3, material: Material) -> void:
	var wire := Geometry.new()
	var start := anchor + Vector3(2.90, 7.0, 0.0)
	var end := Vector3(20.0, 21.2, -22.0)
	for pole in [start, end]:
		wire.beam(pole, pole - Vector3.UP * 17, 0.135, WOOD)
		wire.beam(pole - Vector3(0.57,0.22,0), pole + Vector3(0.57,-0.22,0), 0.092, WOOD)
	for i in 3:
		var offset := Vector3(0.47 * (i-1), -0.22, 0.0)
		var last := start + offset
		for j in range(1,25):
			var t := j / 24.0
			var pt := start.lerp(end, t) + offset
			pt.y += (cosh(t - 0.5) - cosh(0.5)) * (12 + i)
			wire.beam(last, pt, 0.033, STEEL)
			last = pt
	wire.place(parent, "PowerLines", material)
