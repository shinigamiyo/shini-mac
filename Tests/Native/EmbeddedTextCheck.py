"""Exercise the actual Metal helper using only synthetic weights, offline."""
import json
from pathlib import Path
import subprocess
import tempfile

import gguf
import numpy as np


def fixture(path, structured):
    # Minimal hybrid network with one recurrent layer and one attention layer.
    g = gguf.GGUFWriter(str(path), 'qwen35')
    g.add_name('Synthetic test only')
    g.add_block_count(2)
    g.add_context_length(32768)
    g.add_embedding_length(64)
    g.add_feed_forward_length(128)
    g.add_head_count(1)
    g.add_head_count_kv(1)
    g.add_layer_norm_rms_eps(1e-06)
    g.add_rope_dimension_sections([8, 12, 12, 0])
    g.add_full_attention_interval(2)
    g.add_ssm_conv_kernel(4)
    g.add_ssm_inner_size(64)
    g.add_ssm_state_size(64)
    g.add_ssm_time_step_rank(1)
    g.add_ssm_group_count(1)
    g.add_tokenizer_model('gpt2')
    g.add_tokenizer_pre('qwen2')
    bs = [*range(33, 127), *range(161, 173), *range(174, 256)]
    extra = [x for x in range(256) if x not in bs]
    tokens = [chr(x if x in bs else 256 + extra.index(x)) for x in range(256)] + ['<|im_end|>', '<|im_start|>', 'OK', '<|endoftext|>']
    g.add_token_list(tokens)
    g.add_token_types([1] * 256 + [3, 3, 1, 3])
    g.add_token_merges(['O K'])
    g.add_eos_token_id(256)
    g.add_bos_token_id(259)
    g.add_add_bos_token(False)
    a = np.zeros((260, 64), np.float32)
    a[:, 0] = 1
    a[258, 0] = 0
    a[258, 1] = 1
    b = np.zeros_like(a)
    if structured:
        # Prefer closing JSON delimiters whenever the grammar allows them.
        b[256, 0], b[34, 0], b[93, 0], b[125, 0] = 10, 9, 8, 7
    else:
        # Always emit OK followed by the end-of-turn token.
        b[258, 0] = 1
        b[256, 1] = 1
    g.add_tensor('token_embd.weight', a)
    g.add_tensor('output.weight', b)
    g.add_tensor('output_norm.weight', np.ones(64, np.float32))
    for name in ['attn_norm', 'post_attention_norm', 'attn_q_norm', 'attn_k_norm']:
        g.add_tensor('blk.1.' + name + '.weight', np.ones(64, np.float32))
    for (name, n, m) in [('attn_q', 128, 64), ('attn_k', 64, 64), ('attn_v', 64, 64), ('attn_output', 64, 64), ('ffn_gate', 128, 64), ('ffn_up', 128, 64), ('ffn_down', 64, 128)]:
        g.add_tensor('blk.1.' + name + '.weight', np.zeros((n, m), np.float32))
    for name in ['attn_norm', 'post_attention_norm', 'ssm_norm']:
        g.add_tensor('blk.0.' + name + '.weight', np.ones(64, np.float32))
    for (name, n, m) in [('attn_qkv', 192, 64), ('attn_gate', 64, 64), ('ssm_conv1d', 192, 4), ('ssm_beta', 1, 64), ('ssm_alpha', 1, 64), ('ssm_out', 64, 64), ('ffn_gate', 128, 64), ('ffn_up', 128, 64), ('ffn_down', 64, 128)]:
        g.add_tensor('blk.0.' + name + '.weight', np.zeros((n, m), np.float32))
    for name in ['ssm_dt.bias', 'ssm_a']:
        g.add_tensor('blk.0.' + name, np.zeros(1, np.float32))
    g.write_header_to_file()
    g.write_kv_data_to_file()
    g.write_tensors_to_file()
    g.close()


def verify(path, mode, prompt, expected=0):
    result = subprocess.run(
        ["out/build.noindex/speech/Shini.app/Contents/Helpers/ShiniText", str(path), mode],
        input=prompt, text=True, capture_output=True, timeout=60, env={}
    )
    assert result.returncode == expected, (mode, result.returncode, result.stderr[-500:])
    return result.stdout


with tempfile.TemporaryDirectory() as directory:
    model = Path(directory) / "chat.gguf"
    fixture(model, False)
    verify(model, "check", "Shini")
    assert verify(model, "chat", "Встреча " * 180) == "OK"
    verify(model, "chat", "x" * 25000, expected=4)
    model = Path(directory) / "minutes.gguf"
    fixture(model, True)
    summary = json.loads(verify(model, "minutes", "Тест"))
    assert set(summary) == {"overview", "topics", "questions", "decisions"}
    print("PASS synthetic Qwen35 check, multi-batch chat, length bound and structured minutes")
