# Q 技能：窝瓜跳砸（施工清单版）

> **文档类型：实现文档。只描述改哪里、改成什么，不直接改代码。**
>
> 需求一句话：按 **Q** → 角色沿当前移动方向跳出 → 上升 / 滞空 / 加速下砸 → 落点圆形范围伤害。
> **跳跃距离、伤害半径、伤害数值**三项必须能在检查器面板里调。
>
> 本文所有 `文件:行号` 均按 **2026-11-21 当前工作区**的实际代码核对过；旧的实现方案中有几处行号和结论已过时，见 §0.2。
>
> 阅读顺序：**§1 总表 → §2 代码 → §3 动画 → §4 其他增改 → §5 面板 → §10 执行清单**。
> 只想先知道「到底要动哪些文件」，看 §1 就够了。

---

## 0. 结论先行

### 0.1 要做的事只有 4 类

| 类别 | 要做的事 | 是否必需 |
| --- | --- | --- |
| 代码 | 填 `squash_skills.gd`；给 `player.gd` 加锁；给 `character_skills.gd` 加施放前置判断；5 个角色脚本改继承 | 必需 |
| 动画 | 新增一个 `SkillAnimPlayer`，做 `q_rise / q_hang / q_slam` 三个片段 | 推荐（不做也能跑，表现差很多） |
| 其他 | 落地特效、落点预警圈、音效、HUD 图标、可选镜头震动 | 可选 |
| 面板 | 在 5 个角色的 `Skills` 节点里调 3 个核心数值 + 6 个手感数值 | 必需（需求 R5） |

### 0.2 旧文档已经过时的 4 处（本次已修正）

1. **`squash_skills.gd` 已经存在**：目前是 11 行的空模板（`scenes/unit/players/skills/squash_skills.gd:1-11`），不是「新建」，而是「填内容 + 补 `class_name`」。
2. **`player.gd` 行号变了**：Q/E 输入现在在 `player.gd:116-119`；`is_facing_right()` 在 `player.gd:202-204`。
3. **`idle` 动画其实没有 `Visuals/Sprite:position` 轨道**：只有 `move`（`unit.tscn:167-220`）和 `die`（`unit.tscn:72-124`）会改 Sprite 位置。但起跳时仍然要停掉主 `AnimationPlayer`，否则 `move` 的 scale/rotation 会覆盖技能动作。
4. **代码里 `HitboxComponent.new()` 创建的攻击盒，`_on_area_entered` 不会自动连接**：Area2D 的 `_on_xxx` 自动连接只对场景文件里保存的信号连接有效。**好消息**：伤害不依赖它，敌人受击盒自己会检测到攻击盒（连接在 `unit.tscn:266`）。**坏消息**：受击音效不会自动播，需要手动 `connect`，见 §2.7。

---

## 1. 一页总表：要改哪些文件、哪些位置

### 1.1 必需改动（按执行顺序）

| # | 文件 | 具体位置 | 改什么 |
| --- | --- | --- | --- |
| 1 | `scenes/unit/players/skills/squash_skills.gd` | 整个文件（现 1-11 行是空模板） | 填完整实现：导出参数 + 跳跃状态机 + 落地伤害 |
| 2 | `scenes/unit/players/skills/character_skills.gd` | `49-55`（`try_cast_skill_1`） | 加 `_can_cast_skill_1()` 前置判断（虚函数，默认 `true`） |
| 3 | `scenes/unit/players/player.gd` | `63-67` 运行时变量区 | 新增 `is_skill_locked := false` |
| 4 | `scenes/unit/players/player.gd` | `85-91`（`_process` 暂停判断之后） | 加技能锁定早退分支，拦截移动 / 冲刺 / 技能输入 |
| 5 | `scenes/unit/players/skills/brawler_skills.gd` 等 5 个 | 第 1 行 + `7-13` 行 | `extends SquashSkills`；删除旧 `_execute_skill_1()` |
| 6 | 5 个角色的 `Skills` 节点 | `player_well_rounded.tscn:162-165`、`player_brawler.tscn:16-19` 等 | 检查器里设置 Q 距离 / 半径 / 伤害 |

### 1.2 推荐改动（表现层）

| # | 文件 / 资源 | 改什么 |
| --- | --- | --- |
| 7 | `scenes/unit/players/player_well_rounded.tscn` | 新增 `SkillAnimPlayer`（AnimationPlayer）+ `q_rise / q_hang / q_slam` 三个动画 |
| 8 | `scenes/effects/squash_land_effect.tscn`（新建） | 落地冲击圈 / 扬尘，落地时生成，播完自毁 |
| 9 | `scenes/effects/squash_warning.tscn`（新建） | 起跳时在落点显示半透明预警圆，落地消失 |
| 10 | `autoloads/sound_manager.gd` | 新增 `SQUASH_LAND` 音效（`16-28` 行的枚举与字典） |
| 11 | `scenes/arena/camera_2d.gd` | 可选：加 `shake()` 落地震屏 |
| 12 | 5 个角色场景的 `Skills` 节点 | 换 Q 图标 `skill_1_icon`，可选 `skill_1_name = "窝瓜跳砸"` |

### 1.3 明确不用改的文件

| 文件 | 原因 |
| --- | --- |
| `project.godot` | `skill_1` 已经是 Q（`64-68`，物理键码 81） |
| `scenes/unit/unit.tscn` | 节点结构、`idle/move/die` 够用；技能动画放到玩家基场景，不污染敌人 |
| `scenes/unit/unit.gd` | 扣血 / 格挡 / 伤害飘字链路完全复用（`63-82`） |
| `scenes/unit/enemy/enemy.gd` | 击退链路复用（`179-188`） |
| `scenes/ui/character_status/character_status.gd` | HUD 自动读技能图标与计时器（`40-63`） |
| `scenes/ui/upgrade_panel/*` | 升级卡只改 `stats`，不直接改技能数值，详见 §5.5 |
| `scenes/arena/*` | 伤害、掉金币、刷怪都不用动 |

