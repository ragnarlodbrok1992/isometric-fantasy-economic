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
};

PSInput VSMain(VSInput input)
{
  PSInput result;
  result.position = mul(view_projection, float4(input.position, 1.0));

  // Flipping Y so the image isn't mirrored
  result.uv = float2(input.position.x, -input.position.y) / TEXTURE_WORLD_SIZE;

  return result;
}

float4 PSMain(PSInput input) : SV_TARGET
{
  return tile_texture.Sample(tile_sampler, input.uv);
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
cbuffer Camera : register(b0)
{
  row_major float4x4 view_projection;
};

Texture2D model_texture : register(t0);
SamplerState model_sampler : register(s0);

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
  return model_texture.Sample(model_sampler, input.uv);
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
