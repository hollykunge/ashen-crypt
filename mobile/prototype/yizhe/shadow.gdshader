shader_type canvas_item;
// 影人离灯：离幕越远，影子越大、越糊、越暗。blur 是模糊半径（贴图像素），shade 是压暗的程度。
uniform float blur = 0.0;
uniform float shade = 0.0;
uniform float flash = 0.0;  // 挨打、出招时一闪（往白里提）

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
	c *= tint;
	c.rgb = mix(c.rgb, c.rgb * vec3(0.30, 0.17, 0.10), shade);
	c.rgb = mix(c.rgb, vec3(1.0, 0.96, 0.85), flash * c.a);
	COLOR = c;
}
