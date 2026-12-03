#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uTime;

out vec4 fragColor;

float hash31(vec3 p) {
  p = fract(p * 0.1031);
  p += dot(p, p.yzx + 33.33);
  return fract((p.x + p.y) * p.z);
}

float noise3(vec3 x) {
  vec3 i = floor(x);
  vec3 f = fract(x);
  f = f * f * (3.0 - 2.0 * f);

  float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
  float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
  float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
  float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
  float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
  float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
  float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
  float n111 = hash31(i + vec3(1.0, 1.0, 1.0));

  float nx00 = mix(n000, n100, f.x);
  float nx10 = mix(n010, n110, f.x);
  float nx01 = mix(n001, n101, f.x);
  float nx11 = mix(n011, n111, f.x);

  float nxy0 = mix(nx00, nx10, f.y);
  float nxy1 = mix(nx01, nx11, f.y);

  return mix(nxy0, nxy1, f.z);
}

float fbm(vec3 p) {
  float v = 0.0;
  float a = 0.5;
  for (int i = 0; i < 5; i++) {
    v += a * noise3(p);
    p = p * 2.03 + vec3(13.1, 7.7, 5.3);
    a *= 0.5;
  }
  return v;
}

void main() {
  vec2 res = max(uSize, vec2(1.0));
  vec2 p = (FlutterFragCoord().xy - 0.5 * res) / (0.48 * min(res.x, res.y));
  float r2 = dot(p, p);
  float edge = 1.0 - smoothstep(0.95, 1.02, r2);
  if (edge <= 0.001) {
    fragColor = vec4(0.0);
    return;
  }

  float z = sqrt(max(0.0, 1.0 - min(r2, 1.0)));
  vec3 n = normalize(vec3(p.x, p.y, z));

  // Domain-warped 3D FBM cloud turbulence on the sphere surface
  vec3 flow = vec3(uTime * 0.16, -uTime * 0.08, uTime * 0.11);
  vec3 q = vec3(
    fbm(n * 2.2 + flow),
    fbm(n * 2.2 + vec3(5.2, 1.3, 2.8) - flow * 0.7),
    fbm(n * 2.2 + vec3(2.1, 8.4, 4.1) + flow * 0.5)
  );
  float f = fbm(n * 2.7 + q * 1.45 + vec3(0.0, -uTime * 0.05, 0.0));

  // Sky-blue upper dome + milky periwinkle-white volumetric cloud body
  vec3 skyTop = vec3(0.20, 0.45, 0.98);
  vec3 skyMid = vec3(0.42, 0.66, 1.00);
  vec3 skyCol = mix(skyTop, skyMid, smoothstep(-0.95, 0.35, n.y) * 0.75 + f * 0.25);

  // Cloud density biased so top ~25% shows vibrant sky blue & wispy billows,
  // upper-mid forms a sunlit white ridge, and lower ~65% is creamy cloud volume
  float cloudMask = smoothstep(-0.38, 0.34, n.y + (f - 0.46) * 0.92);
  float ridgeHighlight = smoothstep(-0.18, 0.08, n.y + (f - 0.50) * 0.65) *
                         (1.0 - smoothstep(0.12, 0.62, n.y));

  vec3 cloudLower = mix(vec3(0.76, 0.85, 1.00), vec3(0.95, 0.97, 1.00), smoothstep(0.28, 0.78, f));
  vec3 col = mix(skyCol, cloudLower, cloudMask);
  col = mix(col, vec3(1.0, 1.0, 1.0), clamp(ridgeHighlight * 0.85 + pow(f, 2.4) * 0.35, 0.0, 1.0));

  // Subtle 3D spherical shading & soft atmospheric rim
  float diff = 0.88 + 0.12 * dot(n, normalize(vec3(-0.3, -0.45, 0.85)));
  float fresnel = pow(1.0 - clamp(n.z, 0.0, 1.0), 2.8);
  col *= diff;
  col = mix(col, vec3(0.72, 0.85, 1.0), fresnel * 0.32);

  fragColor = vec4(col * edge, edge);
}
