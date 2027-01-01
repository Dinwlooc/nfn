## Buff 规则实验室处理器：在无渲染条件下验证节点0/1系统层契约与燃烧-点燃链路。
extends LabHandler
class_name BuffLabHandler
## 摧毁组件脚本
const DestroyXScript: Script = preload("res://resource/default/data/CardModifier/Component/ComponentDestroyX.gd")
## 遍历变异探针脚本
const ProbeScript: Script = preload("res://lab/buff_lab/MutationProbeModifier.gd")

## 失败断言数
var failed: int = 0
## 断言输出行
var details: PackedStringArray = PackedStringArray()
## 被检查的集合
var _checks: int = 0

## 解析预设资源
func resolve_preset(_name: StringName, path: String) -> Resource:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	return load(path)

## 执行预设：运行节点0/1全链路判据
func apply(_preset: Resource, _target: Node) -> void:
	failed = 0
	_checks = 0
	details = PackedStringArray()
	_run_node1()

## 判据主体：资源加载、Buff 生命周期、燃烧转化、点燃伤害、弃牌清理与燃烧牌结算
func _run_node1() -> void:
	var burn: BuffData = GlobalConfig.load_resource(&"buffs", &"burn") as BuffData
	var ignite: BuffData = GlobalConfig.load_resource(&"buffs", &"ignite") as BuffData
	_expect(burn != null and burn.buff_name == &"burn", "burn BuffData 实载")
	_expect(ignite != null and ignite.buff_name == &"ignite", "ignite BuffData 实载")
	var paths: PackedStringArray = GlobalConfig.get_cards_list()
	var found_card: bool = false
	for path: String in paths:
		if path.ends_with("default_ignite_strike.tres"):
			found_card = true
	_expect(found_card, "cards.cfg 展开含 ignite_strike")
	var found_fireball: bool = false
	for path: String in paths:
		if path.ends_with("default_fireball.tres"):
			found_fireball = true
	_expect(found_fireball, "cards.cfg 展开含 fireball")
	var card_data: CardData = load("res://resource/default/data/Card/default_ignite_strike.tres") as CardData
	_expect(card_data != null, "ignite_strike CardData 实载")
	if not burn or not ignite or not card_data:
		return
	var state: GameState = GameState.new()
	var bus: CommandBus = CommandBus.new()
	var queued: Array[BehaviorCommand] = []
	bus.new_behavior.connect(func(cmd: BehaviorCommand) -> void: queued.append(cmd))
	var player: Player = state.player_manager.add_player(-1)
	var defender: Player = state.player_manager.add_player(-1)
	state.area_registry.create_areas_for_player(player)
	state.area_registry.create_areas_for_player(defender)
	var card1: Card = _build_card(card_data, player, 10)
	var card2: Card = _build_card(card_data, player, 11)
	var card3: Card = _build_card(card_data, player, 12)
	_apply_buff(state, player, burn, 7, player)
	var burn_buff: Buff = state.buff_manager.get_buff(player, &"burn")
	_expect(burn_buff != null and burn_buff.stack_count == 7, "施加7层燃烧")
	_expect(burn_buff != null and player.has_buff_id(burn_buff.get_instance_id()), "Item.buff_ids 同步")
	_expect(state.buff_manager.instances.has(burn_buff.get_instance_id()) and burn_buff.host_item == player, "instances 为唯一实例源且宿主引用一致")
	_draw(state, bus, queued, player, card1)
	_expect(state.buff_manager.has_buff(card1, &"ignite"), "抽1触发点燃")
	_expect(state.buff_manager.get_buff(player, &"burn") != null and state.buff_manager.get_buff(player, &"burn").stack_count == 2, "燃烧7→2")
	_draw(state, bus, queued, player, card2)
	_expect(not state.buff_manager.has_buff(card2, &"ignite"), "不足5不再点燃")
	_apply_buff(state, player, burn, 5, player)
	_draw(state, bus, queued, player, card3)
	_expect(state.buff_manager.has_buff(card3, &"ignite") and state.buff_manager.has_buff(card1, &"ignite"), "再抽点燃新牌且不扰旧点燃")
	_expect(state.buff_manager.get_buff(player, &"burn").stack_count == 2, "燃烧再次扣5")
	var hp_before: int = player.HP
	_play(state, bus, queued, player, card1)
	var damage_tagged: bool = false
	var self_damage: bool = false
	for cmd: BehaviorCommand in queued:
		if cmd is DamageCommand:
			var dctx: DamageCommand.Context = cmd._context as DamageCommand.Context
			self_damage = dctx.health_damage == 2 and dctx.source_player_id == 0
			damage_tagged = dctx.damage_tags.has(&"high_temp") and dctx.damage_tags.has(&"no_source")
			break
	_expect(self_damage, "点燃自伤2点无源")
	_expect(damage_tagged, "点燃伤害含 high_temp/no_source")
	for index: int in range(queued.size() - 1, -1, -1):
		_run_command(queued[index], state)
	queued.clear()
	_expect(player.HP == hp_before - 2, "打出扣2生命")
	_expect(not state.buff_manager.has_buff(card1, &"ignite") and card1.buff_ids.is_empty(), "打出解除点燃无残留")
	var ignite_mod: Modifier = load("res://resource/default/data/CardModifier/IgniteDamageModifier.tres") as Modifier
	_expect(ignite_mod != null and not card1.command_modifiers.get_modifiers().has(ignite_mod), "点燃修饰器卸挂")
	_apply_buff(state, card2, ignite, 1, player)
	var hp_discard: int = player.HP
	var discard: AreaDiscard = AreaDiscard.new()
	var dctx: CardMoveCommand.Context = CardMoveCommand.Context.new()
	dctx.target_area = discard
	dctx.moved_cards = [card2]
	CardMoveCommand.do_move_in(dctx, state)
	_expect(not state.buff_manager.has_buff(card2, &"ignite") and card2.buff_ids.is_empty(), "弃牌解除点燃无残留")
	_expect(player.HP == hp_discard, "弃牌不触发点燃伤害")
	var card4: Card = _build_card(card_data, player, 13)
	var defence: AreaDefence = AreaDefence.new(defender)
	var sctx: SettleCommand.Context = SettleCommand.Context.new()
	sctx.phase = SettleCommand.Context.Phase.PREPARE
	sctx.set_defensive_area(defence)
	sctx.set_attacker(player)
	sctx.settle_card = card4
	defence.cards_add([card4])
	sctx.phase = SettleCommand.Context.Phase.DAMAGE
	queue_clear(queued)
	card4.command_modifiers.process_modifiers(sctx, state, bus, card4, 3)
	_expect(sctx.damage_tags.has(&"high_temp"), "燃烧牌结算伤害含 high_temp")
	sctx.phase = SettleCommand.Context.Phase.EFFECT
	queue_clear(queued)
	card4.command_modifiers.process_modifiers(sctx, state, bus, card4, 4)
	for cmd: BehaviorCommand in queued:
		_run_command(cmd, state)
	queued.clear()
	_expect(state.buff_manager.has_buff(defender, &"burn") and state.buff_manager.get_buff(defender, &"burn").stack_count == 7, "燃烧牌结算施加7层燃烧")
	_expect(state.get_hand_area(player.get_id()).get_card_by_id(card4.get_id()) == null and defence.get_card_by_id(card4.get_id()) == card4, "燃烧牌结算不回手且留守区")
	var immune_card: Card = _build_card(card_data, player, 30)
	immune_card.set_rule_overrides({&"buff_immune": true})
	_apply_buff(state, immune_card, ignite, 1, player)
	_expect(not state.buff_manager.has_buff(immune_card, &"ignite") and immune_card.buff_ids.is_empty(), "免疫拒挂")
	var inv_card: Card = _build_card(card_data, player, 31)
	inv_card.set_rule_overrides({&"buff_invalidated": &"ignite"})
	_apply_buff(state, inv_card, ignite, 1, player)
	var hp_inv: int = player.HP
	_play(state, bus, queued, player, inv_card)
	for cmd: BehaviorCommand in queued:
		_run_command(cmd, state)
	queued.clear()
	_expect(state.buff_manager.has_buff(inv_card, &"ignite") and player.HP == hp_inv, "无效化跳过效果并保留实例")
	var pack: BuffPack = BuffPack.new()
	pack.buff = &"burn"
	pack.stack_count = 3
	pack.host_item_type = &"player"
	pack.host_item_id = 2
	pack.render_values[&"name"] = &"燃烧"
	var buffer: StreamPeerBuffer = StreamPeerBuffer.new()
	pack.serialize_to_buffer(buffer)
	buffer.seek(0)
	var restored: BuffPack = BuffPack.deserialize_from_buffer(buffer, BuffPack.new())
	_expect(restored.buff == &"burn" and restored.stack_count == 3 and restored.host_item_type == &"player" and restored.host_item_id == 2 and restored.render_values.get(&"name") == &"燃烧", "BuffPack 序列化往返")
	var target_card: Card = _build_card(card_data, player, 40)
	var source_card: Card = _build_card(card_data, player, 41)
	state.get_hand_area(player.get_id()).cards_add([target_card])
	var flat_cmd: BehaviorCommand = DestroyXScript.generate_command(player, source_card, target_card, defence, 1, state) as BehaviorCommand
	_run_command(flat_cmd, state)
	_expect(target_card.get_power() == 1 and (target_card.get_full_pack() as HandCardPack).modified_power == 1, "摧毁扁平属性命令生效")
	var state2: GameState = GameState.new()
	var bus2: CommandBus = CommandBus.new()
	var processor: CommandProcessor = CommandProcessor.new(state2)
	var modifier_manager: ModifierManager = ModifierManager.new()
	bus2.new_behavior.connect(processor.queue_behavior)
	processor.command_processing.connect(func(cmd: BehaviorCommand, seq: int) -> void: modifier_manager.process_modifiers(cmd._context, state2, bus2, seq))
	var player3: Player = state2.player_manager.add_player(-1)
	state2.area_registry.create_areas_for_player(player3)
	_apply_buff(state2, player3, burn, 7, null)
	var card_full: Card = _build_card(card_data, player3, 50)
	state2.get_drawing_area().cards_add([card_full])
	bus2.queue_behavior(DrawCardsCommand.new(player3, 1))
	var guard: int = 0
	while not processor.behavior_stack.is_empty() and guard < 300:
		processor.process()
		guard += 1
	_expect(guard < 300 and state2.buff_manager.has_buff(card_full, &"ignite"), "完整命令栈抽牌触发点燃")
	_expect(state2.buff_manager.get_buff(player3, &"burn") != null and state2.buff_manager.get_buff(player3, &"burn").stack_count == 2, "完整命令栈燃烧7→2")
	var player4: Player = state2.player_manager.add_player(-1)
	state2.area_registry.create_areas_for_player(player4)
	_apply_buff(state2, player4, burn, 7, player4)
	var card_same_seq: Card = _build_card(card_data, player4, 51)
	var ctx_same: DrawCardsCommand.Context = DrawCardsCommand.Context.new()
	ctx_same.set_source_player(player4)
	ctx_same.set_draw_count(1)
	ctx_same.phase = CardMoveCommand.Context.Phase.MOVE_IN
	ctx_same.moved_cards = [card_same_seq]
	queue_clear(queued)
	player4.command_modifiers.process_modifiers(ctx_same, state2, bus, player4, 99)
	var first_seq_count: int = queued.size()
	player4.command_modifiers.process_modifiers(ctx_same, state2, bus, player4, 99)
	_expect(first_seq_count == 2 and queued.size() == 2, "同动作链内同一修饰器只生效一次（前处理状态锁）")
	var cm: CommandModifiers = CommandModifiers.new()
	var probe_a: Variant = ProbeScript.new()
	var probe_b: Variant = ProbeScript.new()
	var probe_c: Variant = ProbeScript.new()
	var handler_a: CommandModifiers.ModifierHandler = cm.mount(probe_a, false)
	var handler_b: CommandModifiers.ModifierHandler = cm.mount(probe_b, false)
	probe_a.container = cm
	probe_a.handler_to_unmount = handler_b
	probe_a.modifier_to_mount = probe_c
	probe_a.mutate_on_call = true
	var dummy_ctx: DrawCardsCommand.Context = DrawCardsCommand.Context.new()
	cm.process_modifiers(dummy_ctx, state, bus, player, 0)
	var snapshot_ok: bool = probe_a.calls == 1 and probe_b.calls == 1 and probe_c.calls == 0 and cm.get_modifiers().size() == 2 and cm.get_modifiers().has(probe_a) and cm.get_modifiers().has(probe_c)
	_expect(snapshot_ok and handler_a != null, "遍历快照下卸载旧句柄并挂载新句柄不扰本轮")
	cm.process_modifiers(dummy_ctx, state, bus, player, 1)
	_expect(probe_a.calls == 2 and probe_b.calls == 1 and probe_c.calls == 1, "下一轮新句柄生效且旧句柄不再执行")
	var basic_data: CardData = load("res://resource/default/data/Card/default_basic_attack.tres") as CardData
	var gen_card: Card = _build_card(basic_data, player, 60)
	_apply_buff(state, gen_card, ignite, 1, player)
	_play(state, bus, queued, player, gen_card)
	for cmd: BehaviorCommand in queued:
		_run_command(cmd, state)
	queued.clear()
	var follow_damage: DamageCommand = DamageCommand.new(defender, 1, 0)
	follow_damage.add_source_item(gen_card)
	var follow_ctx: DamageCommand.Context = follow_damage._context as DamageCommand.Context
	_expect(follow_ctx.damage_tags.has(&"high_temp") and follow_ctx.get_source_items().has(gen_card), "点燃牌作为来源时后续伤害命令继承 high_temp")
	gen_card.reset_item()
	_expect(not gen_card.damage_tags.has(&"high_temp"), "重置卡牌清除遗留伤害标签")
	var fireball_data: CardData = load("res://resource/default/data/Card/default_fireball.tres") as CardData
	_expect(fireball_data != null and fireball_data.type == &"spell", "fireball CardData 实载且为 spell")
	var fireball_card: Card = _build_card(fireball_data, player, 70)
	_expect(fireball_card.get_cost() == 1, "fireball 消耗为 1")
	var target_player: Player = state.player_manager.add_player(-1)
	state.area_registry.create_areas_for_player(target_player)
	var skill_ctx: SkillCommand.Context = SkillCommand.Context.new()
	skill_ctx.set_skill_card(fireball_card).set_target_players([target_player])
	skill_ctx.phase = SkillCommand.Context.Phase.SKILL
	queue_clear(queued)
	fireball_card.command_modifiers.process_modifiers(skill_ctx, state, bus, fireball_card, 4)
	for cmd: BehaviorCommand in queued:
		_run_command(cmd, state)
	queued.clear()
	_expect(state.buff_manager.has_buff(target_player, &"burn") and state.buff_manager.get_buff(target_player, &"burn").stack_count == 5, "火球术对目标施加5层燃烧")
	var leak_buff_id: int = state.buff_manager.get_buff(target_player, &"burn").get_instance_id()
	target_player.reset_item()
	state.buff_manager.reset_host_buffs(target_player)
	_expect(not state.buff_manager.instances.has(leak_buff_id), "先清 buff_ids 后 reset_host_buffs 不残留实例")
	_expect(failed == 0, "全部断言通过 %d/%d" % [_checks - failed, _checks])

