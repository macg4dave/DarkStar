class_name WritingTool
extends Resource
## What a held thing can mark or wipe, set on its PropDefinition.

## Which surfaces take it, such as marker, pen or wiper.
@export var kind: StringName
@export var colour := Color.BLACK
## Width of a line in metres.
@export var width := 0.001
## The point that touches the surface, measured from the origin of the body. Pens lie along X.
@export var tip: Vector3
## Metres that one pass cleans. Zero for things that write. A wiper lies flat on its base.
@export var wipes := Vector2.ZERO
