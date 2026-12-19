#!/usr/bin/env python3
# Halcyon - the Switch simulator: the REAL menu code runs on the PC in real time (uisim --live), the browser shows it in a
# Switch, plays its sounds, shows its rumble, and the keyboard / mouse / touch are the controller.
#   wsl -d archlinux -u root -- python3 <checkout>/tools/uisim/live.py [port]      then open
#   http://localhost:<port>/tools/uisim/view.html?menu=halcyon&live
# It also WATCHES the code: a changed .cpp / .hpp rebuilds the simulator and restarts the menu, a changed shader only
# reloads the page; the browser sees a new « version » and reloads by itself (a build error is shown on screen).
# Endpoints: POST /keys (the button mask), GET /evenements?depuis=N (sounds, rumble), GET /etat (version, build state).
import http.server, json, os, subprocess, sys, threading, time

SRC = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8767
OBJ = os.environ.get('UISIM_OBJ', '/root/halcyon-uisim/obj')
RUN = os.environ.get('UISIM_RUN', '/root/halcyon-uisim/run')       # the fake card (a COPY, never the real card)
OUT = os.path.join(SRC, 'tools', 'uisim', 'out', 'live')   # (its own folder: a tour of Brume empties out/)
os.makedirs(os.path.join(RUN, 'sdmc:', 'halcyon'), exist_ok=True)
os.makedirs(OUT, exist_ok=True)
ENV = dict(os.environ, UISIM_JEUX=os.environ.get('UISIM_JEUX', '24'))

lock = threading.Lock()
state = {'version': 1, 'statut': 'pret', 'erreur': ''}
events = []            # (id, dict)
frame = {'n': 0, 'data': b''}          # the newest frame (all 60 a second, from the menu's fd 3)
frame_cv = threading.Condition()
next_id = [1]
proc = [None]


def reader(p):
    for raw in p.stdout:
        line = raw.decode('utf-8', 'ignore').strip()
        parts = line.split()
        ev = None
        if len(parts) == 6 and parts[0] == 'S':
            try:
                ev = {'t': 's', 'n': parts[1], 'pan': float(parts[2]), 'vol': float(parts[3]), 'pitch': float(parts[4]), 'delay': float(parts[5])}
            except ValueError:
                pass
        elif len(parts) == 2 and parts[0] == 'H':
            try:
                ev = {'t': 'h', 'f': float(parts[1])}
            except ValueError:
                pass
        if ev:
            with lock:
                events.append((next_id[0], ev))
                next_id[0] += 1
                del events[:-300]


def frames(fd):
    # each frame: 4 bytes of length (little endian), then the frame
    f = os.fdopen(fd, 'rb', buffering=0)
    def read(n):
        b = b''
        while len(b) < n:
            c = f.read(n - len(b))
            if not c:
                return None
            b += c
        return b
    while True:
        h = read(4)
        if h is None:
            return
        n = int.from_bytes(h, 'little')
        data = read(n) if n else b''
        if data is None:
            return
        with frame_cv:
            frame['n'] += 1
            frame['data'] = data
            frame_cv.notify_all()


def start_menu():
    with lock:
        if proc[0]:
            try:
                proc[0].kill()
            except Exception:
                pass
        r, w = os.pipe()
        p = subprocess.Popen([os.path.join(OBJ, 'uisim'), '--live', OUT], cwd=RUN, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                             env=dict(ENV, UISIM_FD=str(w)), pass_fds=(w,))   # (the frames' pipe: its number in UISIM_FD)
        os.close(w)
        proc[0] = p
    threading.Thread(target=reader, args=(p,), daemon=True).start()
    threading.Thread(target=frames, args=(r,), daemon=True).start()


def newest(dirs, exts):
    m = 0
    for d in dirs:
        full = os.path.join(SRC, d)
        if not os.path.isdir(full):
            continue
        for f in os.listdir(full):
            if f.endswith(exts):
                try:
                    m = max(m, os.path.getmtime(os.path.join(full, f)))
                except OSError:
                    pass
    return m


