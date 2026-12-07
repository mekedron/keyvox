"""Builds the mel-frontend fixture for the Swift tests with GigaAM's own preprocessor.

The reference is the preprocessor of the loaded ai-sage/GigaAM-v4 (rnnt) checkpoint, so its
window and filterbank buffers are the checkpoint's, not a re-derivation.
"""
import sys, json
import numpy as np
import soundfile as sf
import torch, torchaudio
from transformers import AutoModel

REV = "9fe3ebf50c9e0cce5eed60d546938632238b6a96"
clip, out_path = sys.argv[1], sys.argv[2]

model = AutoModel.from_pretrained("ai-sage/GigaAM-v4", revision=REV, trust_remote_code=True).eval()
pre = model.model.preprocessor
ms = pre.featurizer[0]
fb_ckpt = ms.mel_scale.fb.detach().numpy()
win_ckpt = ms.spectrogram.window.detach().numpy()
fb_formula = torchaudio.functional.melscale_fbanks(161, 0.0, 8000.0, 64, 16000, None, "htk").numpy()
win_formula = torch.hann_window(320).numpy()
print("fb shape", fb_ckpt.shape, "fb diff vs formula", np.abs(fb_ckpt - fb_formula).max())
print("window diff vs periodic hann", np.abs(win_ckpt - win_formula).max())

audio, sr = sf.read(clip, dtype="int16")
assert sr == 16000
# 0.4 s of speech plus a stretch of digital silence, so the 1e-9 clamp is exercised too.
start = 16000
speech = audio[start:start + 6400].astype(np.int16)
samples = np.concatenate([speech, np.zeros(960, np.int16)])
wav = torch.from_numpy(samples.astype(np.float32) / 32768.0)[None]
with torch.inference_mode():
    feats, flen = pre(wav, torch.tensor([wav.shape[-1]]))
mel = feats[0].numpy()  # [64, frames]
print("frames", int(flen[0]), mel.shape, "min", mel.min(), "max", mel.max())

json.dump({
    "source": f"ai-sage/GigaAM-v4@{REV} preprocessor (torchaudio {torchaudio.__version__}, torch {torch.__version__})",
    "sampleRate": 16000,
    "int16Samples": samples.tolist(),
    "frameCount": int(flen[0]),
    "melBins": 64,
    "logMel": [[float(v) for v in row] for row in mel],
}, open(out_path, "w"))
