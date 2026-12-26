class_name TouchScroll
extends ScrollContainer
## Vertical ScrollContainer that a finger can drag from anywhere on its content. Buttons, text fields and
## RichTextLabels stop the pointer by default (MOUSE_FILTER_STOP), so the press never reached the
## container and only the thin scroll bar worked: here they pass it on. A drag cancels the button under
## the finger. Sliders keep the drag, or scrolling would change their value.

const DEADZONE := 12  # Pixels a finger may move and still count as a tap


func _init() -> void:
	horizontal_scroll_mode = SCROLL_MODE_DISABLED
	scroll_deadzone = DEADZONE
	follow_focus = true  # Keyboard and gamepad


func _enter_tree() -> void:
	get_tree().node_added.connect(_on_node_added)


func _exit_tree() -> void:
	get_tree().node_added.disconnect(_on_node_added)


func _on_node_added(node: Node) -> void:
	"""Any control added at any depth, also later (e.g. the volume sliders' labels)"""
	if node is Control and node.mouse_filter == MOUSE_FILTER_STOP and is_ancestor_of(node):
		if not node is Slider and not node is ScrollBar:
			node.mouse_filter = MOUSE_FILTER_PASS
		if node is LineEdit:  # Consumes the press even when it passes events: scroll from its drag events
			if not node.gui_input.is_connected(_on_field_input):
				node.gui_input.connect(_on_field_input)


func _on_field_input(event: InputEvent) -> void:
	if event is InputEventScreenDrag:
		scroll_vertical -= roundi(event.relative.y)
