#!/usr/bin/env python3
"""djmantra_api.py: control DJ Mantra for Mac from Python (or from an AI) through its local API door.

    from djmantra_api import DJMantra
    dj = DJMantra()                       # finds the port in ~/.mantra/djmantra_api.json (default 8851)
    dj.load(0, "/path/a.mp3"); dj.load(1, "/path/b.mp3")
    dj.play(0); dj.set(0, pitch=2.5, low=0.3); dj.sync(1); dj.crossfader(0.5); dj.transition(1, seconds=8)
    dj.do("cue:1", deck=0); dj.key("1")                 # djay's Default keyboard shortcuts
    print(dj.state()["decks"][0]["section"])            # what is playing now
    open("shot.png", "wb").write(dj.screenshot())       # the window as PNG (to let an AI look)

Command line:  python3 djmantra_api.py state | help | actions | play 0 | load 0 FILE | set 0 pitch=2 low=0.3 | cf 0.5 | do cue:1 0 | shot out.png
Only the Python standard library. The API listens on 127.0.0.1 only; the app must be running.
"""
import json, os, sys, urllib.request, urllib.error


class DJMantra:
    def __init__(self, port=None, timeout=10):
        if port is None:
            try:
                port = json.load(open(os.path.expanduser("~/.mantra/djmantra_api.json")))["port"]
            except Exception:
                port = 8851
        self.base = f"http://127.0.0.1:{port}"
        self.timeout = timeout

    # the wire
    def _req(self, method, path, body=None, raw=False):
        data = None if body is None else json.dumps(body).encode()
        r = urllib.request.Request(self.base + path, data=data, method=method, headers={"Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(r, timeout=self.timeout) as f:
                out = f.read()
        except urllib.error.HTTPError as e:
            out = e.read()
            raise RuntimeError(f"{path}: {json.loads(out).get('error', e)}") from None
        except urllib.error.URLError:
            raise RuntimeError("DJ Mantra is not running (or its API is off): open the app first") from None
        return out if raw else json.loads(out)

    # reading
    def state(self): return self._req("GET", "/state")
    def deck(self, n): return self._req("GET", f"/deck/{n}")
    def help(self): return self._req("GET", "/help")
    def actions(self): return self._req("GET", "/actions")["actions"]
    def analysis(self, path): return self._req("GET", "/analysis?path=" + urllib.request.quote(os.path.abspath(path)))
    def screenshot(self): return self._req("GET", "/screenshot", raw=True)
    def tracks(self): return self._req("POST", "/library/tracks", {})["tracks"]

    # decks
    def load(self, deck, path, play=False): return self._req("POST", f"/deck/{deck}/load", {"path": os.path.abspath(path), "play": play})
    def play(self, deck): return self._req("POST", f"/deck/{deck}/play", {})
    def pause(self, deck): return self._req("POST", f"/deck/{deck}/pause", {})
    def toggle(self, deck): return self._req("POST", f"/deck/{deck}/toggle", {})
    def seek(self, deck, seconds): return self._req("POST", f"/deck/{deck}/seek", {"time": seconds})
    def section(self, deck, index): return self._req("POST", f"/deck/{deck}/section", {"index": index})
    def set(self, deck, **fields): return self._req("POST", f"/deck/{deck}/set", fields)
    def sync(self, deck, on=True): return self.set(deck, sync=on)
    def loop(self, deck, on=True, beats=None):
        return self.set(deck, **({"loopBeats": beats} if beats else {}), loop=on)
    def action(self, deck, name): return self._req("POST", f"/deck/{deck}/{name}", {})
    def do(self, name, deck=None, hold=1):
        b = {"action": name, "hold": hold}
        if deck is not None: b["deck"] = deck
        return self._req("POST", "/do", b)
    def key(self, key, mods=""): return self._req("POST", "/key", {"key": key, "mods": mods})

    # mixer
    def crossfader(self, x): return self._req("POST", "/mixer", {"crossfader": x})
    def master(self, x): return self._req("POST", "/mixer", {"master": x})
    def transition(self, to, seconds=4): return self._req("POST", "/mixer", {"transition": to, "seconds": seconds})

    # library and automix
    def browse(self, folder): return self._req("POST", "/library/browse", {"path": os.path.abspath(folder)})
    def search(self, text): return self._req("POST", "/library/search", {"text": text})
    def bpm_filter(self, lo="", hi=""): return self._req("POST", "/library/bpm", {"min": lo, "max": hi})
    def select(self, path): return self._req("POST", "/library/select", {"path": os.path.abspath(path)})
    def analyse(self, paths=None): return self._req("POST", "/library/analyse", {"paths": [os.path.abspath(p) for p in paths]} if paths else {})
    def automix(self, on=True): return self._req("POST", "/automix/" + ("start" if on else "stop"), {})


def _val(v):
    for f in (int, float):
        try: return f(v)
        except ValueError: pass
    return {"true": True, "false": False}.get(v.lower(), v)


def main(a):
    if not a or a[0] in ("-h", "--help"):
        print(__doc__); return
    dj, c = DJMantra(), a[0]
    if c == "state": r = dj.state()
    elif c == "help": r = dj.help()
    elif c == "actions": r = dj.actions()
    elif c in ("play", "pause", "toggle"): r = getattr(dj, c)(int(a[1]))
    elif c == "load": r = dj.load(int(a[1]), a[2], play="--play" in a)
    elif c == "seek": r = dj.seek(int(a[1]), float(a[2]))
    elif c == "set": r = dj.set(int(a[1]), **{k: _val(v) for k, v in (x.split("=", 1) for x in a[2:])})
    elif c == "cf": r = dj.crossfader(float(a[1]))
    elif c == "do": r = dj.do(a[1], int(a[2]) if len(a) > 2 else None)
    elif c == "key": r = dj.key(a[1], a[2] if len(a) > 2 else "")
    elif c == "browse": r = dj.browse(a[1])
    elif c == "automix": r = dj.automix(a[1] != "stop" if len(a) > 1 else True)
    elif c == "shot": open(a[1] if len(a) > 1 else "djmantra.png", "wb").write(dj.screenshot()); r = {"ok": True}
    else: print("unknown command; python3 djmantra_api.py --help"); return
    print(json.dumps(r, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    try: main(sys.argv[1:])
    except RuntimeError as e: print("error:", e, file=sys.stderr); sys.exit(1)
