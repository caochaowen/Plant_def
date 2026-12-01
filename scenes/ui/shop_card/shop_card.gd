extends Panel
class_name ShopCard
## =============================================================================
## ShopCard（商店商品卡片 / Panel）
## -----------------------------------------------------------------------------
## 作用：商店里的一件商品。显示图标/名称/类型/描述/价格，并按品质着色；
##       玩家点击购买时校验武器数量上限与金币是否足够，足够则扣钱并发出
##       购买信号，然后销毁自身。
## =============================================================================


## 信号：商品被购买。参数 item：被购买的商品（ItemBase）。
## 连接到 ShopPanel._on_item_purchased。
signal on_item_purchased(item: ItemBase)


## 商品数据（ItemBase）。使用 setter _set_shop_item 在赋值时刷新显示。
@export var shop_item: ItemBase: set = _set_shop_item


## ---------------------------------------------------------------------------
## Balatro 卡片悬停动效配置参数（参考 godotshaders.com/shader/balatro-card-hover）
## ---------------------------------------------------------------------------
@export_group("Balatro Hover Effect")

## 是否启用 Balatro 风格悬停 Shader 与微动效。
@export var hover_effect_enabled: bool = true

## 鼠标悬停时的卡片目标缩放比例（参考原版 1.05）。
@export var hover_scale: Vector2 = Vector2(1.06, 1.06)

## 缩放、悬停权重、鼠标偏移的平滑插值速度（越大响应越快）。
@export var hover_lerp_speed: float = 12.0

## 鼠标相对卡片中心偏移的放大倍率（参考原版 * 2，用于增强透视倾斜感）。
@export var mouse_offset_multiplier: float = 1.5

## 鼠标相对中心偏移的最大限幅像素（对应原版 clampf(..., -value, value)）。
@export var max_mouse_offset: float = 400.0

## 待机状态下卡片微幅呼吸摆动的频率（对应原版 sin(TIME)）。
@export var idle_sway_speed: float = 1.6

## 待机微摆动最大旋转角（弧度，约 0.85 度，避免影响文字阅读）。
@export var idle_sway_angle: float = 0.015

## 悬停时卡片随鼠标左右位置产生的轻微跟随倾角（弧度，约 2 度）。
@export var hover_tilt_angle: float = 0.035


## ---------------------------------------------------------------------------
## 节点引用
## ---------------------------------------------------------------------------

## 商品图标控件。
@onready var item_icon: TextureRect = %ItemIcon

## 商品名称标签。
@onready var item_name: Label = %ItemName

## 商品类型标签。
@onready var item_type: Label = %ItemType

## 商品描述富文本。
@onready var item_description: RichTextLabel = %ItemDescription

## 价格标签。
@onready var coins_label: Label = %CoinsLabel


## ---------------------------------------------------------------------------
## Balatro 悬停动效运行时状态
## ---------------------------------------------------------------------------

## 累计时间（对应参考脚本中的 TIME），初始化时叠加随机相位错开同排卡片节奏。
var _hover_time: float = 0.0

## 平滑后的悬停权重（0.0 ~ 1.0），传给 Shader 的 hovering uniform。
var _hover_weight: float = 0.0

## 平滑后的鼠标相对卡片中心偏移，传给 Shader 的 mouse_screen_pos uniform。
var _smoothed_mouse_offset: Vector2 = Vector2.ZERO

## 缓存当前卡片独立的 ShaderMaterial，避免每帧重复类型检查。
var _shader_mat: ShaderMaterial = null


## 函数说明：节点就绪时初始化 Balatro 悬停 Shader 材质、中心轴点与待机相位。
## 被谁调用：由 Godot 引擎在节点进入场景树时自动调用。
## 调用了：_update_pivot_offset()、_apply_parent_material_recursive()。
func _ready() -> void:
	# 给每张卡片分配随机初始相位，防止商店 4 张卡片同步机械摆动。
	_hover_time = randf_range(0.0, TAU)

	# 将旋转/缩放轴点设为卡片中心，并在尺寸变化时自动保持居中。
	_update_pivot_offset()
	resized.connect(_update_pivot_offset)

	# 缓存 ShaderMaterial；若未设置本地独立副本则主动 duplicate，防止 4 张卡片共用参数。
	if material is ShaderMaterial:
		if not material.resource_local_to_scene:
			material = material.duplicate()
		_shader_mat = material as ShaderMaterial

	# 递归开启所有 CanvasItem 子节点的 use_parent_material，确保底板、图标、文字、按钮一体形变。
	_apply_parent_material_recursive(self)


