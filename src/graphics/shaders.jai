// HLSL shader sources (D3D12 backend).

NDC_SHADER_HLSL :: #string DONE
struct VSInput
{
  float2 position : POSITION;
  float3 color : COLOR;
};

struct PSInput
{
    float4 position : SV_POSITION;
    float4 color    : COLOR;
};

PSInput VSMain(VSInput input)
{
    PSInput result;
    result.position = float4(input.position, 0.0, 1.0);
    result.color    = float4(input.color, 1.0);

    return result;
}

float4 PSMain(PSInput input) : SV_TARGET
{
    return input.color;
}
DONE;

NDC_ALPHA_SHADER_HLSL :: #string DONE
cbuffer Draw : register(b0)
{
  float alpha;
};

struct VSInput
{
  float2 position : POSITION;
  float3 color : COLOR;
};

struct PSInput
{
  float4 position : SV_POSITION;
  float4 color : COLOR;
};

PSInput VSMain(VSInput input)
{
  PSInput result;
  result.position = float4(input.position, 0.0, 1.0);
  result.color = float4(input.color, alpha);

  return result;
}

float4 PSMain(PSInput input) : SV_TARGET
{
  return input.color;
}

DONE;

// Positions in world space, moved onto the screen by the camera's view-projection
// matrix, and a color per vertex. The matrix arrives as 16 root constants at
// register b0 (see create_pipeline and renderer_draw).
WORLD_SHADER_HLSL :: #string DONE
cbuffer Camera : register(b0)
{
    // Jai's Matrix4 is stored row by row and multiplies column vectors (m * v),
    // so read it as row_major and put the matrix on the left of mul.
    row_major float4x4 view_projection;
};

struct VSInput
{
    float3 position : POSITION;
    float3 color    : COLOR;
};

struct PSInput
{
    float4 position : SV_POSITION;
    float4 color    : COLOR;
};

PSInput VSMain(VSInput input)
{
    PSInput result;
    result.position = mul(view_projection, float4(input.position, 1.0));
    result.color    = float4(input.color, 1.0);

    return result;
}

float4 PSMain(PSInput input) : SV_TARGET
{
    return input.color;
}
DONE;

LIGHTING_HLSL :: #string DONE

#define MAX_POINT_LIGHTS 16

struct Point_Light
{
  float3 position;
  float radius;
  float3 color;
  float pad;
};

cbuffer Lighting : register(b1)
{
  float3 to_sun;
  uint point_light_count;
  float3 sun_color;
  float pad0;
  float3 sky_color;
  float pad1;
  float3 ground_color;
  float pad2;

  Point_Light point_lights[MAX_POINT_LIGHTS];
};

float3 light_at(float3 position, float3 normal)
{
  float3 light = lerp(ground_color, sky_color, normal.z * 0.5 + 0.5);

  light += sun_color * saturate(dot(normal, to_sun));

  for (uint i = 0; i < point_light_count; i++) {
    float3 to_light = point_lights[i].position - position;
    float distance = length(to_light);
    float falloff = saturate(1.0 - distance / point_lights[i].radius);
    light += point_lights[i].color * falloff * falloff * saturate(dot(normal, to_light / max(distance, 0.0001)));
  }
  
  return light;
}

DONE;

WORLD_TEXTURE_SHADER_HLSL :: #string DONE

#define TEXTURE_WORLD_SIZE 1.0

cbuffer Camera : register(b0)
{
  row_major float4x4 view_projection;
};

Texture2D tile_texture : register(t0);
SamplerState tile_sampler : register(s0);

struct VSInput
{
  float3 position : POSITION;
  float3 color : COLOR;
};

struct PSInput
{
  float4 position : SV_POSITION;
  float2 uv : TEXCOORD0;
  float3 world_position: TEXCOORD1;
};

PSInput VSMain(VSInput input)
{
  PSInput result;
  result.position = mul(view_projection, float4(input.position, 1.0));

  // Flipping Y so the image isn't mirrored
  result.uv = float2(input.position.x, -input.position.y) / TEXTURE_WORLD_SIZE;
  result.world_position = input.position;

  return result;
}

float4 PSMain(PSInput input) : SV_TARGET
{
  float4 albedo = tile_texture.Sample(tile_sampler, input.uv);
  float3 light = light_at(input.world_position, float3(0, 0, 1));
  return float4(albedo.rgb * light, albedo.a);
}

DONE;

MODEL_UV_SHADER_HLSL :: #string DONE
cbuffer Camera : register(b0)
{
  row_major float4x4 view_projection;
};

struct VSInput
{
  float3 position : POSITION;
  float2 uv : TEXCOORD;
};

struct PSInput
{
  float4 position : SV_POSITION;
  float2 uv : TEXCOORD0;
};

PSInput VSMain(VSInput input)
{
  PSInput result;
  result.position = mul(view_projection, float4(input.position, 1.0));
  result.uv = input.uv;

  return result;
}

float4 PSMain(PSInput input) : SV_TARGET
{
  return float4(input.uv, 0.0, 1.0);
}

DONE;

MODEL_TEXTURE_SHADER_HLSL :: #string DONE

cbuffer Draw : register(b0)
{
  row_major float4x4 model_view_projection;
  row_major float4x4 model_to_world;
};

Texture2D model_texture : register(t0);
SamplerState model_sampler : register(s0);

struct VSInput {
  float3 position : POSITION;
  float2 uv : TEXCOORD;
  float3 normal : NORMAL;
};

struct PSInput {
  float4 position : SV_POSITION;
  float2 uv : TEXCOORD0;
  float3 world_position : TEXCOORD1;
  float3 normal : NORMAL;
};

PSInput VSMain(VSInput input) {
  PSInput result;
  result.position = mul(model_view_projection, float4(input.position, 1.0));
  result.uv = input.uv;
  result.world_position = mul(model_to_world, float4(input.position, 1.0)).xyz;
  result.normal = mul((float3x3) model_to_world, input.normal);

  return result;
}

float4 PSMain(PSInput input) : SV_TARGET {
  float4 albedo = model_texture.Sample(model_sampler, input.uv);
  float3 light = light_at(input.world_position, normalize(input.normal));
  return float4(albedo.rgb * light, albedo.a);
}

DONE;

TEXT_SHADER_HLSL :: #string DONE

cbuffer Screen : register(b0)
{
  float2 screen_size;
};

Texture2D font_atlas : register(t0);
SamplerState font_sampler : register(s0);

struct VSInput
{
  float2 position : POSITION;
  float2 uv : TEXCOORD;
  float4 color : COLOR;
};

struct PSInput
{
  float4 position : SV_POSITION;
  float2 uv : TEXCOORD0;
  float4 color : COLOR;
};

PSInput VSMain(VSInput input)
{
  PSInput result;
  float2 ndc = float2(input.position.x / screen_size.x * 2.0 - 1.0,
                      1.0 - input.position.y / screen_size.y * 2.0);
  result.position = float4(ndc, 0.0, 1.0);
  result.uv = input.uv;
  result.color = input.color;
  return result;
}

float4 PSMain(PSInput input) : SV_TARGET
{
  float coverage = font_atlas.Sample(font_sampler, input.uv).a;
  return float4(input.color.rgb, input.color.a * coverage);
}

DONE;
