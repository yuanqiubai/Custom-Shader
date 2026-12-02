#ifndef NPR_METAL_INCLUDED
#define NPR_METAL_INCLUDED

// Node previews use the fallback below and do not need URP lighting declarations.
#ifndef SHADERGRAPH_PREVIEW
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"

// 探针混合 / 盒体投影关键字：Custom Function 被内联后需在此重复声明，
// 否则这两条分支缺失且编译期不报错（表现为探针静默失效）。
// Reflection probe blending is declared by the Shader Graph Boolean Keyword.
#pragma multi_compile_fragment _ _REFLECTION_PROBE_BOX_PROJECTION
#endif

// NPR 金属层
// 在既有 NPR 链之后叠加「环境反射 + 直射高光染色」，按 Metallic 混合；Metallic=0 时输出不变。
// ViewWS 需为「片元 → 相机」方向（接反会使反射上下颠倒）；Albedo 在此充当导体 F0，不给漫反射染色。
void NPRMetal_float(float3 NPRColor, float3 Albedo, float3 DirectSpecular,
    float3 NormalWS, float3 ViewWS, float3 PositionWS, float Metallic,
    float ReflectionRoughness, float ReflectionStrength, float ReflectionBands,
    out float3 Color)
{
    float metal = saturate(Metallic);
    float roughness = saturate(ReflectionRoughness);
    float3 normal = normalize(NormalWS);
    float3 view = normalize(ViewWS);
    float3 reflected = reflect(-view, normal);  // 入射取 -view，得到出射反射方向 R
    float3 environment;

#ifdef SHADERGRAPH_PREVIEW
    // 预览无探针数据，用暗地面→亮天空的垂直渐变伪造环境
    environment = lerp(float3(0.025, 0.035, 0.055), float3(0.8, 0.85, 0.95),
        smoothstep(-0.25, 0.35, reflected.y));
#else
    // 屏幕 UV 用于 Forward+ 探针簇查询；除 w 夹 1e-4 防近裁剪面出 Inf
    float4 clip = TransformWorldToHClip(PositionWS);
    float4 screen = ComputeScreenPos(clip);
    float2 screenUV = screen.xy / max(screen.w, 0.0001);
    // occlusion 固定 1.0：本层不吃 AO；roughness 决定 cubemap mip（越大越糊）
    environment = GlossyEnvironmentReflection(reflected, PositionWS, roughness, 1.0h, screenUV);
#endif

    // 色阶量化：只压亮度再按比例缩回 RGB，避免分通道取整把色相弄崩。
    // L/(1+L) 压缩 → 分档 floor → 逆解 s/(1-s)；否则 HDR 亮度会整片卡在最高档。
    if (ReflectionBands >= 2.0)
    {
        float bands = max(floor(ReflectionBands + 0.5), 2.0);
        float luminance = max(dot(environment, float3(0.2126, 0.7152, 0.0722)), 0.0);
        float compressed = luminance / (1.0 + luminance);
        float stepped = floor(compressed * bands) / bands;
        float expanded = stepped / max(1.0 - stepped, 0.0001);
        environment *= expanded / max(luminance, 0.0001);
    }

    // 导体菲涅尔：F0 用 Albedo；掠射端取 max(1-roughness, f0)，
    // 让粗糙金属不会在轮廓出现假亮白边。grazing^5 用连乘替代 pow。
    float3 f0 = saturate(Albedo);
    float noV = saturate(dot(normal, view));
    float grazing = 1.0 - noV;
    float grazing2 = grazing * grazing;
    float fresnelWeight = grazing2 * grazing2 * grazing;
    float3 fresnel = f0 + (max(1.0 - roughness, f0) - f0) * fresnelWeight;
    // 1/(1+r²) 是艺术化压暗而非能量守恒：把「很糊」的反射整体拉暗，读起来像磨砂金属
    float reduction = 1.0 / (1.0 + roughness * roughness);
    // 环境反射被 F0 染色，直射高光同样乘 F0（导体高光带颜色，与电介质相反）
    float3 metalColor = max(ReflectionStrength, 0.0) * environment * fresnel * reduction;
    metalColor += max(DirectSpecular, 0.0) * f0;

    // 混合放在原 NPR 链之后，保证 Metallic=0 输出逐位不变；这是颜色插值而非物理金属度
    Color = lerp(NPRColor, metalColor, metal);
}

#endif
