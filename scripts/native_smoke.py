#!/usr/bin/env python3
"""Exercise actual bundled offline models through both native Metal-enabled C bridges."""
import ctypes
from pathlib import Path
import wave

ROOT = Path(__file__).resolve().parents[1]
MODELS = ROOT / "WisperNote/Resources/Models"

def load(name, prefix):
    lib = ctypes.CDLL(str(ROOT / f"Libraries/{name}.framework/{name}"))
    opener = getattr(lib, prefix+"_open")
    opener.argtypes = [ctypes.c_char_p]; opener.restype = ctypes.c_void_p
    getattr(lib, prefix+"_error").restype = ctypes.c_char_p
    getattr(lib, prefix+"_close").argtypes = [ctypes.c_void_p]
    return lib

speech = load("WNSpeech", "wn_speech")
speech.wn_speech_decode.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_float), ctypes.c_int32]
speech.wn_speech_decode.restype = ctypes.c_char_p
handle = speech.wn_speech_open(str(MODELS / "openthai-2.1-offline-q8_0.bin").encode())
assert handle, speech.wn_speech_error()
try:
    for filename in ("thai.wav", "english.wav"):
        with wave.open(str(ROOT / "Tests/Fixtures" / filename)) as audio:
            assert audio.getframerate() == 16000 and audio.getnchannels() == 1 and audio.getsampwidth() == 2
            raw = audio.readframes(audio.getnframes())
        pcm = (ctypes.c_int16 * (len(raw)//2)).from_buffer_copy(raw)
        samples = (ctypes.c_float * len(pcm))(*(x/32768 for x in pcm))
        result = speech.wn_speech_decode(handle, samples, len(samples))
        assert result, speech.wn_speech_error()
        text = result.decode().strip()
        if filename == "thai.wav": assert any("\u0e00" <= c <= "\u0e7f" for c in text), text
        else: assert "meeting" in text.lower() or "friday" in text.lower(), text
        print(filename, text, flush=True)
    speech.wn_speech_cancel()
    assert speech.wn_speech_decode(handle, samples, len(samples)) is None
finally: speech.wn_speech_close(handle)

translation = load("WNTranslation", "wn_translation")
translation.wn_translation_run.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int]
translation.wn_translation_run.restype = ctypes.c_char_p
handle = translation.wn_translation_open(str(MODELS / "ChindaMT-0.8B.Q4_K_M.gguf").encode())
assert handle, translation.wn_translation_error()
try:
    for source, english in [("วันนี้อากาศดีมาก", 1), ("The meeting is scheduled for Friday morning.", 0)]:
        result = translation.wn_translation_run(handle, source.encode(), english)
        assert result, translation.wn_translation_error()
        text = result.decode().strip()
        if english: assert "weather" in text.lower(), text
        else: assert "ประชุม" in text and "ศุกร์" in text, text
        print("Translation:", text, flush=True)
    translation.wn_translation_cancel()
    assert translation.wn_translation_run(handle, b"Hello", 0) is None
finally: translation.wn_translation_close(handle)
print("Real OpenThai Thai/English, ChindaMT both directions, and cancellation passed.")
