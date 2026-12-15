class_name StudioTestMeter
extends Label

signal changed(amount: int)

@export var amount := 0

func display(value: int) -> void:
	text = str(value)
