## Buff 实验室：观测台运行既有预设判定，交互沙盒按人类编排发出实际命令并回读修饰效果。
extends FaceLab
## 处理器脚本预加载常量
const HandlerScript: Script = preload("res://lab/buff_lab/BuffLabHandler.gd")
## 交互沙盒脚本预加载常量
const SandboxScript: Script = preload("res://lab/buff_lab/BuffLabSandbox.gd")

#==字段==
## 读取区文本（观测台）
var readout: RichTextLabel = null
## 顶部状态标签
var status_label: Label = null
## 模式页签
var tabs: TabContainer = null
## 预设列表控件
var preset_list: VBoxContainer = null
## 沙盒逻辑实例
var _sandbox: RefCounted = null
## 沙盒回读文本
var _sandbox_readout: RichTextLabel = null
## 沙盒命令类型选择框
var _command_option: OptionButton = null
## 沙盒目标玩家选择框
var _player_option: OptionButton = null
## 沙盒 Buff 选择框
var _buff_option: OptionButton = null
## 沙盒数值输入框
var _value_spin: SpinBox = null
## 沙盒数值标签
var _value_label: Label = null
## 沙盒步骤列表
var _step_list: ItemList = null
## 当前选中的步骤下标
var _selected_step: int = -1

#==生命周期==
## 提供处理器
## @override
func _create_handler() -> LabHandler:
	return HandlerScript.new(data)

## 建界面：绑定静态场景树、填充预设与沙盒选项
## @override
func _build_gui() -> void:
	readout = get_node("%Readout") as RichTextLabel
	status_label = get_node("%StatusLabel") as Label
	tabs = get_node("%Tabs") as TabContainer
	preset_list = get_node("%PresetList") as VBoxContainer
	_sandbox_readout = get_node("%SandboxReadout") as RichTextLabel
	_command_option = get_node("%CommandOption") as OptionButton
	_player_option = get_node("%PlayerOption") as OptionButton
	_buff_option = get_node("%BuffOption") as OptionButton
	_value_spin = get_node("%ValueSpin") as SpinBox
	_value_label = get_node("%ValueLabel") as Label
	_step_list = get_node("%StepList") as ItemList
	_sandbox = SandboxScript.new()
	tabs.set_tab_title(0, "观测台")
	tabs.set_tab_title(1, "交互沙盒")
	_bind_actions()
	_fill_presets()
	_fill_sandbox_options()
	_sync_parameter_controls()
	_sandbox.call("reset")
	_show_sandbox_output(PackedStringArray(["初始状态", str(_sandbox.call("format_state"))]))
	_set_status("观测台就绪：点选左侧预设运行判定")

## 上报同步到读数区
## @override
func _on_reported(text: String) -> void:
	if readout == null:
		return
	readout.text = (readout.text + "\n" + text) if not readout.text.is_empty() else text

## 预设结束：读取处理器失败数与明细
## @override
func _end_preset() -> void:
	failures += int(handler.get("failed"))
	var detail: PackedStringArray = handler.get("details")
	for line: String in detail:
		lines.append(line)
		report_line(line)

#==界面装配==
## 连接按钮与列表动作
func _bind_actions() -> void:
	get_node("%ClearReadoutButton").pressed.connect(_on_clear_readout_pressed)
	preset_finished.connect(_on_preset_finished)
	get_node("%AddStepButton").pressed.connect(_on_add_step_pressed)
	get_node("%MoveUpButton").pressed.connect(_on_move_up_pressed)
	get_node("%MoveDownButton").pressed.connect(_on_move_down_pressed)
	get_node("%RemoveStepButton").pressed.connect(_on_remove_step_pressed)
	get_node("%ClearStepsButton").pressed.connect(_on_clear_steps_pressed)
	get_node("%RunSandboxButton").pressed.connect(_on_run_sandbox_pressed)
	get_node("%ResetSandboxButton").pressed.connect(_on_reset_sandbox_pressed)
	_step_list.item_selected.connect(_on_step_list_item_selected)
	_command_option.item_selected.connect(_on_command_option_item_selected)
	tabs.tab_changed.connect(_on_tabs_tab_changed)

## 重建预设按钮列
func _fill_presets() -> void:
	var labels: PackedStringArray = PackedStringArray()
	for index: int in presets.size():
		labels.append("%d. %s" % [index + 1, presets[index]])
	preset_list.call("fill", labels, _on_preset_picked)
	preset_list.call("mark_selected", -1)

## 填充沙盒下拉选项
func _fill_sandbox_options() -> void:
	for label: String in SandboxScript.STEP_NAMES:
		_command_option.add_item(label)
	for label: String in SandboxScript.PLAYER_NAMES:
		_player_option.add_item(label)
	for key: StringName in SandboxScript.BUFF_KEYS:
		_buff_option.add_item(SandboxScript.buff_label(key))
	_command_option.select(0)
	_player_option.select(0)
	_buff_option.select(0)

