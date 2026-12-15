#version 460 core
#include <flutter/runtime_effect.glsl>

// One pool ball as a real sphere surface, not a rotating sticker.
//
// The painter hands over the ball centre/radius in canvas pixels and
// the ball's orientation quaternion (world axes: x right, y down,
// z toward the viewer). For each fragment inside the disc we rebuild
// the sphere normal, rotate it back into ball space with the inverse
// quaternion, and sample the equirectangular texture
// (assets/pool/ball3d_N.png) at that surface point. Colour, stripe
// and number therefore wrap around the ball and disappear over its
// edge as it rolls, while the light below stays fixed in world space
// so the highlight never travels with the markings.

uniform vec2 uCenter;
uniform float uRadius;
uniform vec4 uQuat;
uniform sampler2D uTexture;

out vec4 fragColor;

vec3 quatRotate(vec4 q, vec3 v) {
  vec3 u = q.xyz;
  float s = q.w;
  return 2.0 * dot(u, v) * u
       + (s * s - dot(u, u)) * v
       + 2.0 * s * cross(u, v);
}

void main() {
  vec2 p2 = (FlutterFragCoord().xy - uCenter) / uRadius;
  float r2 = dot(p2, p2);
  vec4 result = vec4(0.0);

  if (r2 <= 1.0) {
    float z = sqrt(max(0.0, 1.0 - r2));
    vec3 normal = normalize(vec3(p2.x, p2.y, z));
    vec4 qInv = vec4(-uQuat.xyz, uQuat.w);
    vec3 obj = quatRotate(qInv, normal);

    float u = atan(obj.x, obj.z) / 6.28318530718 + 0.5;
    float v = acos(clamp(-obj.y, -1.0, 1.0)) / 3.14159265359;
    vec3 base = texture(uTexture, vec2(u, v)).rgb;

    // Fixed lamp, upper left, in front of the cloth.
    vec3 lightDir = normalize(vec3(-0.45, -0.65, 0.75));
    vec3 viewDir = vec3(0.0, 0.0, 1.0);
    float diffuse = max(dot(normal, lightDir), 0.0);
    vec3 halfDir = normalize(lightDir + viewDir);
    float specular = pow(max(dot(normal, halfDir), 0.0), 110.0) * 0.55;
    float fresnel = pow(1.0 - max(dot(normal, viewDir), 0.0), 3.0) * 0.10;

    vec3 color = base * (0.42 + 0.68 * diffuse);
    color += vec3(1.0) * specular;
    color += vec3(0.65, 0.85, 1.0) * fresnel;

    float edge = smoothstep(1.0, 0.985, sqrt(r2));
    result = vec4(color, edge);
  }

  fragColor = result;
}
