extends Node
## Keep legacy UI coordinates stable while expanding the visible canvas.
const DESIGN := Vector2(1280, 720)
var scene_root: Control
var backgrounds: Array[WeakRef] = []
var modal_canvas: CanvasLayer
var modal_overlay: Control
var modal_scrim: ColorRect
var viewport: Viewport

func attach(root: Control) -> void:
	scene_root = root
	viewport = root.get_viewport()
	root.add_child(self, false, Node.INTERNAL_MODE_BACK)
	root.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	root.size = DESIGN
	viewport.size_changed.connect(_layout)
	_layout()

func cover(control: Control) -> void:
	backgrounds.append(weakref(control))
	_layout()

func set_modal(layer: CanvasLayer, panel: Control) -> void:
	modal_canvas = layer
	modal_overlay = panel
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	panel.size = DESIGN
	modal_scrim = ColorRect.new()
	modal_scrim.color = Color(0, 0, 0, 0.68)
	modal_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(modal_scrim)
	layer.move_child(modal_scrim, 0)
	# The existing overlay supplies the buttons; avoid doubling its dimmer.
	if panel is ColorRect:
		panel.color = Color.TRANSPARENT
	panel.visibility_changed.connect(_sync_modal)
	_sync_modal()
	_layout()

func _sync_modal() -> void:
	if is_instance_valid(modal_scrim) and is_instance_valid(modal_overlay):
		modal_scrim.visible = modal_overlay.visible

func _layout() -> void:
	if not is_instance_valid(viewport):
		return
	var available := viewport.get_visible_rect().size
	var margin := (available - DESIGN) * 0.5
	viewport.canvas_transform = Transform2D(0.0, margin)
	for i in range(backgrounds.size() - 1, -1, -1):
		var control := backgrounds[i].get_ref() as Control
		if not is_instance_valid(control) or control.is_queued_for_deletion():
			backgrounds.remove_at(i)
			continue
		control.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		control.position = -margin
		control.size = available
	if is_instance_valid(modal_canvas):
		modal_canvas.offset = margin
	if is_instance_valid(modal_scrim):
		modal_scrim.position = -margin
		modal_scrim.size = available

func _exit_tree() -> void:
	if is_instance_valid(viewport):
		if viewport.size_changed.is_connected(_layout):
			viewport.size_changed.disconnect(_layout)
		viewport.canvas_transform = Transform2D.IDENTITY
