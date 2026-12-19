# Shini offline diarization

Shini builds the offline diarizer from [FluidAudio 0.18.7](https://github.com/FluidInference/FluidAudio/tree/a4a2679591e9c9c2fa73c417f60c5cdc1930bdfb).
The build selects a subset of source files and extracts the unmodified ASRError declaration.
See the included Apache-2.0, VBx and fastcluster license files.

[Core ML model pack](https://huggingface.co/FluidInference/speaker-diarization-coreml/tree/7eab74f3463c736418d0eb10296261ae581146c9)
is installed separately. Segmentation, FBank, Embedding, PldaRho and PLDA parameters
are modified Core ML conversions by Fluid Inference of pyannote Community-1, WeSpeaker
and BUT Speech@FIT assets, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
Shini does not modify these weights. The downloaded pack includes the original NOTICE and LICENSE.
## Citations

### Speaker segmentation

```bibtex
@inproceedings{Plaquet23,
  author={Alexis Plaquet and Hervé Bredin},
  title={{Powerset multi-class cross entropy loss for neural speaker diarization}},
  year=2023,
  booktitle={Proc. INTERSPEECH 2023},
}
```

### Speaker embedding

```bibtex
@inproceedings{Wang2023,
  title={Wespeaker: A research and production oriented speaker embedding learning toolkit},
  author={Wang, Hongji and Liang, Chengdong and Wang, Shuai and Chen, Zhengyang and Zhang, Binbin and Xiang, Xu and Deng, Yanlei and Qian, Yanmin},
  booktitle={ICASSP 2023, IEEE International Conference on Acoustics, Speech and Signal Processing (ICASSP)},
  pages={1--5},
  year={2023},
  organization={IEEE}
}
```

### Speaker clustering

```bibtex
@article{Landini2022,
  author={Landini, Federico and Profant, J{\'a}n and Diez, Mireia and Burget, Luk{\'a}{\v{s}}},
  title={{Bayesian HMM clustering of x-vector sequences (VBx) in speaker diarization: theory, implementation and analysis on standard tasks}},
  year={2022},
  journal={Computer Speech & Language},
}
```
