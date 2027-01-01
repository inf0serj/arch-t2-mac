#!/usr/bin/env python3
"""Prepare the speaker profile for PipeWire, or test it without a sound. Used by sound.sh.

speakers.py config DIR   print the PipeWire settings
speakers.py mic DIR      print the PipeWire settings for the built-in microphone
speakers.py check DIR    play test signals into a virtual device and measure the six channels
"""
import array
import json
import math
import os
import random
import subprocess
import sys
import tempfile
import time
import wave

RATE = 48000
WOOFERS, TWEETERS = (0, 1, 3, 4), (2, 5)
PROBE = "arch-t2-mac-probe"
# If the probe dies, a test stream must end. Otherwise it moves to the real speakers.
STAY = "node.dont-fallback=true node.dont-reconnect=true"


def load(folder):
    with open(os.path.join(folder, "graph.json")) as f:
        text = f.read()
    return json.loads(text.replace("/usr/share/kait2en/audio-dsp/16_1/", folder.rstrip("/") + "/"))


def module(graph):
    # nofail: if a plugin is ever missing, sound goes on without the processing.
    return {"context.modules": [
        {"name": "libpipewire-module-filter-chain", "flags": ["nofail"], "args": graph}]}


def raw_speakers():
    """The six-channel output of the built-in card. Its name depends on the order of sound cards."""
    for item in json.loads(run("pw-dump")):
        props = (item.get("info") or {}).get("props") or {}
        if props.get("alsa.card_name") == "Apple T2 Audio" and props.get("api.alsa.split.parent"):
            return props["node.name"]
    sys.exit("The built-in speakers were not found. Unplug headphones and try again.")


def raw_mic():
    for item in json.loads(run("pw-dump")):
        props = (item.get("info") or {}).get("props") or {}
        if (props.get("alsa.card_name") == "Apple T2 Audio"
                and props.get("device.profile.name") == "HiFi: Mic: source"):
            return props["node.name"]
    sys.exit("The built-in microphone was not found. Unplug the headset and try again.")


def config(folder):
    graph = load(folder)
    graph["node.description"] = "MacBook Pro Speakers"
    # 25% on the volume slider until sound.sh sets it. The profile starts at 0.75.
    graph["capture.props"]["state.default-volume"] = 0.25 ** 3
    # Never fall back to another output.
    # It goes away while headphones are plugged in. linger: wait for it instead of being removed.
    graph["playback.props"].update({"target.object": raw_speakers(), "node.dont-move": True,
                                    "node.linger": True})
    print(json.dumps(module(graph), indent=1))


def mic(folder):
    with open(os.path.join(folder, "mic.json")) as f:
        graph = json.load(f)
    graph["node.description"] = "MacBook Pro Microphone"
    # The built-in microphone goes away while the headset one is on. Wait, never take another one.
    graph["capture.props"].update({"target.object": raw_mic(), "node.dont-fallback": True,
                                   "node.linger": True})
    graph["playback.props"].update({"node.description": "MacBook Pro Microphone",
                                    "priority.session": 1800})
    print(json.dumps(module(graph), indent=1))


def write_signal(path, sample):
    with wave.open(path, "wb") as f:
        f.setparams((2, 2, RATE, 0, "NONE", ""))
        data = array.array("h")
        for i in range(RATE * 4):
            v = int(max(-1, min(1, sample(i / RATE))) * 32767)
            data.extend((v, v))
        f.writeframes(data.tobytes())


def db(x):
    return 20 * math.log10(max(x, 1e-6))


def measure(path):
    """Level of each channel after the first second, while the plugins settle, and its peak overall."""
    with wave.open(path) as f:
        n = f.getnchannels()
        data = array.array("i", f.readframes(f.getnframes()))
    out = []
    for c in range(n):
        ch = data[c::n]
        body = ch[RATE:]
        out.append((db(math.sqrt(sum((x / 2**31) ** 2 for x in body) / max(1, len(body)))),
                    max((abs(x) / 2**31 for x in ch), default=0)))
    return out


def run(*cmd):
    return subprocess.run(cmd, check=True, capture_output=True, text=True).stdout.strip()


