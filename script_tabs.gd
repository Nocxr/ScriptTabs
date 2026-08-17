@tool
extends EditorPlugin


var script_tabs: TabBar
var scene_tabs: TabBar

var setup_in_progress := false
var plugin_active := false


func _enter_tree() -> void:
	print("Script Tabs plugin loaded")

	plugin_active = true

	if not scene_changed.is_connected(_on_scene_changed):
		scene_changed.connect(_on_scene_changed)

	var script_editor := EditorInterface.get_script_editor()

	if not script_editor.editor_script_changed.is_connected(_on_script_changed):
		script_editor.editor_script_changed.connect(_on_script_changed)

	if not script_editor.script_close.is_connected(_on_script_closed):
		script_editor.script_close.connect(_on_script_closed)

	# Godot's scene-tab UI may not exist yet during editor startup.
	call_deferred("_ensure_script_tabs")


func _exit_tree() -> void:
	plugin_active = false

	if scene_changed.is_connected(_on_scene_changed):
		scene_changed.disconnect(_on_scene_changed)

	if is_instance_valid(scene_tabs):
		if scene_tabs.tab_clicked.is_connected(_on_scene_tab_clicked):
			scene_tabs.tab_clicked.disconnect(_on_scene_tab_clicked)

	var script_editor := EditorInterface.get_script_editor()

	if script_editor.editor_script_changed.is_connected(_on_script_changed):
		script_editor.editor_script_changed.disconnect(_on_script_changed)

	if script_editor.script_close.is_connected(_on_script_closed):
		script_editor.script_close.disconnect(_on_script_closed)

	if is_instance_valid(script_tabs):
		script_tabs.queue_free()

	script_tabs = null
	scene_tabs = null
	setup_in_progress = false


# -------------------------------------------------------------------
# Scene tab -> 3D
# -------------------------------------------------------------------

func _on_scene_changed(_scene_root: Node) -> void:
	# If startup happened before the scene-tab UI existed,
	# this gives us another chance to create our custom tabs.
	call_deferred("_ensure_script_tabs")

	call_deferred("_switch_to_3d")


func _on_scene_tab_clicked(_index: int) -> void:
	# Unlike scene_changed, this also fires if the user clicks
	# the scene tab that is already selected.
	call_deferred("_switch_to_3d")


func _switch_to_3d() -> void:
	# Waiting two frames makes the editor switch reliably.
	await get_tree().process_frame
	await get_tree().process_frame

	if not plugin_active:
		return

	EditorInterface.set_main_screen_editor("3D")


# -------------------------------------------------------------------
# Custom script tabs
# -------------------------------------------------------------------

func _ensure_script_tabs() -> void:
	if not plugin_active:
		return

	# Already set up.
	if is_instance_valid(script_tabs):
		_refresh_tabs()
		return

	# Prevent multiple startup/script-change callbacks from all
	# running their own retry loops.
	if setup_in_progress:
		return

	setup_in_progress = true

	# The editor UI is built asynchronously during startup.
	# Wait until the real scene TabBar exists.
	while plugin_active:
		var found_scene_tabs := _find_scene_tab_bar()

		if found_scene_tabs != null:
			_create_script_tabs(found_scene_tabs)
			setup_in_progress = false
			return

		await get_tree().process_frame

	setup_in_progress = false


func _create_script_tabs(found_scene_tabs: TabBar) -> void:
	if not plugin_active:
		return

	if is_instance_valid(script_tabs):
		return

	# Keep a reference to Godot's real scene TabBar.
	scene_tabs = found_scene_tabs

	# This fires even when clicking the currently-selected scene tab.
	if not scene_tabs.tab_clicked.is_connected(_on_scene_tab_clicked):
		scene_tabs.tab_clicked.connect(_on_scene_tab_clicked)

	script_tabs = TabBar.new()
	script_tabs.name = "CustomScriptTabs"

	script_tabs.clip_tabs = false

	# Show an X only on the selected script.
	script_tabs.tab_close_display_policy = (
		TabBar.CLOSE_BUTTON_SHOW_ACTIVE_ONLY
	)

	script_tabs.tab_clicked.connect(
		_on_script_tab_clicked
	)

	script_tabs.tab_close_pressed.connect(
		_on_script_tab_close_pressed
	)

	# Put our script tabs directly beside Godot's scene tabs.
	var parent := scene_tabs.get_parent()

	parent.add_child(script_tabs)

	parent.move_child(
		script_tabs,
		scene_tabs.get_index() + 1
	)

	print("Script Tabs: Custom tabs created")

	_refresh_tabs()


