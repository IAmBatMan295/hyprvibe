#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float u_width;
    float u_height;
    float u_radius;
    float u_power;
    float u_borderWidth;
    vec4 u_fillColor;
    vec4 u_borderColor;
};

// Exact Lp-norm superellipse (squircle) distance matching Hyprland's rounding.glsl.
// power = 2.0 matches circular arcs; power = 4.0 matches Apple-style continuous corners.
float squircleSdf(vec2 p, vec2 halfSize, float r, float power) {
    vec2 ap = abs(p);
    float rr = clamp(r, 0.0, min(halfSize.x, halfSize.y));
    if (rr <= 0.01) {
        vec2 d = ap - halfSize;
        return length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0);
    }
    vec2 inner = halfSize - vec2(rr);
    vec2 q = ap - inner;
    if (q.x <= 0.0 || q.y <= 0.0) {
        return max(q.x, q.y) - rr;
    }
    return pow(pow(q.x, power) + pow(q.y, power), 1.0 / power) - rr;
}

void main() {
    vec2 size = max(vec2(u_width, u_height), vec2(1.0));
    vec2 halfSize = size * 0.5;
    vec2 p = (qt_TexCoord0 - 0.5) * size;
    float pwr = clamp(u_power, 1.0, 10.0);
    float bw = max(0.0, u_borderWidth);

    float dOuter = squircleSdf(p, halfSize, u_radius, pwr);
    float aa = max(1.0, fwidth(dOuter));
    float outerCov = clamp(0.5 - dOuter / aa, 0.0, 1.0);
    float innerCov = (bw > 0.001) ? clamp(0.5 - (dOuter + bw) / aa, 0.0, 1.0) : outerCov;
    float borderCov = max(0.0, outerCov - innerCov);

    // Note: QML passes colors premultiplied by alpha in ShaderEffect.
    fragColor = (u_fillColor * innerCov + u_borderColor * borderCov) * qt_Opacity;
}
