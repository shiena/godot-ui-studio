extends Control

const Valley = preload("valley.gd")

func _ready() -> void:
	# Wait for UIState to apply the initial bindings before formatting the clock.
	ready.connect(func(): $Landscape.add_child(Valley.new()), CONNECT_ONE_SHOT)