#==观测台==
## 点选预设：清空读数并启动该预设
func _on_preset_picked(index: int) -> void:
	if index < 0 or index >= presets.size():
		return
	readout.text = ""
	_set_status("运行观测预设：%s" % str(presets[index]))
	start_preset(presets[index])

## 预设判定完成回调
func _on_preset_finished(result: Dictionary[StringName, Variant]) -> void:
	var ok: bool = bool(result.get(&"ok", false))
	_set_status("观测结果 %s：%s（失败 %d）" % [str(result.get(&"tag", "?")), "PASS" if ok else "FAIL", int(result.get(&"failures", 0))])

## 清空观测读数
func _on_clear_readout_pressed() -> void:
	if readout != null:
		readout.text = ""
	_set_status("观测读数已清空")

#==交互沙盒==
## 添加所选步骤到序列
func _on_add_step_pressed() -> void:
	var kind: int = _command_option.selected
	var player_index: int = _player_option.selected
	var buff_key: StringName = StringName(SandboxScript.BUFF_KEYS[_buff_option.selected])
	var amount: int = int(_value_spin.value)
	_sandbox.call("add_step", kind, player_index, buff_key, amount)
	_selected_step = int(_sandbox.call("step_count")) - 1
	_refresh_step_list()
	_set_status("已添加步骤：%s" % str(_sandbox.call("get_step_label", _selected_step)))

## 选中步骤上移
func _on_move_up_pressed() -> void:
	_move_selected(-1)

## 选中步骤下移
func _on_move_down_pressed() -> void:
	_move_selected(1)

## 移动选中步骤并刷新列表
func _move_selected(delta: int) -> void:
	if _selected_step < 0:
		return
	var count: int = int(_sandbox.call("step_count"))
	var target: int = _selected_step + delta
	if target < 0 or target >= count:
		return
	_sandbox.call("move_step", _selected_step, delta)
	_selected_step = target
	_refresh_step_list()

## 删除选中步骤
func _on_remove_step_pressed() -> void:
	if _selected_step < 0:
		return
	_sandbox.call("remove_step", _selected_step)
	_refresh_step_list()
	_set_status("已删除步骤")

## 清空全部步骤
func _on_clear_steps_pressed() -> void:
	_sandbox.call("clear_steps")
	_selected_step = -1
	_refresh_step_list()
	_set_status("步骤已清空")

## 运行当前编排并显示回读
func _on_run_sandbox_pressed() -> void:
	var output_lines: PackedStringArray = _sandbox.call("run")
	_show_sandbox_output(output_lines)
	_set_status("沙盒已运行 %d 步" % int(_sandbox.call("step_count")))

## 重置沙盒状态并回显初始状态
func _on_reset_sandbox_pressed() -> void:
	_sandbox.call("reset")
	_show_sandbox_output(PackedStringArray(["初始状态", str(_sandbox.call("format_state"))]))
	_set_status("沙盒状态已重置")

## 步骤列表选中回调
func _on_step_list_item_selected(index: int) -> void:
	_selected_step = index

## 重建步骤列表显示
func _refresh_step_list() -> void:
	_step_list.clear()
	var count: int = int(_sandbox.call("step_count"))
	for index: int in count:
		_step_list.add_item("%d. %s" % [index + 1, str(_sandbox.call("get_step_label", index))])
	if _selected_step < 0 or _selected_step >= count:
		_selected_step = count - 1
	if _selected_step >= 0:
		_step_list.select(_selected_step)

## 写入沙盒回读文本
func _show_sandbox_output(output_lines: PackedStringArray) -> void:
	if _sandbox_readout == null:
		return
	_sandbox_readout.text = "\n".join(output_lines)

func _set_status(text: String) -> void:
	if status_label == null:
		return
	status_label.text = text

#==参数联动==
## 切换命令类型时联动参数控件
func _on_command_option_item_selected(_index: int) -> void:
	_sync_parameter_controls()

## 切换页签时更新状态提示
func _on_tabs_tab_changed(tab: int) -> void:
	if tab == 0:
		_set_status("观测台：点选左侧预设运行判定")
		return
	_set_status("交互沙盒：编排命令后点运行编排")

## 按命令类型启停参数控件并更新数值标签
func _sync_parameter_controls() -> void:
	var kind: int = _command_option.selected
	var uses_buff: bool = kind == SandboxScript.StepKind.APPLY_BUFF or kind == SandboxScript.StepKind.DISPEL_BUFF
	var uses_amount: bool = kind == SandboxScript.StepKind.APPLY_BUFF or kind == SandboxScript.StepKind.DRAW
	_buff_option.disabled = not uses_buff
	_value_spin.editable = uses_amount
	_value_label.text = amount_label(kind)

## 数值字段标签
## @pure
static func amount_label(kind: int) -> String:
	match kind:
		SandboxScript.StepKind.APPLY_BUFF:
			return "层数"
		SandboxScript.StepKind.DRAW:
			return "张数"
	return "不使用"

## 重载配置表后重建预设与选项
## @override
func _on_reload() -> void:
	_fill_presets()
	_set_status("配置表已重载")
