"""Bake the transition into the volume file so playback decodes one frame."""
import json
from pathlib import Path
import zlib

import numpy as np

source = Path(__file__).resolve().parent.parent / "Otakiage"
manifest_path = source / "BakedFire.json"
volume_path = source / "BakedFire.bin"
manifest = json.loads(manifest_path.read_text())
frames = manifest["frames"]
raw = volume_path.read_bytes()

for index in range(229, 250):
    current = frames[index]
    other = frames[140 + index - 229]
    assert current["dims"] == other["dims"]
    assert current["origin"] == other["origin"]
    assert current["size"] == other["size"]

    def decode(frame):
        start = frame["offset"]
        return np.frombuffer(zlib.decompress(raw[start:start + frame["length"]], -15),
                             dtype=np.uint8).astype(np.float32)

    t = (index - 229) / 20
    weight = t * t * (3 - 2 * t)
    mixed = np.rint(decode(current) * (1 - weight) + decode(other) * weight).astype(np.uint8)
    packed = zlib.compress(mixed.tobytes(), level=4, wbits=-15)
    current["offset"] = len(raw)
    current["length"] = len(packed)
    raw += packed

volume_path.write_bytes(raw)
manifest_path.write_text(json.dumps(manifest, separators=(",", ":")))
