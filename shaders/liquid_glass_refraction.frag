#include <flutter/runtime_effect.glsl>

uniform vec2 u_size;
uniform sampler2D u_backdrop;

out vec4 frag_color;

void main() {
  vec2 uv = FlutterFragCoord().xy / u_size;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif

  // Measure distance from the capsule's axis so the lens follows its round ends.
  vec2 p = (uv - 0.5) * u_size;
  float radius = 0.5 * u_size.y;
  float half_axis = max(0.0, 0.5 * u_size.x - radius);
  vec2 radial = p - vec2(clamp(p.x, -half_axis, half_axis), 0.0);
  float rim = smoothstep(0.82, 1.0, length(radial) / radius);
  vec2 shifted = clamp(uv - radial * (0.055 * rim) / u_size, vec2(0.0), vec2(1.0));
  frag_color = texture(u_backdrop, shifted);
}
