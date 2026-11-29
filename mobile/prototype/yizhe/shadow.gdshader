shader_type canvas_item;
// 影人离灯：离幕越远，影子越大、越糊、越暗。blur 是模糊半径（贴图像素），shade 是压暗的程度。
uniform float blur = 0.0;
uniform float shade = 0.0;
uniform float flash = 0.0;  // 挨打、出招时一闪（往白里提）
uniform float ghost = 0.0;  // 夜色画风的妖：皮子压暗，亮处透出鬼火绿，外沿一圈紫光

varying vec4 tint;

const vec2 DISC[12] = vec2[](
	vec2(-0.326, -0.406), vec2(-0.840, -0.074), vec2(-0.696, 0.457), vec2(-0.203, 0.621),
	vec2(0.962, -0.195), vec2(0.473, -0.480), vec2(0.519, 0.767), vec2(0.185, -0.893),
	vec2(0.507, 0.064), vec2(0.896, 0.412), vec2(-0.322, -0.933), vec2(-0.792, -0.598)
);

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	if (blur > 0.05) {
		vec2 px = TEXTURE_PIXEL_SIZE * blur;
		for (int i = 0; i < 12; i++) {
			c += texture(TEXTURE, UV + DISC[i] * px);
		}
		c /= 13.0;
	}
	if (ghost > 0.0) {
		float l = dot(c.rgb, vec3(0.3, 0.59, 0.11));
		vec3 dark = c.rgb * vec3(0.5, 0.46, 0.62);
		vec3 fire = vec3(0.45, 1.0, 0.5) * smoothstep(0.45, 0.85, l) * 0.75;
		c.rgb = mix(c.rgb, dark + fire, ghost);
		// 外沿一圈紫光，暗底上也认得出轮廓
		float edge = 0.0;
		for (int i = 0; i < 8; i++) {
			edge = max(edge, texture(TEXTURE, UV + DISC[i] * TEXTURE_PIXEL_SIZE * 2.5).a);
		}
		float rim = edge * (1.0 - c.a) * ghost;
		c = vec4(mix(vec3(0.62, 0.42, 1.0), c.rgb, c.a), max(c.a, rim * 0.4));
	}
	c *= tint;
	c.rgb = mix(c.rgb, c.rgb * vec3(0.30, 0.17, 0.10), shade);
	c.rgb = mix(c.rgb, vec3(1.0, 0.96, 0.85), flash * c.a);
	COLOR = c;
}
