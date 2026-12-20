"""Stream the exact HF Whisper checkpoint to ggml, without PyTorch or a second ASR model.

Tensor naming and file layout follow whisper.cpp's MIT-licensed convert-h5-to-ggml.py.
Memory mapping one tensor at a time makes conversion practical on an 8 GB M1 Mac.
"""
import json
from pathlib import Path
import struct
import numpy as np

CONVERSIONS = {
    "self_attn.k_proj": "attn.key", "self_attn.q_proj": "attn.query",
    "self_attn.v_proj": "attn.value", "self_attn.out_proj": "attn.out",
    "self_attn_layer_norm": "attn_ln", "encoder_attn.q_proj": "cross_attn.query",
    "encoder_attn.v_proj": "cross_attn.value", "encoder_attn.out_proj": "cross_attn.out",
    "encoder_attn_layer_norm": "cross_attn_ln", "fc1": "mlp.0", "fc2": "mlp.2",
    "final_layer_norm": "mlp_ln", "encoder.layer_norm.bias": "encoder.ln_post.bias",
    "encoder.layer_norm.weight": "encoder.ln_post.weight",
    "encoder.embed_positions.weight": "encoder.positional_embedding",
    "decoder.layer_norm.bias": "decoder.ln.bias", "decoder.layer_norm.weight": "decoder.ln.weight",
    "decoder.embed_positions.weight": "decoder.positional_embedding",
    "decoder.embed_tokens.weight": "decoder.token_embedding.weight",
}

def map_name(original):
    name = original.removeprefix("model.")
    parts = name.split(".")
    if len(parts) > 3 and parts[1] == "layers":
        mapping = ".".join(parts[3:-1])
        if mapping == "encoder_attn.k_proj":
            converted = "cross_attn.key"
        else:
            converted = CONVERSIONS[mapping]
        return ".".join([parts[0], "blocks", parts[2], converted, parts[-1]])
    return CONVERSIONS.get(name, name)

def byte_decoder():
    values = list(range(33, 127)) + list(range(161, 173)) + list(range(174, 256))
    characters = values.copy()
    extra = 0
    for value in range(256):
        if value not in values:
            values.append(value); characters.append(256 + extra); extra += 1
    return {chr(character): value for value, character in zip(values, characters)}

def convert(source: Path, filters: Path, output: Path):
    config = json.loads((source / "config.json").read_text(encoding="utf-8"))
    expected = {"model_type": "whisper", "d_model": 1280, "encoder_layers": 32, "decoder_layers": 4, "num_mel_bins": 128}
    if any(config.get(key) != value for key, value in expected.items()):
        raise ValueError("Source is not the expected OpenThai large-v3-turbo architecture")
    weights = source / "model.safetensors"
    with weights.open("rb") as stream:
        header_size = struct.unpack("<Q", stream.read(8))[0]
        metadata = json.loads(stream.read(header_size))
    base_offset = 8 + header_size
    vocabulary = json.loads((source / "vocab.json").read_text(encoding="utf-8"))
    ordered = sorted(vocabulary.items(), key=lambda item: item[1])
    if [value for _, value in ordered] != list(range(len(ordered))):
        raise ValueError("Non-contiguous source vocabulary")
    with np.load(filters) as file:
        mel = file["mel_128"].astype("<f4")
    output.parent.mkdir(parents=True, exist_ok=True)
    temporary = output.with_suffix(".partial")
    with temporary.open("wb") as target:
        values = [0x67676D6C, config["vocab_size"], config["max_source_positions"], config["d_model"],
                  config["encoder_attention_heads"], config["encoder_layers"], config["max_target_positions"],
                  config["d_model"], config["decoder_attention_heads"], config["decoder_layers"], 128, 1]
        target.write(struct.pack("<12i", *values))
        target.write(struct.pack("<2i", *mel.shape)); target.write(mel.tobytes())
        decoder = byte_decoder()
        target.write(struct.pack("<i", len(ordered)))
        for token, _ in ordered:
            data = bytes(decoder[character] for character in token)
            target.write(struct.pack("<i", len(data))); target.write(data)
        written = set()
        for original, description in metadata.items():
            if original == "__metadata__" or original == "proj_out.weight":
                continue
            name = map_name(original)
            if name in written: raise ValueError("Duplicate tensor: " + name)
            written.add(name)
            dtype = description["dtype"]
            dtypes = {"F32": "<f4", "F16": "<f2", "BF16": "<u2"}
            array = np.memmap(weights, dtype=dtypes[dtype], mode="r", offset=base_offset+description["data_offsets"][0], shape=tuple(description["shape"]))
            if dtype == "BF16": array = (array.astype(np.uint32) << 16).view(np.float32)
            array = array.squeeze()
            if name in ("encoder.conv1.bias", "encoder.conv2.bias"): array = array.reshape(-1, 1)
            full_precision = array.ndim < 2 or name in ("encoder.conv1.bias", "encoder.conv2.bias", "encoder.positional_embedding", "decoder.positional_embedding")
            data = array.astype("<f4" if full_precision else "<f2")
            encoded = name.encode("utf-8")
            target.write(struct.pack("<3i", data.ndim, len(encoded), 0 if full_precision else 1))
            target.write(struct.pack("<" + "i" * data.ndim, *reversed(data.shape)))
            target.write(encoded); data.tofile(target)
            del array, data
    temporary.replace(output)
