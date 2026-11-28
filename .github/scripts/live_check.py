"""Checks that GEMINI_API_KEY can open a Live session, printing model names and server answers but never the key."""
import asyncio
import json
import os
import urllib.request

import websockets

KEY = os.environ["GEMINI_API_KEY"]
BASE = "generativelanguage.googleapis.com"


def list_models():
    """Prints the models the key can use that support live sessions."""
    url = f"https://{BASE}/v1beta/models?pageSize=1000&key={KEY}"
    try:
        data = json.load(urllib.request.urlopen(url, timeout=30))
    except Exception as e:
        print("models.list failed:", str(e).replace(KEY, "***"))
        return
    for m in data.get("models", []):
        methods = m.get("supportedGenerationMethods", [])
        if "bidiGenerateContent" in methods or "live" in m["name"]:
            print("model:", m["name"], methods)


async def try_setup(version, model, translation):
    """Opens one session and prints the first answer or the close reason."""
    url = f"wss://{BASE}/ws/google.ai.generativelanguage.{version}.GenerativeService.BidiGenerateContent?key={KEY}"
    setup = {
        "model": f"models/{model}",
        "generationConfig": {"responseModalities": ["AUDIO"]},
        "inputAudioTranscription": {},
        "outputAudioTranscription": {},
    }
    if translation:
        setup["translationConfig"] = {"targetLanguageCode": "en", "echoTargetLanguage": False}
    label = f"{version} {model} translationConfig={translation}"
    try:
        async with websockets.connect(url, open_timeout=20) as ws:
            await ws.send(json.dumps({"setup": setup}))
            answer = await asyncio.wait_for(ws.recv(), 20)
            text = answer.decode() if isinstance(answer, bytes) else answer
            print(label, "->", text[:300])
    except websockets.ConnectionClosed as e:
        print(label, "-> closed", e.code, str(e.reason)[:300])
    except Exception as e:
        print(label, "-> error", type(e).__name__, str(e).replace(KEY, "***")[:300])


async def main():
    """Runs the checks."""
    list_models()
    models = os.environ.get("MODELS", "").split()
    for version in ("v1beta", "v1alpha"):
        for model in models:
            for translation in (True, False):
                await try_setup(version, model, translation)


asyncio.run(main())
