"""Generate two known speakers with pauses and interruptions using macOS voices."""
import json
import subprocess
import tempfile
import wave
from pathlib import Path
import numpy as np

lines = [
    "I can send the project outline before the end of our call today.",
    "Please add the new timeline and check the budget with the team.",
    "The first draft was ready on Friday. We should discuss it here.",
    "Before I forget, I still need the latest notes from the client.",
    "Let's set a date for our next design review, maybe Thursday.",
    "My flight arrives at noon so we can have the review after lunch.",
    "Good, I will invite you and the other people this afternoon.",
    "Do you want me to bring a printed copy of the financial report?",
    "A link to the document is enough. We can use the comments.",
    "Thanks for your time today. I will follow up with the group.",
    "Please send the invitation to the engineering team as well.",
    "All right. I have put the next meeting in the calendar.",
]

def prepare(root):
    root.mkdir(exist_ok=True, parents=True)
    truth, end, rate = [], 0, 16000
    output = np.zeros(120 * rate, np.float32)
    for i, line in enumerate(lines):
        speaker = ["Samantha", "Daniel"][i % 2]
        with tempfile.TemporaryDirectory(dir=root) as work:
            clip = Path(work) / f"{i}.aiff"
            subprocess.run(["say", "-v", speaker, "-o", str(clip), line], check=True)
            wav = clip.with_suffix(".wav")
            subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@16000", "-c", "1", str(clip), str(wav)], check=True)
            with wave.open(str(wav)) as reader:
                samples = np.frombuffer(reader.readframes(reader.getnframes()), dtype="<i2").astype(np.float32)
        speech = np.where(np.abs(samples) > 0.02 * np.max(np.abs(samples)))[0]
        samples = samples[speech[0]:speech[-1]+1]
        start = end + (-16000 if i in (3, 5, 9) else 4000)
        end = start + len(samples)
        output[start:end] += 0.44 * samples / np.max(np.abs(samples))
        truth.append([start/rate, end/rate, speaker])
    output[:end+4000].tofile(root/"audio.f32")
    (root/"truth.json").write_text(json.dumps(truth))
if __name__ == "__main__":
    prepare(Path("out/voicelab/fixture"))
