# Optional Russian word timing

The signed notebook build includes a small worker. The Python environment and
acoustic model are separate from the application. Neither is needed for
Parakeet. Setup requires Python 3.11 for Apple Silicon and about 3.5 GB free
during installation. The installed pack uses about 2.1 GiB.

Run `python3.11 Packaging/Alignment/install.py` from the repository root.
It installs only the alignment dependencies in a dedicated environment
and verifies the pinned Russian model assets and tokenizer before activation.
The importer needs the model's five files, without the separate language model.

Shini offers this pass in the voice confirmation sheet for untimed Russian
Whisper rows. Existing timecodes and manual edits take priority. WhisperX
returns word boundaries only. Shini joins the validated words with the
chosen local diarizer on the meeting clock. A failed worker aborts analysis
before any edit. Remove the optional pack by moving
`~/Library/Application Support/Shini/Alignment/whisperx-ru-v1` to the Trash
with Shini closed. No transcript or audio is stored in this folder.

- [WhisperX](https://github.com/m-bain/whisperX) alignment module.
- [Russian Wav2Vec2 by Jonatas Grosman](https://huggingface.co/jonatasgrosman/wav2vec2-large-xlsr-53-russian/tree/2329100508896c6d9b157019803ab5601e6f3406).
- [Punkt language data](https://github.com/nltk/nltk_data).
