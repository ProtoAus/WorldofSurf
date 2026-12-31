// GLSL of everything drawn. One surface shader serves brush faces, displacements and
// props; materials.ts picks its defines and fills P[].

// The parts every vertex shader shares.
const SURFACE_OUT = `
uniform mat4 u_Clip;
out vec3 v_Pos;
out vec4 v_UV;                  // the material's coordinates, and as they are stored
out vec4 v_Normal;              // w: blend of a two-layer ground
out vec4 v_Tangent;
out vec4 v_Tint;
centroid out vec2 v_LightUV;
flat out vec2 v_LightAt;        // layer (below 0: none; -2: v_Baked), step to the next bump page
out vec3 v_Baked;
uniform vec4 P[9];
void place(vec3 pos, vec2 uv) {
    v_Pos = pos;
    v_UV = vec4(dot(vec3(uv, 1.0), P[0].xyz), dot(vec3(uv, 1.0), P[1].xyz), uv);
    gl_Position = u_Clip * vec4(pos, 1.0);
}
`;

export const WORLD_ATTRIBUTES = ['a_Pos', 'a_UV', 'a_Light', 'a_Normal', 'a_Tangent', 'a_Tint'];
export const WORLD_VERTEX = `
in vec3 a_Pos; in vec2 a_UV; in vec4 a_Light; in vec4 a_Normal; in vec4 a_Tangent; in vec4 a_Tint;
${SURFACE_OUT}
void main() {
    v_Normal = a_Normal; v_Tangent = a_Tangent; v_Tint = a_Tint;
    v_LightUV = a_Light.xy; v_LightAt = a_Light.zw; v_Baked = vec3(1.0);
    place(a_Pos, a_UV);
}`;

// One prop: rows of its placement, tint, where its baked vertex colours begin (below 0:
// none), then what the light around it gives to each of the six directions.
export const INSTANCE_TEXELS = 10;
export const PROP_ATTRIBUTES = ['a_Pos', 'a_UV', 'a_Normal', 'a_Instance'];
export const PROP_VERTEX = `
in vec3 a_Pos; in vec2 a_UV; in vec4 a_Normal; in uint a_Instance;
uniform highp sampler2D u_Instances;
uniform highp sampler2D u_BakedLight;
${SURFACE_OUT}
vec4 field(int k) {
    int i = int(a_Instance) * ${INSTANCE_TEXELS} + k;
    return texelFetch(u_Instances, ivec2(i % ${2000}, i / ${2000}), 0);
}
void main() {
    vec4 x = field(0), y = field(1), z = field(2), tint = field(3);
    vec4 p = vec4(a_Pos, 1.0);
    vec3 n = normalize(vec3(dot(x.xyz, a_Normal.xyz), dot(y.xyz, a_Normal.xyz), dot(z.xyz, a_Normal.xyz)));
    v_Normal = vec4(n, 0.0); v_Tangent = vec4(0.0); v_Tint = tint;
    v_LightUV = vec2(0.0); v_LightAt = vec2(-2.0, 0.0);
    vec4 sx = field(n.x >= 0.0 ? 4 : 5);
    float baked = sx.w;
    if (baked > -1e9) {
        int i = int(baked) + gl_VertexID;
        vec3 c = texelFetch(u_BakedLight, ivec2(i & 2047, i >> 11), 0).rgb * 2.0;
        v_Baked = pow(c, vec3(2.2));
    } else {
        vec3 s = n * n;
        v_Baked = s.x * sx.rgb + s.y * field(n.y >= 0.0 ? 6 : 7).rgb + s.z * field(n.z >= 0.0 ? 8 : 9).rgb;
    }
    place(vec3(dot(x, p), dot(y, p), dot(z, p)), a_UV);
}`;

const COLOUR = `
vec3 display(vec3 c) {
    c = max(c, vec3(0.0));
    return pow(c, vec3(1.0 / 2.2));     // the game's own curve: darks come out brighter than with sRGB's
}
#ifdef GRADE
uniform lowp sampler3D u_Grade;
vec3 grade(vec3 c) { return texture(u_Grade, clamp(c, 0.0, 1.0) * (31.0 / 32.0) + 1.0 / 64.0).rgb; }
#else
#define grade(c) (c)
#endif
`;

