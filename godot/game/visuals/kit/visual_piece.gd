class_name VisualPiece
extends MeshInstance3D
## One rigid piece of a model: its primitive part children are authored in the
## scene (so they can be edited in the editor) and baked into this node's single
## mesh when the owning VisualRig is ready, so the piece costs one draw call.
## Pivots and markers are siblings or children that are not primitive parts, and
## are kept. Baked meshes are cached per scene and piece path, so every instance
## of a scene shares one mesh. A piece wears its rig's shared material: the
## hull's (player mech, bosses) or the hostile one every regular enemy shares
## (#135), so the material never adds a draw call. The hit flash and the kill
## dissolve are instance uniforms on that same material (MaterialFx, #196).

const HULL_MATERIAL: ShaderMaterial = preload("res://game/visuals/kit/hull_material.tres")
const HOSTILE_MATERIAL: ShaderMaterial = preload("res://game/visuals/kit/hostile_material.tres")

static var _cache: Dictionary[StringName, ArrayMesh] = {}

## The shared material this piece wears (set by bake()).
var look_material: ShaderMaterial = HULL_MATERIAL


## Bake the primitive part children into this piece's mesh, free them, and
## wear `material`. An empty cache_key disables caching (for pieces built
## outside a saved scene).
func bake(
	palette: Dictionary[StringName, Color],
	cache_key: StringName,
	material: ShaderMaterial = HULL_MATERIAL
) -> void:
	var parts: Array[MeshInstance3D] = primitive_parts()
	var baked: ArrayMesh = null
	if cache_key != &"" and _cache.has(cache_key):
		baked = _cache[cache_key]
	else:
		baked = MeshBaker.bake(parts, palette)
		if cache_key != &"" and baked != null:
			_cache[cache_key] = baked
	for part: MeshInstance3D in parts:
		remove_child(part)
		part.free()
	mesh = baked
	look_material = material
	material_override = look_material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## The direct children that are primitive parts (not pieces, pivots or markers).
func primitive_parts() -> Array[MeshInstance3D]:
	var parts: Array[MeshInstance3D] = []
	for child: Node in get_children():
		if child is VisualPiece:
			continue
		var part: MeshInstance3D = child as MeshInstance3D
		if part != null and part.mesh is PrimitiveMesh:
			parts.append(part)
	return parts


## The hit flash: 0 shows the look, 1 white (faded in between).
func set_flash(amount: float) -> void:
	set_instance_shader_parameter(MaterialFx.FLASH, clampf(amount, 0.0, 1.0))


## The hit flash shown now (0..1).
func flash() -> float:
	return _instance_float(MaterialFx.FLASH)


## The kill dissolve: 0 whole, 1 gone.
func set_dissolve(amount: float) -> void:
	set_instance_shader_parameter(MaterialFx.DISSOLVE, clampf(amount, 0.0, 1.0))


## The kill dissolve shown now (0..1).
func dissolve() -> float:
	return _instance_float(MaterialFx.DISSOLVE)


## A boss's energy shield over this piece (#196, hull.gdshader): how far up
## it shows, how far its break has gone, and its ripple (where, world space,
## and how long ago). 0 strength and no break hides it.
func set_shield(
	strength: float, break_progress: float, ripple_at: Vector3, ripple_age: float
) -> void:
	set_instance_shader_parameter(MaterialFx.SHIELD, clampf(strength, 0.0, 1.0))
	set_instance_shader_parameter(MaterialFx.SHIELD_BREAK, clampf(break_progress, 0.0, 1.0))
	set_instance_shader_parameter(MaterialFx.RIPPLE_AT, ripple_at)
	set_instance_shader_parameter(MaterialFx.RIPPLE_AGE, ripple_age)


## The shield's strength shown on this piece now (0..1).
func shield() -> float:
	return _instance_float(MaterialFx.SHIELD)


func _instance_float(param: StringName) -> float:
	var value: Variant = get_instance_shader_parameter(param)
	return value if value is float else 0.0
