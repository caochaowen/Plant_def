extends CharacterSkills
class_name SquashSkills
## =============================================================================
## SquashSkills（窝瓜跳砸 / CharacterSkills 子类）
## -----------------------------------------------------------------------------
## Q：沿移动方向跳出 → 上升 / 滞空 / 加速下砸 → 落点圆形范围伤害。
## 所有数值均为 @export，可在每个角色场景的 Skills 节点检查器中单独调整。
## =============================================================================


@export_group("Q 技能 · 窝瓜跳砸")

## 跳跃水平距离（像素）。
@export_range(0.0, 2000.0, 10.0) var jump_distance := 300.0

## 落地伤害半径（像素，圆形）。
@export_range(0.0, 800.0, 5.0) var damage_radius := 120.0

## 落地基础伤害。
@export_range(0.0, 9999.0, 1.0) var damage_value := 10.0

## 跳跃总时长（秒）。
@export_range(0.1, 3.0, 0.05) var jump_duration := 0.65

## 上升段占比。
@export_range(0.1, 0.9, 0.01) var rise_ratio := 0.45

## 滞空段占比（下落段 = 1 - rise_ratio - hang_ratio）。
@export_range(0.0, 0.5, 0.01) var hang_ratio := 0.15

## 视觉腾空高度（像素，只影响表现，不影响判定）。
@export_range(0.0, 600.0, 5.0) var jump_visual_height := 150.0

## 落地击退力度（0 = 不击退）。
@export_range(0.0, 1000.0, 10.0) var landing_knockback := 0.0

## 空中是否无敌（关闭受击盒 monitorable）。
@export var invulnerable_in_air := false

## 技能伤害与玩家攻击力的换算比例：最终伤害 = damage_value + stats.damage × 本值。
## 0 = 不随攻击力成长；1 = 完整叠加一次攻击力。
@export_range(0.0, 5.0, 0.05) var damage_stat_scale := 0.0


## ---------------------------------------------------------------------------
## 运行时状态
## ---------------------------------------------------------------------------

## Sprite 的待机基准 y（unit.tscn 的 RESET / idle 位置；move 动画会跑到 -75）。
const SPRITE_REST_Y := -61.0

## 是否正在跳跃。
var _is_leaping := false

## 已跳跃时间（秒）。
var _leap_elapsed := 0.0

## 起跳点 / 落点（世界坐标）。
var _leap_start := Vector2.ZERO
var _leap_target := Vector2.ZERO

## 下坠段起点（归一化时间 0~1）。
var _fall_start := 0.55

## 当前动画阶段：0=未开始，1=上升，2=滞空，3=下砸。
var _phase := 0

## 技能专用动画播放器（玩家基场景上的 SkillAnimPlayer，可为空）。
var _skill_anim: AnimationPlayer

## 落点预警特效（可选）。
var _warning: Node2D


## 函数说明：取技能动画播放器；没有也能正常运行，只是没有腾空姿态动画。
func _ready() -> void:
	super._ready()
	_skill_anim = player.get_node_or_null("SkillAnimPlayer") as AnimationPlayer


## 函数说明：Q 入口。子类删除旧 _execute_skill_1 后自动继承本实现。
func _execute_skill_1() -> void:
	_start_squash_leap()


## 函数说明：跳跃中或冲刺中不允许再次施放 Q。
func _can_cast_skill_1() -> bool:
	return not _is_leaping and not player.is_dashing


## 函数说明：逐帧推进上升 / 滞空 / 下坠。
func _process(delta: float) -> void:
	if not _is_leaping:
		return
	# 软暂停（升级/商店/结算）时冻结；恢复后从原进度继续。
	if Global.game_paused:
		return
	if not is_instance_valid(player):
		return

	_leap_elapsed += delta
	var t := clampf(_leap_elapsed / jump_duration, 0.0, 1.0)

	# 水平：线性插值，保证落点严格等于 jump_distance（未撞边界时）。
	player.global_position = _leap_start.lerp(_leap_target, t)
	# 纵向：只动 Sprite，影子留在脚下，形成腾空感。
	player.sprite.position.y = SPRITE_REST_Y - _visual_height(t)

	_update_phase_animation(t)

	if t >= 1.0:
		_finish_squash_leap()