export const SURFACE_FRAGMENT = `
in vec3 v_Pos; in vec4 v_UV; in vec4 v_Normal; in vec4 v_Tangent; in vec4 v_Tint;
centroid in vec2 v_LightUV; flat in vec2 v_LightAt; in vec3 v_Baked;
out vec4 o_Color;
uniform vec4 P[9];
uniform vec4 u_Eye;             // w: exposure
uniform vec4 u_FogColor;        // linear; w: the most it covers
uniform vec4 u_Fog;             // start, 1 / length, size of this space's unit in the world's
uniform float u_Time;
uniform sampler2D u_Base, u_Normal, u_Base2, u_BlendMap, u_Detail, u_Mask, u_Normal2;
uniform samplerCube u_Env;
uniform sampler2DArray u_Light;
${COLOUR}
const vec3 B0 = vec3(0.8164966, 0.0, 0.5773503), B1 = vec3(-0.4082483, 0.7071068, 0.5773503), B2 = vec3(-0.4082483, -0.7071068, 0.5773503);
vec3 lightAt(float page) { return texture(u_Light, vec3(v_LightUV.x + v_LightAt.y * page, v_LightUV.y, v_LightAt.x)).rgb * (256.0 / 255.0); }

#ifdef SEAMLESS
// Laid on from the three sides of the world, wherever the surface faces.
vec3 sides;
vec4 pick(sampler2D t, vec2 uv) {
    vec3 p = v_Pos * P[0].x;
    return sides.x * texture(t, p.yz) + sides.y * texture(t, p.xz) + sides.z * texture(t, p.xy);
}
#else
#define pick texture
#endif

float fogAt(vec3 pos) {
    return clamp((distance(pos, u_Eye.xyz) * u_Fog.z - u_Fog.x) * u_Fog.y, 0.0, 1.0) * u_FogColor.w * (1.0 - P[7].y);
}

void main() {
    vec2 uv = v_UV.xy;
    float blend = v_Normal.w;
    vec3 n = normalize(v_Normal.xyz);
#ifdef SEAMLESS
    sides = n * n;
#endif
    vec4 base = pick(u_Base, uv);
#ifdef TWO_SIDED
    if (!gl_FrontFacing) n = -n;
#endif
    vec3 bump = vec3(0.0, 0.0, 1.0);
    float normalAlpha = 1.0;
#ifdef BUMP
    vec4 nt = pick(u_Normal, uv + P[8].zw);
#endif
#ifdef SECOND
    if (P[7].x > 0.5) base *= texture(u_Base2, v_UV.zw + P[8].xy);
    else {
#ifdef BLEND_MAP
        vec2 m = pick(u_BlendMap, uv).rg;
        blend = smoothstep(m.g - m.r, m.g + m.r + 1e-4, blend);
#endif
        base = mix(base, pick(u_Base2, uv), blend);
#if defined(BUMP) && defined(NORMAL2)
        nt = mix(nt, pick(u_Normal2, uv), blend);
#endif
    }
#endif
#ifdef BUMP
    normalAlpha = nt.a;
    bump = nt.xyz * 2.0 - 1.0;
#endif
    vec3 glow = vec3(0.0);
#ifdef DETAIL
    vec4 d = texture(u_Detail, uv * P[5].xy);
    vec3 dl = pow(d.rgb, vec3(2.2));
    int mode = int(P[5].w + 0.5);
    float f = P[5].z;
    if (mode == 0 || mode == 7) base.rgb *= mix(vec3(1.0), 2.0 * d.rgb, f);
    else if (mode == 1) base.rgb += dl * f;
    else if (mode == 2) base.rgb = mix(base.rgb, dl, f * d.a);
    else if (mode == 3) base = mix(base, vec4(dl, d.a), f);
    else if (mode == 4) base.rgb = mix(base.rgb, dl, f * (1.0 - base.a));
    else if (mode == 5 || mode == 6) glow = dl * f;
    else if (mode == 8) base.rgb *= mix(vec3(1.0), dl, f);
    else if (mode == 9) base.a *= mix(1.0, d.a, f);
#endif
    float alpha = P[2].w * v_Tint.a;
#ifdef CUTOUT
#ifdef COVERAGE
    float edge = clamp((base.a - P[1].w) / max(fwidth(base.a), 1e-3) + 0.5, 0.0, 1.0);
    if (edge < 0.02) discard;
    alpha = edge;
#else
    if (base.a < P[1].w) discard;
    alpha = 1.0;
#endif
#else
    if (P[7].w < 0.5) alpha *= base.a;
    if (P[7].w < -0.5) alpha *= v_Normal.w;      // painted onto the ground's points
#endif

    vec3 light = vec3(1.0);
    if (P[0].w < 0.5) {
        if (v_LightAt.x < -1.5) light = v_Baked;
        else if (v_LightAt.x > -0.5) {
#ifdef BUMP
            if (v_LightAt.y > 0.0) {
                vec3 w;
                if (P[4].w > 0.5) w = nt.xyz;
                else {
                    w = max(vec3(dot(bump, B0), dot(bump, B1), dot(bump, B2)), 0.0);
                    w *= w;
                    w /= max(w.x + w.y + w.z, 1e-3);
                }
                light = w.x * lightAt(1.0) + w.y * lightAt(2.0) + w.z * lightAt(3.0);
            } else light = lightAt(0.0);
#else
            light = lightAt(0.0);
#endif
        }
    }
    vec3 tint = P[2].rgb * v_Tint.rgb;
    vec3 lit = base.rgb * tint * light + glow;
    if (P[6].w > 0.5) lit = mix(lit, base.rgb * tint * P[6].rgb, clamp(base.a, 0.0, 1.0));
    if (P[7].z > 0.5) lit = vec3(0.0);

#ifdef ENV
    vec3 view = normalize(v_Pos - u_Eye.xyz);
    vec3 t = v_Tangent.xyz;
    vec3 wn = n;
#ifdef BUMP
    if (dot(t, t) > 0.1 && P[4].w < 0.5) wn = normalize(t * bump.x + cross(n, t) * v_Tangent.w * bump.y + n * bump.z);
#endif
    // A window shows its cube map as a view through the wall.
    vec3 mirror = texture(u_Env, P[7].z > 1.5 ? view : reflect(view, wn)).rgb * P[3].rgb;
    float mask = P[3].w < 0.5 ? 1.0 : P[3].w < 1.5 ? -1.0 : P[3].w < 2.5 ? 1.0 - base.a : P[3].w < 3.5 ? normalAlpha : base.a;
    mirror *= mask < 0.0 ? pick(u_Mask, uv).rgb : vec3(mask);
    mirror = mix(mirror, mirror * mirror, P[4].x);
    mirror = max(mix(vec3(dot(mirror, vec3(0.299, 0.587, 0.114))), mirror, P[4].y), 0.0);
    float glance = pow(1.0 - clamp(-dot(view, wn), 0.0, 1.0), 5.0);
    lit += mirror * (P[7].z > 1.5 ? 1.0 : mix(P[4].z, 1.0, glance));
#endif

#ifdef MODULATE
    // Times twice what is behind it: grey changes nothing.
    o_Color = vec4(mix(display(base.rgb), vec3(0.5), fogAt(v_Pos)), 1.0);
#elif defined(ADD)
    o_Color = vec4(max(grade(display(lit * u_Eye.w)) - grade(vec3(0.0)), 0.0) * alpha * (1.0 - fogAt(v_Pos)), 1.0);
#else
    // Fog is mixed as it is seen: on light, half a fog would already hide what is dark.
    o_Color = vec4(grade(mix(display(lit * u_Eye.w), display(u_FogColor.rgb), fogAt(v_Pos))), alpha);
#endif
}`;