## 构造测试卡牌
func _build_card(card_data: CardData, owner: Player, card_id: int) -> Card:
	var card: Card = Card.new(card_data)
	card.set_id(card_id)
	card.set_player(owner)
	return card

## 经 BuffApi 施加 Buff 并推进完整命令
func _apply_buff(state: GameState, target: Item, data: BuffData, stacks: int, source_player: Player) -> void:
	var cmd: BuffCommand = BuffApi.build_apply_buff(target, data, stacks, null, source_player)
	_run_command(cmd, state)

## 移除 Buff 并推进完整命令
func _remove_buff(state: GameState, target: Item, key: StringName) -> void:
	var cmd: BuffCommand = BuffApi.build_remove_buff(target, key, 99, true)
	_run_command(cmd, state)

## 模拟一次抽牌修饰结算
func _draw(state: GameState, bus: CommandBus, queued: Array[BehaviorCommand], player: Player, card: Card) -> void:
	queue_clear(queued)
	_draw_no_clear(state, bus, queued, player, card)
	for index: int in range(queued.size() - 1, -1, -1):
		_run_command(queued[index], state)
	queued.clear()

## 模拟动作链序号（每次模拟抽牌视为独立动作链）
var _sim_seq: int = 0

## 仅收集抽牌修饰器入队命令
func _draw_no_clear(state: GameState, bus: CommandBus, queued: Array[BehaviorCommand], player: Player, card: Card) -> void:
	var ctx: DrawCardsCommand.Context = DrawCardsCommand.Context.new()
	ctx.set_source_player(player)
	ctx.set_draw_count(1)
	ctx.phase = CardMoveCommand.Context.Phase.MOVE_IN
	ctx.moved_cards = [card]
	_sim_seq += 1
	player.command_modifiers.process_modifiers(ctx, state, bus, player, _sim_seq)

## 模拟一次出牌修饰结算
func _play(state: GameState, bus: CommandBus, queued: Array[BehaviorCommand], player: Player, card: Card) -> void:
	queue_clear(queued)
	var ctx: PlayCardsCommand.Context = PlayCardsCommand.Context.new()
	ctx.set_source_player(player)
	ctx.phase = CardMoveCommand.Context.Phase.MOVE_IN
	ctx.moved_cards = [card]
	card.command_modifiers.process_modifiers(ctx, state, bus, card, 1)

## 清空命令缓存
func queue_clear(queued: Array[BehaviorCommand]) -> void:
	queued.clear()

## 推进命令直到完成
func _run_command(cmd: BehaviorCommand, state: GameState) -> void:
	var guard: int = 0
	while not cmd._is_completed and guard < 16:
		cmd.execute(state)
		guard += 1

## 记录断言
func _expect(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		details.append("PASS " + label)
		return
	failed += 1
	details.append("FAIL " + label)
