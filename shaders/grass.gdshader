shader_type spatial;
// Pasto que se mece con el viento. El color de cada mata viene del MultiMesh (COLOR);
// `tint` lo aclara u oscurece según la restauración del bioma. La punta se mueve más
// que la base y el pie de cada hoja es más oscuro (oclusión barata).
render_mode cull_disabled, specular_disabled;

uniform vec4 tint : source_color = vec4(1.0);
uniform float sway = 0.14;
uniform float wind_speed = 1.3;

varying float blade_height;

void vertex() {
	blade_height = clamp(VERTEX.y + 0.5, 0.0, 1.0);
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float phase = TIME * wind_speed + origin.x * 0.31 + origin.z * 0.23;
	float gust = sin(phase) * 0.7 + sin(phase * 2.3 + 1.7) * 0.3;
	float bend = gust * sway * blade_height * blade_height;
	VERTEX.x += bend;
	VERTEX.z += bend * 0.45;
}

void fragment() {
	vec3 base = COLOR.rgb * tint.rgb;
	ALBEDO = mix(base * 0.5, base * 1.1, blade_height);
	ROUGHNESS = 0.92;
}
