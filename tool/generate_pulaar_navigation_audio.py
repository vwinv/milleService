"""Génère le pack Pulaar (Fulah) via facebook/mms-tts-ful.

Les formulations doivent être validées par un locuteur natif avant publication.
Le modèle MMS-TTS Fulah est sous licence CC-BY-NC 4.0 (Meta).
"""

from __future__ import annotations

from pathlib import Path

import numpy as np
import scipy.io.wavfile as wavfile
import torch
from transformers import AutoTokenizer, VitsModel


# Phrases GPS en pulaar (Fuuta Tooro) — à faire relire par un locuteur natif.
PHRASES = {
    "soon_left": "Jooni, waylu nano.",
    "now_left": "Jooɗii, waylu nano.",
    "soon_right": "Jooni, waylu ñaamo.",
    "now_right": "Jooɗii, waylu ñaamo.",
    "soon_keepLeft": "Jooni, jokku nano.",
    "now_keepLeft": "Jooɗii, jokku nano.",
    "soon_keepRight": "Jooni, jokku ñaamo.",
    "now_keepRight": "Jooɗii, jokku ñaamo.",
    "soon_straight": "Jooni, yahu e yeeso.",
    "now_straight": "Jooɗii, yahu e yeeso.",
    "soon_roundabout": "Jooni, naat e tippudi ndi jokku laawol.",
    "now_roundabout": "Jooɗii, naat e tippudi ndi jokku laawol.",
    "soon_uTurn": "Jooni, artir caggal.",
    "now_uTurn": "Jooɗii, artir caggal.",
    "arrival": "A yettii e nokku maa.",
    "recalculated": "Laawol ngol artiraama.",
}

MODEL_ID = "facebook/mms-tts-ful"
TARGET_RATE = 24000  # aligné sur le pack Wolof


def _resample(waveform: np.ndarray, src_rate: int, dst_rate: int) -> np.ndarray:
    if src_rate == dst_rate:
        return waveform
    duration = waveform.shape[-1] / float(src_rate)
    dst_len = max(1, int(round(duration * dst_rate)))
    x_old = np.linspace(0.0, 1.0, num=waveform.shape[-1], endpoint=False)
    x_new = np.linspace(0.0, 1.0, num=dst_len, endpoint=False)
    return np.interp(x_new, x_old, waveform).astype(np.float32)


def synthesize(
    model: VitsModel,
    tokenizer: AutoTokenizer,
    text: str,
) -> tuple[int, np.ndarray]:
    inputs = tokenizer(text, return_tensors="pt")
    with torch.no_grad():
        output = model(**inputs).waveform
    waveform = output.squeeze().cpu().numpy().astype(np.float32)
    src_rate = int(model.config.sampling_rate)
    resampled = _resample(waveform, src_rate, TARGET_RATE)
    # PCM 16-bit mono
    pcm = np.clip(resampled, -1.0, 1.0)
    pcm_i16 = (pcm * 32767.0).astype(np.int16)
    return TARGET_RATE, pcm_i16


def main() -> None:
    root = Path(__file__).resolve().parents[1]
    output = root / "assets" / "audio" / "navigation" / "ff"
    output.mkdir(parents=True, exist_ok=True)

    print(f"Chargement {MODEL_ID}…")
    model = VitsModel.from_pretrained(MODEL_ID)
    tokenizer = AutoTokenizer.from_pretrained(MODEL_ID)
    model.eval()

    for name, text in PHRASES.items():
        target = output / f"{name}.wav"
        if target.exists():
            print(f"skip {target.name}")
            continue
        rate, pcm = synthesize(model, tokenizer, text)
        wavfile.write(str(target), rate, pcm)
        print(f"{target.name}: {text} ({pcm.shape[0] / rate:.1f}s)")


if __name__ == "__main__":
    main()
