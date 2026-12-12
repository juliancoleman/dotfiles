#version 440

// The clock as panes of frosted glass standing a little off the picture. Inside the numerals the picture is
// out of focus and takes some of the numeral's own ink; the face is flat, and only a narrow edge leans:
// it bends what shows through, catches light on the side toward the top left and goes dark on the other.
// Under the pane lies its shadow.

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
    vec2 edge;
    vec2 drop;
    vec4 low;
    vec4 high;
};

layout(binding = 1) uniform sampler2D sharp;
layout(binding = 2) uniform sampler2D soft;
layout(binding = 3) uniform sampler2D ink;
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
    vec4 i = texture(ink, uv);
    float a = i.a;
    vec3 s = a > 0.0 ? i.rgb / a : vec3(0.0);

    // The way the edge leans: how the numeral's coverage changes a few pixels either way. It is zero on
    // the face, which is what makes this a pane and not a bubble.
    vec2 dx = vec2(edge.x, 0.0);
    vec2 dy = vec2(0.0, edge.y);
    vec2 lean = vec2(texture(ink, uv + dx).a - texture(ink, uv - dx).a,
                     texture(ink, uv + dy).a - texture(ink, uv - dy).a);
    float rim = clamp(length(lean), 0.0, 1.0);
    vec2 toward = rim > 0.001 ? normalize(lean) : vec2(0.0);

    vec3 through = inks(texture(soft, uv + lean * bend).rgb);
    through = clamp(through * (1.0 + lift) + lift * 0.1, 0.0, 1.0);
    vec3 body = mix(through, overlay(through, s), tint);
    body = mix(body, s, milk);
    // A flat sheet catches a little more light toward the top left.
    body += (0.5 - (uv.x * 0.45 + uv.y * 0.55)) * 0.07;
    float lit = max(dot(toward, vec2(0.7071, 0.7071)), 0.0);
    float dark = max(dot(toward, vec2(-0.7071, -0.7071)), 0.0);
    body += bevel * rim * (0.10 + lit * 0.60 - dark * 0.40);

    vec3 back = inks(texture(sharp, uv).rgb);
    back *= 1.0 - shadow * texture(inkSoft, uv - drop).a;
    fragColor = vec4(mix(back, clamp(body, 0.0, 1.0), a), 1.0) * qt_Opacity;
}
