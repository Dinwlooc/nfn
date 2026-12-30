## 阵营胜负纯规则：按设计 8.1 统计存活阵营；仅剩一个阵营时该阵营全员（含阵亡队友）获胜，0 个阵营为平局。
extends RefCounted
class_name RuleVictory

## 评估当前对局终局结果：多于一个存活阵营返回 null；仅一个阵营或全灭时返回 MatchResult
## @factory
static func evaluate(game_state: GameState) -> MatchResult:
	if game_state == null:
		return null
	var alive_players: Array[Player] = game_state.player_manager.players
	var alive_camps: Dictionary[int, bool] = {}
	for player: Player in alive_players:
		alive_camps[camp_key(player)] = true
	if alive_camps.size() > 1:
		return null
	var result: MatchResult = MatchResult.new()
	if alive_camps.is_empty():
		result.is_draw = true
		return result
	var winning_camp: int = int(alive_camps.keys()[0])
	result.is_draw = false
	if winning_camp <= 0:
		for player: Player in alive_players:
			if camp_key(player) == winning_camp:
				result.winner_player_ids.append(player.get_id())
		return result
	result.winner_team_ids.append(winning_camp)
	var winner_ids: Dictionary[int, bool] = {}
	for player_id: int in game_state.participant_team_ids.keys():
		if int(game_state.participant_team_ids[player_id]) != winning_camp:
			continue
		winner_ids[player_id] = true
		result.winner_player_ids.append(player_id)
	for player: Player in alive_players:
		if camp_key(player) != winning_camp:
			continue
		if winner_ids.has(player.get_id()):
			continue
		winner_ids[player.get_id()] = true
		result.winner_player_ids.append(player.get_id())
	return result
## 阵营键：团队战取 team_id（>0 按队计），各自为战取负的玩家 id（按人计）
## @pure
static func camp_key(player: Player) -> int:
	if player.team_id > 0:
		return player.team_id
	return -player.get_id()
