#include <flutter/runtime_effect.glsl>

uniform vec2 u_size;
uniform sampler2D u_backdrop;

out vec4 frag_color;

void main() {
  vec2 uv = FlutterFragCoord().xy / u_size;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif

  // Preserve the center. A small inward shift near the rim imitates the
  // curved edge of a clear glass lens without blur or animated uniforms.
  vec2 from_center = uv - vec2(0.5);
  vec2 edge = smoothstep(vec2(0.31, 0.24), vec2(0.50, 0.50), abs(from_center));
  float rim = max(edge.x, edge.y);
  vec2 shifted = clamp(uv - from_center * (0.010 * rim), vec2(0.0), vec2(1.0));
  frag_color = texture(u_backdrop, shifted);
}
