#ifndef VOLUMETRIC_LIGHTING_HLSL
#define VOLUMETRIC_LIGHTING_HLSL

#include "VolumetricScattering.hlsl"

#ifndef SHADERGRAPH_PREVIEW
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"
#endif

// 子图使用 Include With Pragmas，保留主光阴影变体
#pragma multi_compile_fragment _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
#pragma multi_compile_fragment _ _SHADOWS_SOFT _SHADOWS_SOFT_LOW _SHADOWS_SOFT_MEDIUM _SHADOWS_SOFT_HIGH

// ================================ 体积光 (内部函数) ================================

// ========== 光线在盒子内的步进范围 ==========
float2 VolumeLightRayRange(float3 rayOrigin, float3 rayDir, float rayLength, float3 boxCenter, float3 boxSize)
{
    float3 boxMinPos = boxCenter - boxSize * 0.5;
    float3 boxMaxPos = boxCenter + boxSize * 0.5;
    float2 marchRange = float2(0.0, rayLength);

    // 平行盒面时单独判断，避免除以 0
    [unroll]
    for (int axis = 0; axis < 3; axis++)
    {
        if (rayDir[axis] == 0.0)
        {
            if (rayOrigin[axis] < boxMinPos[axis] || rayOrigin[axis] > boxMaxPos[axis])
                return float2(1.0, -1.0);
        }
        else
        {
            float t0 = (boxMinPos[axis] - rayOrigin[axis]) / rayDir[axis];
            float t1 = (boxMaxPos[axis] - rayOrigin[axis]) / rayDir[axis];
            marchRange.x = max(marchRange.x, min(t0, t1));
            marchRange.y = min(marchRange.y, max(t0, t1));
        }
    }

    return marchRange;
}

// ========== 介质噪声因子 ==========
float VolumeLightNoise(float3 noisePos, float noiseStrength)
{
    if (noiseStrength <= 0.0) return 1.0;

    float baseNoise = ValueNoise3D(noisePos);
    float detailNoise = ValueNoise3D(noisePos * 2.03 + float3(17.1, 31.7, 11.3));

    return lerp(1.0, baseNoise * 0.7 + detailNoise * 0.3, saturate(noiseStrength));
}

// ========== 介质密度采样 ==========
float VolumeLightDensity(
    float3 samplePosWS, float3 boxCenter, float3 boxSize, float density,
    float falloffWidth, float heightFalloff, float3 noisePosition, float noiseScale, float noiseStrength)
{
    float3 localPos = samplePosWS - boxCenter;
    float height = max(localPos.y + boxSize.y * 0.5, 0.0);
    float heightFactor = exp(-height * max(heightFalloff, 0.0));

    // 边界衰减因子，宽度为 0 时不衰减
    float3 distanceToBoundary = boxSize * 0.5 - abs(localPos);
    float minDistance = min(min(distanceToBoundary.x, distanceToBoundary.y), distanceToBoundary.z);
    float boundaryFactor = falloffWidth > 0.0 ? smoothstep(0.0, max(falloffWidth, 1e-5), minDistance) : 1.0;
    float noiseFactor = VolumeLightNoise(localPos * noiseScale + noisePosition, noiseStrength);

    return max(density, 0.0) * heightFactor * boundaryFactor * noiseFactor;
}

// ========== Henyey-Greenstein 散射相位 ==========
float VolumeLightPhase(float3 rayDir, float3 lightDir, float anisotropy)
{
    float g = clamp(anisotropy, -0.9, 0.9);
    float cosTheta = clamp(dot(rayDir, lightDir), -1.0, 1.0); // 正值表示朝向主光观察
    float denominator = max(1.0 + g * g - 2.0 * g * cosTheta, 1e-4);

    return (1.0 - g * g) / (12.5663706 * denominator * sqrt(denominator));
}

// ========== 主光颜色与方向 ==========
void VolumeLightMainLight(out float3 lightDir, out float3 lightColor)
{
#ifdef SHADERGRAPH_PREVIEW
    lightDir = normalize(float3(0.5, 0.8, 0.3));
    lightColor = float3(1.0, 1.0, 1.0);
#else
    Light mainLight = GetMainLight();
    lightDir = mainLight.direction;
    lightColor = mainLight.color * mainLight.distanceAttenuation;
#endif
}

// ========== 采样点的主光阴影坐标 ==========
#if !defined(SHADERGRAPH_PREVIEW) && defined(MAIN_LIGHT_CALCULATE_SHADOWS)
float4 VolumeLightShadowCoord(float3 samplePosWS)
{
    int cascadeIndex = 0;
    #if defined(_MAIN_LIGHT_SHADOWS_CASCADE)
        cascadeIndex = (int)ComputeCascadeIndex(samplePosWS);
    #elif defined(_MAIN_LIGHT_SHADOWS_SCREEN)
        // 屏幕阴影会关闭级联关键字，URP 的未使用矩阵首行全为 0
        float3 cascadeRow = _MainLightWorldToShadow[1][0].xyz;
        if (dot(cascadeRow, cascadeRow) > 0.0)
            cascadeIndex = (int)ComputeCascadeIndex(samplePosWS);
    #endif

    return float4(mul(_MainLightWorldToShadow[cascadeIndex], float4(samplePosWS, 1.0)).xyz, 0.0);
}
#endif

