#ifndef NBR_SURFACE_INCLUDED
#define NBR_SURFACE_INCLUDED
#ifndef SHADERGRAPH_PREVIEW
#include "NPRMetal.hlsl"
#endif

// Occlusion=1 表示完全开阔的空间。AO 只影响反射的环境光。
float NBR_OccludedReflection(float strength, float occlusion)
{
    return max(strength, 0.0) * saturate(occlusion);
}

// 烘焙的缝隙遮蔽（cavity）是用于 NPR 漫反射的美术性接触压暗项。
float3 NBR_ApplyCavity(float3 color, float occlusion)
{
    return color * lerp(0.4, 1.0, saturate(occlusion));
}

// 自发光在光照之后叠加，因此阴影不会让亮着的窗户熄灭。
float3 NBR_AddEmission(float3 shadedColor, float3 emission)
{
    return shadedColor + max(emission, 0.0);
}

// 环境球谐（SH）提供自定义 NPR 光照链中缺失的间接漫反射。
float3 NBR_IndirectDiffuse(float3 albedo, float3 normalWS)
{
#ifdef SHADERGRAPH_PREVIEW
    return albedo * 0.15;
#else
    return albedo * max(SampleSH(normalize(normalWS)), 0.0);
#endif
}

// ShaderGraph 入口：把反射着色交给下层处理，然后叠加自发光。
// 贴图采样和功能开关关键字都位于 ShaderGraph 中，在本函数之外。
void NBRSurface_float(float3 NPRColor, float3 Albedo, float3 DirectSpecular,
    float3 NormalWS, float3 ViewWS, float3 PositionWS, float Metallic,
    float ReflectionRoughness, float ReflectionStrength, float ReflectionBands,
    float Occlusion, float3 Emission, float EnableOcclusion, float EnableEmission, out float3 Color)
{
    float reflection = NBR_OccludedReflection(ReflectionStrength, lerp(1.0, Occlusion, saturate(EnableOcclusion)));
    float3 shadedColor;
    float occlusion = lerp(1.0, Occlusion, saturate(EnableOcclusion));
    float3 cavityColor = NBR_ApplyCavity(NPRColor, occlusion);
#ifdef SHADERGRAPH_PREVIEW
    shadedColor = NPRColor;
#else
    NPRMetal_float(cavityColor + NBR_IndirectDiffuse(Albedo, NormalWS) * occlusion, Albedo, DirectSpecular, NormalWS, ViewWS, PositionWS,
        Metallic, ReflectionRoughness, reflection, ReflectionBands, shadedColor);
#endif
    Color = NBR_AddEmission(shadedColor, Emission * saturate(EnableEmission));
}
#endif
