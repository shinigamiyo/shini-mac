"""One private WhisperX session. stdin = JSON header + little-endian PCM per
segment, stdout = a single array of timestamps. Never receive a file or a name."""
import contextlib
import json
import os
from pathlib import Path
import sys


def offline(event, args):
    if event in ("socket.connect", "socket.getaddrinfo", "socket.sendto"):
        raise PermissionError("Offline alignment")


def run():
    sys.addaudithook(offline)
    root = Path(sys.prefix).parent
    os.environ.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1",
                      HF_HUB_DISABLE_TELEMETRY="1", TOKENIZERS_PARALLELISM="false",
                      NLTK_DATA=str(root / "nltk"), PYANNOTE_METRICS_ENABLED="0")
    import nltk
    import numpy as np
    import torch
    from whisperx.alignment import align, load_align_model
    torch.set_num_threads(min(4, os.cpu_count() or 1))
    nltk.data.path[:] = [os.environ["NLTK_DATA"]]
    nltk.data.find("tokenizers/punkt_tab/russian/")
    # Require the local resources, including the tokenizer. Never repair by download.
    nltk.download = lambda *a, **k: False
    model, meta = load_align_model("ru", "cpu", model_name=str(root / "russian"),
                                   model_cache_only=True)
    stream = sys.stdin.buffer
    results = []
    with torch.inference_mode():
        while line := stream.readline(65536):
            row = json.loads(line)
            n = row["count"]
            if not 0 < n <= 35 * 16000:
                raise ValueError("Invalid sample count")
            audio = np.frombuffer(stream.read(n*4), dtype="<f4").copy()
            if len(audio) != n:
                raise EOFError
            transcript = [{"start": 0.0, "end": n / 16000, "text": row["text"]}]
            aligned = align(transcript, model, meta, audio, "cpu", interpolate_method="ignore")
            words = aligned["word_segments"]
            ok = words and " ".join(w["word"] for w in words) == row["text"]
            ok = ok and all("start" in w and "end" in w and "score" in w for w in words)
            results.append([[w["start"], w["end"], w["score"]] for w in words] if ok else [])
    return results


if __name__ == "__main__":
    with contextlib.redirect_stdout(sys.stderr):
        result = run()
    print(json.dumps(result, allow_nan=False, separators=(",", ":")))
