"""Offline smoke test for the packaged WhisperX worker on generated Russian."""
from array import array
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import wave

SENTENCES = (
    "В пятницу после обеда отправим новый договор.",
    "Давайте назначим встречу на следующую среду.",
    "Кто пришлёт ссылку на прототип в общий чат?",
    "Я проверю список задач до конца недели.",
    "Обсудим заметки и исправим ошибки.",
    "Договорились, спасибо за встречу.",
)


def check(app):
    runtime = Path.home() / "Library/Application Support/Shini/Alignment/whisperx-ru-v1"
    worker = app / "Contents/Resources/Voices/align.py"
    payload = bytearray()
    counts = []
    with tempfile.TemporaryDirectory() as tmp:
        for index, text in enumerate(SENTENCES):
            file = Path(tmp) / f"{index}.wav"
            subprocess.run(["say", "-v", "Milena", "-o", file, "--file-format=WAVE",
                            "--data-format=LEI16@16000", text], check=True)
            with wave.open(str(file)) as handle:
                assert handle.getframerate() == 16000 and handle.getnchannels() == 1
                raw = array("h", handle.readframes(handle.getnframes()))
            counts.append(len(raw))
            header = {"count": len(raw), "text": text}
            payload.extend(json.dumps(header).encode() + b"\n")
            payload.extend(array("f", (sample / 32768 for sample in raw)).tobytes())
    proc = subprocess.run([runtime / "py/bin/python", "-I", "-B", worker],
                          input=payload, stdout=subprocess.PIPE, check=True, timeout=180,
                          env={"HOME": str(runtime), "PATH": "/usr/bin:/bin"})
    rows = json.loads(proc.stdout)
    assert len(rows) == len(SENTENCES)
    for words, text, count in zip(rows, SENTENCES, counts):
        assert len(words) == len(text.split())
        previous = 0
        for start, end, confidence in words:
            assert previous <= start < end <= count / 16000 + 0.005
            assert 0 <= confidence <= 1
            previous = end
        assert sum(word[2] for word in words) >= len(words) * 0.5
    print("PASS Russian token order, bounds and confidence for", sum(map(len, rows)), "words")


if __name__ == "__main__":
    check(Path(sys.argv[1]) if len(sys.argv) > 1 else Path("out/build.noindex/speech/Shini.app"))
