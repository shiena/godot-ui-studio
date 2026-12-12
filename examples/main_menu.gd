extends CenterContainer

var count := 0

func count_up() -> void:
	count += 1
	$VStack/Count.text = str(count)
