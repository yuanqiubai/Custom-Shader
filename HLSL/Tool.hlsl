#ifndef BOTANICA_TOOL_HLSL
#define BOTANICA_TOOL_HLSL

// Shared vegetation wind functions. Object-space Y is height; pivot is at the root.
// Phase uses object origin to keep per-plant bending coherent.

void VegetationWindPhase_float(float Time, float Strength, float Speed, float Frequency, float Phase, float TimeOverride, out float Weight)
{
    float t = TimeOverride >= 0.0 ? TimeOverride : Time;
    float p = dot(TransformObjectToWorld(float3(0,0,0)).xz, float2(0.73,0.41)) * Frequency + Phase;
    Weight = Strength * (0.78 * sin(t * Speed + p) + 0.22 * sin(t * Speed * 1.73 + p * 1.31));
}

void VegetationWindPhase_half(half Time, half Strength, half Speed, half Frequency, half Phase, half TimeOverride, out half Weight)
{
    float resultWeight;
    VegetationWindPhase_float(Time, Strength, Speed, Frequency, Phase, TimeOverride, resultWeight);
    Weight = resultWeight;
}

void VegetationWindApply_float(float3 PositionOS, float3 NormalOS, float3 TangentOS, float3 OffsetOS, float Height, float Weight, float DirectionX, float DirectionZ, out float3 Position, out float3 Normal, out float3 Tangent)
{
    float2 dir = float2(DirectionX, DirectionZ);
    dir /= max(length(dir), 0.0001);
    Position = PositionOS + float3(OffsetOS.x * dir.x, 0, OffsetOS.z * dir.y);
    float h = max(Height, 0.0001);
    float u = saturate(PositionOS.y / h);
    float slope = (PositionOS.y > 0 && PositionOS.y < h) ? Weight * 6 * u * (1-u) / h : 0;
    Normal = normalize(float3(NormalOS.x, NormalOS.y - slope * dot(dir, NormalOS.xz), NormalOS.z));
    Tangent = normalize(TangentOS + float3(dir.x,0,dir.y) * slope * TangentOS.y);
}

void VegetationWindApply_half(half3 PositionOS, half3 NormalOS, half3 TangentOS, half3 OffsetOS, half Height, half Weight, half DirectionX, half DirectionZ, out half3 Position, out half3 Normal, out half3 Tangent)
{
    float3 resultPosition;
    float3 resultNormal;
    float3 resultTangent;
    VegetationWindApply_float(PositionOS, NormalOS, TangentOS, OffsetOS, Height, Weight, DirectionX, DirectionZ, resultPosition, resultNormal, resultTangent);
    Position = resultPosition;
    Normal = resultNormal;
    Tangent = resultTangent;
}

#endif
