#version 440

// The wallpaper in two inks: its tones laid between the page's ink and `span` of the way to the writing's.
// The lock screen is set on this, so its writing meets a known range of tones whatever the picture is.
// The darkest tone is printed a little above the page's ink and the rest in proportion, so a dark part of
// the picture keeps what is in it and does not end in a flat band.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float span;
    vec4 low;
    vec4 high;
};

layout(binding = 1) uniform sampler2D source;

void main() {
    float tone = dot(texture(source, qt_TexCoord0).rgb, vec3(0.299, 0.587, 0.114));
    vec3 c = mix(low.rgb, high.rgb, (0.08 + 0.92 * tone) * span);
    fragColor = vec4(c, 1.0) * qt_Opacity;
}
