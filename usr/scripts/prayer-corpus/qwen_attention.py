"""Offline MLX probe for the study's Qwen2.5 checkpoint. Run in a dedicated process."""
import hashlib
import os
from unittest.mock import patch


def load(directory):
    os.environ.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1")
    import mlx.core as mx
    from mlx_lm.models import qwen2
    from mlx_lm.utils import load_model
    from tokenizers import Tokenizer

    tokenizer = Tokenizer.from_file(str(directory / "tokenizer.json"))
    model, config = load_model(directory)
    if (config["model_type"] != "qwen2" or config.get("use_sliding_window")
            or config["max_position_embeddings"] < 2048):
        raise ValueError("Expected a Qwen2 checkpoint with full causal attention")
    with (directory / "model.safetensors").open("rb") as file:
        label = "Qwen2-" + hashlib.file_digest(file, "sha256").hexdigest()[:16]

    def encode(text):
        return tokenizer.encode(text, add_special_tokens=False).ids

    if any(len(encode(letter)) != 1 for letter in "AB") or encode("A") == encode("B"):
        raise ValueError("Expected single-token alternatives")
    choices = mx.array([encode("A")[0], encode("B")[0]])
    original = qwen2.scaled_dot_product_attention

    def observe(ids, baseline):
        inputs = mx.array([ids])
        rows, errors = [], []

        def capture(queries, keys, values, cache, scale, mask, **options):
            if cache is not None or options or queries.shape[2] != len(ids) or keys.shape[2] != len(ids):
                raise ValueError("Unsupported attention layout")
            output = original(queries, keys, values, cache=cache, scale=scale, mask=mask)
            # Only the last query sees every prompt token. Reuse grouped keys without a square matrix.
            groups = queries.shape[1] // keys.shape[1]
            query = queries[:, :, -1:, :].astype(mx.float32).reshape(1, keys.shape[1], groups, -1)
            scores = query @ keys.astype(mx.float32).swapaxes(-1, -2)
            weights = mx.softmax(scores * scale, axis=-1)
            rows.append(mx.mean(weights, axis=(0, 1, 2)))
            reconstructed = weights @ values.astype(mx.float32)
            actual = output[:, :, -1:, :].astype(mx.float32).reshape(reconstructed.shape)
            errors.append(mx.sum(mx.square(reconstructed - actual)) / mx.sum(mx.square(actual)))
            return output

        if baseline:
            with patch.object(qwen2, "scaled_dot_product_attention", capture):
                logits = model(inputs)
            if len(rows) != config["num_hidden_layers"] or not mx.max(mx.stack(errors)).item() < 0.02**2:
                raise ValueError("Could not verify the reconstructed attention weights")
            attention = mx.mean(mx.stack(rows), axis=0).tolist()
        else:
            logits = model(inputs)
            attention = None
        probability = mx.softmax(logits[0, -1, choices].astype(mx.float32))[0].item()
        return probability, attention

    return label, encode, observe
