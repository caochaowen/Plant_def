# 商店卡片（ShopCard）与煅体卡片（UpgradeCard）Balatro 风格悬停 Shader 实现与修改记录

> 参考来源：[Balatro Card Hover - Godot Shaders](https://godotshaders.com/shader/balatro-card-hover/)  
> 适用引擎：Godot 4.6（Mobile 渲染器，`canvas_item` 着色器）  
> 目标节点：`scenes/ui/shop_card/shop_card.tscn`（`ShopCard`）、`scenes/ui/upgrade_card/upgrade_card.tscn`（`UpgradeCard`）、`scenes/ui/upgrade_panel/upgrade_panel.tscn`（`UpgradePanel`）

---

## 1. 效果目标与参考方案分析

参考页面 **Balatro Card Hover** 移植自《Balatro》的卡牌悬停表现，由两部分协同完成：

1. **顶点着色器（`shader_type canvas_item`）**  
   通过 `mouse_screen_pos`、`hovering`、`screen_scale` 三个 uniform，按顶点到中心的距离 `mid_dist` 与相对鼠标偏移 `mouse_offset` 的二次方衰减，计算顶点缩放量 `scale`，让卡片在 2D 平面上呈现出随鼠标位置变化的 3D 透视倾斜感。
2. **GDScript 交互脚本**  
   在 `_process(delta)` 中维护时间 `TIME`、检测光标是否落在卡片区域内（`is_cursor_touching`），平滑切换卡片缩放与待机摆动，并实时把 `hovering` 与限幅后的 `mouse_screen_pos` 写入 `ShaderMaterial`。

### 针对本项目 UI（`ShopCard`）的关键适配点

参考原版脚本是面向单张可拖拽 `Sprite2D / Button` 主菜单卡写的，直接照搬到本项目的 `ShopCard` 会遇到 4 个典型问题，本次实现已逐一适配：

| 问题 | 原版写法在 `ShopCard` 中的隐患 | 本项目适配方案 |
| --- | --- | --- |
| **1. 像素坐标除零风险** | 原版 `screen_size = vec2(1.0, 1.0)` 直接与像素级 `VERTEX`（`320×400`）相减，导致 `mid_dist` 远大于 `1.0`，分母 `2.0 - mid_dist` 可能逼近 `0` 或变负，造成顶点飞散 | 传入 `card_center` 与 `card_size`，先把顶点归一化到 `[0, 1]` 卡片空间，确保 `mid_dist ∈ [0, 0.5]`、分母恒在 `[1.5, 2.0]` |
| **2. 多子节点错位撕裂** | `ShopCard` 下包含 `ItemBG`、`ItemIcon`、`ItemName`、`ItemType`、`ItemDescription`、`BuyButtom`、`CoinsLabel` 等子节点，各自局部 `VERTEX` 原点不同 | 所有子节点开启 `use_parent_material = true`，并在 `vertex()` 中使用 `MODEL_MATRIX` 统一换算到卡片中心坐标系，实现整卡一体透视形变 |
| **3. 与 `HBoxContainer` 布局冲突** | `ShopCard` 放在 `ShopPanel` 的 `ItemsContainer (HBoxContainer)` 中，直接修改 `self.position` 会与容器布局打架或发生漂移 | 不修改 `position`，改用 `pivot_offset = size * 0.5` 配合 `scale`、`rotation` 与着色器顶点 `hover_lift` 实现放大、摆动与上浮 |
| **4. 多张卡片共享材质串扰** | `ShopPanel.load_shop()` 会实例化 4 张 `ShopCard`，默认共用同一个 `ShaderMaterial` 资源，悬停一张会导致四张同时倾斜 | `shop_card.tscn` 中为 `ShaderMaterial` 开启 `resource_local_to_scene = true`，且在 `shop_card.gd` 的 `_ready()` 中做 `duplicate()` 兜底 |

此外，原版主菜单卡的左键拖拽（`bla = 1`）不适用于商店购买卡片，已改为保留原购买按钮点击逻辑，并在片元着色器 `fragment()` 中补充了基于统一 `card_uv` 的柔和斜向悬停反光（`sheen`），使卡片交互反馈更接近 Balatro 质感。

---

## 2. 具体修改清单与过程

本次共涉及 **1 个新增着色器文件**、**2 个修改文件**：

1. **新增**：`shaders/balatro_card_hover.gdshader`
2. **修改**：`scenes/ui/shop_card/shop_card.tscn`
3. **修改**：`scenes/ui/shop_card/shop_card.gd`

---

### 步骤一：新增 Balatro 悬停着色器

新建文件：`shaders/balatro_card_hover.gdshader`

- **Uniform 参数说明**：
  - `mouse_screen_pos`（`vec2`）：鼠标相对卡片中心的像素偏移，由脚本每帧更新。
  - `hovering`（`float`，`0.0 ~ 1.0`）：悬停权重，由脚本指数平滑插值驱动。
  - `screen_scale`（`float`，默认 `1.0`）：对应原版 `screen_scale`，值越小对鼠标移动越敏感。
  - `card_center` / `card_size`（`vec2`）：卡片在 Canvas 中的全局中心与实际尺寸，用于统一归一化坐标。
  - `tilt_strength`（`float`，默认 `10.0`）：3D 透视倾斜强度倍率（在 `320×400` 卡片上远角约收缩 `12~16px`）。
  - `hover_lift`（`float`，默认 `8.0`）：悬停时整卡向上抬升的像素高度。
  - `sheen_strength` / `sheen_color`：悬停时的斜向卡面高光强度（`0.16`）与颜色（暖白）。
- **顶点阶段 `vertex()`**：
  1. 通过 `(MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy - card_center` 获取顶点相对卡片中心的坐标，并归一化到 `[0, 1]`（同步传给 `varying vec2 card_uv`）。
  2. 套用 Balatro 核心公式：
     ```glsl
     float mid_dist = length(norm_pos - 0.5 * screen_size) / length(screen_size);
     vec2 mouse_offset = (v_centered - norm_mouse) / max(screen_scale, 0.001);
     float scale = 0.2 * (-0.03 - 0.3 * max(0.0, 0.3 - mid_dist)) *
                   hovering * dot(mouse_offset, mouse_offset) / (2.0 - mid_dist);
     ```
  3. 沿径向 `v_centered` 施加 `v_centered * scale * safe_size * tilt_strength`，实现四象限对称的 3D 透视倾斜，并叠加 `VERTEX.y -= hover_lift * hovering`。
- **片元阶段 `fragment()`**：
  - 保留 Godot 4 自动填充的 `COLOR`（兼容 `StyleBoxFlat` 品质边框、`TextureRect` 图标、`Label` / `RichTextLabel` 文字）。
  - 当 `hovering > 0.001` 时，利用 `card_uv` 与 `norm_mouse` 计算随鼠标滑动的斜向高光带，乘以 `COLOR.a` 后叠加到 `COLOR.rgb`，避免圆角外透明区域被提亮。

---

### 步骤二：在商店卡片场景中挂载独立材质

修改文件：`scenes/ui/shop_card/shop_card.tscn`

1. 引入外部着色器资源 `res://shaders/balatro_card_hover.gdshader`（`load_steps` 从 `9` 更新为 `11`）。
2. 新建 `ShaderMaterial` 子资源 `ShaderMaterial_balatro`：
   - 开启 `resource_local_to_scene = true`，确保每次在商店实例化的 4 张卡片各自拥有独立材质实例。
   - 绑定上述 shader 并写入默认参数。
3. 在根节点 `ShopCard (Panel)` 上：
   - 设置 `material = SubResource("ShaderMaterial_balatro")`。
   - 设置 `pivot_offset = Vector2(160, 200)`（卡片 `320×400` 的几何中心），保证缩放和旋转以中心为轴。
4. 为 `ShopCard` 下所有 UI 子节点（`MarginContainer`、`Control`、`ItemBG`、`ItemIcon`、`ItemName`、`ItemType`、`ItemDescription`、`BuyButtom`、`HBoxContainer`、`TextureRect`、`CoinsLabel`）开启 `use_parent_material = true`，让整张卡片作为一个整体参与着色器形变与高光渲染。

---

### 步骤三：在商店卡片脚本中接入悬停交互与 Uniform 更新

修改文件：`scenes/ui/shop_card/shop_card.gd`

在保留原有 `shop_item` 显示刷新与 `_on_buy_buttom_pressed()` 购买逻辑的基础上，新增以下功能（均已添加完整中文注释）：

1. **导出参数分组 `@export_group("Balatro Hover Effect")`**  
   支持在 Godot Inspector 中直接微调：
   - `hover_effect_enabled`（总开关，默认 `true`）
   - `hover_scale`（悬停缩放，默认 `Vector2(1.06, 1.06)`）
   - `hover_lerp_speed`（平滑插值速度，默认 `12.0`）
   - `mouse_offset_multiplier`（鼠标偏移倍率，默认 `1.5`）
   - `max_mouse_offset`（偏移限幅，默认 `400.0`）
   - `idle_sway_speed` / `idle_sway_angle`（待机呼吸微摆动频率 `1.6`、最大倾角 `0.015 rad`）
   - `hover_tilt_angle`（悬停水平跟随倾角 `0.035 rad`）
2. **初始化 `_ready()`**
   - 随机化 `_hover_time = randf_range(0.0, TAU)`，错开同排 4 张卡片的待机摆动相位。
   - 调用 `_update_pivot_offset()` 并连接 `resized` 信号，保证轴点始终居中。
   - 缓存 `_shader_mat`，若未开启 `resource_local_to_scene` 则主动 `duplicate()` 兜底。
   - 调用 `_apply_parent_material_recursive(self)` 递归为子 `CanvasItem` 开启 `use_parent_material`，后续新增子节点也能自动生效。
3. **逐帧更新 `_process(delta)`**
   - 若关闭动效或卡片不可见（`not is_visible_in_tree()`），调用 `_reset_hover_state()` 复位。
   - 使用 `_is_cursor_touching(global_rect)`（基于 `get_global_rect().has_point(get_global_mouse_position())`）判断悬停。相比 `mouse_entered/exited`，鼠标移到内部 `BuyButtom` 上时不会误判离开卡片。
   - 使用帧率无关平滑系数 `lerp_t = 1.0 - exp(-hover_lerp_speed * delta)`：
     - **悬停时**：`_hover_weight -> 1.0`、`scale -> hover_scale`、`z_index = 10`（置顶防遮挡），计算限幅后的鼠标相对中心偏移并轻微跟随旋转。
     - **未悬停时**：`_hover_weight -> 0.0`、`scale -> Vector2.ONE`、`z_index -> 0`，旋转回归柔和的 `sin(_hover_time * idle_sway_speed) * idle_sway_angle` 待机摆动。
   - 每帧向 `_shader_mat` 写入 `hovering`、`mouse_screen_pos`、`card_center`、`card_size`。

---

### 步骤四：煅体面板卡片（UpgradeCard）统一尺寸、布局与 Balatro Shader

为了让煅体面板与商店面板拥有一致的视觉比例与悬停手感，复用同一个着色器 `shaders/balatro_card_hover.gdshader`，同步调整了 3 个文件：

1. **修改场景**：`scenes/ui/upgrade_card/upgrade_card.tscn`
   - **尺寸与边距对齐 `ShopCard`**：根节点 `custom_minimum_size` 从 `Vector2(300, 220)` 调整为 `Vector2(320, 400)`，`pivot_offset` 设为 `Vector2(160, 200)`；`MarginContainer` 四周内边距从 `8` 调整为 `16`。
   - **内部结构对齐 `ShopCard`**：
     - 新增 `ItemBG (Panel)`（`100×100` 深灰圆角底板）置于 `Icon` 下方。
     - `Name` 与新增的 `ItemType` 标签统一放在图标右侧（`offset_left = 118`，`font_size = 24`）。
     - `Description` 由单行 `Label` 改为 `RichTextLabel`（`288×186`，锚定卡片中下方、`font_size = 24`、`bbcode_enabled = true`，保留原有的黄绿高亮色），更好地兼容多属性强化描述。
     - `CustomButtom` 尺寸与定位调整为 `Vector2(240, 70)`、底部居中（`offset_left = -120, offset_top = -70, offset_right = 120`），与 `ShopCard` 的 `BuyButtom` 完全一致。
   - **挂载独立 ShaderMaterial**：绑定 `res://shaders/balatro_card_hover.gdshader` 并开启 `resource_local_to_scene = true`，所有子节点开启 `use_parent_material = true`。

2. **修改面板间距**：`scenes/ui/upgrade_panel/upgrade_panel.tscn`
   - 卡片加宽至 `320px` 后，将 `ItemsContainer` 的 `separation` 从 `24` 调整为 `16` 并设置 `custom_minimum_size = Vector2(1328, 400)`（与 `ShopPanel` 一致）。
   - 将主 `HBoxContainer` 的 `separation` 从 `64` 调整为 `32`，确保 4 张卡片（`1328px`）+ 间距（`32px`）+ `StatsContainer`（`480px`）总宽 `1840px`，在 `1920×1080` 视口左右各保留 `40px` 边距，悬停放大到 `1.06` 时不会被屏幕边缘裁切。

3. **修改脚本**：`scenes/ui/upgrade_card/upgrade_card.gd`
   - 新增 `%ItemType` 节点引用，并将 `%Description` 类型更新为 `RichTextLabel`；在 `_set_data()` 中同步填充 `item_type.text = ItemBase.ItemType.keys()[item_data.item_type]`。
   - 接入与 `ShopCard` 规范完全一致的 `@export_group("Balatro Hover Effect")` 参数、`_ready()` 初始化（随机待机相位、居中轴点、独立材质兜底、递归 `use_parent_material`）以及 `_process(delta)` 悬停检测与 Shader uniform 实时更新逻辑。

---

## 3. 参数微调建议

在 Godot 编辑器中打开 `scenes/ui/shop_card/shop_card.tscn`，选中根节点 `ShopCard` 即可实时调参：

- **觉得倾斜幅度偏大或偏小**：调节 `Material -> Shader Parameters -> Tilt Strength`（建议范围 `6.0 ~ 15.0`）。
- **想要更明显或关闭卡面反光**：调节 `Shader Parameters -> Sheen Strength`（`0.0` 为关闭，`0.25` 以上更亮）。
- **觉得悬停上浮高度不够**：调节 `Shader Parameters -> Hover Lift`（默认 `8.0` 像素）。
- **关闭待机微摆动**：在 `Inspector -> Balatro Hover Effect` 中将 `Idle Sway Angle` 设为 `0.0`。

---

## 4. 验证清单

在 Godot 编辑器中运行游戏并进入商店界面后，可按以下条目验收：

- [ ] 4 张商店卡片在未悬停时呈现错开相位的轻微呼吸摆动，无位置漂移。
- [ ] 鼠标移入任意一张卡片时，仅当前卡片放大、抬升并置顶，其余 3 张卡片不受影响。
- [ ] 鼠标在卡片四角移动时，卡片整体（包含品质边框、图标、名称、描述文字和购买按钮）同步产生 3D 透视倾斜与斜向高光移动，无文字/图标错位。
- [ ] 鼠标移到卡片底部的购买按钮（`BuyButtom`）上时，悬停效果保持稳定不闪烁，点击购买功能与金币扣除正常。
- [ ] 购买其中一张卡片销毁后，剩余卡片在 `HBoxContainer` 中的排版和悬停中心点自动更新正常。
- [ ] 进入煅体面板（`UpgradePanel`）后，4 张 `UpgradeCard` 与商店卡片保持完全一致的 `320×400` 尺寸、内部排版与间距，左右留白充足不贴边。
- [ ] 鼠标悬停在任意一张 `UpgradeCard`（含底部 `select` 按钮）上时，呈现与 `ShopCard` 相同的 3D 透视倾斜、上浮、放大置顶及斜向反光效果，点击选择强化后属性正常生效。
