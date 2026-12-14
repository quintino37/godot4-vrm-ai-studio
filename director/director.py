#!/usr/bin/env python3
"""Director de diálogo en streaming (fase 0, plan v2).

chat/espontáneo → LLM (llama.cpp, streaming) → cada réplica JSONL cerrada → TTS Kokoro GPU → cadena de audio (pedalboard)
→ visemas sacados del audio → evento UDP a Godot (que la reproduce y avisa de cuándo empieza a sonar) → latencia medida.

Puertos: HTTP 127.0.0.1:8811 (POST /chat {"user","text"}), UDP → Godot 9050, UDP ← Godot 9051.
"""
import json, os, queue, re, socket, threading, time, uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import numpy as np
import requests
import soundfile as sf
from pedalboard import Compressor, Distortion, Gain, HighpassFilter, HighShelfFilter, Limiter, PeakFilter, PitchShift, Pedalboard, Reverb

LLM = os.environ.get("LLM_URL", "http://127.0.0.1:8810/v1/chat/completions")
TTS_F5 = os.environ.get("TTS_F5_URL", "http://127.0.0.1:8798/tts")
TTS_KOKORO = os.environ.get("TTS_URL", "http://127.0.0.1:8796/crear")
USAR_F5 = os.environ.get("USAR_F5", "1") == "1"
EMO_F5 = {"alegre": "happy", "burla": "sarcastic", "sorpresa": "excited", "enfado": "angry", "pena": "sad", "calma": "neutral"}
GODOT = ("127.0.0.1", 9050)
AUDIO_DIR = Path(os.environ.get("AUDIO_DIR", "/dev/shm/cine_voces")); AUDIO_DIR.mkdir(parents=True, exist_ok=True)
LOG = Path(os.environ.get("LAT_LOG", str(Path(__file__).with_name("latencias.jsonl"))))
GUION = Path(os.environ.get("GUION_LOG", str(Path(__file__).with_name("guion_sesion.jsonl"))))
ESPONTANEO = os.environ.get("ESPONTANEO", "1") == "1"

GRAMATICA = r'''root ::= linea linea linea linea? linea? linea?
linea ::= "{\"q\":\"" quien "\",\"t\":\"" texto "\",\"emo\":\"" emo "\",\"mira\":\"" mira "\",\"corta\":" corta "}\n"
quien ::= "vega" | "evil"
texto ::= [^"\\\n]{2,110}
emo ::= "alegre" | "burla" | "sorpresa" | "enfado" | "pena" | "calma"
mira ::= "otra" | "camara"
corta ::= "0" | "0.5" | "0.6" | "0.7"
'''

SISTEMA = """Eres el guionista EN DIRECTO de un show de dos VTubers anime que hablan entre ellas y con el chat.
VEGA: alegre, curiosa, rápida, cariñosa, un poco nerd. EVIL: su gemela traviesa, sarcástica, picante pero con buen fondo.
Son de MyBestia, el estudio de Francis. Hablan en español de España, frases MUY cortas y naturales, como una charla real.
FORMATO OBLIGATORIO: solo líneas JSON, una por réplica, sin texto fuera, sin ```:
{"q":"vega","t":"¡Hola, Paco! Esta noche toca misión secreta.","emo":"alegre","mira":"camara","corta":0}
{"q":"evil","t":"Secreta hasta que tú la cuentes, bocazas.","emo":"burla","mira":"otra","corta":0.6}
{"q":"vega","t":"¡Oye!","emo":"sorpresa","mira":"otra","corta":0}
(Ese es solo un EJEMPLO del formato: escribe diálogo NUEVO. "q" es "vega" o "evil"; "emo" uno de: alegre, burla, sorpresa, enfado, pena, calma; "mira": "otra" o "camara".)
Reglas:
- 3 a 6 réplicas por turno, alternando sobre todo, máximo 14 palabras cada una.
- 1 de cada 4 réplicas es una reacción rápida de 1-4 palabras («¿Qué?», «¡Ja!», «Ni de broma»).
- "corta": 0.5-0.8 SOLO cuando la siguiente réplica interrumpe a esta (máximo 1 por turno); si no, 0.
- Si hay un mensaje del chat: la PRIMERA réplica lo contesta ya, nombrando a quien lo escribe, y "mira":"camara".
- Nada de emojis, nada de acotaciones, nada de inventar que hay más personajes."""

