class_name SoundLibrary
extends RefCounted
## Canonical registry of multi-variation CC0 foley AudioStreamRandomizer banks for every object
## material and interaction state. Uses RANDOM_NO_REPEATS to avoid repetitive "machine-gun" hits.

const FOLEY := "res://assets/sound/foley/"
const OFFICE := "res://assets/office/"

static var _banks: Dictionary[StringName, AudioStreamRandomizer] = {}

static var _specs: Dictionary[StringName, Dictionary] = {
	# --- Impacts by material and energy tier ---
	&"wood_impact_light": {
		"paths": [
			FOLEY + "foley_impact_wood_light_000.ogg",
			OFFICE + "office_impact_wood_light_001.ogg",
			FOLEY + "foley_impact_wood_light_002.ogg",
			FOLEY + "foley_impact_wood_light_003.ogg",
		],
		"pitch": 1.07, "vol": 1.5,
	},
	&"wood_impact_medium": {
		"paths": [
			FOLEY + "foley_impact_wood_medium_000.ogg",
			FOLEY + "foley_impact_wood_medium_001.ogg",
			FOLEY + "foley_impact_wood_medium_002.ogg",
			FOLEY + "foley_impact_wood_medium_003.ogg",
		],
		"pitch": 1.06, "vol": 1.5,
	},
	&"wood_impact_heavy": {
		"paths": [
			FOLEY + "foley_impact_wood_heavy_000.ogg",
			FOLEY + "foley_impact_wood_heavy_001.ogg",
			FOLEY + "foley_impact_wood_heavy_002.ogg",
		],
		"pitch": 1.05, "vol": 1.5,
	},
	&"cardboard_impact_light": {
		"paths": [
			FOLEY + "foley_impact_soft_medium_000.ogg",
			FOLEY + "foley_impact_soft_medium_001.ogg",
			FOLEY + "foley_impact_plank_medium_000.ogg",
		],
		"pitch": 1.08, "vol": 1.5,
	},
	&"cardboard_impact_medium": {
		"paths": [
			FOLEY + "foley_impact_plank_medium_000.ogg",
			FOLEY + "foley_impact_plank_medium_001.ogg",
			FOLEY + "foley_impact_plank_medium_002.ogg",
		],
		"pitch": 1.07, "vol": 1.5,
	},
	&"cardboard_impact_heavy": {
		"paths": [
			FOLEY + "foley_impact_soft_heavy_000.ogg",
			FOLEY + "foley_impact_soft_heavy_001.ogg",
			FOLEY + "foley_impact_plank_medium_002.ogg",
		],
		"pitch": 1.05, "vol": 1.5,
	},
	&"metal_impact_light": {
		"paths": [
			FOLEY + "foley_impact_metal_light_000.ogg",
			FOLEY + "foley_impact_metal_light_001.ogg",
			FOLEY + "foley_impact_metal_light_002.ogg",
			FOLEY + "foley_impact_metal_light_003.ogg",
		],
		"pitch": 1.07, "vol": 1.5,
	},
	&"metal_impact_medium": {
		"paths": [
			FOLEY + "foley_impact_metal_medium_000.ogg",
			FOLEY + "foley_impact_metal_medium_001.ogg",
			FOLEY + "foley_impact_metal_medium_002.ogg",
			FOLEY + "foley_impact_metal_medium_003.ogg",
		],
		"pitch": 1.06, "vol": 1.5,
	},
	&"metal_impact_heavy": {
		"paths": [
			FOLEY + "foley_impact_metal_heavy_000.ogg",
			FOLEY + "foley_impact_metal_heavy_001.ogg",
			FOLEY + "foley_impact_metal_heavy_002.ogg",
		],
		"pitch": 1.05, "vol": 1.5,
	},
	&"ceramic_impact_light": {
		"paths": [
			FOLEY + "foley_impact_plate_light_000.ogg",
			FOLEY + "foley_impact_plate_light_001.ogg",
			FOLEY + "foley_impact_plate_light_002.ogg",
			FOLEY + "foley_impact_plate_light_003.ogg",
		],
		"pitch": 1.06, "vol": 1.5,
	},
	&"ceramic_impact_medium": {
		"paths": [
			FOLEY + "foley_impact_plate_medium_000.ogg",
			FOLEY + "foley_impact_plate_medium_001.ogg",
			FOLEY + "foley_impact_plate_medium_002.ogg",
			FOLEY + "foley_impact_plate_medium_003.ogg",
		],
		"pitch": 1.05, "vol": 1.5,
	},
	&"ceramic_impact_heavy": {
		"paths": [
			FOLEY + "foley_impact_plate_heavy_000.ogg",
			FOLEY + "foley_impact_plate_heavy_001.ogg",
			FOLEY + "foley_impact_plate_heavy_002.ogg",
		],
		"pitch": 1.05, "vol": 1.5,
	},
	&"glass_impact_light": {
		"paths": [
			OFFICE + "office_impact_glass_light_000.ogg",
			FOLEY + "foley_impact_glass_light_001.ogg",
			FOLEY + "foley_impact_glass_light_002.ogg",
			FOLEY + "foley_impact_glass_light_003.ogg",
		],
		"pitch": 1.06, "vol": 1.5,
	},
	&"glass_impact_medium": {
		"paths": [
			FOLEY + "foley_impact_glass_medium_000.ogg",
			FOLEY + "foley_impact_glass_medium_001.ogg",
			FOLEY + "foley_impact_glass_medium_002.ogg",
		],
		"pitch": 1.05, "vol": 1.5,
	},
	&"plastic_impact_light": {
		"paths": [
			FOLEY + "foley_impact_generic_light_000.ogg",
			FOLEY + "foley_impact_generic_light_001.ogg",
			FOLEY + "foley_impact_generic_light_002.ogg",
			FOLEY + "foley_impact_generic_light_003.ogg",
		],
		"pitch": 1.08, "vol": 1.5,
	},
	&"plastic_impact_medium": {
		"paths": [
			FOLEY + "foley_impact_generic_light_000.ogg",
			FOLEY + "foley_impact_generic_light_001.ogg",
			FOLEY + "foley_impact_wood_light_000.ogg",
			OFFICE + "office_impact_wood_light_001.ogg",
		],
		"pitch": 1.12, "vol": 2.2,
	},
	&"soft_impact_medium": {
		"paths": [
			FOLEY + "foley_impact_soft_medium_000.ogg",
			FOLEY + "foley_impact_soft_medium_001.ogg",
			OFFICE + "office_impact_soft_medium_002.ogg",
			FOLEY + "foley_impact_soft_medium_003.ogg",
		],
		"pitch": 1.08, "vol": 1.5,
	},
	&"soft_impact_heavy": {
		"paths": [
			FOLEY + "foley_impact_soft_heavy_000.ogg",
			FOLEY + "foley_impact_soft_heavy_001.ogg",
			FOLEY + "foley_impact_soft_heavy_002.ogg",
		],
		"pitch": 1.06, "vol": 1.5,
	},
	# --- Paper, books, fabric ---
	&"paper_rustle": {
		"paths": [
			OFFICE + "office_book_flip1.ogg",
			FOLEY + "foley_book_flip_2.ogg",
			FOLEY + "foley_book_flip_3.ogg",
		],
		"pitch": 1.08, "vol": 1.5,
	},
	&"book_place": {
		"paths": [
			OFFICE + "office_book_place1.ogg",
			FOLEY + "foley_book_place_2.ogg",
			FOLEY + "foley_book_place_3.ogg",
		],
		"pitch": 1.06, "vol": 1.5,
	},
	&"book_open": {
		"paths": [FOLEY + "foley_book_open.ogg", OFFICE + "office_book_flip1.ogg"],
		"pitch": 1.05, "vol": 1.0,
	},
	&"book_close": {
		"paths": [FOLEY + "foley_book_close.ogg", FOLEY + "foley_book_place_2.ogg"],
		"pitch": 1.05, "vol": 1.0,
	},
	&"fabric_rustle": {
		"paths": [
			OFFICE + "office_cloth1.ogg",
			FOLEY + "foley_cloth_2.ogg",
			FOLEY + "foley_cloth_3.ogg",
			FOLEY + "foley_cloth_4.ogg",
		],
		"pitch": 1.08, "vol": 1.5,
	},
	# --- Handling (pickup & gentle set-down) ---
	&"handle_soft": {
		"paths": [
			FOLEY + "foley_handle_leather_1.ogg",
			FOLEY + "foley_handle_leather_2.ogg",
			FOLEY + "foley_drop_leather.ogg",
		],
		"pitch": 1.08, "vol": 1.5,
	},
	&"handle_metal": {
		"paths": [
			FOLEY + "foley_handle_coins_1.ogg",
			FOLEY + "foley_handle_coins_2.ogg",
			FOLEY + "foley_metal_pot_1.ogg",
			FOLEY + "foley_metal_pot_2.ogg",
			FOLEY + "foley_metal_pot_3.ogg",
		],
		"pitch": 1.07, "vol": 1.5,
	},
	# --- Mechanisms, doors, drawers, controls ---
	&"creak": {
		"paths": [
			OFFICE + "office_creak1.ogg",
			FOLEY + "foley_creak_2.ogg",
			FOLEY + "foley_creak_3.ogg",
		],
		"pitch": 1.07, "vol": 1.5,
	},
	&"drawer_open": {
		"paths": [
			FOLEY + "foley_door_open_1.ogg",
			FOLEY + "foley_door_open_2.ogg",
		],
		"pitch": 1.06, "vol": 1.5,
	},
	&"drawer_close": {
		"paths": [
			FOLEY + "foley_door_close_1.ogg",
			FOLEY + "foley_door_close_2.ogg",
			FOLEY + "foley_door_close_3.ogg",
		],
		"pitch": 1.06, "vol": 1.5,
	},
	&"click": {
		"paths": [
			OFFICE + "office_metal_click.ogg",
			FOLEY + "foley_tick_001.ogg",
			FOLEY + "foley_tick_002.ogg",
			FOLEY + "foley_tick_004.ogg",
		],
		"pitch": 1.12, "vol": 2.0,
	},
	&"switch_on": {
		"synth_switch": true,
		"pitch": 1.08, "vol": 1.8,
	},
	&"switch_off": {
		"synth_switch": false,
		"pitch": 1.08, "vol": 1.8,
	},
	&"toggle": {
		"synth_switch": true,
		"pitch": 1.12, "vol": 2.0,
	},
	&"tick": {
		"paths": [
			FOLEY + "foley_tick_001.ogg",
			FOLEY + "foley_tick_002.ogg",
			FOLEY + "foley_tick_004.ogg",
		],
		"pitch": 1.06, "vol": 1.2,
	},
	&"scratch": {
		"paths": [
			FOLEY + "foley_scratch_001.ogg",
			FOLEY + "foley_scratch_002.ogg",
			FOLEY + "foley_scratch_003.ogg",
			FOLEY + "foley_scratch_004.ogg",
		],
		"pitch": 1.14, "vol": 2.4,
	},
	&"metal_click": {
		"paths": [OFFICE + "office_metal_click.ogg"],
		"synth_switch": true,
		"pitch": 1.10, "vol": 1.8,
	},
	&"metal_latch": {
		"paths": [OFFICE + "office_metal_latch.ogg", OFFICE + "office_metal_click.ogg"],
		"pitch": 1.10, "vol": 1.8,
	},
	# --- Footsteps ---
	&"footstep_carpet": {
		"paths": [
			OFFICE + "office_footstep_carpet_000.ogg",
			OFFICE + "office_footstep_carpet_001.ogg",
			OFFICE + "office_footstep_carpet_002.ogg",
			FOLEY + "foley_footstep_carpet_003.ogg",
			FOLEY + "foley_footstep_carpet_004.ogg",
		],
		"pitch": 1.06, "vol": 1.5,
	},
	&"footstep_wood": {
		"paths": [
			FOLEY + "foley_footstep_wood_000.ogg",
			FOLEY + "foley_footstep_wood_001.ogg",
			FOLEY + "foley_footstep_wood_002.ogg",
			FOLEY + "foley_footstep_wood_003.ogg",
		],
		"pitch": 1.06, "vol": 1.5,
	},
}


