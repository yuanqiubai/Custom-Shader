// 黑耀死星 —— 程序化天空球自定义函数（ShaderGraph Custom Function 引用）
// 只承担节点搭不出来的事：
//   1) SkyDirAndStars      : 球体局部坐标 -> 方向；方向哈希出的星点（含闪烁）
//   2) SkyGalaxyDust       : 方向上的 3D fbm 噪声 -> 银河尘埃丝（节点只有 2D 梯度噪声，做不出球面均匀的云丝）
// 其余（地平线-天顶渐变、日食环、暗核遮挡、银河大圆带、银核增亮、曝光）全部由 ShaderGraph 节点完成。

#ifndef SKY_HEIYAO_DEATHSTAR_FUNCTIONS_INCLUDED
#define SKY_HEIYAO_DEATHSTAR_FUNCTIONS_INCLUDED

// ---------------- 噪声基元 ----------------
float SkyHash13(float3 p)
{
    return frac(sin(dot(p, float3(12.9898, 78.233, 37.719))) * 43758.5453);
}

float SkyValueNoise3(float3 p)
{
    float3 i = floor(p);
    float3 f = frac(p);
    f = f * f * (3.0 - 2.0 * f);            // smoothstep 插值

    float n000 = SkyHash13(i + float3(0.0, 0.0, 0.0));
    float n100 = SkyHash13(i + float3(1.0, 0.0, 0.0));
    float n010 = SkyHash13(i + float3(0.0, 1.0, 0.0));
    float n110 = SkyHash13(i + float3(1.0, 1.0, 0.0));
    float n001 = SkyHash13(i + float3(0.0, 0.0, 1.0));
    float n101 = SkyHash13(i + float3(1.0, 0.0, 1.0));
    float n011 = SkyHash13(i + float3(0.0, 1.0, 1.0));
    float n111 = SkyHash13(i + float3(1.0, 1.0, 1.0));

    float nx00 = lerp(n000, n100, f.x);
    float nx10 = lerp(n010, n110, f.x);
    float nx01 = lerp(n001, n101, f.x);
    float nx11 = lerp(n011, n111, f.x);
    return lerp(lerp(nx00, nx10, f.y), lerp(nx01, nx11, f.y), f.z);
}

float SkyFbm3(float3 p, int octaves)
{
    float sum = 0.0;
    float amp = 0.5;
    float norm = 0.0;
    for (int k = 0; k < 6; k++)
    {
        if (k >= octaves) break;
        sum  += amp * SkyValueNoise3(p);
        norm += amp;
        p    *= 2.03;
        amp  *= 0.5;
    }
    return sum / max(norm, 1e-4);
}

// ---------------- 1) 方向 + 星点 ----------------
void SkyDirAndStars_float(float3 PosObject, float StarDensity, float StarBright,
                          out float3 Dir, out float3 Stars)
{
    float3 dir = normalize(PosObject);
    Dir = dir;

    // 方向 -> 3D 格子，一格最多一颗星
    float scale = lerp(16.0, 40.0, saturate(StarDensity));
    float3 p    = dir * scale;
    float3 cell = floor(p);
    float3 f    = frac(p) - 0.5;

    float  h      = frac(sin(dot(cell, float3(12.9898, 78.233, 37.719))) * 43758.5453);
    float3 jitter = float3(frac(h * 7.123), frac(h * 13.771), frac(h * 3.987)) - 0.5;
    float  dist   = length(f - jitter * 0.55);

    float  size    = lerp(0.30, 0.10, h);           // 星点大小随机
    float  pt      = smoothstep(size, 0.0, dist);   // 中心亮、边缘软
    float  gate    = smoothstep(0.55, 0.92, h);     // 只有部分格子亮
    float  twinkle = 0.62 + 0.38 * sin(_Time.y * 1.6 + h * 37.0);

    float s = pt * gate * twinkle;
    s *= saturate(dir.y * 8.0);                     // 地平线以下不出星

    Stars = s * StarBright * float3(1.0, 0.86, 0.58);
}

void SkyDirAndStars_half(half3 PosObject, half StarDensity, half StarBright,
                         out half3 Dir, out half3 Stars)
{
    float3 d; float3 s;
    SkyDirAndStars_float((float3)PosObject, (float)StarDensity, (float)StarBright, d, s);
    Dir = (half3)d;
    Stars = (half3)s;
}

// ---------------- 2) 银河尘埃 ----------------
// Dir        : 归一化方向
// NoiseScale : 云丝尺度（越大越碎）
// Contrast   : 对比度（越大尘埃丝越"硬"，空隙越黑）
// Dust       : 0..1 的尘埃/云密度，供节点与银河底色做 Lerp 和乘法
void SkyGalaxyDust_float(float3 Dir, float NoiseScale, float Contrast, out float Dust)
{
    float3 p = Dir * max(NoiseScale, 0.5);

    float n1 = SkyFbm3(p, 5);                       // 大块云气
    float n2 = SkyFbm3(p * 3.1 + 17.0, 4);          // 叠加细节
    float n3 = SkyFbm3(p * 7.3 + 41.0, 3);          // 丝状纹

    // 用细节去"撕裂"大块，形成明暗相间的尘埃带
    float base   = lerp(n1, n1 * (0.55 + 0.9 * n2), 0.6);
    float thread = smoothstep(0.35, 0.85, n3);
    float v      = base * lerp(0.75, 1.25, thread);

    v = pow(saturate(v * 1.35), max(Contrast, 0.05));
    Dust = saturate(v);
}

void SkyGalaxyDust_half(half3 Dir, half NoiseScale, half Contrast, out half Dust)
{
    float d;
    SkyGalaxyDust_float((float3)Dir, (float)NoiseScale, (float)Contrast, d);
    Dust = (half)d;
}

#endif // SKY_HEIYAO_DEATHSTAR_FUNCTIONS_INCLUDED