---

## 2. 代码要改哪些地方（逐文件）

### 2.1 `squash_skills.gd`：从空模板填成完整技能

**文件**：`scenes/unit/players/skills/squash_skills.gd`（当前只有 1-11 行的默认模板）

**改法**：整个文件替换为 §2.7 的完整代码。要点：

- 补 `class_name SquashSkills`（现在没有，5 个角色脚本没法 `extends SquashSkills`）；
- 所有数值用 `@export`，分组名 `"Q 技能 · 窝瓜跳砸"`，面板自带折叠分组；
- `_execute_skill_1()` 被基类 `_try_cast()` 通过 `exec.call()` 调用，**不需要自己扣体力 / 转冷却**；
- 用 `_process(delta)` 逐帧推进，不用 Tween（原因见 §9 第 8 条）。

### 2.2 `character_skills.gd`：加「能否施放」前置判断

**文件**：`scenes/unit/players/skills/character_skills.gd`

**位置**：`49-55` 的 `try_cast_skill_1()`。

**现状**：先扣体力、先启动冷却，再执行技能。如果技能里发现「正在冲刺/正在跳」直接 return，玩家会白白损失体力和冷却。

**改成**：

```gdscript
func try_cast_skill_1() -> void:
	if not _can_cast_skill_1():
		return
	_try_cast(_skill_1_timer, skill_1_cooldown, skill_1_stamina_cost, _execute_skill_1)


## 子类可重写：技能 1 的额外施放条件（默认允许）。
func _can_cast_skill_1() -> bool:
	return true
```

`SquashSkills` 里重写：

```gdscript
func _can_cast_skill_1() -> bool:
	return not _is_leaping and not player.is_dashing
```

这样跳跃中 / 冲刺中按 Q **既不扣体力也不进冷却**。

### 2.3 `player.gd`：加技能锁定，拦截移动与输入

**文件**：`scenes/unit/players/player.gd`

#### 2.3.1 新增成员变量（`63-67` 运行时变量区）

在 `var is_dashing := false`（`64` 行）后面加：

```gdscript
## 窝瓜跳砸期间锁定玩家操作；锁定时忽略移动、冲刺与新的技能输入。
var is_skill_locked := false
```

#### 2.3.2 `_process` 开头早退（`85-91`）

在暂停判断 `if Global.game_paused: return`（`87` 行）之后、`move_dir = Input.get_vector(...)`（`91` 行）之前插入：

```gdscript
	# 技能锁定（跳跃/下砸）期间：不读移动输入、不处理冲刺和技能。
	# 注意：这里不能调用 update_animations()，否则会把技能动画的 Sprite.scale 覆盖掉。
	if is_skill_locked:
		move_dir = Vector2.ZERO
		regen_stamina(delta)   # 可选：空中体力照常回复
		return
```

**为什么必须在 Player 里拦**：`_process` 每帧都用 `move_dir` 直接改 `position`（`91-103`）。不拦的话，空中按方向键会和跳跃位移叠加，落点漂移。

**为什么不在这里调 `update_animations()`**：`update_animations()`（`145-150`）每帧 `play("idle"/"move")`，会把主 AnimationPlayer 重新拉起来，覆盖技能动画。锁定时直接 return，落地解锁后下一帧自然恢复。

> 执行顺序：Player 是父节点、Skills 是子节点，父节点 `_process` 先跑。按 Q 当帧 Player 转发输入 → Skills 进入跳跃；下一帧 Player 的早退生效。落地当帧解锁，下一帧恢复输入，没有空窗。

### 2.4 五个角色技能脚本：替换 Q

**文件**（5 个，除 `class_name` 外当前内容完全相同）：

```
scenes/unit/players/skills/brawler_skills.gd
scenes/unit/players/skills/bunny_skills.gd
scenes/unit/players/skills/crazy_skills.gd
scenes/unit/players/skills/knight_skills.gd
scenes/unit/players/skills/well_rounded_skills.gd
```

**当前旧 Q**：`7-13` 行，临时加 5 点伤害，5 秒后还原。
**当前 E**：`17-39` 行，临时圆形攻击盒。

**两种落地方式，二选一**：

**方式 A（推荐，5 个角色都换成窝瓜跳砸）**

1. 第 1 行 `extends CharacterSkills` → `extends SquashSkills`；
2. 删除各自的 `_execute_skill_1()`（`7-13` 行）；
3. `_execute_skill_2()` 不动（除非顺手修 §2.5 的 layer 问题）；
4. `class_name` 保持不变（`BrawlerSkills` 等）；`player.gd:13` 的 `var skills: CharacterSkills` 仍然成立，因为 `SquashSkills` 也继承 `CharacterSkills`。

**方式 B（只给一个角色换 Q）**

只改目标角色脚本，例如 `knight_skills.gd`：

1. 第 1 行改为 `extends SquashSkills`；
2. 删除该文件的旧 `_execute_skill_1()`；
3. 其他角色保持 `extends CharacterSkills`，Q 仍是原来的狂暴增伤。

> ⚠️ **最容易漏的一步**：子类自己定义了 `_execute_skill_1()` 就会覆盖父类。改了 `extends` 但没删旧方法，按 Q 仍然是加伤害。

### 2.5 可选但建议：顺手修复 E 技能不生效

**问题**：5 个脚本的 `_execute_skill_2()` 只设了 `hitbox.collision_mask = 8`，**没设 `collision_layer`**（`brawler_skills.gd:20`）。`HitboxComponent.new()` 默认 layer 是 1，而敌人受击盒的 `mask = 16`（`enemy_chaser_slow.tscn:43-45`），所以现有 E 的范围伤害大概率打不到人。