func _on_script_tab_clicked(index: int) -> void:
	var script_editor := EditorInterface.get_script_editor()
	var scripts := script_editor.get_open_scripts()

	if index < 0 or index >= scripts.size():
		return

	var script := scripts[index]

	EditorInterface.edit_script(script)
	EditorInterface.set_main_screen_editor("Script")

	if is_instance_valid(script_tabs):
		script_tabs.current_tab = index


func _on_script_tab_close_pressed(index: int) -> void:
	var script_editor := EditorInterface.get_script_editor()
	var scripts := script_editor.get_open_scripts()

	if index < 0 or index >= scripts.size():
		return

	var script := scripts[index]
	var path := script.resource_path

	# Don't close unsaved scripts automatically.
	var unsaved_files := script_editor.get_unsaved_files()

	if path in unsaved_files:
		push_warning(
			"Script has unsaved changes. Save it before closing: "
			+ path
		)

		EditorInterface.edit_script(script)
		EditorInterface.set_main_screen_editor("Script")
		return

	script_editor.close_file(path)

	await get_tree().process_frame

	if not plugin_active:
		return

	_refresh_tabs()


# -------------------------------------------------------------------
# Script tab synchronization
# -------------------------------------------------------------------

func _on_script_changed(_script: Script) -> void:
	# Godot may have loaded the plugin before the scene-tab UI.
	# Make sure our custom TabBar exists.
	call_deferred("_ensure_script_tabs")

	# Wait until Godot updates its internal script state.
	await get_tree().process_frame

	if not plugin_active:
		return

	_refresh_tabs()


func _on_script_closed(_script: Script) -> void:
	# script_close happens before the script disappears from the list.
	await get_tree().process_frame

	if not plugin_active:
		return

	_refresh_tabs()


func _refresh_tabs() -> void:
	if not is_instance_valid(script_tabs):
		return

	script_tabs.clear_tabs()

	var script_editor := EditorInterface.get_script_editor()
	var open_scripts := script_editor.get_open_scripts()

	for script: Script in open_scripts:
		script_tabs.add_tab(
			script.resource_path.get_file()
		)

	# Match our highlighted tab to Godot's currently active script.
	var current_script := script_editor.get_current_script()

	if current_script != null:
		var current_index := open_scripts.find(
			current_script
		)

		if current_index != -1:
			script_tabs.current_tab = current_index


# -------------------------------------------------------------------
# Find Godot's scene TabBar
# -------------------------------------------------------------------

func _find_scene_tab_bar() -> TabBar:
	var root := EditorInterface.get_base_control()
	var open_scene_paths := EditorInterface.get_open_scenes()

	# Avoid accidentally matching some unrelated empty TabBar
	# while Godot is still starting.
	if open_scene_paths.is_empty():
		return null

	var scene_names: Array[String] = []

	for path in open_scene_paths:
		scene_names.append(
			path.get_file().get_basename()
		)

	return _find_matching_scene_tab_bar(
		root,
		scene_names
	)


func _find_matching_scene_tab_bar(
	node: Node,
	scene_names: Array[String]
) -> TabBar:
	if node is TabBar:
		var tab_bar := node as TabBar

		if (
			tab_bar.get_parent() is HBoxContainer
			and tab_bar.tab_count == scene_names.size()
		):
			var matches := true

			for i in tab_bar.tab_count:
				if tab_bar.get_tab_title(i) != scene_names[i]:
					matches = false
					break

			if matches:
				return tab_bar

	for child in node.get_children():
		var found := _find_matching_scene_tab_bar(
			child,
			scene_names
		)

		if found != null:
			return found

	return null
