"""Explicit, optional, local Russian WhisperX alignment runtime for Apple Silicon."""
import argparse
import hashlib
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import zipfile

BASE = Path.home() / "Library/Application Support/Shini/Alignment"
MODEL = "https://huggingface.co/jonatasgrosman/wav2vec2-large-xlsr-53-russian/resolve/2329100508896c6d9b157019803ab5601e6f3406/"
ASSETS = {
    "config.json": "9f02bcac826a79be1bc20cff20fb2ed830f3538ec282c65050f9195d61499deb",
    "preprocessor_config.json": "ca5999a45e98bb76ea87a461ba28a23ad32a5bb9f733b8e0f6546ff38b6c612d",
    "pytorch_model.bin": "d1cdb1a7921de7d363f967a9b0101a713602e109dba62b6f3f9ae2e0b2df0c1c",
    "special_tokens_map.json": "bb7068de1150661a10b55f9e4b12a0e77af8bf91f5e45e1b58afaf1d0e17f675",
    "vocab.json": "3def5e6b6c6fcbe9a674e58b8f7f9e608742414db0188ec50bb3ac565612f0d7",
}
PUNKT = "https://raw.githubusercontent.com/nltk/nltk_data/gh-pages/packages/tokenizers/punkt_tab.zip"
PUNKT_HASH = "e57f64187974277726a3417ca6f181ec5403676c717672eef6a748a7b20e0106"


def install(cache):
    if sys.version_info[:2] != (3, 11) or sys.platform != "darwin":
        raise SystemExit("Use Python 3.11 on Apple Silicon.")
    BASE.mkdir(parents=True, mode=0o700, exist_ok=True)
    target = BASE / "whisperx-ru-v1"
    if target.exists():
        raise SystemExit("A runtime already exists. Move it aside before reinstallation.")
    if shutil.disk_usage(BASE).free < 3_500_000_000:
        raise SystemExit("Keep 3.5 GB free for installation.")

    def fetch(relative, url, digest):
        dest = root / relative
        dest.parent.mkdir(parents=True, exist_ok=True)
        if cache:
            subprocess.run(["cp", "-c", cache / relative, dest], check=True)
        else:
            subprocess.run(["curl", "-fsSL", "--retry", "2", url, "-o", dest], check=True)
        with dest.open("rb") as f:
            if hashlib.file_digest(f, "sha256").hexdigest() != digest:
                raise ValueError(f"Checksum mismatch: {dest.name}")
        return dest

    with tempfile.TemporaryDirectory(dir=BASE) as folder:
        root = Path(folder) / "runtime"
        root.mkdir(mode=0o700)
        for name, digest in ASSETS.items():
            fetch("russian/" + name, MODEL + name, digest)
        tokenizer = fetch("nltk/tokenizers/punkt_tab.zip", PUNKT, PUNKT_HASH)
        with zipfile.ZipFile(tokenizer) as z:
            for name in z.namelist():
                if name.startswith("punkt_tab/russian/"):
                    z.extract(name, tokenizer.parent)
        tokenizer.unlink()
        # Only the alignment module. No Python diarizer, CTranslate2 or extra recognizer.
        subprocess.run([sys.executable, "-m", "venv", "--without-pip", root/"py"], check=True)
        python = root / "py/bin/python"
        subprocess.run([sys.executable, "-m", "pip", "--python", python, "install",
                        "--disable-pip-version-check", "--no-cache-dir", "--only-binary=:all:",
                        "--no-deps", "-r", Path(__file__).with_name("requirements.txt")], check=True)
        check = subprocess.run([python, "-I", "-B", Path(__file__).with_name("align.py")],
                               env={"HOME":str(root), "PATH":"/usr/bin:/bin"}, input=b"",
                               stdout=subprocess.PIPE, timeout=180, check=True)
        if check.stdout.strip() != b"[]":
            raise ValueError("Invalid aligner response")
        (root / "revision").write_text("whisperx-3.8.6-ru-v1")
        root.rename(target)
    print("WhisperX ready", target)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--asset-cache", type=Path)
    install(parser.parse_args().asset_cache)
