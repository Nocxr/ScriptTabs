@tool
extends EditorPlugin

var script_tabs: TabBar


func _enter_tree() -> void:
	print("Scene Tab 3D + Script Tabs plugin loaded")

	# When changing scenes normally, switch back to the 3D editor.
	scene_changed.connect(_on_scene_changed)

	var script_editor := EditorInterface.get_script_editor()

	# Keep our custom tabs synced with Godot's real script tabs.
	script_editor.editor_script_changed.connect(_on_script_changed)
	script_editor.script_close.connect(_on_script_closed)

	# Wait until Godot's editor UI is fully built.
	call_deferred("_setup_script_tabs")


func _exit_tree() -> void:
	if scene_changed.is_connected(_on_scene_changed):
		scene_changed.disconnect(_on_scene_changed)

	var script_editor := EditorInterface.get_script_editor()

	if script_editor.editor_script_changed.is_connected(_on_script_changed):
		script_editor.editor_script_changed.disconnect(_on_script_changed)

	if script_editor.script_close.is_connected(_on_script_closed):
		script_editor.script_close.disconnect(_on_script_closed)

	if is_instance_valid(script_tabs):
		script_tabs.queue_free()


# -------------------------------------------------------------------
# Scene tab -> 3D
# -------------------------------------------------------------------

func _on_scene_changed(scene_root: Node) -> void:
	print("Scene changed to: ", scene_root)
	call_deferred("_switch_to_3d")


func _switch_to_3d() -> void:
	# Waiting two frames was what made this work reliably before.
	await get_tree().process_frame
	await get_tree().process_frame

	print("Switching to 3D")
	EditorInterface.set_main_screen_editor("3D")


# -------------------------------------------------------------------
# Custom script tabs
# -------------------------------------------------------------------

func _setup_script_tabs() -> void:
	await get_tree().process_frame

	var scene_tabs := _find_scene_tab_bar()

	if scene_tabs == null:
		push_error("Could not find scene tabs")
		return

	script_tabs = TabBar.new()
	script_tabs.clip_tabs = false

	# Show an X only on the selected script.
	script_tabs.tab_close_display_policy = TabBar.CLOSE_BUTTON_SHOW_ACTIVE_ONLY

	script_tabs.tab_clicked.connect(_on_script_tab_clicked)
	script_tabs.tab_close_pressed.connect(_on_script_tab_close_pressed)

	# Put our script tabs directly beside Godot's scene tabs.
	var parent := scene_tabs.get_parent()

	parent.add_child(script_tabs)
	parent.move_child(
		script_tabs,
		scene_tabs.get_index() + 1
	)

	_refresh_tabs()


func _on_script_tab_clicked(index: int) -> void:
	var script_editor := EditorInterface.get_script_editor()
	var scripts := script_editor.get_open_scripts()

	if index < 0 or index >= scripts.size():
		return

	var script := scripts[index]

	EditorInterface.edit_script(script)
	EditorInterface.set_main_screen_editor("Script")

	script_tabs.current_tab = index


func _on_script_tab_close_pressed(index: int) -> void:
	var script_editor := EditorInterface.get_script_editor()
	var scripts := script_editor.get_open_scripts()

	if index < 0 or index >= scripts.size():
		return

	# First make that script the active script.
	EditorInterface.edit_script(scripts[index])
	EditorInterface.set_main_screen_editor("Script")

	await get_tree().process_frame

	# Use Godot's native Close action instead of close_file(),
	# so unsaved changes still get Godot's normal warning.
	if not _invoke_native_script_close(script_editor):
		push_error("Could not invoke native Script Editor Close action")


# -------------------------------------------------------------------
# Script tab synchronization
# -------------------------------------------------------------------

func _on_script_changed(_script: Script) -> void:
	# Wait until Godot updates its internal open-script state.
	await get_tree().process_frame
	_refresh_tabs()


func _on_script_closed(_script: Script) -> void:
	# script_close happens before the script disappears from the list.
	await get_tree().process_frame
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
		var current_index := open_scripts.find(current_script)

		if current_index != -1:
			script_tabs.current_tab = current_index


# -------------------------------------------------------------------
# Native script close
# -------------------------------------------------------------------

func _invoke_native_script_close(script_editor: ScriptEditor) -> bool:
	var popup := _find_script_close_popup(script_editor)

	if popup == null:
		return false

	for i in popup.item_count:
		if popup.get_item_text(i) == "Close":
			popup.id_pressed.emit(
				popup.get_item_id(i)
			)
			return true

	return false


func _find_script_close_popup(node: Node) -> PopupMenu:
	if node is PopupMenu:
		var popup := node as PopupMenu

		var has_close := false
		var has_close_all := false

		for i in popup.item_count:
			var text := popup.get_item_text(i)

			if text == "Close":
				has_close = true

			elif text == "Close All":
				has_close_all = true

		if has_close and has_close_all:
			return popup

	for child in node.get_children():
		var found := _find_script_close_popup(child)

		if found != null:
			return found

	return null


# -------------------------------------------------------------------
# Find Godot's scene TabBar
# -------------------------------------------------------------------

func _find_scene_tab_bar() -> TabBar:
	var root := EditorInterface.get_base_control()
	var open_scene_paths := EditorInterface.get_open_scenes()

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