**修法**：在 5 个脚本的 `_execute_skill_2()` 里，`hitbox.collision_mask = 8` 旁边补一行：

```gdscript
	hitbox.collision_layer = 16      # ★ 必须，敌人 Hurtbox mask=16 才检测得到
```

这与 Q 的落地攻击盒是同一条碰撞规则，见 §2.7。

### 2.6 碰撞层对照表（做范围伤害必须核对）

当前工程的碰撞层：

| 对象 | 节点 | layer | mask | 证据 |
| --- | --- | --- | --- | --- |
| 玩家根 Area2D | `PlayerWellRounded` | 1 | 2 | `player_well_rounded.tscn:24` |
| 玩家受击盒 | `HurtboxComponent` | 32 | 4 | `player_well_rounded.tscn:145-147` |
| 敌人根 Area2D | `EnemyChaserSlow` | 2 | 默认 | `enemy_chaser_slow.tscn:22` |
| 敌人受击盒 | `HurtboxComponent` | 8 | 16 | `enemy_chaser_slow.tscn:43-45` |
| 敌人攻击盒 | `HitboxComponent` | 4 | 32 | `enemy_chaser_slow.tscn:52-54` |
| 武器近战攻击盒 | `weapon_axe.tscn` 等 | 16 | 8 | `scenes/weapons/melee/weapon_axe.tscn` |
| **Q 落地攻击盒（新建）** | `HitboxComponent.new()` | **16** | **8** | 本文要求 |

层名定义在 `project.godot:82-87`：layer 5 = `HitboxPlayer`，layer 4 = `HurtboxEnemy`。所以「玩家攻击盒」的 layer 必须落在 **16**（第 5 位），mask 落在 **8**（第 4 位）。

命中链路（不用改，理解即可）：

```
Q 落地攻击盒(layer 16, mask 8)
  → 敌人 HurtboxComponent(layer 8, mask 16) 检测到重叠
  → HurtboxComponent._on_area_entered 发 on_damaged（连接见 unit.tscn:266）
  → Enemy._on_hurtbox_component_on_damaged（enemy.gd:179-188）
      → Unit._on_hurtbox_component_on_damaged（unit.gd:63-82）：格挡 → 闪白 → 扣血 → 伤害飘字
      → 若 knockback_power > 0：apply_knockback
  → 敌人死亡 → Global.on_enemy_died → Arena 掉金币
```

> 注意：代码里 `HitboxComponent.new()` 的 `_on_area_entered` **不会自动连接**。伤害不受影响（敌人受击盒主动检测），但「受击音效」不会播。要音效就手动连：`hitbox.area_entered.connect(hitbox._on_area_entered)`（§2.7 已写）。

### 2.7 `squash_skills.gd` 完整参考实现

> 可直接照抄，按项目现有注释风格保留了说明。**这份代码只写在文档里，落地由实现者操作。**

```gdscript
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
```

---

## 3. 要新增哪些动画（重点）

### 3.1 现状盘点：现有动画只有 3 个，且都是全身整体变换

`scenes/unit/unit.tscn` 的 `AnimationPlayer`（`247-249`）里只有：

