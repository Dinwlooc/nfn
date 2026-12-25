## 等待房间信息层：显示房间/连接状态或错误文案，提供启动游戏与退出房间按钮。
extends Control

## 请求离开房间
## @emitter
signal leave_requested()
## 请求房主启动游戏（进入对局）
## @emitter
signal start_requested()

## 状态/错误文案标签
@onready var status_label: Label = $StatusLabel
## 启动游戏按钮（仅房主 CREATE 就绪后可见）
@onready var start_button: Button = $ButtonStart
## 退出房间按钮
@onready var leave_button: Button = $ButtonLeave

## 就绪：接线启动与退出按钮
func _ready() -> void:
	start_button.pressed.connect(_on_start_pressed)
	leave_button.pressed.connect(_on_leave_pressed)

## 显示等待房间占位状态；is_host 为真时显示启动游戏按钮
## @side_effect
func show_lobby(is_host: bool = true) -> void:
	visible = true
	status_label.text = "等待房间（骨架）" if is_host else "等待房主开始游戏"
	start_button.visible = is_host
	start_button.text = "启动游戏"
	leave_button.visible = true
	leave_button.text = "退出房间"

## 显示连接失败/解散错误文案（用户可见）
## @side_effect
func show_error(text_value: String) -> void:
	visible = true
	status_label.text = text_value
	start_button.visible = false
	leave_button.visible = false

## 按钮回调：请求启动游戏
## @signal_listener
func _on_start_pressed() -> void:
	start_requested.emit()

## 按钮回调：请求离开房间
## @signal_listener
func _on_leave_pressed() -> void:
	leave_requested.emit()