// ========== 采样点的主光阴影 ==========
float VolumeLightShadow(float3 samplePosWS)
{
#if defined(SHADERGRAPH_PREVIEW) || !defined(MAIN_LIGHT_CALCULATE_SHADOWS)
    return 1.0;
#else
    // 屏幕阴影对应场景表面，体积内的采样点必须查询主光阴影图
    float4 shadowCoord = VolumeLightShadowCoord(samplePosWS);
    float shadow = SampleShadowmap(
        TEXTURE2D_ARGS(_MainLightShadowmapTexture, sampler_LinearClampCompare),
        shadowCoord, GetMainLightShadowSamplingData(), GetMainLightShadowParams(), false);

    return lerp(shadow, 1.0, GetMainLightShadowFade(samplePosWS));
#endif
}
// ========== 体积光步进积分【float】==========
float4 VolumeLightIntegrate_f(
    float3 rayOrigin, float3 rayDir, float2 marchRange, int stepCount,
    float density, float4 lightColor, float3 boxCenter, float3 boxSize,
    float falloffWidth, float heightFalloff, float3 noisePosition, float noiseScale,
    float noiseStrength, float anisotropy)
{
    float3 lightDir;
    float3 mainLightColor;
    VolumeLightMainLight(lightDir, mainLightColor);

    float stepSize = (marchRange.y - marchRange.x) / stepCount;
    float phase = VolumeLightPhase(rayDir, lightDir, anisotropy);
    float transmittance = 1.0;
    float3 scattering = float3(0.0, 0.0, 0.0); // 累积保留 float，避免半精度丢失微小贡献
    float3 scatteringColor = max(lightColor.rgb, (float3)0.0) * saturate(lightColor.a);

    [loop]
    for (int i = 0; i < stepCount; i++)
    {
        float3 samplePosWS = rayOrigin + rayDir * (marchRange.x + (i + 0.5) * stepSize);
        float sampleDensity = (float)VolumeLightDensity(
            samplePosWS, boxCenter, boxSize, density, falloffWidth,
            heightFalloff, noisePosition, noiseScale, noiseStrength);

        float opticalDepth = (float)sampleDensity * stepSize;
        float stepTransmittance = exp(-opticalDepth);
        // 薄介质使用泰勒展开，避免 1 - exp(-x) 的相减误差
        float stepOpacity = opticalDepth < 0.001 ? opticalDepth * (1.0 - 0.5 * opticalDepth) : 1.0 - stepTransmittance;
        float shadow = (float)VolumeLightShadow(samplePosWS);

        scattering += transmittance * stepOpacity * phase * (float)shadow * mainLightColor * (float3)scatteringColor;
        transmittance *= stepTransmittance;

        // 透射率低于 0.0001 时提前结束
        if (transmittance <= 0.0001) break;
    }

    return float4((float3)scattering, (float)(1.0 - transmittance));
}
// ================================ 体积光【尺寸版本 · float】================================
/*
n2wPos: 深度重建的场景世界坐标，作为步进终点
lightColor: RGB 为散射染色，A 为散射比例【0 ~ 1】，主光颜色由 URP 自动读取
anisotropy: 散射方向性【-0.9 ~ 0.9】，正值增强朝向光源时的光束
result: RGB 为已积分的体积光，A 为介质遮蔽量
合成方式: sceneColor * (1.0 - result.a) + result.rgb
精度说明: 世界坐标、噪声、相位及积分保留 float，介质与颜色使用对应精度
阴影说明: 主方向光需要开启实时阴影，遮挡物需要投射阴影；不包含附加灯与介质自阴影
*/
void VolumeLight_float(
    float3 n2wPos,         // 当前像素世界坐标
    float3 rayOrigin,      // 相机世界位置
    int    stepCount,      // 步进数
    float   density,        // 基础密度
    float4  lightColor,     // 散射颜色 + 散射比例
    float3 boxCenter,      // 盒子中心
    float3 boxSize,        // 盒子尺寸
    float  falloffWidth,   // 边缘衰减宽度
    float  heightFalloff,  // 高度衰减速度
    float3 noisePosition,  // 噪声位置，可随时间偏移
    float  noiseScale,     // 噪声频率
    float   noiseStrength, // 噪声强度
    float   anisotropy,    // 散射方向性
    out float4 result)     // 输出体积光
{
    result = float4(0, 0, 0, 0);

    float3 ray = n2wPos - rayOrigin;
    float rayLength = length(ray);
    if (rayLength < 1e-5 || stepCount <= 0 || density <= 0.0 || any(boxSize <= 0.0)) return;

    float3 rayDir = ray / rayLength;
    float2 marchRange = VolumeLightRayRange(rayOrigin, rayDir, rayLength, boxCenter, boxSize);
    if (marchRange.y <= marchRange.x) return;

    result = VolumeLightIntegrate_f(
        rayOrigin, rayDir, marchRange, stepCount, density, lightColor, boxCenter,
        boxSize, falloffWidth, heightFalloff, noisePosition, noiseScale, noiseStrength, anisotropy);
}
// ========== 体积光步进积分【half】==========
half4 VolumeLightIntegrate_h(
    float3 rayOrigin, float3 rayDir, float2 marchRange, int stepCount,
    half density, half4 lightColor, float3 boxCenter, float3 boxSize,
    float falloffWidth, float heightFalloff, float3 noisePosition, float noiseScale,
    half noiseStrength, half anisotropy)
{
    float3 lightDir;
    float3 mainLightColor;
    VolumeLightMainLight(lightDir, mainLightColor);

    float stepSize = (marchRange.y - marchRange.x) / stepCount;
    float phase = VolumeLightPhase(rayDir, lightDir, anisotropy);
    float transmittance = 1.0;
    float3 scattering = float3(0.0, 0.0, 0.0); // 累积保留 float，避免半精度丢失微小贡献
    half3 scatteringColor = max(lightColor.rgb, (half3)0.0) * saturate(lightColor.a);

    [loop]
    for (int i = 0; i < stepCount; i++)
    {
        float3 samplePosWS = rayOrigin + rayDir * (marchRange.x + (i + 0.5) * stepSize);
        half sampleDensity = (half)VolumeLightDensity(
            samplePosWS, boxCenter, boxSize, density, falloffWidth,
            heightFalloff, noisePosition, noiseScale, noiseStrength);

        float opticalDepth = (float)sampleDensity * stepSize;
        float stepTransmittance = exp(-opticalDepth);
        // 薄介质使用泰勒展开，避免 1 - exp(-x) 的相减误差
        float stepOpacity = opticalDepth < 0.001 ? opticalDepth * (1.0 - 0.5 * opticalDepth) : 1.0 - stepTransmittance;
        half shadow = (half)VolumeLightShadow(samplePosWS);

        scattering += transmittance * stepOpacity * phase * (float)shadow * mainLightColor * (float3)scatteringColor;
        transmittance *= stepTransmittance;

        // 透射率低于 0.0001 时提前结束
        if (transmittance <= 0.0001) break;
    }

    return half4((half3)scattering, (half)(1.0 - transmittance));
}
// ================================ 体积光【尺寸版本 · half】================================
/*
n2wPos: 深度重建的场景世界坐标，作为步进终点
lightColor: RGB 为散射染色，A 为散射比例【0 ~ 1】，主光颜色由 URP 自动读取
anisotropy: 散射方向性【-0.9 ~ 0.9】，正值增强朝向光源时的光束
result: RGB 为已积分的体积光，A 为介质遮蔽量
合成方式: sceneColor * (1.0 - result.a) + result.rgb
精度说明: 世界坐标、噪声、相位及积分保留 float，介质与颜色使用对应精度
阴影说明: 主方向光需要开启实时阴影，遮挡物需要投射阴影；不包含附加灯与介质自阴影
*/
void VolumeLight_half(
    float3 n2wPos,         // 当前像素世界坐标
    float3 rayOrigin,      // 相机世界位置
    int    stepCount,      // 步进数
    half   density,        // 基础密度
    half4  lightColor,     // 散射颜色 + 散射比例
    float3 boxCenter,      // 盒子中心
    float3 boxSize,        // 盒子尺寸
    float  falloffWidth,   // 边缘衰减宽度
    float  heightFalloff,  // 高度衰减速度
    float3 noisePosition,  // 噪声位置，可随时间偏移
    float  noiseScale,     // 噪声频率
    half   noiseStrength, // 噪声强度
    half   anisotropy,    // 散射方向性
    out half4 result)     // 输出体积光
{
    result = half4(0, 0, 0, 0);

    float3 ray = n2wPos - rayOrigin;
    float rayLength = length(ray);
    if (rayLength < 1e-5 || stepCount <= 0 || density <= 0.0 || any(boxSize <= 0.0)) return;

    float3 rayDir = ray / rayLength;
    float2 marchRange = VolumeLightRayRange(rayOrigin, rayDir, rayLength, boxCenter, boxSize);
    if (marchRange.y <= marchRange.x) return;

    result = VolumeLightIntegrate_h(
        rayOrigin, rayDir, marchRange, stepCount, density, lightColor, boxCenter,
        boxSize, falloffWidth, heightFalloff, noisePosition, noiseScale, noiseStrength, anisotropy);
}
#endif
