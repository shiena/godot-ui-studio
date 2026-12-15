class_name StudioTestMeter
extends Label

signal changed(amount: int)

@export var labels: Array[String] = []
@export var stats: Dictionary[String, int] = {}
@export var bounds := Rect2()
@export var tags := PackedStringArray()
@export var values := {}
@export var amount := 0
@export_enum("Compact", "Full size") var density: String = "Compact"

func display(value: int) -> void:
	text = str(value)
