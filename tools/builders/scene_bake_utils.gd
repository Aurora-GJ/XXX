extends RefCounted

## Shared helpers for the bake-time scene builders (tools/bake_scenes.gd).


## Saves a generated resource to its own file and binds it to that path, so scenes packed
## afterwards reference the file instead of embedding a copy.
static func save_external(resource: Resource, path: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var err: Error = ResourceSaver.save(resource, path)
	if err != OK:
		push_error("SceneBakeUtils: failed to save %s (error %d)" % [path, err])
		return
	resource.take_over_path(path)


## Packs a built node tree into a PackedScene file. Every descendant gets the root as owner,
## so the whole tree is stored in the .tscn and editable in the Godot editor.
static func pack_and_save(root: Node, path: String) -> Error:
	_assign_owner(root, root)
	var packed: PackedScene = PackedScene.new()
	var err: Error = packed.pack(root)
	if err != OK:
		push_error("SceneBakeUtils: failed to pack %s (error %d)" % [path, err])
		return err
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	err = ResourceSaver.save(packed, path)
	if err != OK:
		push_error("SceneBakeUtils: failed to save %s (error %d)" % [path, err])
	return err


static func _assign_owner(node: Node, scene_root: Node) -> void:
	for child in node.get_children():
		child.owner = scene_root
		# Instanced sub-scenes keep their own internals; only the instance root is owned here.
		if child.scene_file_path.is_empty():
			_assign_owner(child, scene_root)
