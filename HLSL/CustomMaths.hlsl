#ifndef _CUSTOM_MATHS_HLSL_
#define _CUSTOM_MATHS_HLSL_

// 哈希随机
float Hash31(float3 p)
{
    p = frac(p * 0.1031);
    p += dot(p, p.yzx + 33.33);
    return frac((p.x + p.y) * p.z);
}

half Hash31(half3 p)
{
    p = frac(p * 0.1031);
    p += dot(p, p.yzx + 33.33);
    return frac((p.x + p.y) * p.z);
}

// ========= 3D 噪声计算 =========
float ValueNoise3D(float3 position)
{
    float3 i = floor(position); // 取最小整数
    float3 f = frac(position); // 取小数

    // 平滑插值
    float3 u = f * f * (3.0 - 2.0 * f);

    float n000 = Hash31(i + float3(0, 0, 0));
    float n100 = Hash31(i + float3(1, 0, 0));
    float n010 = Hash31(i + float3(0, 1, 0));
    float n110 = Hash31(i + float3(1, 1, 0));

    float n001 = Hash31(i + float3(0, 0, 1));
    float n101 = Hash31(i + float3(1, 0, 1));
    float n011 = Hash31(i + float3(0, 1, 1));
    float n111 = Hash31(i + float3(1, 1, 1));

    float x00 = lerp(n000, n100, u.x);
    float x10 = lerp(n010, n110, u.x);
    float x01 = lerp(n001, n101, u.x);
    float x11 = lerp(n011, n111, u.x);

    float y0 = lerp(x00, x10, u.y);
    float y1 = lerp(x01, x11, u.y);

    return lerp(y0, y1, u.z);
}

half ValueNoise3D(half3 position)
{
    half3 i = floor(position); // 取最小整数
    half3 f = frac(position); // 取小数

    // 平滑插值
    half3 u = f * f * (3.0 - 2.0 * f);

    half n000 = Hash31(i + half3(0, 0, 0));
    half n100 = Hash31(i + half3(1, 0, 0));
    half n010 = Hash31(i + half3(0, 1, 0));
    half n110 = Hash31(i + half3(1, 1, 0));

    half n001 = Hash31(i + half3(0, 0, 1));
    half n101 = Hash31(i + half3(1, 0, 1));
    half n011 = Hash31(i + half3(0, 1, 1));
    half n111 = Hash31(i + half3(1, 1, 1));

    half x00 = lerp(n000, n100, u.x);
    half x10 = lerp(n010, n110, u.x);
    half x01 = lerp(n001, n101, u.x);
    half x11 = lerp(n011, n111, u.x);

    half y0 = lerp(x00, x10, u.y);
    half y1 = lerp(x01, x11, u.y);

    return lerp(y0, y1, u.z);
}

// 求光线与立方体的交集。
float2 RaySphereIntersect(float3 rayOrigin, float3 rayDir, float3 sphereCenter, float sphereRadius)
{
    float3 oc = rayOrigin - sphereCenter;   // 光线起点到球心的向量
    float b = dot(oc, rayDir);              // 光线起点到球心的投影长度
    float c = dot(oc, oc) - sphereRadius * sphereRadius; // 光线起点到球心的距离平方减去球半径平方
    float h = b * b - c;
    
    // 无交点
    if (h < 0.0) return float2(1.0, -1.0);
    
    h = sqrt(h);
    return float2(-b - h, -b + h);
}

#endif
