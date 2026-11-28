"""Checks which Live setup shapes the Gemini key accepts, printing server answers but never the key."""
import asyncio
import json
import os

import websockets

KEY = os.environ["GEMINI_API_KEY"]
BASE = "generativelanguage.googleapis.com"
MODEL = "models/gemini-3.5-live-translate-preview"
TC = {"targetLanguageCode": "vi"}

VARIANTS = {
    "generationConfig.translationConfig": {"generationConfig": {"responseModalities": ["AUDIO"], "translationConfig": TC}},
    "generationConfig.speechConfig.languageCode": {"generationConfig": {"responseModalities": ["AUDIO"], "speechConfig": {"languageCode": "vi"}}},
    "speechConfig.translationConfig": {"generationConfig": {"responseModalities": ["AUDIO"], "speechConfig": {"translationConfig": TC}}},
    "outputAudioTranscription.languageCode": {"generationConfig": {"responseModalities": ["AUDIO"]}, "outputAudioTranscription": {"languageCode": "vi"}},
    "realtimeInputConfig.translationConfig": {"generationConfig": {"responseModalities": ["AUDIO"]}, "realtimeInputConfig": {"translationConfig": TC}},
    "translation": {"generationConfig": {"responseModalities": ["AUDIO"]}, "translation": TC},
    "liveTranslationConfig": {"generationConfig": {"responseModalities": ["AUDIO"]}, "liveTranslationConfig": TC},
    "speechTranslationConfig": {"generationConfig": {"responseModalities": ["AUDIO"]}, "speechTranslationConfig": TC},
    "translateConfig": {"generationConfig": {"responseModalities": ["AUDIO"]}, "translateConfig": TC},
}


async def run(label, extra, text=None):
    """Opens one session with [extra] in setup; optionally sends [text] and prints the replies."""
    url = f"wss://{BASE}/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent?key={KEY}"
    setup = {"model": MODEL, "inputAudioTranscription": {}, "outputAudioTranscription": {}, **extra}
    try:
        async with websockets.connect(url, open_timeout=20, max_size=None) as ws:
            await ws.send(json.dumps({"setup": setup}))
            first = await asyncio.wait_for(ws.recv(), 20)
            first = first.decode() if isinstance(first, bytes) else first
            print(label, "->", first.replace("\n", " ")[:200])
            if text is None:
                return
            await ws.send(json.dumps({"realtimeInput": {"text": text}}))
            seen = []
            try:
                while True:
                    msg = await asyncio.wait_for(ws.recv(), 15)
                    msg = json.loads(msg)
                    sc = msg.get("serverContent", {})
                    for k in ("inputTranscription", "outputTranscription"):
                        if k in sc:
                            seen.append(f"{k}:{sc[k].get('text')}")
                    for p in sc.get("modelTurn", {}).get("parts", []):
                        if "text" in p:
                            seen.append("text:" + p["text"])
                    if sc.get("turnComplete"):
                        break
            except asyncio.TimeoutError:
                seen.append("(timeout)")
            print("   replies:", " | ".join(seen)[:600])
    except websockets.ConnectionClosed as e:
        print(label, "-> closed", e.code, str(e.reason)[:250])
    except Exception as e:
        print(label, "-> error", type(e).__name__, str(e).replace(KEY, "***")[:250])


async def main():
    """Runs the checks."""
    for label, extra in VARIANTS.items():
        await run(label, extra)
    await run("plain + text", {"generationConfig": {"responseModalities": ["AUDIO"]}}, "Hello, how are you today? The weather is nice.")
    await run("speech vi + text", VARIANTS["generationConfig.speechConfig.languageCode"], "Hello, how are you today? The weather is nice.")


asyncio.run(main())