// Water and distorting glass, without a second look at the scene: the surface's own
// colour, thicker at a flat angle, and the surroundings mirrored in its waves.
export const LIQUID_FRAGMENT = `
in vec3 v_Pos; in vec4 v_UV; in vec4 v_Normal; in vec4 v_Tangent; in vec4 v_Tint;
centroid in vec2 v_LightUV; flat in vec2 v_LightAt; in vec3 v_Baked;
out vec4 o_Color;
uniform vec4 P[9];
uniform vec4 u_Eye, u_FogColor, u_Fog;
uniform float u_Time;
uniform sampler2D u_Normal;
uniform samplerCube u_Env;
uniform vec4 u_Mirror;          // rgb: what is mirrored where the map has no cube map; w: use it
${COLOUR}
void main() {
    vec3 n = normalize(v_Normal.xyz);
    vec3 view = v_Pos - u_Eye.xyz;
    float far = length(view);
    view /= far;
    if (dot(n, view) > 0.0) n = -n;
#ifdef WATER
    vec2 uv = v_Pos.xy / 192.0;
    vec3 a = texture(u_Normal, uv + vec2(0.021, 0.013) * u_Time).xyz * 2.0 - 1.0;
    vec3 b = texture(u_Normal, uv.yx * 0.61 + vec2(-0.017, 0.019) * u_Time).xyz * 2.0 - 1.0;
    vec2 w = (a.xy + b.xy) * 0.5 * (0.35 / (1.0 + far / 3000.0));
#else
    vec4 nt = texture(u_Normal, v_UV.xy + P[8].zw);
    vec2 w = (nt.xy * 2.0 - 1.0) * 0.3;
#endif
    vec3 s = abs(n.z) > 0.9 ? vec3(1.0, 0.0, 0.0) : normalize(cross(vec3(0.0, 0.0, 1.0), n));
    n = normalize(n + s * w.x + cross(n, s) * w.y);
    float facing = clamp(-dot(view, n), 0.0, 1.0);
    float fresnel = 0.03 + 0.97 * pow(1.0 - facing, 5.0);
    vec3 r = reflect(view, n);
#ifdef WATER
    r.z = abs(r.z);
#endif
    vec3 mirror = mix(texture(u_Env, r).rgb, u_Mirror.rgb, u_Mirror.w) * P[3].rgb;
#ifdef WATER
    vec3 c = P[5].rgb * P[5].rgb * (0.6 + 0.4 * n.z * n.z) + mirror * min(fresnel * P[3].w, 1.0);
    float alpha = clamp(mix(0.72 + 0.2 * clamp(256.0 / P[5].w, 0.0, 1.0), 1.0, fresnel), 0.0, 1.0);
#else
    mirror = mix(mirror, mirror * mirror, P[4].x);
    vec3 c = max(mix(vec3(dot(mirror, vec3(0.299, 0.587, 0.114))), mirror, P[4].y), 0.0) * max(fresnel, P[4].z) * (P[3].w > 2.5 && P[3].w < 3.5 ? nt.a : 1.0);
#endif
    float fog = clamp((far * u_Fog.z - u_Fog.x) * u_Fog.y, 0.0, 1.0) * u_FogColor.w;
#ifdef WATER
    o_Color = vec4(grade(mix(display(c * u_Eye.w), display(u_FogColor.rgb), fog)), alpha * v_Tint.a);
#else
    // Added to what is seen through it, which the blending tints (scene.ts).
    o_Color = vec4(max(grade(display(c * u_Eye.w)) - grade(vec3(0.0)), 0.0) * v_Tint.a * (1.0 - fog), 1.0);
#endif
}`;

// Sky windows: they hide what lies behind them and show the sky drawn before.
export const DEPTH_FRAGMENT = `
out vec4 o_Color;
void main() { o_Color = vec4(0.0); }`;

export const SKY_VERTEX = `
in vec3 a_Pos; in vec2 a_UV;
uniform mat4 u_Clip;
out vec2 v_UV;
void main() { v_UV = a_UV; gl_Position = u_Clip * vec4(a_Pos, 1.0); }`;
export const SKY_FRAGMENT = `
in vec2 v_UV;
out vec4 o_Color;
uniform sampler2D u_Base;
uniform float u_Exposure;
${COLOUR}
void main() { o_Color = vec4(grade(display(texture(u_Base, v_UV).rgb * u_Exposure)), 1.0); }`;

export const MARK_VERTEX = `
in vec3 a_Pos; in vec4 a_Color;
uniform mat4 u_Clip;
out vec4 v_Color;
void main() { v_Color = a_Color; gl_Position = u_Clip * vec4(a_Pos, 1.0); }`;
export const MARK_FRAGMENT = `
in vec4 v_Color;
out vec4 o_Color;
uniform float u_Alpha;
void main() { o_Color = vec4(v_Color.rgb, v_Color.a * u_Alpha); }`;