def watcher():
    code = newest(['halcyon', 'src', 'tools/uisim'], ('.cpp', '.hpp', '.h'))
    shaders = newest(['shaders'], ('.glsl',))
    while True:
        time.sleep(0.8)
        c = newest(['halcyon', 'src', 'tools/uisim'], ('.cpp', '.hpp', '.h'))
        s = newest(['shaders'], ('.glsl',))
        if c != code:
            code = c
            with lock:
                state['statut'] = 'compilation'
            r = subprocess.run(['sh', os.path.join(SRC, 'tools/uisim/build.sh')], cwd=SRC,
                               env=dict(os.environ, MENU='halcyon', BUILD_ONLY='1'), capture_output=True, text=True)
            if r.returncode == 0:
                start_menu()
                with lock:
                    state['statut'], state['erreur'] = 'pret', ''
                    state['version'] += 1
            else:
                with lock:
                    state['statut'] = 'erreur'
                    state['erreur'] = '\n'.join((r.stdout + r.stderr).strip().splitlines()[-25:])
        if s != shaders:
            shaders = s
            with lock:
                state['version'] += 1


class Handler(http.server.SimpleHTTPRequestHandler):
    protocol_version = "HTTP/1.1"                  # (keep-alive: the window asks 60 times a second)
    disable_nagle_algorithm = True                  # (TCP_NODELAY: without it every answer waited 40 ms - Nagle + delayed ACK)
    def __init__(self, *a, **k):
        super().__init__(*a, directory=SRC, **k)

    def reply(self, code, body=b'', ctype='application/json'):
        self.send_response(code)
        self.send_header('Content-Type', ctype)
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        n = int(self.headers.get('Content-Length', '0') or 0)
        body = self.rfile.read(min(n, 32)).decode('ascii', 'ignore').strip()
        if self.path == '/keys' and body.isdigit():
            with lock:
                try:
                    proc[0].stdin.write((body + '\n').encode())
                    proc[0].stdin.flush()
                except Exception:
                    pass
            self.reply(204)
            return
        self.send_error(404)

    def do_GET(self):
        path, _, query = self.path.partition('?')
        if path == '/tools/uisim/out/live.bin':
            # the newest frame: replaced 20 times a second (renamed over), so it is read whole here, again if it was
            # being replaced at that very moment
            data = None
            for _ in range(20):
                try:
                    with open(os.path.join(OUT, 'live.bin'), 'rb') as f:
                        data = f.read()
                    break
                except OSError:
                    time.sleep(0.004)
            if data is None:
                self.send_error(503)
                return
            self.reply(200, data, 'application/octet-stream')
            return
        if path == '/frame':
            # the next frame after ?apres=<n> (waits for it, 0.2 s at most): the window asks again as soon as it has drawn
            after = 0
            for kv in query.split('&'):
                if kv.startswith('apres='):
                    try:
                        after = int(kv[6:])
                    except ValueError:
                        pass
            with frame_cv:
                if frame['n'] <= after:
                    frame_cv.wait(0.2)
                n, data = frame['n'], frame['data']
            self.send_response(200)
            self.send_header('Content-Type', 'application/octet-stream')
            self.send_header('Content-Length', str(len(data)))
            self.send_header('X-Image', str(n))
            self.end_headers()
            self.wfile.write(data)
            return
        if path == '/evenements':
            since = 0
            for kv in query.split('&'):
                if kv.startswith('depuis='):
                    try:
                        since = int(kv[7:])
                    except ValueError:
                        pass
            with lock:
                evs = [e for i, e in events if i > since]
                last = next_id[0] - 1
            self.reply(200, json.dumps({'id': last, 'ev': evs}).encode())
            return
        if path == '/etat':
            with lock:
                self.reply(200, json.dumps(state).encode())
            return
        super().do_GET()

    def end_headers(self):
        self.send_header('Cache-Control', 'no-store')
        super().end_headers()

    def log_message(self, *a):
        pass


start_menu()
threading.Thread(target=watcher, daemon=True).start()
print('Simulateur Switch (Halcyon) : http://localhost:%d/tools/uisim/view.html?menu=halcyon&live' % PORT, flush=True)
try:
    http.server.ThreadingHTTPServer(('127.0.0.1', PORT), Handler).serve_forever()   # (this PC only: it serves the checkout)
finally:
    if proc[0]:
        proc[0].kill()
