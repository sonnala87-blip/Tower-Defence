// 바닥에 까는 원/고리 (사거리, 그림자, 예고 원, 지역 효과). 평면(PlaneMesh 1×1) 위에 그린다
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

uniform vec4 color : source_color = vec4(1.0);
uniform float inner = 0.0;   // 0 = 꽉 찬 원, 0.96 = 얇은 고리 (반지름 1 기준)
uniform float soft = 0.0;    // 1 = 가장자리로 갈수록 흐려짐 (그림자)
uniform float fill = 1.0;    // 예고 원: 안쪽이 차오르는 정도

void fragment() {
	float r = length(UV - vec2(0.5)) * 2.0;
	if (r > 1.0 || r < inner) discard;
	if (r > fill && inner == 0.0) discard;
	float a = color.a;
	if (soft > 0.0) a *= 1.0 - smoothstep(0.35, 1.0, r) * soft;
	ALBEDO = color.rgb;
	ALPHA = a;
}
