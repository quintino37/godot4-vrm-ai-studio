# 🎬 godot4-vrm-ai-studio

**Open-source 60 FPS 3D AI VTuber & Autonomous Broadcast Studio built on Godot 4.8 + Jolt Physics + VRM + Spatial Audio + Clean Subtitles + Python UDP AI Director.**

<p align="center">
  <img src="./docs/preview_studio_1080p.png" alt="Godot 4.8 AI VTuber Studio 1080p60" width="100%" />
</p>

> *Built in production at [MyBestia](https://mybestia.com) — [YouTube @fjqg](https://youtube.com/@fjqg) · [Ko-fi](https://ko-fi.com/mybestia)*

## Features / Características
- 🧱 **Jolt Physics + `NavigationAgent3D`**: solid collisions on walls & furniture (`CharacterBody3D`) so VRM avatars walk autonomously around the 3D studio without ever clipping through walls.
- 🎭 **VRM Acting + Lip-Sync + Emotion FX**: real-time viseme lip-sync (50 Hz formant analysis from audio), natural blinking, eye/head `LookAtModifier3D`, procedural gestures + walk cycle, and floating 3D emotion symbols.
- 🔊 **3D Spatial Audio + Sidechain Ducking**: `AudioStreamPlayer3D` attached to each avatar's head with automatic music ducking.
- 💬 **Clean Broadcast Subtitles**: bold bottom subtitles with automatic golden emphasis (`#F5C451`) and zero dark box.
- 📡 **UDP Real-Time AI Director (`director/director.py`)**: streams LLM dialogue, synthesizes emotional speech via [f5-spanish-emotion-tts](https://github.com/quintino37/f5-spanish-emotion-tts) (with Kokoro fallback), and controls camera cuts, movement, emotions, and the 3D wall screen over UDP (`127.0.0.1:9050`).

## Requirements
- **Godot 4.8** (Forward+ Vulkan) + [`V-Sekai/godot-vrm`](https://github.com/V-Sekai/godot-vrm) addon inside `plato/addons/`
- Your own `.vrm` avatars inside `plato/personajes/`
- Python 3.11+ (`requests`, `numpy`, `soundfile`, `pedalboard`) for `director/director.py`

## Headless GPU Render (Linux + gamescope)
```bash
SHOTS=/tmp/shots gamescope --backend headless -W 1920 -H 1080 -- godot --path ./plato
```

## License
MIT © [MyBestia](https://mybestia.com)
