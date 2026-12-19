"""Measure timing on synthetic data. Shared features isolate pyannote.audio clustering."""
import json
import os
from pathlib import Path
os.environ.update(PYANNOTE_METRICS_ENABLED="0", HF_HUB_OFFLINE="1", HF_HUB_DISABLE_TELEMETRY="1")
import numpy as np
from pyannote.core import Annotation, Segment, SlidingWindow, SlidingWindowFeature, Timeline
from pyannote.audio.pipelines.clustering import AgglomerativeClustering
from pyannote.audio.pipelines.speaker_diarization import SpeakerDiarization
from pyannote.metrics.diarization import DiarizationErrorRate

def read(name):
    return json.loads((Path("out/voicelab/fixture") / (name + ".json")).read_text())

def annotation(lines):
    out = Annotation(uri="synthetic")
    for a,b,who in lines:
        out[Segment(a,b),str(who)] = str(who)
    return out

def reference(features):
    segments = features["segmentation"]
    w = np.array(segments["speakerWeights"], dtype=np.float32)
    offsets = segments["chunkOffsets"]
    hop = offsets[1] - offsets[0]
    duration = segments["frameDuration"]
    steps = SlidingWindow(duration=10, step=hop)
    frames = SlidingWindow(duration=duration, step=duration)
    masks = SlidingWindowFeature((w > 0.5).astype(np.float32), steps)
    emb = np.full((w.shape[0], w.shape[2], 256), np.nan, dtype=np.float32)
    for row in features["timedEmbeddings"]:
        emb[row["chunkIndex"],row["speakerIndex"]] = row["embedding256"]
    cluster = AgglomerativeClustering(metric="cosine", constrained_assignment=True)
    cluster.instantiate(dict(method="centroid", threshold=0.7, min_cluster_size=3))
    hard, _, _ = cluster(embeddings=emb, segmentations=masks)
    hard[np.sum(masks.data, axis=1)==0] = -2
    count = SpeakerDiarization.speaker_count(masks, frames, warm_up=(0,0))
    discrete = SpeakerDiarization.reconstruct(SpeakerDiarization, masks, hard, count)
    return SpeakerDiarization.to_annotation(discrete, min_duration_on=0.0, min_duration_off=0.0)

truth = annotation(read("truth"))
scope = Timeline([Segment(0,read("truth")[-1][1]+0.25)])
for name in ("legacy", "speakerkit", "fluid", "pyannote-ahc"):
    pred = reference(read("features")) if name == "pyannote-ahc" else annotation(read(name))
    metric = DiarizationErrorRate(collar=0.25,skip_overlap=False)
    score = metric(truth,pred,uem=scope,detailed=True)
    print(name, "speakers", len(pred.labels()), {k:round(float(v),4) for k,v in score.items()})
