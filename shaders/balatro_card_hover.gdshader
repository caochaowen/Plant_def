shader_type canvas_item;

// =============================================================================
// Balatro Card Hover Shader（小丑牌风格卡片悬停着色器）
// -----------------------------------------------------------------------------
// 参考来源：https://godotshaders.com/shader/balatro-card-hover/
// 适配目标：Godot 4.x UI Control（ShopCard Panel 及其子节点）
//
// 核心原理：
//   1. 利用 MODEL_MATRIX 将卡片及所有开启 use_parent_material 的子节点顶点
//      统一换算到以卡片中心为原点的归一化空间，确保底板、图标、文字、购买按钮
//      同步形变，不发生错位撕裂。
//   2. 沿用参考 Shader 中来自 Balatro 的 mid_dist 与 mouse_offset 距离公式，
//      计算悬停权重下的顶点收缩量 scale：靠近鼠标的角保持放大、远离鼠标的角
//      向中心透视收缩，在 2D UI 上模拟 3D 卡片倾斜效果。
//   3. 在 fragment() 中基于统一的卡片坐标 card_uv 叠加随鼠标移动的柔和斜向反光，
//      同时完整保留原有的 StyleBoxFlat 品质边框、图标贴图和字体颜色。
// =============================================================================

// 鼠标相对卡片中心的像素偏移（由 shop_card.gd 每帧更新）
uniform vec2 mouse_screen_pos = vec2(0.0, 0.0);
// 悬停状态权重（0.0 = 未悬停，1.0 = 完全悬停，由脚本平滑插值驱动）
uniform float hovering : hint_range(0.0, 1.0) = 0.0;
// 鼠标偏移缩放系数（参考原版 screen_scale，值越小形变越灵敏）
uniform float screen_scale : hint_range(0.1, 5.0) = 1.0;

// 卡片在 Canvas 中的全局中心坐标（像素，由脚本每帧写入）
uniform vec2 card_center = vec2(160.0, 200.0);
// 卡片实际尺寸（像素，用于把坐标归一化到 [0, 1]）
uniform vec2 card_size = vec2(320.0, 400.0);

// 3D 透视倾斜形变倍率（默认值 10.0 在 320x400 卡片上约产生 12~16px 的远角收缩）
uniform float tilt_strength : hint_range(0.0, 25.0) = 10.0;
// 悬停时整卡向上轻微抬升的像素高度（在顶点阶段偏移，不干扰 HBoxContainer 布局）
uniform float hover_lift : hint_range(0.0, 30.0) = 8.0;
// 悬停卡面反光高光强度（设为 0.0 可关闭反光）
uniform float sheen_strength : hint_range(0.0, 0.5) = 0.16;
// 悬停卡面反光颜色
uniform vec4 sheen_color : source_color = vec4(1.0, 0.98, 0.92, 1.0);

// 传递给 fragment() 的统一卡片归一化坐标（范围约 [0, 1]）
varying vec2 card_uv;

void vertex() {
	// 防止初始化前 card_size 为 0 导致除零
	vec2 safe_size = max(card_size, vec2(1.0));

	// 1. 将当前节点的局部 VERTEX 变换到 Canvas 全局坐标，再求相对卡片中心的偏移
	vec2 world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	vec2 rel_pos = world_pos - card_center;

	// 2. 归一化到 [0, 1] 卡片空间（对应参考 Shader 中的 screen_size = vec2(1.0, 1.0)）
	vec2 screen_size = vec2(1.0, 1.0);
	vec2 norm_pos = (rel_pos / safe_size) + 0.5 * screen_size;
	card_uv = norm_pos;

	// 3. 参考 Shader 核心公式：计算顶点到卡片中心的归一化距离 mid_dist ∈ [0.0, ~0.5]
	//    分母 (2.0 - mid_dist) 恒在 [1.5, 2.0]，避免原始像素坐标直接运算时的除零风险
	float mid_dist = length(norm_pos - 0.5 * screen_size) / length(screen_size);

	// 4. 计算顶点与鼠标在归一化空间中的偏移向量
	vec2 norm_mouse = mouse_screen_pos / safe_size;
	vec2 v_centered = norm_pos - 0.5 * screen_size;
	vec2 mouse_offset = (v_centered - norm_mouse) / max(screen_scale, 0.001);

	// 5. Balatro 经典悬停顶点缩放公式：
	//    远离鼠标的顶点 |mouse_offset|^2 更大，scale 更负，从而向中心收缩形成 3D 透视
	float mouse_dist_sq = dot(mouse_offset, mouse_offset);
	float scale = 0.2 * (-0.03 - 0.3 * max(0.0, 0.3 - mid_dist)) *
				  hovering * mouse_dist_sq / (2.0 - mid_dist);

	// 6. 按中心径向方向施加透视缩放，并叠加悬停时的轻微上浮
	VERTEX += v_centered * scale * safe_size * tilt_strength;
	VERTEX.y -= hover_lift * hovering;
}

void fragment() {
	// Godot 4 中 COLOR 已预填充原始渲染结果（StyleBox、纹理、字体），此处仅做叠加反光
	if (hovering > 0.001 && sheen_strength > 0.0) {
		vec2 safe_size = max(card_size, vec2(1.0));
		vec2 norm_mouse = mouse_screen_pos / safe_size;
		vec2 centered_uv = card_uv - vec2(0.5);

		// 斜向高光带随鼠标位置滑动，模拟卡面倾斜时的光线反射
		float light_proj = dot(centered_uv, normalize(vec2(0.7, 1.0))) - dot(norm_mouse, vec2(0.6, 0.6));
		float sheen = smoothstep(0.35, 0.0, abs(light_proj));

		// 乘以 COLOR.a 确保圆角外的透明像素不会被提亮
		COLOR.rgb += sheen_color.rgb * sheen * hovering * sheen_strength * COLOR.a;
	}
}
