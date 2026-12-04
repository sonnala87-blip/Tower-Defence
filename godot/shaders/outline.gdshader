// 블렌더 모델용 외곽선: 법선 방향으로 살짝 부풀린 뒷면을 진갈색으로 칠한다
shader_type spatial;
render_mode unshaded, cull_front;

uniform vec4 color : source_color = vec4(0.243, 0.153, 0.137, 1.0);
uniform float width = 0.018;

void vertex() {
	VERTEX += normalize(NORMAL) * width / max(length(MODEL_MATRIX[0].xyz), 0.0001);
}

void fragment() {
	ALBEDO = color.rgb;
}
