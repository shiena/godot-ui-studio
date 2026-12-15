@tool
extends RefCounted

# Flat triangles, with one vertex color per face.
var points := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()

func tri(a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	var normal := (b - a).cross(c - a).normalized()
	for point in [a, b, c]:
		points.append(point)
		normals.append(normal)
		colors.append(color)

func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	tri(a, b, c, color)
	tri(a, c, d, color)

func beam(a: Vector3, b: Vector3, width: float, color: Color, depth := -1.0) -> void:
	var axis := (b - a).normalized()
	var guide := Vector3.UP if absf(axis.y) < 0.99 else Vector3.BACK
	var u := axis.cross(guide).normalized()
	var v := axis.cross(u)
	u *= width * 0.5
	v *= (depth if depth > 0 else width) * 0.5
	var corners := [u + v, -u + v, -u - v, u - v]
	for i in 4:
		var p: Vector3 = corners[i]
		var q: Vector3 = corners[(i + 1) % 4]
		quad(a + p, a + q, b + q, b + p, color)
	quad(a - u + v, a + u + v, a + u - v, a - u - v, color)
	quad(b + u + v, b - u + v, b - u - v, b + u - v, color)

func mesh() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result

func place(parent: Node, label: String, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = label
	instance.mesh = mesh()
	instance.material_override = material
	parent.add_child(instance)
	return instance