## 函数说明：每帧更新卡片待机摆动、悬停检测、缩放旋转以及 Shader 参数。
## 被谁调用：由 Godot 引擎每渲染帧自动调用。
## 调用了：_is_cursor_touching()、_reset_hover_state()、ShaderMaterial.set_shader_parameter()。
func _process(delta: float) -> void:
	# 动效关闭或商店面板隐藏时重置状态，避免后台无意义计算。
	if not hover_effect_enabled or not is_visible_in_tree():
		_reset_hover_state()
		return

	_hover_time += delta

	# 帧率无关的指数平滑插值因子，保证不同刷新率下手感一致。
	var lerp_t := 1.0 - exp(-hover_lerp_speed * delta)
	var global_rect := get_global_rect()
	var card_center := global_rect.get_center()

	# 参考原版脚本：用全局矩形检测光标是否触碰卡片（鼠标移到内部 BuyButtom 上也保持悬停）。
	if _is_cursor_touching(global_rect):
		# 悬停态：平滑提升悬停权重、放大卡片、提高渲染层级避免被相邻卡片遮挡。
		_hover_weight = lerpf(_hover_weight, 1.0, lerp_t)
		scale = scale.lerp(hover_scale, lerp_t)
		z_index = 10

		# 计算鼠标相对卡片中心的偏移，放大并限幅（对应参考脚本的 clampf 逻辑）。
		var raw_offset := (get_global_mouse_position() - card_center) * mouse_offset_multiplier
		var clamped_offset := Vector2(
			clampf(raw_offset.x, -max_mouse_offset, max_mouse_offset),
			clampf(raw_offset.y, -max_mouse_offset, max_mouse_offset)
		)
		_smoothed_mouse_offset = _smoothed_mouse_offset.lerp(clamped_offset, lerp_t)

		# 卡片随鼠标水平位置轻微倾斜，增强 3D 跟随手感。
		var norm_x := clampf((get_global_mouse_position().x - card_center.x) / maxf(size.x * 0.5, 1.0), -1.0, 1.0)
		rotation = lerpf(rotation, norm_x * hover_tilt_angle, lerp_t)
	else:
		# 非悬停态：平滑回落到原始大小与 0 悬停权重，并叠加柔和的待机呼吸摆动。
		_hover_weight = lerpf(_hover_weight, 0.0, lerp_t)
		scale = scale.lerp(Vector2.ONE, lerp_t)
		if _hover_weight < 0.05:
			z_index = 0

		_smoothed_mouse_offset = _smoothed_mouse_offset.lerp(Vector2.ZERO, lerp_t)

		# 对应参考脚本中的 sin(TIME + phase) 待机摆动；不修改 position 以兼容 HBoxContainer 布局。
		var idle_rot := sin(_hover_time * idle_sway_speed) * idle_sway_angle
		rotation = lerpf(rotation, idle_rot, lerp_t)

	# 将本帧计算结果同步写入 Balatro Shader 的 uniform 参数。
	if _shader_mat:
		_shader_mat.set_shader_parameter("hovering", _hover_weight)
		_shader_mat.set_shader_parameter("mouse_screen_pos", _smoothed_mouse_offset)
		_shader_mat.set_shader_parameter("card_center", card_center)
		_shader_mat.set_shader_parameter("card_size", size * scale)


## 函数说明：将卡片变换轴点保持在几何中心，确保缩放与旋转围绕中心进行。
## 被谁调用：_ready() 以及 resized 信号。
func _update_pivot_offset() -> void:
	pivot_offset = size * 0.5


## 函数说明：判断全局鼠标位置是否落在卡片矩形范围内（对应参考脚本的 is_cursor_touching）。
## 参数 global_rect：当前卡片的全局边界矩形。
## 返回值：鼠标在卡片内返回 true，否则返回 false。
func _is_cursor_touching(global_rect: Rect2) -> bool:
	return global_rect.has_point(get_global_mouse_position())


## 函数说明：递归将所有子 CanvasItem 的 use_parent_material 设为 true，使整卡统一应用着色器。
## 参数 node：当前遍历的父节点。
func _apply_parent_material_recursive(node: Node) -> void:
	for child in node.get_children():
		if child is CanvasItem:
			child.use_parent_material = true
		_apply_parent_material_recursive(child)


## 函数说明：重置卡片悬停变换与 Shader 参数到初始静止状态。
## 被谁调用：_process()（当动效关闭或节点不可见时）。
func _reset_hover_state() -> void:
	_hover_weight = 0.0
	_smoothed_mouse_offset = Vector2.ZERO
	scale = Vector2.ONE
	rotation = 0.0
	z_index = 0
	if _shader_mat:
		_shader_mat.set_shader_parameter("hovering", 0.0)
		_shader_mat.set_shader_parameter("mouse_screen_pos", Vector2.ZERO)


## 函数说明：商品的 setter，赋值时刷新所有显示字段与品质边框。
## 被谁调用：由 Godot 在给 shop_item 赋值时自动调用（ShopPanel.load_shop）。
## 调用了：value.get_description()、Global.get_tier_style()、add_theme_stylebox_override()。
func _set_shop_item(value: ItemBase) -> void:
	# 保存商品数据到 shop_item。
	shop_item = value
	# 填充图标、名称、价格。
	item_icon.texture = value.item_icon
	item_name.text = value.item_name
	# ItemBase.ItemType.keys() 返回枚举所有键名（如 ["WEAPON","UPGRADE","PASSIVE"]），
	# 用 value.item_type（整数）作为下标取出对应的类型名文本。
	item_type.text = ItemBase.ItemType.keys()[value.item_type]
	# 调用商品的 get_description() 获取 BBCode 描述文本。
	item_description.text = value.get_description()
	# 价格文本。
	coins_label.text = str(value.item_cost)

	# 用品质取样式覆盖 panel 样式，让商品卡片边框显示品质颜色。
	var style := Global.get_tier_style(value.item_tier)
	add_theme_stylebox_override("panel", style)


## 函数说明：购买按钮回调，校验后购买商品。
## 被谁调用：由购买按钮的 pressed 信号触发。
## 调用了：SoundManager.play_sound()、on_item_purchased.emit()、queue_free()。
func _on_buy_buttom_pressed() -> void:
	# 播放 UI 点击音效。
	SoundManager.play_sound(SoundManager.Sound.UI)

	# 若已装备武器已达 6 把上限，直接返回（武器槽满，不允许再买武器）。
	if Global.equipped_weapons.size() >= 6:
		return

	# 若全局金币足够支付商品价格。
	if Global.coins >= shop_item.item_cost:
		# 扣除金币。
		Global.coins -= shop_item.item_cost
		# 发出购买信号（把商品传给 ShopPanel 处理入背包/生效）。
		on_item_purchased.emit(shop_item)
		# 购买成功后销毁本商品卡片。
		queue_free()