historial: list[dict] = []
cola_triggers: "queue.Queue[dict]" = queue.Queue()
cola_tts: "queue.Queue[dict]" = queue.Queue()
lat: dict[str, dict] = {}          # id de réplica → tiempos
ocupada = threading.Event()        # Godot está hablando o hay réplicas pendientes
ultimo_fin = [time.time()]
udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)

CADENA = {
    "vega": Pedalboard([HighpassFilter(85), PeakFilter(3500, 2.5, 1.0), HighShelfFilter(9000, -2.0), Compressor(-20, 3.0, 4, 80),
                        Reverb(room_size=0.12, wet_level=0.07, dry_level=0.95), Gain(2.0), Limiter(-1.0)]),
    "evil": Pedalboard([HighpassFilter(80), PitchShift(-1.6), PeakFilter(2800, 2.0, 1.0), Distortion(4.0), Compressor(-20, 3.5, 4, 80),
                        Reverb(room_size=0.14, wet_level=0.08, dry_level=0.95), Gain(1.5), Limiter(-1.0)]),
}
VELOCIDAD = {"vega": 1.06, "evil": 1.0}


def visemas(a: np.ndarray, sr: int, fps: int = 50) -> list[list[float]]:
    """A/I/U/E/O cada 20 ms a partir del audio real: apertura = energía; vocal = reparto de energía por bandas de formantes."""
    hop = sr // fps; win = hop * 2; out = []
    w = np.hanning(win); f = np.fft.rfftfreq(win, 1 / sr)
    bandas = [(250, 700), (700, 1200), (1200, 2000), (2000, 3200)]
    idx = [(f >= lo) & (f < hi) for lo, hi in bandas]
    rms_ref = max(1e-4, float(np.percentile(np.abs(a), 99)) * 0.5)
    for i in range(0, max(1, len(a) - win), hop):
        x = a[i:i + win] * w
        rms = float(np.sqrt(np.mean(x ** 2)))
        ab = min(1.0, (rms / rms_ref) ** 0.7)
        if ab < 0.06:
            out.append([0, 0, 0, 0, 0]); continue
        s = np.abs(np.fft.rfft(x)) ** 2
        b1, b2, b3, b4 = (float(s[m].sum()) + 1e-9 for m in idx)
        t = b1 + b2 + b3 + b4
        b1, b2, b3, b4 = b1 / t, b2 / t, b3 / t, b4 / t
        aa = b2 * 1.6; oh = b1 * (1 - b3) * 1.1; ou = b1 * max(0.0, 0.35 - b3 - b4) * 2.0; ee = b3 * 1.3; ih = b4 * 1.5
        v = np.array([aa, ih, ou, ee, oh]); v = v / max(1e-6, v.sum()) * ab
        out.append([round(float(x), 3) for x in v])
    return out