def check(folder):
    random.seed(1)
    tone = lambda hz, level: lambda t: level * math.sin(2 * math.pi * hz * t)
    signals = {
        "bass 80 Hz": tone(80, 0.5),
        "voice 500 Hz": tone(500, 0.5),
        "treble 6 kHz": tone(6000, 0.5),
        "loudest noise": lambda t: random.choice((-1, 1)),
    }
    graph = load(folder)
    graph["capture.props"].update({"node.name": PROBE + "-in", "priority.session": 0,
                                   "state.restore-props": False, "state.default-volume": 1.0})
    graph["playback.props"].update({"node.name": PROBE + "-out", "target.object": PROBE,
                                    "node.dont-move": True})
    results, host, null = {}, None, None
    with tempfile.TemporaryDirectory() as tmp:
        try:
            null = run("pactl", "load-module", "module-null-sink", "sink_name=" + PROBE, "channels=6",
                       f"rate={RATE}", "channel_map=aux0,aux1,aux2,aux3,aux4,aux5")
            settings = {
                "context.spa-libs": {"audio.convert.*": "audioconvert/libspa-audioconvert",
                                     "support.*": "support/libspa-support"},
                "context.modules": [{"name": "libpipewire-module-" + m} for m in
                                    ("protocol-native", "client-node", "adapter")]
                + [{"name": "libpipewire-module-filter-chain", "args": graph}]}
            conf = os.path.join(tmp, "check.conf")
            with open(conf, "w") as f:
                json.dump(settings, f, indent=1)  # PipeWire complains about one long line
            log = open(os.path.join(tmp, "log"), "w+")
            host = subprocess.Popen(["pipewire", "-c", conf], stdout=log, stderr=log)
            end = time.monotonic() + 15
            while time.monotonic() < end and host.poll() is None:
                time.sleep(0.5)
                if PROBE + "-in" in run("pactl", "list", "short", "sinks"):
                    break
            else:
                log.seek(0)
                sys.exit("The profile did not load:\n" + log.read())
            time.sleep(1)
            run("pactl", "set-sink-volume", PROBE + "-in", "100%")
            for name, sample in signals.items():
                src, dst = os.path.join(tmp, "in.wav"), os.path.join(tmp, "out.wav")
                write_signal(src, sample)
                rec = subprocess.Popen(
                    ["pw-record", "--target", PROBE, "-P", "{ stream.capture.sink=true " + STAY + " }",
                     "--channels", "6",
                     "--channel-map", "AUX0,AUX1,AUX2,AUX3,AUX4,AUX5", "--rate", str(RATE),
                     "--format", "s32", dst])
                try:
                    time.sleep(0.5)
                    run("pw-play", "--target", PROBE + "-in", "-P", "{ " + STAY + " }", src)
                finally:
                    rec.terminate()
                    rec.wait(timeout=5)
                results[name] = measure(dst)
        finally:
            try:
                if host:
                    host.terminate()
                    host.wait(timeout=5)
            finally:
                if null:
                    run("pactl", "unload-module", null)

    print(f"{'level, dB':15}" + "".join(f"{c:>10}" for c in
          ("woofer L", "woofer L", "tweeter L", "woofer R", "woofer R", "tweeter R")))
    for name, chans in results.items():
        print(f"{name:15}" + "".join(f"{level:10.1f}" for level, _ in chans))
    peak = max(p for chans in results.values() for _, p in chans)
    print(f"highest peak: {peak:.2f} of 1.00")

    level = lambda name, group: [results[name][c][0] for c in group]
    problems = []
    if max(level("bass 80 Hz", TWEETERS)) > min(level("bass 80 Hz", WOOFERS)) - 40:
        problems.append("bass reaches the tweeters")
    if min(level("treble 6 kHz", TWEETERS)) < -50:
        problems.append("the tweeters are silent")
    if min(level("voice 500 Hz", WOOFERS)) < -50:
        problems.append("a woofer is silent")
    if peak > 0.95:
        problems.append("the limiters let through too much")
    if problems:
        sys.exit("FAILED: " + "; ".join(problems))
    print("OK")


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in ("config", "check", "mic"):
        sys.exit(__doc__)
    {"config": config, "check": check, "mic": mic}[sys.argv[1]](sys.argv[2])
