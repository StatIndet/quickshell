#version 440

// Qt Quick port of niri-edge resources/minimize/{scale,genie}.frag.
// All rectangles use logical Dock surface coordinates.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float morph;
    float edge; // Scale: -1. Genie: bottom, left, right, top.
    float restoring;
    float pixelScale;
    vec4 window_rect;
    vec4 target_rect;
    vec4 area;
};
layout(binding = 1) uniform sampler2D source;

// Inverse-map a sheet flowing through a fixed funnel, with +Y toward the Dock.
// Side-rail Bezier control points follow usagimaru/GenieWarpMesh (MIT):
// https://github.com/usagimaru/GenieWarpMesh/tree/5a6f2a4460dde2c487b0ac4138aa479732ee8d90
// See licenses/GenieWarpMesh-MIT.txt for the source notice. The inverse mapping and intake are local.
// All four edges use the same deformation; the snapshot keeps its original orientation.
vec4 scale_color(vec2 point) {
    vec4 rect = mix(window_rect, target_rect, morph);
    vec2 uv = (point - rect.xy) / rect.zw;
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThanEqual(uv, vec2(1.0))))
        return vec4(0.0);
    return texture(source, uv) * clamp((1.0 - morph) / 0.15, 0.0, 1.0);
}

vec2 to_axis(vec2 p) {
    if (edge < 0.5) return p;
    if (edge < 1.5) return vec2(p.y, -p.x);
    if (edge < 2.5) return p.yx;
    return vec2(p.x, -p.y);
}

vec2 from_axis(vec2 p) {
    if (edge < 0.5) return p;
    if (edge < 1.5) return vec2(-p.y, p.x);
    if (edge < 2.5) return p.yx;
    return vec2(p.x, -p.y);
}

vec4 axis_rect(vec4 r) {
    vec2 a = to_axis(r.xy);
    vec2 b = to_axis(r.xy + r.zw);
    return vec4(min(a, b), abs(b - a));
}

// Invert the monotone axial component of a cubic Bezier whose side-rail
// controls lie at 45% and 65% of the window-to-mouth distance. Its transverse
// controls stay on the respective endpoints, giving vertical tangents at both
// ends instead of a kink where the neck meets the Dock. The derivative is
// bounded away from zero, so four Newton steps converge without a texture LUT.
float funnel_pull(float distance) {
    float u = clamp(distance, 0.0, 1.0);
    for (int i = 0; i < 4; i++) {
        float y = u * (1.35 + u * (-0.75 + 0.4 * u));
        float dy = 1.35 + u * (-1.5 + 1.2 * u);
        u = clamp(u - (y - distance) / dy, 0.0, 1.0);
    }
    return u * u * (3.0 - 2.0 * u);
}

vec4 minimize_color(vec2 output_point) {
    if (edge < 0.0) return scale_color(output_point);
    vec4 w = axis_rect(window_rect);
    vec4 t = axis_rect(target_rect);
    if (t.y < w.y) return scale_color(output_point);
    vec2 point = to_axis(output_point);

    float lead = smoothstep(0.0, 0.55, morph);
    // Form the neck before drawing the trailing edge away from the window.
    float gather = smoothstep(0.0, 0.4, morph);
    float lag = smoothstep(0.38, 1.0, morph);
    float mouth = t.y + t.w * 0.5;
    float far_edge = mix(w.y, mouth, lag);
    // Once the leading edge reaches the icon, keep feeding the sheet through
    // the mouth. Clipping there absorbs rows instead of squashing all content
    // into a persistent icon-sized rectangle at the end of the transition.
    float feed = smoothstep(0.55, 1.0, morph);
    float near_edge = mix(w.y + w.w, mouth, lead) + w.w * feed;
    float length = max(near_edge - far_edge, 0.001);
    float row = (point.y - far_edge) / length;
    if (point.y < far_edge - 1.0 || point.y > min(near_edge, max(mouth, w.y + w.w)) + 1.0)
        return vec4(0.0);

    // Evaluate the side rails in OUTPUT space, not the moving texture's row.
    // They stop moving once the neck is formed; content slides through them.
    float distance = clamp((point.y - w.y) / max(mouth - w.y, 0.001), 0.0, 1.0);
    float pull = funnel_pull(distance) * gather;
    float width = mix(w.z, t.z, pull);
    float center = mix(w.x + w.z * 0.5, t.x + t.z * 0.5, pull);
    if (abs(point.x - center) > 0.5 * width + 1.0)
        return vec4(0.0);
    float column = (point.x - center) / max(width, 0.001) + 0.5;

    // The Wayland snapshot covers the client rect, without compositor shadow padding.
    vec2 original = from_axis(w.xy + vec2(column, row) * w.zw);
    vec2 uv = (original - window_rect.xy) / window_rect.zw;
    vec2 extent = (edge < 0.5 || edge > 2.5)
        ? vec2(width, length) : vec2(length, width);
    vec2 coverage = clamp(min(uv, 1.0 - uv) * extent * pixelScale + 0.5, 0.0, 1.0);
    // Fullscreen windows can overlap the icon. Start the intake below the last row.
    float intake = mix(max(mouth, w.y + w.w), mouth, lead);
    float intake_coverage = clamp((intake - point.y) * pixelScale + 0.5, 0.0, 1.0);
    float opacity = smoothstep(0.0, restoring > 0.5 ? 0.04 : 0.06, 1.0 - morph);
    return texture(source, clamp(uv, 0.0, 1.0))
        * (coverage.x * coverage.y * intake_coverage * opacity);
}

void main() {
    fragColor = minimize_color(area.xy + qt_TexCoord0 * area.zw) * qt_Opacity;
}
