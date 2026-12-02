
Shader "Custom/ProceduralGalaxySkybox"
{
    Properties
    {
        _BackgroundColor ("Background", Color) = (0.005, 0.008, 0.025, 1)
        _GalaxyColor ("Galaxy Color", Color) = (0.24, 0.32, 0.85, 1)
        _GalaxyIntensity ("Galaxy Intensity", Range(0, 5)) = 1.5
        _GalaxyWidth ("Galaxy Width", Range(1, 150)) = 40
        _StarDensity ("Star Density", Range(10, 250)) = 90
        _StarIntensity ("Star Intensity", Range(0, 10)) = 2
    }

    SubShader
    {
        Tags
        {
            "Queue" = "Background"
            "RenderType" = "Background"
            "PreviewType" = "Skybox"
        }

        Pass
        {
            Cull Off
            ZWrite Off
            ZTest LEqual

            HLSLPROGRAM
            #pragma vertex vert
            #pragma fragment frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            CBUFFER_START(UnityPerMaterial)
                float4 _BackgroundColor;
                float4 _GalaxyColor;
                float _GalaxyIntensity;
                float _GalaxyWidth;
                float _StarDensity;
                float _StarIntensity;
            CBUFFER_END

            struct Attributes
            {
                float4 positionOS : POSITION;
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float3 direction : TEXCOORD0;
            };

            Varyings vert(Attributes v)
            {
                Varyings o;

                o.positionCS = TransformObjectToHClip(v.positionOS.xyz);

                // Unity 天空盒网格的局部方向
                o.direction = v.positionOS.xyz;

                return o;
            }

            float Hash31(float3 p)
            {
                p = frac(p * 0.1031);
                p += dot(p, p.yzx + 33.33);
                return frac((p.x + p.y) * p.z);
            }

            // 三维 Value Noise
            float Noise3D(float3 p)
            {
                float3 i = floor(p);
                float3 f = frac(p);

                // 三次平滑插值
                float3 u = f * f * (3.0 - 2.0 * f);

                float n000 = Hash31(i);
                float n100 = Hash31(i + float3(1,0,0));
                float n010 = Hash31(i + float3(0,1,0));
                float n110 = Hash31(i + float3(1,1,0));
                float n001 = Hash31(i + float3(0,0,1));
                float n101 = Hash31(i + float3(1,0,1));
                float n011 = Hash31(i + float3(0,1,1));
                float n111 = Hash31(i + float3(1,1,1));

                float x00 = lerp(n000, n100, u.x);
                float x10 = lerp(n010, n110, u.x);
                float x01 = lerp(n001, n101, u.x);
                float x11 = lerp(n011, n111, u.x);

                float y0 = lerp(x00, x10, u.y);
                float y1 = lerp(x01, x11, u.y);

                return lerp(y0, y1, u.z);
            }

            // 分形噪声：叠加不同空间频率
            float FBM(float3 p)
            {
                float value = 0.0;
                float amplitude = 0.5;

                for (int i = 0; i < 4; i++)
                {
                    value += Noise3D(p) * amplitude;
                    p *= 2.0;
                    amplitude *= 0.5;
                }

                return value;
            }

            float Stars(float3 dir)
            {
                float3 p = dir * _StarDensity;  // 当前天空像素对应的网格采样位置。
                float3 cell = floor(p);         // 向下取整
                float3 local = frac(p);         // 取小数

                // 每个网格的随机出现概率
                float existence = Hash31(cell);

                // 网格内部的随机位置
                float3 starPos = float3(
                    Hash31(cell + float3(17, 3, 7)),
                    Hash31(cell + float3(5, 23, 11)),
                    Hash31(cell + float3(13, 19, 29))
                );

                // 防止星星跨越网格边界被裁切
                starPos = lerp(0.25, 0.75, starPos);    

                float dist = length(local - starPos);   // 

                float star = 1.0 - smoothstep(0.012, 0.075, dist);

                // 仅让少部分网格生成星星
                star *= step(0.96, existence);

                return star * _StarIntensity;
            }

            float Galaxy(float3 dir)
            {
                float3 galaxyNormal =
                    normalize(float3(0.2, 1.0, 0.3));

                // 到银河平面的大圆角距离指标
                float latitude = abs(dot(dir, galaxyNormal));

                // 银河基础光带
                float band = exp(
                    -_GalaxyWidth * latitude * latitude
                );

                // 云状密度扰动
                float cloud = FBM(dir * 6.0);

                // 细节扰动
                float detail = FBM(dir * 25.0);

                float density = cloud * 0.75
                              + detail * 0.25;

                density = smoothstep(0.2, 0.75, density);

                return band * density * _GalaxyIntensity;
            }

            half4 frag(Varyings i) : SV_Target
            {
                float3 dir = normalize(i.direction);

                float3 color = _BackgroundColor.rgb;

                // 银河
                float galaxy = Galaxy(dir);
                color += _GalaxyColor.rgb * galaxy;

                // 恒星
                float stars = Stars(dir);
                color += stars.xxx;

                return half4(color, 1.0);
            }

            ENDHLSL
        }
    }

    Fallback Off
}