## Return the cached AudioStreamRandomizer for a named bank.
static func bank(id: StringName) -> AudioStreamRandomizer:
	if _banks.has(id):
		return _banks[id]
	var spec: Dictionary = _specs.get(id, _specs[&"plastic_impact_light"])
	var rand := AudioStreamRandomizer.new()
	rand.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
	rand.random_pitch = maxf(float(spec.get("pitch", 1.12)), 1.10)
	rand.random_volume_offset_db = maxf(float(spec.get("vol", 2.2)), 2.0)
	for path: String in spec.get("paths", []):
		if ResourceLoader.exists(path):
			var stream := load(path) as AudioStream
			if stream:
				rand.add_stream(-1, stream, 1.0)
	if spec.has("synth_switch"):
		var turned_on := bool(spec["synth_switch"])
		for v in 5:
			rand.add_stream(-1, Synth.mechanical_switch(turned_on, v), 1.0)
	_banks[id] = rand
	return rand


## Resolve the best sound bank for a (material, state) pair.
## Supported states: impact_light, impact_medium, impact_heavy, pickup, place, rustle,
## scrape, roll.
static func material_stream(acoustic_class: StringName, state: StringName,
		variant := 0) -> AudioStream:
	if state == &"scrape":
		return Synth.scrape_loop(acoustic_class, variant % 3)
	if state == &"roll":
		return Synth.roll_loop(acoustic_class, variant % 3)
	return bank(_resolve_bank_id(acoustic_class, state))