def sintetizar(linea: dict) -> dict:
    q = linea["q"]
    emo_f5 = EMO_F5.get(linea.get("emo", "calma"), "neutral")
    a = None
    sr = 24000
    if USAR_F5:
        try:
            r = requests.post(
                TTS_F5,
                json={"texto": linea["t"], "voz": q, "emocion": emo_f5},
                timeout=25,
            )
            if r.ok and len(r.content) > 1000:
                import io as _io
                a, sr = sf.read(_io.BytesIO(r.content), dtype="float32")
                if a.ndim > 1:
                    a = a.mean(axis=1)
        except Exception as e:
            print(f"[tts] F5-Spanish fallback a Kokoro ({e})", flush=True)
    if a is None:
        r = requests.post(TTS_KOKORO, json={"texto": linea["t"], "voz": "ef_dora", "speed": VELOCIDAD.get(q, 1.0)}, timeout=20)
        sr = int(r.headers.get("X-SR", "24000"))
        a = np.frombuffer(r.content, dtype=np.float32).copy()
        a = CADENA[q](a.reshape(1, -1), sr)[0]
    a = np.concatenate([np.zeros(int(sr * 0.03), np.float32), a, np.zeros(int(sr * 0.08), np.float32)])
    ruta = AUDIO_DIR / f"{linea['id']}.wav"
    sf.write(ruta, a, sr, subtype="PCM_16")
    return {"wav": str(ruta), "dur": round(len(a) / sr, 3), "vis": visemas(a, sr)}


GEN = [0]   # turno vigente: el chat lo sube y todo lo anterior se descarta


def trabajador_tts():
    while True:
        linea = cola_tts.get()
        try:
            if linea.get("gen", GEN[0]) != GEN[0]: continue   # réplica de un turno ya cortado por el chat
            t = time.time(); extra = sintetizar(linea)
            if linea.get("gen", GEN[0]) != GEN[0]: continue   # 13-12: se sintetizaba vieja y sonaba ANTES de la respuesta al chat (+3 s)
            lat.setdefault(linea["id"], {})["tts"] = time.time() - t
            ev = {"tipo": "linea", **{k: linea[k] for k in ("id", "q", "t", "emo", "mira", "corta")}, **extra}
            udp.sendto(json.dumps(ev).encode(), GODOT)
            lat[linea["id"]]["enviada"] = time.time()
            with GUION.open("a") as g:
                g.write(json.dumps({**ev, "ts": time.time()}) + "\n")
        except Exception as e:
            print("[tts] fallo", type(e).__name__, e, flush=True)


def turno(trig: dict):
    t0 = trig["t0"]
    if trig.get("chat"):
        user_msg = (f'NUEVO MENSAJE DEL CHAT. Usuario: {trig["user"]}. Dice: «{trig["text"]}».\n'
                    f'La primera réplica CONTESTA a eso empezando por «{trig["user"]}», mirando a cámara. Luego reaccionan entre ellas.')
    else:
        user_msg = "Seguid la charla entre vosotras (tema libre, con chispa; si se agota, cambiad de tema)."
    msgs = [{"role": "system", "content": SISTEMA}] + historial[-24:] + [{"role": "user", "content": user_msg}]
    r = requests.post(LLM, json={"messages": msgs, "stream": True, "temperature": 0.9, "top_p": 0.95, "max_tokens": 420, "cache_prompt": True, "grammar": GRAMATICA},
                      stream=True, timeout=60)
    buf = ""; primera_tok = None; n = 0; texto_turno = []; cortas = 0
    if trig.get("chat"):
        # el chat manda: fuera lo que estaba en cola (lo que ya suena acaba su frase) y Godot vacía su cola
        while not cola_tts.empty():
            try: cola_tts.get_nowait()
            except queue.Empty: break
        GEN[0] += 1
        udp.sendto(json.dumps({"tipo": "vaciar"}).encode(), GODOT)
    for raw in r.iter_lines():
        if any(x.get("chat") for x in list(cola_triggers.queue)):
            r.close(); break          # llega un mensaje del chat: se corta lo que se esté generando (13-12: antes solo el espontáneo → 3-10 s de espera)
        if not raw or not raw.startswith(b"data: "): continue
        if raw == b"data: [DONE]": break
        d = json.loads(raw[6:])
        tok = d["choices"][0]["delta"].get("content") or ""
        if tok and primera_tok is None: primera_tok = time.time()
        buf += tok
        while "\n" in buf or (buf.rstrip().endswith("}") and buf.count("{") == buf.count("}") and buf.strip()):
            if "\n" in buf: linea_txt, buf = buf.split("\n", 1)
            else: linea_txt, buf = buf, ""
            m = re.search(r"\{.*\}", linea_txt)
            if not m: continue
            try: j = json.loads(m.group(0))
            except Exception: continue
            if j.get("q") not in ("vega", "evil") or not str(j.get("t", "")).strip(): continue
            linea = {"id": uuid.uuid4().hex[:10], "q": j["q"], "t": str(j["t"])[:160], "emo": j.get("emo", "calma"),
                     "mira": j.get("mira", "otra"), "corta": float(j.get("corta") or 0)}
            lat[linea["id"]] = {"t0": t0, "tok1": primera_tok, "cerrada": time.time(), "n": n, "chat": bool(trig.get("chat")), "trig": trig.get("tid")}
            # el 4B pone «corta» en casi todas: máximo 1 por turno y nunca en la respuesta al chat
            if linea["corta"] and (cortas or n == 0 or (trig.get("chat") and n == 0)): linea["corta"] = 0.0
            if linea["corta"]: cortas += 1
            if trig.get("chat") and n == 0: linea["mira"] = "camara"
            linea["gen"] = GEN[0]
            n += 1; ocupada.set(); cola_tts.put(linea); texto_turno.append(json.dumps(j, ensure_ascii=False))
    historial.append({"role": "user", "content": user_msg})
    historial.append({"role": "assistant", "content": "\n".join(texto_turno)})
    del historial[:-24]


