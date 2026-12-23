class_name TapeRecording
extends Resource
## What is on a cassette: pieces that play one after another, with a short gap between them.

## Seconds of silence after each piece.
const GAP := 2.0

@export var pieces: Array[AudioStream]


func length() -> float:
	var total := 0.0
	for piece in pieces:
		total += piece.get_length() + GAP
	return total


## The piece at a place on the tape and the seconds into it, which pass its end in a gap.
func at(seconds: float) -> Dictionary:
	var left := maxf(0.0, seconds)
	for piece in pieces:
		var span := piece.get_length() + GAP
		if left < span:
			return {"piece": piece, "into": left, "silent": left >= piece.get_length()}
		left -= span
	return {}