| 动画 | 位置 | 长度 | 会改哪些属性 |
| --- | --- | --- | --- |
| `RESET` | `unit.tscn:9-71` | 0.001 | Sprite 的 scale/rotation/position、Shadow 的 scale/position |
| `die` | `unit.tscn:72-124` | 0.5 | Sprite position/rotation/scale、Shadow scale |
| `idle` | `unit.tscn:125-166` | 0.8 循环 | Sprite scale/rotation、Shadow position（**没有** Sprite.position） |
| `move` | `unit.tscn:167-220` | 0.6 循环 | Sprite scale/rotation/**position**、Shadow scale |

关键点：

- 角色是**单张 Sprite2D**（`unit.tscn:241-243`），没有四肢骨骼，能做出来的技能动画只有**压扁 / 拉伸 / 倾斜 / 影子缩放**。
- `Visuals.scale` 被左右朝向占用（`player.gd:162-165`），**动画绝对不要动 `Visuals:scale`**。
- `Sprite.position` 由跳跃脚本逐帧写高度（§2.7）。**技能动画不要包含 `Sprite:position` 轨道**，否则两套系统打架。
- `idle` / `move` 会改 `Sprite:scale`。技能期间必须停主 AnimationPlayer（§2.7 的 `anim_player.stop()`），否则技能动画每帧被覆盖。

### 3.2 动画放哪：在玩家基场景新增独立的 `SkillAnimPlayer`

**位置**：`scenes/unit/players/player_well_rounded.tscn` 末尾新增节点（所有角色场景都继承它）。

```
[node name="SkillAnimPlayer" type="AnimationPlayer" parent="."]
```

**为什么独立一个 AnimationPlayer**：

1. 主 `AnimationPlayer` 正在被 idle/move 使用，同一个播放器同时只能播一个动画，切来切去会打断待机循环；
2. 独立播放器只负责技能表现，落地后 `stop()` 就干净退出；
3. 敌人也继承 `unit.tscn`，把技能动画放 `unit.tscn` 会让每个敌人白持有一份数据。放玩家基场景最合适。

**动画轨道路径**（相对玩家根节点，和你现在 `unit.tscn` 的写法一致）：

```
Visuals/Sprite:scale
Visuals/Sprite:rotation
Visuals/Shadow:scale
```

> 再强调一次：**不要加 `Visuals/Sprite:position`，不要加 `Visuals:scale`。**

### 3.3 必须新增的 3 个片段

在 `SkillAnimPlayer` 里新建以下 3 个 Animation，`resource_name` 分别设成 `q_rise`、`q_hang`、`q_slam`。长度不必等于实际阶段时长，脚本会用 `speed = 片段长度 / 阶段时长` 自动缩放（§2.7 的 `_play_phase_anim`）。

#### ① `q_rise`（起跳上升）

长度 `0.15s`，不循环。

| 轨道 | 关键帧 |
| --- | --- |
| `Visuals/Sprite:scale` | `0.0s (0.9, 1.1)` → `0.15s (0.72, 1.28)` |
| `Visuals/Sprite:rotation` | `0.0s 0` → `0.15s -0.12`（约 -7°，向后仰） |
| `Visuals/Shadow:scale` | `0.0s (0.8, 1.0)` → `0.15s (0.5, 0.65)`（人升高、影子变小） |

#### ② `q_hang`（滞空悬停）

长度 `0.25s`，**循环模式 = Linear**（`loop_mode = 1`）。脚本会一直播到进入下坠段。

| 轨道 | 关键帧 |
| --- | --- |
| `Visuals/Sprite:scale` | `0.0 (0.72, 1.28)` → `0.12 (0.78, 1.22)` → `0.25 (0.72, 1.28)` |
| `Visuals/Sprite:rotation` | `0.0 -0.12` → `0.12 -0.05` → `0.25 -0.12` |
| `Visuals/Shadow:scale` | `0.0 (0.5, 0.65)` → `0.12 (0.45, 0.6)` → `0.25 (0.5, 0.65)` |

#### ③ `q_slam`（加速下砸）

长度 `0.12s`，不循环。这是「窝瓜砸下」的爆发帧。

| 轨道 | 关键帧 |
| --- | --- |
| `Visuals/Sprite:scale` | `0.0 (0.72, 1.28)` → `0.12 (1.15, 0.78)`（拉长 → 砸扁） |
| `Visuals/Sprite:rotation` | `0.0 -0.12` → `0.12 0`（回正） |
| `Visuals/Shadow:scale` | `0.0 (0.5, 0.65)` → `0.12 (0.95, 1.05)`（影子回到脚下并放大） |

落地后主 `AnimationPlayer` 恢复 `idle`，`idle` 的第一帧 scale 是 `(1,1)`，会从 `q_slam` 的压扁状态自然弹回——这个「回弹」本身就是落地手感，不需要额外动画。

### 3.4 可选的 2 个片段

#### ④ `q_land`（落地压扁回弹，可选）

长度 `0.18s`：`scale (1.15,0.78) → (0.9,1.1) → (1,1)`，Shadow `(1.05,0.9) → (0.8,1)`。

**加了它就必须加「动画锁」**，否则落地后 `player.gd` 的 `update_animations()` 会立刻 `play("idle")`，主播放器和 `SkillAnimPlayer` 同时写 `Sprite.scale`，出现闪动。

需要的额外改动（三处）：

1. `character_skills.gd` 加默认虚函数：

```gdscript
## 技能动画是否仍占用角色视觉；为 true 时 Player 暂停 idle/move 切换。
func is_busy_with_skill_animation() -> bool:
	return false
```

2. `SquashSkills` 里加 `_is_landing_anim := false`，重写：

```gdscript
func is_busy_with_skill_animation() -> bool:
	return _is_leaping or _is_landing_anim
```

`_finish_squash_leap()` 里不要立刻 `play("idle")`，改成：

```gdscript
	_is_landing_anim = true
	if _skill_anim and _skill_anim.has_animation("q_land"):
		_skill_anim.play("q_land")
		await _skill_anim.animation_finished
	_is_landing_anim = false
	player.anim_player.play("idle")
```

3. `player.gd:145-150` 的 `update_animations()` 开头加：

```gdscript
	if skills.is_busy_with_skill_animation():
		return
```

> 不想动这三处就**别做 `q_land`**。`q_slam` 结尾已经压扁，落地瞬间恢复 idle 的回弹足够用。

#### ⑤ `q_charge`（起跳蓄力，可选，不推荐）

0.08s 的 `(1,1) → (0.88,1.12)`。它会让起跳晚 0.08 秒，破坏 `jump_duration` 的时间轴。要做就把这 0.08s **算进** `rise_ratio` 里，而不是额外加。

### 3.5 脚本如何驱动这些动画（已包含在 §2.7）

| 时间点 | 脚本动作 | 播放片段 |
| --- | --- | --- |
| 按下 Q，`_start_squash_leap()` | 停主动画、接管 Sprite.position、锁定玩家 | 第一帧由 `_process` 切到 `q_rise` |
| `t < rise_ratio` | `_phase = 1` | `q_rise`，speed = `0.15 / (rise_ratio × jump_duration)` |
| `rise_ratio ≤ t < _fall_start` | `_phase = 2` | `q_hang`，speed 缩放，循环 |
| `t ≥ _fall_start` | `_phase = 3` | `q_slam`，speed 缩放 |
| `t ≥ 1` | 停技能动画、归位、解锁、结算伤害 | 主播放器 `play("idle")` |

面板改 `jump_duration / rise_ratio / hang_ratio` 后，**动画会自动跟着变快变慢**，不需要重新做动画。

### 3.6 如果要用新的卷心菜骨骼角色（`cabbage_2d.tscn`）做窝瓜

当前工作区里有两份骨骼角色场景：

- `scenes/player/cabbage_2d.tscn`：**新**，`CharacterBody2D` + `Skeleton2D` + 6 个 `Polygon2D` 部件（头 / 帽子 / 左手 / 右手 / 左脚 / 右脚），骨骼有 `hip`、`hip/head`、`hip/head/caps`、`left_hand/head`、`right_hand/head`、`right_legs/leg`、`left_legs/leg`。
- `scenes/player/cabbage2d.tscn`：旧版骨骼实验，`body/leg/left_hand/right_hand` 四张贴图 + LookAt 修改器。

**现状**：这两个场景都**没有接入** `Unit / Player` 体系——没有 `stats`、`HealthComponent`、`HurtboxComponent`、`Skills`，节点根也是 `CharacterBody2D`，而 `player.gd` 要求根节点是 `Unit`（Area2D）。另外 `cabbage_2d.tscn` 的 `AnimationPlayer` 只有 `RESET` 和 `walk`，且 `walk` 所有关键帧值相同（等于静止），连 `idle` 都没有。

所以：**先把骨骼场景接到 Player 下，再谈技能动画**。接入方式二选一：

- **方式 1（推荐）**：把 `Skeleton2D` 整套作为 `Visuals` 的子节点放进去，替换/叠加原来的 `Sprite`，保留 `Unit` 的根节点、碰撞、受击盒、`Skills`。动画轨道路径会变成 `Visuals/CabbageSkeleton/Skeleton2D/...`。
- **方式 2**：给 `cabbage_2d.tscn` 的根补 `Unit` 脚本、碰撞、受击盒、`Skills`，把它改造成一个完整的 Player 场景。工作量大，不推荐。

接入后，除现有 `walk` 外，建议补这些骨骼动画（`resource_name` 与单 Sprite 版保持一致，脚本不用改）：

| 片段 | 长度 | 主要骨骼动作 |
| --- | --- | --- |
| `idle` | 1.0 循环 | `hip` y 上下 ±3；`hip/head` rotation ±0.03；`caps` 轻微摆动 |
| `q_rise` | 0.15 | `Skeleton2D:scale (1,1) → (0.9,1.1)`；`left_hand/right_hand` rotation 向上抬；`left_legs/right_legs` 收腿 |
| `q_hang` | 0.25 循环 | `hip` 悬停；双臂左右小幅摆动；`hip/head` 后仰 -0.1 |
| `q_slam` | 0.12 | `Skeleton2D:scale (0.9,1.1) → (1.2,0.8)`；双臂向下砸；`hip/head` 前倾 +0.15 |
| `q_land` | 0.2 | scale 回弹 `(1.2,0.8) → (0.92,1.08) → (1,1)`；手臂回位 |

轨道路径示例（注意同名骨骼要用完整路径）：

```
Skeleton2D:scale
Skeleton2D/hip:position
Skeleton2D/hip:rotation
Skeleton2D/hip/head:rotation
Skeleton2D/left_hand:rotation
Skeleton2D/left_hand/head:rotation
Skeleton2D/right_hand:rotation
Skeleton2D/right_hand/head:rotation
Skeleton2D/left_legs:rotation
Skeleton2D/right_legs:rotation
```

> 如果骨骼版动画放在 `cabbage_2d.tscn` 自己的 AnimationPlayer 里，需要让 `SquashSkills` 能拿到它：要么把该节点命名为 `SkillAnimPlayer`，要么在 `SquashSkills` 里加一个 `@export var skill_anim_path: NodePath`。推荐前者，零代码改动。

### 3.7 动画红线（违反必出问题）

1. **不要给技能动画加 `Visuals/Sprite:position` 轨道**——高度由脚本控制，动画再加会抖。
2. **不要给技能动画加 `Visuals:scale` 轨道**——那是左右朝向，改了角色会乱转。
3. **技能期间主 AnimationPlayer 必须停**——否则 idle/move 的 `Sprite:scale` 每帧覆盖技能动作。
4. **落地恢复时先 `SkillAnimPlayer.stop()` 再 `anim_player.play("idle")`**——避免两个播放器抢同一属性。
5. `q_hang` 记得设循环，否则播完会停在最后一帧（看着像卡住）。

---

## 4. 其他增改（表现与外围系统）

### 4.1 落地冲击特效（推荐）

**新建**：`scenes/effects/squash_land_effect.tscn`

**结构**（照抄 `scenes/effects/enemy_spawn_effect.tscn` 的模式）：

```
SquashLandEffect (Sprite2D)  ← 脚本 squash_land_effect.gd
└─ AnimationPlayer            ← autoplay = "land"
```

**动画 `land`**：0.25s
- `.:scale`：`(0.6, 0.6) → (1.6, 1.6) → (1.8, 1.8)`
- `.:modulate.a`：`0.9 → 0.4 → 0`
- 或直接用 `Polygon2D` 画一个圆环，效果更接近冲击波。

**脚本**：

```gdscript
extends Sprite2D
class_name SquashLandEffect

@onready var anim_player: AnimationPlayer = $AnimationPlayer

func _ready() -> void:
	anim_player.animation_finished.connect(queue_free)
```

**在技能里生成**（`_finish_squash_leap()` 末尾）：

```gdscript
	var fx := preload("res://scenes/effects/squash_land_effect.tscn").instantiate()
	player.get_parent().add_child(fx)
	fx.global_position = _leap_target
```

参照 `spawner.gd:139-146` 的写法：先 `add_child` 再设 `global_position`。

### 4.2 落点预警圈（可选）

起跳时在 `_leap_target` 放一个半透明圆，告诉玩家会砸到哪。

**新建**：`scenes/effects/squash_warning.tscn`

```
SquashWarning (Node2D)
├─ Polygon2D      ← 32 边形近似圆，半径 = damage_radius，颜色 (1, 0.3, 0.2, 0.25)
└─ AnimationPlayer ← autoplay "warn"
```

**动画 `warn`**：长度 = `jump_duration`（或固定 0.65s），`.:modulate.a` 从 `0.35 → 0.1`。

**注意**：`damage_radius` 是面板变量，预警圈半径要么在 `_spawn_warning()` 里动态 `scale`，要么只做固定大小的提示。若要动态：

```gdscript
func _spawn_warning() -> void:
	var scene := load("res://scenes/effects/squash_warning.tscn") as PackedScene
	if scene == null:
		return
	_warning = scene.instantiate()
	player.get_parent().add_child(_warning)
	_warning.global_position = _leap_target + Vector2(0.0, -30.0)
	# Polygon2D 基准半径若为 1，这里按 damage_radius 放大。
	if _warning.has_node("Polygon2D"):
		(_warning.get_node("Polygon2D") as Polygon2D).scale = Vector2.ONE * damage_radius
```

落地 / 被中断时 `queue_free`（§2.7 的 `_finish_squash_leap` 已处理）。

### 4.3 音效（可选）

**现状**：`autoloads/sound_manager.gd:16-28` 只有 `ENEMY_HIT / FIRE / UI` 三种。

**新增**：

```gdscript
enum Sound {
	ENEMY_HIT,
	FIRE,
	UI,
	SQUASH_LAND,     # ← 新增
}
```

并在 `sound_dictionary` 加一条：

```gdscript
	Sound.SQUASH_LAND: preload("uid://你的音效资源"),
```

**调用**：`_finish_squash_leap()` 里：

```gdscript
	SoundManager.play_sound(SoundManager.Sound.SQUASH_LAND)
```

没有音效资源时，先复用 `ENEMY_HIT`，不要新增空条目（`sound_dictionary[type]` 取不到会报错）。

### 4.4 镜头震动（可选）

**现状**：`scenes/arena/camera_2d.gd` 只跟随玩家（`_process` 同步位置），没有震动。

**加**：

```gdscript
var _shake_time := 0.0
var _shake_strength := 0.0

func shake(strength := 6.0, duration := 0.15) -> void:
	_shake_strength = strength
	_shake_time = duration

func _process(delta: float) -> void:
	if is_instance_valid(Global.player):
		global_position = Global.player.global_position
	if _shake_time > 0.0:
		_shake_time -= delta
		offset = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * _shake_strength
		if _shake_time <= 0.0:
			offset = Vector2.ZERO
```

**调用**（落地时）：

```gdscript
	var cam := get_viewport().get_camera_2d()
	if cam and cam.has_method("shake"):
		cam.shake(6.0, 0.15)
```

### 4.5 HUD 图标与名称（建议）

- HUD 自动读 `skills.get_icon(0)`（`character_status.gd:40-41`），**代码不用改**。
- 每个角色场景的 `Skills` 节点上换 `skill_1_icon`：
  - `player_well_rounded.tscn:162-165`（基场景，其余角色继承后各自覆盖）
  - `player_brawler.tscn:16-19`
  - `player_bunny.tscn` / `player_crazy.tscn` / `player_knight.tscn` 同名节点
- 可选：`skill_1_name = "窝瓜跳砸"`。当前 HUD 不显示名称，但面板里更容易辨认。

### 4.6 空中受击 / 无敌

- 默认 `invulnerable_in_air = false`：空中可以被打。
- 开启后脚本把玩家 `HurtboxComponent.monitorable` 设为 `false`（`player_well_rounded.tscn:145-147`），敌人攻击盒（layer 4, mask 32）在跳跃期间检测不到玩家。
- 落地 `_finish_squash_leap()` 恢复 `true`。**这一对开关必须成对写**，漏了恢复就会永久无敌。

### 4.7 伤害成长（可选）

两个方案，二选一：

1. **面板固定值**（默认）：`hitbox.damage = damage_value`。前期小怪 4~8 血（`resources/units/enemies/stats_enemy_*.tres`，slow=4 / mid=6 / fast=8 / charger=6 / shooter=4），默认 10 能秒前期。
2. **随攻击力成长**：把 `damage_stat_scale` 调到 `0.5~1.0`，伤害 = `damage_value + stats.damage × 比例`。`stats.damage` 会被升级卡提升（`item_upgrade.gd` 的 `damage` 字段），所以 Q 会跟着成长。

> `stats.damage` 基础值：well_rounded 是 3（`stats_player_well_rounded.tres` 的 `damage = 3`）。

---

## 5. 面板参数调整（需求 R5）

### 5.1 新增到检查器的参数（全部在 `SquashSkills`）

| 参数 | 默认 | 范围 | 作用 |
| --- | --- | --- | --- |
| `jump_distance` | 300 | 0~2000，步长 10 | 跳跃水平距离 |
| `damage_radius` | 120 | 0~800，步长 5 | 落地圆半径 |
| `damage_value` | 10 | 0~9999，步长 1 | 基础伤害 |
| `jump_duration` | 0.65 | 0.1~3.0，步长 0.05 | 总滞空时间 |
| `rise_ratio` | 0.45 | 0.1~0.9 | 上升段占比 |
| `hang_ratio` | 0.15 | 0~0.5 | 滞空段占比 |
| `jump_visual_height` | 150 | 0~600 | 视觉腾空高度（不影响判定） |
| `landing_knockback` | 0 | 0~1000，步长 10 | 落地击退 |
| `invulnerable_in_air` | false | — | 空中无敌 |
| `damage_stat_scale` | 0 | 0~5，步长 0.05 | 攻击力换算比例 |

### 5.2 在哪个节点里调

1. 打开角色场景，例如 `scenes/unit/players/player_brawler.tscn`；
2. 场景树选中 `Skills` 节点（`player_brawler.tscn:16-19`）；
3. 检查器出现分组 **「Q 技能 · 窝瓜跳砸」**；
4. 改数值，`Ctrl+S`。值作为**场景覆盖**写进该 `.tscn`。

> 五个角色共用 `SquashSkills` 脚本，但**面板值互不影响**：每个场景的 `Skills` 节点各存一份覆盖值。
> 基场景 `player_well_rounded.tscn:162-165` 上的值相当于「所有角色的默认值」，子场景单独覆盖。

### 5.3 五个角色的建议初始值

| 角色 | 场景 | `jump_distance` | `damage_radius` | `damage_value` | 说明 |
| --- | --- | --- | --- | --- | --- |
| Well Rounded | `player_well_rounded.tscn` | 300 | 120 | 10 | 冲刺距离约 324（`300 × 0.4 × 2.7`），跳跃略短 |
| Brawler | `player_brawler.tscn` | 300 | 130 | 12 | 近战定位，范围略大 |
| Bunny | `player_bunny.tscn` | 380 | 100 | 10 | 灵活定位，跳更远 |
| Crazy | `player_crazy.tscn` | 280 | 150 | 12 | 爆发定位，范围更大 |
| Knight | `player_knight.tscn` | 260 | 140 | 14 | 坦克定位，伤害更高 |

> 「角色定位」只是建议值，实际按 §5.4 的调参顺序自己定。

### 5.4 冷却与体力（复用现有变量，不用重写）

`character_skills.gd:18-26` 已有：

```gdscript
@export var skill_1_cooldown := 3.0       # Q 冷却
@export var skill_1_stamina_cost := 20.0  # Q 体力
```

- 冷却从**按下 Q 的瞬间**开始（`character_skills.gd:66-68`），所以「落地后到下次可用」= `skill_1_cooldown - jump_duration`。
- 默认 3.0 - 0.65 ≈ 2.35 秒后可用。希望落地即转冷却，需要重写 `try_cast_skill_1`（可选，不在本方案内）。
- 体力上限 / 回复来自 `UnitStats`（`resources/units/unit_stats.gd` 的 `stamina`、`stamina_regen`），每个角色 `.tres` 不同。

### 5.5 卡片升级面板要不要改

**不用改。**

- `upgrade_panel.gd` 的升级池（`upgrade_list`）用 `ItemUpgrade`（`resources/items/upgrades/item_upgrade.gd`），它只能改 `UnitStats` 的字段：`damage / speed / health / hp_regen / life_steal / luck / block_chance / harvesting`（`STAT_NAMES`）。
- 它**不直接改技能参数**。如果希望「伤害升级」也提升 Q，打开 `damage_stat_scale` 即可（§4.7），不需要动升级面板。
- 如果希望卡片**直接升级 Q 的距离/半径/伤害**，那是一个新功能：需要给 `ItemUpgrade` 加技能字段、给 `UpgradeCard` 加应用逻辑、并让 `SquashSkills` 的 `@export` 可被写回。属于后续扩展，不在本次范围。

---

## 6. 完整时序

```
按下 Q
 └─ Player._process（player.gd:116-117）
      └─ skills.try_cast_skill_1()
           └─ CharacterSkills.try_cast_skill_1（character_skills.gd:49-55）
                ├─ _can_cast_skill_1() 为假？→ return（不扣体力/不进冷却）
                └─ _try_cast（character_skills.gd:58-68）
                     ├─ 冷却中 / 体力不足？→ return
                     ├─ 扣体力
                     ├─ _execute_skill_1()
                     │    └─ SquashSkills._start_squash_leap()
                     │         ├─ 方向 = move_dir 或面朝方向
                     │         ├─ 落点 = clamp(起点 + 方向 × jump_distance)
                     │         ├─ _is_leaping = true
                     │         ├─ player.is_skill_locked = true
                     │         ├─ anim_player.stop()
                     │         ├─ collision.disabled = true
                     │         └─ 生成落点预警圈（可选）
                     └─ 启动冷却计时器

之后每帧（Skills._process）
 ├─ Global.game_paused？→ return（软暂停冻结）
 ├─ t = elapsed / jump_duration
 ├─ player.global_position = lerp(起点, 落点, t)
 ├─ player.sprite.position.y = -61 - 高度曲线(t)
 ├─ 按 t 切 q_rise / q_hang / q_slam
 └─ t ≥ 1 → _finish_squash_leap()
      ├─ 位置 / Sprite 归位
      ├─ SkillAnimPlayer.stop()
      ├─ anim_player.play("idle")
      ├─ collision.disabled = false
      ├─ player.is_skill_locked = false
      ├─ 预警圈销毁
      └─ _deal_landing_damage()
           ├─ HitboxComponent(layer 16, mask 8, damage, source)
           ├─ CircleShape2D(radius = damage_radius)
           ├─ 挂到 Arena，定位到 落点 + (0,-30)
           ├─ 手动连接 area_entered（受击音效）
           ├─ await physics_frame
           └─ queue_free()

命中（现有流程，不改）
 └─ 敌人 Hurtbox.on_damaged → Unit 扣血/飘字 → Enemy 击退 → 死亡掉金币
```

---

## 7. 边界情况

| 场景 | 预期行为 | 保证方式 |
| --- | --- | --- |
| 站着不动按 Q | 朝面朝方向跳 | `move_dir == ZERO` 时用 `is_facing_right()`（`player.gd:202-204`） |
| 贴场边按 Q | 落点不超出 `x ∈ [-1000,1000]`、`y ∈ [-500,500]` | `_leap_target` 的 clamp（与 `player.gd:102-103` 一致） |
| 跳跃中按方向键 | 不响应，落点不变 | `player.is_skill_locked` 早退（§2.3） |
| 跳跃中按冲刺/Q/E | 不响应；不会重复跳 | 输入早退 + `_can_cast_skill_1()` |
| 跳跃中打开升级界面（`Global.game_paused = true`） | 角色冻结在半空，关闭后继续 | `Skills._process` 的 `game_paused` 检查 |
| 跳跃中玩家节点被释放 | 不报错 | `is_instance_valid(player)` |
| 圆内多个敌人 | 每个敌人各受一次伤害 | 攻击盒只存在一个物理帧，`area_entered` 每敌一次 |
| 敌人带格挡 | 走现有格挡流程 | 复用 `unit.gd:63-82` |
| 敌人在落地前一帧死亡 | 不影响 | 攻击盒不依赖敌人引用 |
| `damage_radius = 0` | 不命中 | `_deal_landing_damage` 提前 return |
| `rise_ratio + hang_ratio > 1` | 不崩溃，滞空被压没 | `_fall_start = clampf(maxf(rise_ratio, 1-hang_ratio), rise_ratio, 1)` |
| `jump_duration` 很小 | 面板下限 0.1 | `@export_range(0.1, 3.0, 0.05)` |
| 从 `move` 动画中途起跳 | 不会停在 -75 的半空位置 | 起跳时 `sprite.position` 重置为 `(0, -61)` |

---

## 8. 验收清单

1. **触发**：体力满、冷却结束后按 Q → 跳出；冷却中 / 体力不足按 Q → 无反应且不扣体力。
2. **方向**：按住 D 按 Q → 右跳；A → 左；W/S → 上/下；不动 → 面朝方向。
3. **距离**：`jump_distance` 改 100 / 600，落点明显不同；贴右边界起跳截断在 x=1000。
4. **范围**：`damage_radius` 改 60 / 200，命中范围明显不同；圆外敌人不掉血。
5. **伤害**：`damage_value` 改 1 / 100，飘字对应变化；每个敌人每次落地只掉一次血。
6. **三阶段**：能看出上升 → 悬停 → 加速砸下；落地回到地面，影子正常。
7. **动画**：`q_rise / q_hang / q_slam` 依次播放；落地后恢复 idle/move；没有两个动画互相闪。
8. **控制恢复**：落地后立刻能移动、冲刺、按 E。
9. **HUD**：Q 图标冷却倒计时与 `skill_1_cooldown` 一致；图标不是空白。
10. **暂停**：跳跃中打开升级界面 → 冻结；关闭后继续并正常落地。
11. **重复施放**：连按 Q 不会空中二段跳，不会叠加攻击盒。
12. **边界**：四个角起跳无报错、不飞出场地。
13. **击退**（若启用）：`landing_knockback > 0` 时敌人从落点向外被推开，0.4 秒后恢复（`enemy_chaser_slow.tscn` 的 KnockbackTimer）。

---

## 9. 最容易漏的 10 个坑

1. **攻击盒漏了 `collision_layer = 16`**
   敌人受击盒 `mask = 16`（`enemy_chaser_slow.tscn:43-45`）。只设 `collision_mask = 8` 不造成伤害——现有 E 技能（`brawler_skills.gd:19-26`）就是这么漏的。

2. **忘了拦 `Player._process`**
   空中会被方向键推着走，落点漂移。必须加 `is_skill_locked` 早退。

3. **没停主 `AnimationPlayer` 就改 `Sprite.scale/position`**
   `move` 动画每帧覆盖 `Sprite.position` / `Sprite.scale`，技能动作会被弹回。

4. **动了 `Visuals.scale` 做压扁**
   `visuals.scale` 是左右朝向（`player.gd:162-165`）。压扁只能用 `player.sprite.scale`，或放在 `SkillAnimPlayer` 的 `Visuals/Sprite:scale` 轨道里。

5. **技能动画里加了 `Sprite:position` 轨道**
   和脚本逐帧写的高度打架，角色会抖。技能动画只做 scale/rotation/shadow。

6. **子类仍保留旧 `_execute_skill_1()`**
   子类方法覆盖父类，Q 仍然是加伤害。改 `extends` 后必须删旧方法。

7. **把攻击盒挂在玩家节点下**
   落地后玩家一动，圆跟着走。挂到 Arena（`player.get_parent()`），先 `add_child` 再设 `global_position`。

8. **用 Tween 实现跳跃**
   Tween 不受 `Global.game_paused` 控制，升级界面里角色会继续飞。用逐帧状态机。

9. **忘了 `hitbox.source`**
   启用击退时 `enemy.gd:186` 会访问 `hitbox.source.global_position`，为空直接报错。

10. **给代码创建的攻击盒指望自动受击音效**
     `HitboxComponent.new()` 的 `_on_area_entered` 不会自动连接。伤害照常（敌人 Hurtbox 主动检测），音效要手动 `hitbox.area_entered.connect(hitbox._on_area_entered)`。

---

## 10. 执行顺序清单

- [ ] 1. **填代码**：把 `scenes/unit/players/skills/squash_skills.gd` 替换为 §2.7 的实现（保留 `class_name SquashSkills`）。
- [ ] 2. **基类**：`character_skills.gd:49-55` 加 `_can_cast_skill_1()`（§2.2）。
- [ ] 3. **玩家锁**：`player.gd` 加 `is_skill_locked` + `_process` 早退（§2.3）。
- [ ] 4. **换继承**：目标角色脚本第 1 行改 `extends SquashSkills`，删 `_execute_skill_1()`（§2.4）。
- [ ] 5. **做动画**：在 `player_well_rounded.tscn` 加 `SkillAnimPlayer` + `q_rise / q_hang / q_slam`（§3.2、§3.3）。
- [ ] 6. **设面板**：打开角色场景 → `Skills` 节点 → 调 `jump_distance / damage_radius / damage_value`（§5）。
- [ ] 7. **可选表现**：落地特效（§4.1）、预警圈（§4.2）、音效（§4.3）、震屏（§4.4）、HUD 图标（§4.5）。
- [ ] 8. **可选修复**：5 个脚本的 E 技能补 `collision_layer = 16`（§2.5）。
- [ ] 9. **验收**：按 §8 逐项测试，重点复查 §9 的 10 个坑。