def bucle_llm():
    while True:
        try:
            trig = cola_triggers.get(timeout=0.3)
        except queue.Empty:
            # espontáneo: si nadie escribe y Godot lleva 1 s callado, siguen hablando
            if ESPONTANEO and not ocupada.is_set() and cola_tts.empty() and time.time() - ultimo_fin[0] > 1.0:
                trig = {"t0": time.time(), "chat": False}
            else:
                continue
        try:
            turno(trig)
        except Exception as e:
            print("[llm] fallo", type(e).__name__, e, flush=True); time.sleep(1)


def escucha_godot():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(("127.0.0.1", 9051))
    while True:
        d = json.loads(s.recvfrom(65536)[0])
        if d.get("tipo") == "suena":
            L = lat.get(d["id"])
            if L and "suena" not in L:
                L["suena"] = time.time()
                reg = {"id": d["id"], "chat": L["chat"], "n": L["n"],
                       "llm_1er_token": round((L["tok1"] or L["cerrada"]) - L["t0"], 3), "replica_cerrada": round(L["cerrada"] - L["t0"], 3),
                       "tts": round(L.get("tts", 0), 3), "voz_desde_t0": round(L["suena"] - L["t0"], 3)}
                with LOG.open("a") as g: g.write(json.dumps(reg) + "\n")
                print("[lat]", reg, flush=True)
        elif d.get("tipo") == "callada":
            ultimo_fin[0] = time.time()
            if cola_tts.empty(): ocupada.clear()


class H(BaseHTTPRequestHandler):
    def do_POST(self):
        if self.path != "/chat": return self.send_error(404)
        d = json.loads(self.rfile.read(int(self.headers.get("content-length", 0))) or b"{}")
        tid = uuid.uuid4().hex[:8]
        cola_triggers.put({"t0": time.time(), "chat": True, "user": str(d.get("user", "alguien"))[:40], "text": str(d.get("text", ""))[:300], "tid": tid})
        b = json.dumps({"ok": True, "tid": tid}).encode()
        self.send_response(200); self.send_header("content-length", str(len(b))); self.end_headers(); self.wfile.write(b)

    def log_message(self, *a): pass


if __name__ == "__main__":
    threading.Thread(target=trabajador_tts, daemon=True).start()
    threading.Thread(target=escucha_godot, daemon=True).start()
    threading.Thread(target=bucle_llm, daemon=True).start()
    print("[director] listo · LLM", LLM, flush=True)
    ThreadingHTTPServer(("127.0.0.1", 8811), H).serve_forever()
