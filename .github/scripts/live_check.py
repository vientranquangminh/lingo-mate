"""Sends a spoken English sentence to Live Translate with GEMINI_API_KEY and prints the transcripts, never the key."""
import asyncio
import json
import os
import base64
import subprocess
import wave
import array

import websockets

KEY = os.environ["GEMINI_API_KEY"]
URL = f"wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent?key={KEY}"


def speech(voice="en-us", text="Good morning. Where is the nearest train station? I would like to buy a ticket to the city centre."):
    """Returns 16 kHz mono PCM16 of a sentence followed by silence."""
    subprocess.run(["espeak-ng", "-v", voice, "-w", "/tmp/s.wav", text], check=True)
    with wave.open("/tmp/s.wav") as w:
        rate = w.getframerate()
        src = array.array("h", w.readframes(w.getnframes()))
    out = array.array("h", (src[int(i * rate / 16000)] for i in range(int(len(src) * 16000 / rate))))
    return out.tobytes() + bytes(16000 * 2 * 3)


async def run(model, target, echo, voice="en-us", text=None):
    """Streams the speech in 100 ms chunks and prints what comes back."""
    setup = {
        "model": f"models/{model}",
        "generationConfig": {"responseModalities": ["AUDIO"], "translationConfig": {"targetLanguageCode": target, "echoTargetLanguage": echo}},
        "inputAudioTranscription": {},
        "outputAudioTranscription": {},
    }
    pcm = speech(voice, text) if text else speech(voice)
    async with websockets.connect(URL, max_size=None) as ws:
        await ws.send(json.dumps({"setup": setup}))
        print(model, target, "setup:", (await ws.recv())[:60])
        start = asyncio.get_event_loop().time()
        first_out = None
        inp, out, audio = [], [], 0
        events = []
        peaks = []

        async def reader():
            nonlocal first_out, audio
            async for msg in ws:
                sc = json.loads(msg).get("serverContent", {})
                if sc.get("turnComplete") or sc.get("generationComplete"):
                    events.append(f"{'turnComplete' if sc.get('turnComplete') else 'generationComplete'}@{asyncio.get_event_loop().time() - start:.1f}s")
                if "inputTranscription" in sc:
                    inp.append(sc["inputTranscription"].get("text", ""))
                if "outputTranscription" in sc:
                    out.append(sc["outputTranscription"].get("text", ""))
                    first_out = first_out or asyncio.get_event_loop().time() - start
                for p in sc.get("modelTurn", {}).get("parts", []):
                    if "inlineData" in p:
                        raw = base64.b64decode(p["inlineData"]["data"])
                        audio += len(raw)
                        samples = array.array("h", raw[: len(raw) // 2 * 2])
                        if samples:
                            peaks.append(max(abs(x) for x in samples))

        task = asyncio.create_task(reader())
        for i in range(0, len(pcm), 3200):
            await ws.send(json.dumps({"realtimeInput": {"audio": {"data": base64.b64encode(pcm[i:i + 3200]).decode(), "mimeType": "audio/pcm;rate=16000"}}}))
            await asyncio.sleep(0.1)
        await asyncio.sleep(10)
        task.cancel()
        print("  heard:", "".join(inp)[:300])
        print("  translated:", "".join(out)[:300])
        print(f"  first translation after {first_out}s of streaming, audio bytes {audio}")
        print("  events:", events)
        loud = sum(1 for p in peaks if p > 500)
        print(f"  audio chunks {len(peaks)}, loud {loud}, max peak {max(peaks) if peaks else 0}")


async def main():
    """Runs the checks."""
    m = "gemini-3.5-live-translate-preview"
    print("== English speech, two-way sessions ==")
    await asyncio.gather(run(m, "vi", False), run(m, "en", False))
    print("== English speech, vi only ==")
    await run(m, "vi", False)


asyncio.run(main())