## All registered bank names (for integrity tests).
static func bank_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for k: StringName in _specs.keys():
		ids.append(k)
	return ids


## Release cached AudioStreamRandomizer banks (called during test teardown to avoid exit leaks).
static func clear_cache() -> void:
	_banks.clear()


static func _resolve_bank_id(kind: StringName, state: StringName) -> StringName:
	match state:
		&"pickup":
			match kind:
				&"paper": return &"paper_rustle"
				&"fabric", &"carpet": return &"fabric_rustle"
				&"metal": return &"handle_metal"
				&"ceramic": return &"ceramic_impact_light"
				&"glass": return &"glass_impact_light"
				&"cardboard": return &"book_place"
				_: return &"handle_soft"
		&"place":
			match kind:
				&"paper": return &"paper_rustle"
				&"cardboard": return &"book_place"
				&"wood": return &"wood_impact_light"
				&"ceramic": return &"ceramic_impact_light"
				&"glass": return &"glass_impact_light"
				&"metal": return &"metal_impact_light"
				&"fabric", &"carpet", &"rubber": return &"soft_impact_medium"
				_: return &"plastic_impact_light"
		&"rustle":
			match kind:
				&"paper": return &"paper_rustle"
				&"fabric", &"carpet": return &"fabric_rustle"
				_: return &"scratch"
		&"impact_light":
			match kind:
				&"wood": return &"wood_impact_light"
				&"cardboard": return &"cardboard_impact_light"
				&"metal": return &"metal_impact_light"
				&"ceramic": return &"ceramic_impact_light"
				&"glass": return &"glass_impact_light"
				&"paper": return &"paper_rustle"
				&"rubber", &"fabric", &"carpet": return &"soft_impact_medium"
				_: return &"plastic_impact_light"
		&"impact_medium":
			match kind:
				&"wood": return &"wood_impact_medium"
				&"cardboard": return &"cardboard_impact_medium"
				&"metal": return &"metal_impact_medium"
				&"ceramic": return &"ceramic_impact_medium"
				&"glass": return &"glass_impact_medium"
				&"paper": return &"paper_rustle"
				&"rubber", &"fabric", &"carpet": return &"soft_impact_medium"
				_: return &"plastic_impact_medium"
		&"impact_heavy":
			match kind:
				&"wood": return &"wood_impact_heavy"
				&"cardboard": return &"cardboard_impact_heavy"
				&"metal": return &"metal_impact_heavy"
				&"ceramic": return &"ceramic_impact_heavy"
				&"glass": return &"glass_impact_medium"
				&"paper": return &"book_place"
				&"rubber", &"fabric", &"carpet": return &"soft_impact_heavy"
				_: return &"wood_impact_medium"
	return &"plastic_impact_light"
