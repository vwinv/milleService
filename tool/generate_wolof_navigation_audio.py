"""Génère le pack Wolof via le Space wolof-pocket-tts.

Les formulations doivent être validées par un locuteur natif avant publication.
Le modèle est soumis à CC-BY-SA-4.0 et aux conditions indiquées sur sa carte.
"""

from pathlib import Path
import json
import time
from urllib.request import Request, urlopen


PHRASES = {
    "soon_left": "Léegi-léegi, jaddal ci càmmooñ.",
    "now_left": "Léegi, jaddal ci càmmooñ.",
    "soon_right": "Léegi-léegi, jaddal ci ndeyjoor.",
    "now_right": "Léegi, jaddal ci ndeyjoor.",
    "soon_keepLeft": "Léegi-léegi, toppal càmmooñ.",
    "now_keepLeft": "Léegi, toppal càmmooñ.",
    "soon_keepRight": "Léegi-léegi, toppal ndeyjoor.",
    "now_keepRight": "Léegi, toppal ndeyjoor.",
    "soon_straight": "Léegi-léegi, demal jub.",
    "now_straight": "Léegi, demal jub.",
    "soon_roundabout": (
        "Léegi-léegi, dugal ci rond-point bi te topp yoon wi."
    ),
    "now_roundabout": "Léegi, dugal ci rond-point bi te topp yoon wi.",
    "soon_uTurn": "Léegi-léegi, dellul gannaaw.",
    "now_uTurn": "Léegi, dellul gannaaw.",
    "arrival": "Yegg nga sa bérab.",
    "recalculated": "Yoon wi dañu ko defaraat.",
}

SPACE = "https://abdazizsall-wolof-pocket-tts-demo.hf.space"
VOICE = "Voice 1 (galsenai, female)"


def synthesize(text: str) -> bytes:
    request = Request(
        f"{SPACE}/gradio_api/call/synthesize",
        data=json.dumps({"data": [text, VOICE]}).encode(),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urlopen(request, timeout=30) as response:
        event_id = json.load(response)["event_id"]

    with urlopen(
        f"{SPACE}/gradio_api/call/synthesize/{event_id}", timeout=120
    ) as response:
        events = response.read().decode()
    complete = next(
        line.removeprefix("data: ")
        for line in events.splitlines()
        if line.startswith("data: ")
    )
    audio_url = json.loads(complete)[0]["url"]
    with urlopen(audio_url, timeout=60) as response:
        return response.read()


def main() -> None:
    root = Path(__file__).resolve().parents[1]
    output = root / "assets" / "audio" / "navigation" / "wo"
    output.mkdir(parents=True, exist_ok=True)

    for name, text in PHRASES.items():
        target = output / f"{name}.wav"
        if target.exists():
            continue
        target.write_bytes(synthesize(text))
        print(f"{target}: {text}")
        time.sleep(0.5)


if __name__ == "__main__":
    main()
