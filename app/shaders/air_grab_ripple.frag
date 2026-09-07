#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uTime;
uniform float uScale;
uniform float uLift;
uniform float uAmp;
uniform vec2 uPhotoMin;
uniform vec2 uPhotoMax;
uniform float uFlipY;
uniform sampler2D uImage;

out vec4 fragColor;

float ring(float r, float t, float speed, float fat) {
  float front = t * speed;
  float d = r - front;
  float envelope = 1.0 - smoothstep(0.0, 1.55, front);
  return exp(-d * d * fat) * envelope;
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / uSize;
  vec2 c = uv - vec2(0.5, 0.5);
  c.y *= 1.22;
  float r = length(c);
  vec2 dir = r > 0.0002 ? c / r : vec2(0.0);

  float t = uTime;
  float waves = 0.0;
  waves += ring(r, t, 0.72, 78.0);
  waves += ring(r, t - 0.18, 0.68, 70.0) * 0.85;
  waves += ring(r, t - 0.38, 0.64, 62.0) * 0.7;
  waves += ring(r, t - 0.62, 0.60, 54.0) * 0.55;
  waves += ring(r, t - 0.92, 0.56, 46.0) * 0.4;
  waves += sin(r * 38.0 - t * 7.4) * exp(-r * 2.4) * 0.12;

  vec2 disp = dir * waves * uAmp * 0.055;

  // Scale the contain-fitted photo only. Letterbox stays pond water.
  vec2 photoMin = clamp(uPhotoMin, 0.0, 1.0);
  vec2 photoMax = clamp(uPhotoMax, 0.0, 1.0);
  vec2 photoSize = max(photoMax - photoMin, vec2(0.001));
  vec2 photoC = (photoMin + photoMax) * 0.5;
  vec2 mid = vec2(photoC.x, photoC.y - uLift);
  vec2 photoLocal = ((uv + disp) - mid) / max(uScale, 0.04) / photoSize + 0.5;

  vec4 photo = vec4(0.0);
  if (photoLocal.x > 0.0 && photoLocal.x < 1.0 &&
      photoLocal.y > 0.0 && photoLocal.y < 1.0) {
    vec2 src = mix(photoMin, photoMax, photoLocal);
    // Honor / MagicOS Impeller stores the AnimatedSampler snapshot
    // with Y inverted. Recents stays upright; only this sample is wrong.
    if (uFlipY > 0.5) {
      src.y = 1.0 - src.y;
    }
    photo = texture(uImage, src);
  }

  float shadowR = length((uv - vec2(0.5, 0.54)) * vec2(1.05, 2.6));
  float shadow = exp(-shadowR * 9.0) * (1.0 - clamp(uLift * 1.4, 0.0, 1.0)) * 0.55;

  vec3 water = vec3(0.015, 0.03, 0.07);
  water *= 1.0 - shadow;
  water += vec3(0.28, 0.52, 0.92) * waves * 0.9;
  water += vec3(0.92, 0.97, 1.0) * pow(max(waves, 0.0), 1.8) * 0.75;

  float spec = pow(max(waves, 0.0), 1.5);
  photo.rgb += vec3(0.82, 0.92, 1.0) * spec * 0.5;
  photo.rgb += disp.x * vec3(0.04, 0.08, 0.14);

  vec3 color = mix(water, photo.rgb, photo.a);
  float crest = smoothstep(0.12, 0.0, abs(r - fract(t * 0.35) * 1.35));
  color += vec3(0.55, 0.75, 1.0) * crest * 0.18 * uAmp;

  fragColor = vec4(color, 1.0);
}
