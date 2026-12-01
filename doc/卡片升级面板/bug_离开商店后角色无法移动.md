# Bug：波中找老板 → 购买 → 点「离开」后角色无法移动（死锁）

> 本文是**问题分析与修复方案**，不直接改代码。对应实现方案见 `merge_upgrade_into_shop.md`。
> 所有引用为 `文件:行号`。

## 1. 现象

波中靠近商店老板按交互键打开商店 → 购买完成后点「离开」关闭商店面板 → **角色无法移动**，卡死在安全区内，下一波也永远不触发。

## 2. 根本原因：`Global.shop_phase` 一个标记承担了两个相互冲突的职责，形成死锁

`Global.shop_phase`（`autoloads/global.gd:153`）同时被用来：

1. **软锁玩家** —— `scenes/unit/players/player.gd:88`

   ```gdscript
   if Global.shop_phase: return      # 商店阶段软锁：不处理移动/冲刺/技能输入
   ```

   `shop_phase == true` 时玩家 `_process` 直接早退 → 玩家**不能移动**。

2. **门控「走出安全区 → 下一波」检测** —— `scenes/arena/arena.gd:98`

   ```gdscript
   if Global.shop_phase and is_instance_valid(shopkeeper) and is_instance_valid(Global.player):
       if Global.player.global_position.distance_to(shopkeeper.global_position) > shopkeeper.safe_radius:
           start_new_wave()          # 这里才会把 shop_phase 置回 false
   ```

而 `shop_phase` **唯一**被置回 `false` 的地方，就在 `start_new_wave()` 里（`arena.gd:140`）。

于是形成死锁：

```
点「离开」→ Arena._on_shop_leave (arena.gd:369)
  → 只 hide 面板，刻意不置 shop_phase=false（等玩家走出安全区再触发下一波）
  → shop_phase 仍是 true
  → Player._process 早退 (player.gd:88) → 玩家不能移动
  → 玩家永远走不出安全区
  → Arena._process 距离检测 (arena.gd:98) 永远不触发 → start_new_wave 永远不调用
  → shop_phase 永远无法置回 false → 死锁
```

一句话：**「离开」后需要玩家「能动」才能走出安全区，但 `shop_phase=true` 又把玩家锁死了，两者互相卡住。**

这是方案本身的一处自相矛盾：§5 的软锁（`shop_phase` 早退）与 §10 的「离开后不复位 `shop_phase`、靠走出安全区触发下一波」无法同时成立（文档 §12 决策点 2 其实已经埋了这个坑）。

## 3. 修复方案

### 方案 A（推荐，改动最小）：去掉软锁

删除 `scenes/unit/players/player.gd:88` 这一行：

```gdscript
if Global.shop_phase: return      # ← 删除
```

理由：

- v2 里敌人**不冻结**，安全区靠「斥力」把敌人挡在外，玩家在安全区内天然安全，不再需要「软锁」来防误操作。
- 去掉后，玩家在商店阶段（含面板打开时）都能移动；点「离开」后自然能走出安全区 → 触发 `start_new_wave` → `shop_phase` 置 false，死锁解除。
- 代价：商店面板打开时玩家也能移动，若玩家主动走出安全区（>300px）会提前触发下一波。这正是「离开安全区 = 跳过当前波」的设计本意，不算错误——只是逛店时别乱走即可。

### 方案 B（保留软锁，拆分两个状态，体验更干净）

若希望「面板打开时锁人、点离开后放人」，把两个职责拆开：

1. `autoloads/global.gd` 新增一个独立标记（`shop_phase` 含义改为「商店/升级 UI 正在显示」，只控制软锁）：

   ```gdscript
   var shop_phase := false        # 商店/升级 UI 是否正在显示（控制软锁）
   var waiting_for_exit := false  # 是否已点离开、正等玩家走出安全区再开下一波
   ```

2. `scenes/arena/arena.gd:369` 的 `_on_shop_leave()` 放人并进入「等离场」：

   ```gdscript
   func _on_shop_leave() -> void:
       shop_panel.hide()
       upgrade_panel.hide()
       Global.shop_phase = false      # ★ 释放软锁，玩家恢复移动
       Global.waiting_for_exit = true # ★ 进入「等玩家走出安全区」状态
   ```

3. `scenes/arena/arena.gd:98` 离场检测改用 `waiting_for_exit`：

   ```gdscript
   if Global.waiting_for_exit and is_instance_valid(shopkeeper) and is_instance_valid(Global.player):
       if Global.player.global_position.distance_to(shopkeeper.global_position) > shopkeeper.safe_radius:
           start_new_wave()
           return
   ```

4. `scenes/arena/arena.gd:140` 的 `start_new_wave()` 把两个标记都复位：

   ```gdscript
   Global.shop_phase = false
   Global.waiting_for_exit = false
   ```

5. `scenes/unit/players/player.gd:88` 保留软锁（仍按 `shop_phase` 判断）不变。

这样：面板打开时 `shop_phase=true` 锁人；点离开后 `shop_phase=false` 放人、`waiting_for_exit=true` 等离场；走出安全区 → `start_new_wave` 全部复位。

## 4. 涉及文件

| 文件 | 行号 | 内容 |
| --- | --- | --- |
| `scenes/unit/players/player.gd` | 88 | 软锁（方案 A 删除 / 方案 B 保留） |
| `scenes/arena/arena.gd` | 98–101 | 离场检测（方案 B 改用 `waiting_for_exit`） |
| `scenes/arena/arena.gd` | 140 | `start_new_wave` 复位（方案 B 加复位） |
| `scenes/arena/arena.gd` | 369–373 | `_on_shop_leave`（方案 B 加放人 + 等离场） |
| `autoloads/global.gd` | 153 | `shop_phase`（方案 B 新增 `waiting_for_exit`） |

## 5. 顺带发现（非本次主因，建议一并处理）

`scenes/unit/Shopkeeper/shopkeeper.gd:46` 的 `_process` 只判了 `if Global.game_paused: return`，没判 `shop_phase`。v2 里商店阶段 `game_paused=false`，所以商店面板打开时，玩家若仍在交互距离内按「interact」，会再次触发 `on_interact` → 反复调用 `open_shop()`（重载商品、重开面板）。

建议在 `shopkeeper.gd:48` 之后加一行：

```gdscript
if Global.shop_phase: return      # 商店阶段不重复响应交互，避免反复开店
```

## 6. 验证清单

- [ ] 波中靠近老板 → 交互开商店 → 购买 → 点「离开」→ 角色能正常移动。
- [ ] 离开后走出安全区（>300px）→ 下一波开始、波数 +1、`shop_phase` 复位。
- [ ] 波末自然结束 → 瞬移到老板 → 开商店 → 离开 → 走出安全区 → 下一波。
- [ ] （方案 B）面板打开时角色被锁；点离开后恢复移动。
- [ ] （顺带）商店面板打开时再按交互键不会重复开店。
