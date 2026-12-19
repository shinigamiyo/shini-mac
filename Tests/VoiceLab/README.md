# Offline speaker comparison on Apple Silicon

Build the voice runtime with `make voice-runtime`. Install both packs via Shini.
Use Python 3.11 in a virtual environment with pyannote.audio 4.2.0 and
pyannote.metrics 4.3.0. Run `PYTHON=/path/to/venv/bin/python bash Tests/VoiceLab/run.sh`.

This generates 12 English turns with two built-in macOS voices and three
one-second interruptions. Truth is the manually scheduled span of each phrase
after trimming its leading and trailing quiet samples. The metric includes
overlap and excludes a 250 ms collar around reference boundaries. The test
includes pauses inside phrases. No human recordings or names are inputs.

The Python reference uses pyannote.audio agglomerative clustering, speaker
counting and reconstruction on the same features extracted by FluidAudio. It
does not fetch or benchmark the gated end-to-end Python pipeline. This isolates
postprocessing from acoustics. The comparison measures this fixture alone.

The harness splits the spoken fixture at a pause. It creates in-memory profiles
from the first six turns, matches them against six new utterances, then checks
a single speaker separately. It never writes to the login keychain.

With the [optional local aligner](../../Packaging/Alignment/README.md) and
the macOS Milena voice installed, run
`python3.11 Tests/VoiceLab/russian.py "$HOME/Applications/Shini.app"`.
This checks the signed bundle's actual alignment worker against six synthetic
sentences. It does not evaluate recognition or exact word boundaries.
