@tool
extends RefCounted

const GOLD := Color("#ffbb74")
const INK := Color("#1a263a")

static func decorate(root: Control) -> void:
	# Keep the demo on the game theme when hosted by an editor dock.
	if Engine.is_editor_hint() and root.theme == null:
		root.theme = ThemeDB.get_default_theme()
	var guides := root.get_node_or_null("Guides") as Control
	if guides:
		guides.draw.connect(func():
			for i: int in [1, 2]:
				var p := guides.size * (i / 3.0)
				guides.draw_line(Vector2(p.x,0), Vector2(p.x,guides.size.y), Color(1,1,1,0.60), 1.5)
				guides.draw_line(Vector2(0,p.y), Vector2(guides.size.x,p.y), Color(1,1,1,0.60), 1.5))
	var mark := root.find_child("Emblem",true,false) as Control
	if mark:
		mark.draw.connect(func():
			mark.draw_circle(Vector2(25,7),5,GOLD,true,-1,true)
			mark.draw_polyline(PackedVector2Array([Vector2(1,26),Vector2(12,5),Vector2(23,26),Vector2(1,26)]),GOLD,3,true)
			mark.draw_polyline(PackedVector2Array([Vector2(18,26),Vector2(24,16),Vector2(30,26),Vector2(21,26)]),GOLD,3,true))
	var knob := _pill(17, 17, GOLD)
	var hot := _pill(17, 17, Color("#fff1bd"))
	for slider in root.find_children("*","HSlider",true,false):
		slider.add_theme_icon_override("grabber",knob)
		slider.add_theme_icon_override("grabber_highlight",hot)
	var on := _pill(44,24,GOLD,32)
	var off := _pill(44,24,Color("#44556d"),12)
	for toggle in root.find_children("*","CheckButton",true,false):
		toggle.add_theme_icon_override("checked",on)
		toggle.add_theme_icon_override("unchecked",off)

static func _pill(w: int, h: int, color: Color, knob_x := 0) -> ImageTexture:
	var image := Image.create_empty(w,h,false,Image.FORMAT_RGBA8)
	var r := h * 0.5
	for y in h:
		for x in w:
			var point := Vector2(x+0.5,y+0.5)
			var center := Vector2(clampf(point.x,r,w-r),r)
			var c := color
			if knob_x:
				var mix_weight := smoothstep(9.3,8.3,point.distance_to(Vector2(knob_x,r)))
				c = color.lerp(INK if knob_x > w/2 else Color.WHITE,mix_weight)
			c.a = clampf(r + 0.5 - point.distance_to(center),0,1)
			image.set_pixel(x,y,c)
	return ImageTexture.create_from_image(image)
