// Graphics entities: shapes drawn with NDC_SHADER_HLSL (see rendering.jai).

triangle :: struct {
    // Defaults to the "hello world" triangle: NDC positions, clockwise (front-facing).
    vertices: [3] Vertex_NDC = .[
        .{.[ 0.0,  0.5], .[1, 0, 0]},
        .{.[ 0.5, -0.5], .[0, 1, 0]},
        .{.[-0.5, -0.5], .[0, 0, 1]},
    ];
    mesh: Vertex_Buffer;  // GPU copy of vertices, made by create_ndc_mesh.
}

quad :: struct {
    // Defaults to a square in the middle of the screen, a bit smaller than the
    // hello world triangle. Two triangles (TL-TR-BR, TL-BR-BL), both clockwise.
    vertices: [6] Vertex_NDC = .[
        .{.[-0.3,  0.3], .[1, 1, 0]},  // top-left     (yellow)
        .{.[ 0.3,  0.3], .[0, 1, 1]},  // top-right    (cyan)
        .{.[ 0.3, -0.3], .[1, 0, 1]},  // bottom-right (magenta)

        .{.[-0.3,  0.3], .[1, 1, 0]},  // top-left     (yellow)
        .{.[ 0.3, -0.3], .[1, 0, 1]},  // bottom-right (magenta)
        .{.[-0.3, -0.3], .[1, 1, 1]},  // bottom-left  (white)
    ];
    mesh: Vertex_Buffer;  // GPU copy of vertices, made by create_ndc_mesh.
}
