"""Run in Blender with the source .blend open: -- cache_directory output_directory."""
import json
from pathlib import Path
import struct
import sys
import zlib

import bpy
import numpy as np
import openvdb

cache, output = map(Path, sys.argv[sys.argv.index("--") + 1:])
scene = bpy.context.scene
domain = next(o for o in scene.objects if any(
    m.type == "FLUID" and m.fluid_type == "DOMAIN" for m in o.modifiers))
domain.modifiers[0].domain_settings.cache_directory = str(cache)


def metal(v):
    return (v.x, v.z, -v.y)


def export_logs():
    vertices, indices = bytearray(), bytearray()
    graph = bpy.context.evaluated_depsgraph_get()
    for obj in scene.objects:
        if obj.type != "MESH" or obj.hide_render or not obj.name.startswith("wcjgbc1_"):
            continue
        mesh_obj = obj.evaluated_get(graph)
        mesh = mesh_obj.data
        mesh.calc_loop_triangles()
        base = len(vertices) // 32
        transform = mesh_obj.matrix_world
        normals = transform.to_3x3().inverted().transposed()
        uv = mesh.uv_layers.active.data
        for i, loop in enumerate(mesh.loops):
            point = transform @ mesh.vertices[loop.vertex_index].co
            normal = (normals @ mesh.corner_normals[i].vector).normalized()
            vertices.extend(struct.pack("<8f", *metal(point), *metal(normal), uv[i].uv.x, 1-uv[i].uv.y))
        for tri in mesh.loop_triangles:
            ids = [base + i for i in tri.loops]
            if transform.is_negative:
                ids.reverse()
            indices.extend(struct.pack("<3I", *ids))
    (output / "logs.bin").write_bytes(struct.pack("<2I", len(vertices)//32, len(indices)//4) + vertices + indices)


export_logs()
frames = []
with (output / "BakedFire.bin").open("wb") as stream:
    for frame in range(scene.frame_start, scene.frame_end + 1):
        scene.frame_set(frame)
        obj = domain.evaluated_get(bpy.context.evaluated_depsgraph_get())
        dims = tuple(obj.modifiers[0].domain_settings.domain_resolution)
        corners = np.array([metal(obj.matrix_world @ v.co) for v in obj.data.vertices])
        path = str(cache / "data" / f"fluid_data_{frame:04}.vdb")
        volume = np.zeros((dims[1], dims[2], dims[0], 4), dtype=np.uint8)
        for channel, name in enumerate(("flame", "density", "temperature")):
            grid = openvdb.read(path, name)
            assert tuple(grid.metadata["file_base_resolution"]) == dims
            a = np.empty(dims, dtype=np.float32)
            grid.copyToArray(a)
            if name == "temperature":
                # Blender's heat_grid is 0.5 * Mantaflow temperature. Store heat/2.
                a *= 0.25
            # Metal's x-fastest layout: x, Blender z, negative Blender y.
            volume[..., channel] = np.rint(np.clip(a, 0, 1)*255).transpose(1, 2, 0)[::-1]
        data = zlib.compress(volume.tobytes(), level=4, wbits=-15)
        frames.append(dict(offset=stream.tell(), length=len(data), dims=list(volume.shape[2::-1]),
                           origin=corners.min(axis=0).tolist(), size=np.ptp(corners, axis=0).tolist()))
        stream.write(data)
(output / "BakedFire.json").write_text(json.dumps(dict(fps=scene.render.fps / scene.render.fps_base, frames=frames)))