## 函数说明：开始跳跃：方向、落点、锁定、动画接管。
func _start_squash_leap() -> void:
	if _is_leaping or not is_instance_valid(player):
		return

	# ① 方向：优先当前输入；站着不动时沿面朝方向。
	var dir := player.move_dir
	if dir == Vector2.ZERO:
		dir = Vector2.RIGHT if player.is_facing_right() else Vector2.LEFT
	dir = dir.normalized()

	# ② 落点 = 起点 + 方向 × 距离，并裁剪到场地内（与 player.gd:102-103 一致）。
	_leap_start = player.global_position
	_leap_target = _leap_start + dir * jump_distance
	_leap_target.x = clampf(_leap_target.x, -1000.0, 1000.0)
	_leap_target.y = clampf(_leap_target.y, -500.0, 500.0)

	# ③ 进入跳跃状态并锁操作。
	_leap_elapsed = 0.0
	_phase = 0
	_is_leaping = true
	# rise_ratio + hang_ratio > 1 时，滞空段被压没，也不崩溃。
	_fall_start = clampf(maxf(rise_ratio, 1.0 - hang_ratio), rise_ratio, 1.0)

	player.is_skill_locked = true
	player.move_dir = Vector2.ZERO

	# ④ 朝向：与 player.update_rotation（player.gd:156-165）同一缩放约定。
	if absf(dir.x) >= 0.1:
		player.visuals.scale = Vector2(-0.5, 0.5) if dir.x > 0.0 else Vector2(0.5, 0.5)

	# ⑤ 停主动画，接管 Sprite.position。重置到待机 y，避免从 move 的 -75 起跳。
	player.anim_player.stop()
	player.sprite.position = Vector2(0.0, SPRITE_REST_Y)

	# ⑥ 空中不参与地面碰撞（与冲刺一致，player.gd:181）。
	player.collision.set_deferred("disabled", true)

	# ⑦ 可选：空中无敌。
	if invulnerable_in_air:
		var hurtbox := player.get_node_or_null("HurtboxComponent") as HurtboxComponent
		if hurtbox:
			hurtbox.set_deferred("monitorable", false)

	_spawn_warning()


## 函数说明：结束跳跃，恢复控制并结算伤害。
func _finish_squash_leap() -> void:
	_is_leaping = false
	if not is_instance_valid(player):
		return

	player.global_position = _leap_target
	player.sprite.position = Vector2(0.0, SPRITE_REST_Y)
	if _skill_anim:
		_skill_anim.stop()
	player.anim_player.play("idle")
	player.collision.set_deferred("disabled", false)

	if invulnerable_in_air:
		var hurtbox := player.get_node_or_null("HurtboxComponent") as HurtboxComponent
		if hurtbox:
			hurtbox.set_deferred("monitorable", true)

	player.is_skill_locked = false

	if is_instance_valid(_warning):
		_warning.queue_free()
	_warning = null

	_deal_landing_damage()


## 函数说明：给定归一化时间 t，返回 Sprite 离地高度（像素）。
func _visual_height(t: float) -> float:
	if jump_visual_height <= 0.0:
		return 0.0

	if t < rise_ratio:
		# 上升：ease-out。
		var u := t / maxf(rise_ratio, 0.001)
		return jump_visual_height * (1.0 - (1.0 - u) * (1.0 - u))

	if t < _fall_start:
		# 滞空：停在最高点。
		return jump_visual_height

	# 下坠：ease-in，越接近地面越快。
	var u := clampf((t - _fall_start) / maxf(1.0 - _fall_start, 0.001), 0.0, 1.0)
	return jump_visual_height * (1.0 - u) * (1.0 - u)


## 函数说明：按当前时间切技能动画片段，并按阶段时长自动调播放速度。
func _update_phase_animation(t: float) -> void:
	if _skill_anim == null:
		return

	if t < rise_ratio:
		if _phase != 1:
			_phase = 1
			_play_phase_anim("q_rise", rise_ratio * jump_duration)
	elif t < _fall_start:
		if _phase != 2:
			_phase = 2
			_play_phase_anim("q_hang", (_fall_start - rise_ratio) * jump_duration)
	else:
		if _phase != 3:
			_phase = 3
			_play_phase_anim("q_slam", (1.0 - _fall_start) * jump_duration)


## 函数说明：播放某个片段，speed 缩放使片段长度正好等于阶段时长。
func _play_phase_anim(anim_name: StringName, phase_duration: float) -> void:
	if not _skill_anim.has_animation(anim_name):
		return
	var anim := _skill_anim.get_animation(anim_name)
	var speed := anim.length / maxf(phase_duration, 0.01)
	_skill_anim.play(anim_name, -1.0, speed)


## 函数说明：在落点生成一次性圆形攻击盒。
func _deal_landing_damage() -> void:
	if damage_radius <= 0.0:
		return

	var hitbox := HitboxComponent.new()
	# ★ 必须：layer 16 才能被敌人 Hurtbox 的 mask=16 检测到。
	hitbox.collision_layer = 16
	hitbox.collision_mask = 8
	hitbox.monitoring = true
	hitbox.monitorable = true

	hitbox.damage = damage_value + player.stats.damage * damage_stat_scale
	hitbox.critical = false
	hitbox.knockback_power = landing_knockback
	hitbox.source = player          # 击退方向需要；为空会在 enemy.gd:186 报错

	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = damage_radius
	shape.shape = circle
	hitbox.add_child(shape)

	# 挂到 Arena，不跟玩家走。敌人受击盒相对原点偏移 (0,-30)，圆心也上移 30。
	var arena := player.get_parent()
	arena.add_child(hitbox)
	hitbox.global_position = _leap_target + Vector2(0.0, -30.0)

	# 代码创建的 Area2D 不会自动连接 _on_area_entered；连上才有受击音效。
	hitbox.area_entered.connect(hitbox._on_area_entered)

	# 等一个物理帧完成重叠判定后回收，保证每个敌人只受一次伤害。
	# 如果发现偶发漏判，改成连等两个 physics_frame。
	await get_tree().physics_frame
	if is_instance_valid(hitbox):
		hitbox.queue_free()


## 可选：落点预警圈。没有场景资源时把函数体留空。
func _spawn_warning() -> void:
	pass
