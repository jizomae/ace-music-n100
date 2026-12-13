"""Unofficial: quantize the layer matrices of an official dit.gguf (float16) to Q8_0 or Q4_0.

usage: python quantize_dit.py IN.gguf OUT.gguf Q8_0|Q4_0

Only the large matrices of the layers (MLP, attention, GDN qkv/z/out) are quantized.
Text embeddings stay float16 because the C++ program reads them as float16 directly;
norms, biases, convolutions, refiner buffers and the input/output projections are copied.
"""

import re
import sys

import gguf
import numpy as np
from gguf import quants

source, target, kind = sys.argv[1:]
kind = gguf.GGMLQuantizationType[kind]
layer = re.compile(r"^(backbone|prompt|lyric)\.layer\.\d+\.(mlp\.(gate|up|down)|attn\.[qkvo]|gdn\.(qkv|z|out))$")

reader = gguf.GGUFReader(source)
writer = gguf.GGUFWriter(target, reader.fields["general.architecture"].contents(), use_temp_file=True)
for field in reader.fields.values():
    if field.name == "general.architecture" or field.name.startswith("GGUF."):
        continue
    writer.add_key_value(field.name, field.contents(), field.types[0])

count = before = after = 0
for tensor in reader.tensors:
    if layer.match(tensor.name):
        assert tensor.tensor_type == gguf.GGMLQuantizationType.F16, tensor.name
        data = quants.quantize(np.asarray(tensor.data, np.float32), kind)
        writer.add_tensor(tensor.name, data, raw_dtype=kind)
        count, before, after = count + 1, before + int(tensor.n_bytes), after + data.nbytes
    else:
        writer.add_tensor(tensor.name, tensor.data, raw_dtype=tensor.tensor_type)
writer.write_header_to_file()
writer.write_kv_data_to_file()
writer.write_tensors_to_file()
writer.close()
print(f"{count} matrices: {before / 2**20:.0f} -> {after / 2**20:.0f} MiB ({kind.name})")
