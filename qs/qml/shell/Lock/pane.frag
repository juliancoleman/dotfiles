#version 440

// The clock as panes of frosted glass standing a little off the picture. Inside the numerals the picture is
// out of focus and takes some of the numeral's own ink; the face is flat, and only a narrow edge leans:
// it bends what shows through, catches some light on the side toward the top left and loses some on the
// other. Under the pane lies its shadow.
//
// The pane's outline is not the numeral's own but a slightly blurred copy of it, cut at half: that rounds
// the corners a cut sheet would not have sharp, and gives the edge a slope to light instead of a step.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float base;
    float span;
    float tint;
    float milk;
    float lift;
    float bend;
    float bevel;
    float shadow;
    vec2 reach;
    vec2 drop;
    vec4 low;
    vec4 high;
};

layout(binding = 1) uniform sampler2D sharp;
layout(binding = 2) uniform sampler2D soft;
layout(binding = 3) uniform sampler2D inkEdge;
layout(binding = 4) uniform sampler2D inkSoft;

vec3 inks(vec3 c) {
    float tone = dot(c, vec3(0.299, 0.587, 0.114));
    return mix(low.rgb, high.rgb, base + smoothstep(0.02, 0.95, tone) * span);
}

vec3 overlay(vec3 b, vec3 s) {
    return mix(2.0 * b * s, 1.0 - 2.0 * (1.0 - b) * (1.0 - s), step(0.5, b));
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec4 i = texture(inkEdge, uv);
    float cover = i.a;
    vec3 s = cover > 0.001 ? i.rgb / cover : vec3(0.0);
    // Inside where the blurred numeral is over half, with one pixel of the screen to pass from out to in.
    float a = clamp((cover - 0.5) / max(fwidth(cover), 0.0001) + 0.5, 0.0, 1.0);

    // The way the edge leans: how the coverage changes a pixel or two either way. On the face it does not.
    vec2 dx = vec2(reach.x, 0.0);
    vec2 dy = vec2(0.0, reach.y);
    vec2 lean = vec2(texture(inkEdge, uv + dx).a - texture(inkEdge, uv - dx).a,
                     texture(inkEdge, uv + dy).a - texture(inkEdge, uv - dy).a);
    float rim = smoothstep(0.0, 1.0, clamp(length(lean) * 2.2, 0.0, 1.0));
    vec2 toward = length(lean) > 0.001 ? normalize(lean) : vec2(0.0);

    vec3 through = inks(texture(soft, uv + lean * bend).rgb);
    through = clamp(through * (1.0 + lift) + lift * 0.1, 0.0, 1.0);
    vec3 body = mix(through, overlay(through, s), tint);
    body = mix(body, s, milk);
    // A flat sheet catches a little more light toward the top left.
    body += (0.5 - (uv.x * 0.45 + uv.y * 0.55)) * 0.05;
    float lit = max(dot(toward, vec2(0.7071, 0.7071)), 0.0);
    float dark = max(dot(toward, vec2(-0.7071, -0.7071)), 0.0);
    body += bevel * rim * (0.05 + lit * 0.30 - dark * 0.20);

    vec3 back = inks(texture(sharp, uv).rgb);
    back *= 1.0 - shadow * texture(inkSoft, uv - drop).a;
    fragColor = vec4(mix(back, clamp(body, 0.0, 1.0), a), 1.0) * qt_Opacity;
}
