#!/usr/bin/env python3
import http.server, json, secrets, socket, subprocess, sys, threading, re, ctypes, os, math, time, html, tempfile
from pathlib import Path

PORT = 8765
ROOT = Path(__file__).resolve().parent
TOKEN_FILE = Path.home() / 'Library' / 'Application Support' / 'VibeService' / 'connection.token'
LOCK = threading.Lock()
DRAG = {'button': None, 'id': None, 'deadline': 0.0}
DRAG_TIMEOUT = 5.0
PAGE = (ROOT / 'index.html').read_bytes()
APP_HELPER_SOURCE = ROOT / 'MacApps.swift'
APP_HELPER = ROOT / '.build' / 'vibe-mac-apps'
QR_SOURCE = ROOT / 'QR.swift'
QR_HELPER = ROOT / '.build' / 'vibe-qr'
QR_CACHE = {}

TOKEN_OVERRIDE = os.environ.get('VIBE_TOKEN')
_TOKEN_CACHE = {'value': None, 'mtime': None}

def load_token():
    if TOKEN_OVERRIDE:
        return TOKEN_OVERRIDE.strip()
    try:
        existing = TOKEN_FILE.read_text(encoding='utf-8').strip()
        if existing and re.fullmatch(r'[A-Za-z0-9_-]{4,128}', existing):
            return existing
    except OSError:
        pass
    token = secrets.token_urlsafe(12)
    save_token_file(token)
    return token

def save_token_file(token):
    try:
        TOKEN_FILE.parent.mkdir(parents=True, exist_ok=True)
        tmp = TOKEN_FILE.with_name(TOKEN_FILE.name + '.tmp')
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, 'w', encoding='utf-8') as f:
            f.write(token)
        os.replace(tmp, TOKEN_FILE)
    except OSError:
        pass

def current_token():
    # Without a fixed VIBE_TOKEN override, follow edits made by the Mac app so
    # a new connection code takes effect without restarting the server.
    if TOKEN_OVERRIDE:
        return TOKEN
    try:
        mtime = TOKEN_FILE.stat().st_mtime_ns
        if _TOKEN_CACHE['mtime'] == mtime and _TOKEN_CACHE['value']:
            return _TOKEN_CACHE['value']
        text = TOKEN_FILE.read_text(encoding='utf-8').strip()
        if re.fullmatch(r'[A-Za-z0-9_-]{4,128}', text):
            _TOKEN_CACHE['value'] = text
            _TOKEN_CACHE['mtime'] = mtime
            return text
    except OSError:
        pass
    return TOKEN

TOKEN = load_token()
PARENT_PID = int(os.environ.get('VIBE_PARENT_PID') or 0)
# macOS virtual key codes; the boolean requests the Command modifier.
KEYS = {'enter': (36, False), 'escape': (53, False), 'tab': (48, False),
        'backspace': (51, False), 'undo': (6, True), 'select_all': (0, True),
        'voice': (2, True), 'new': (45, True), 'search': (49, True)}

cg = ctypes.CDLL('/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics')
cf = ctypes.CDLL('/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation')
cg.CGPreflightPostEventAccess.restype = ctypes.c_bool
cg.CGEventCreateKeyboardEvent.argtypes = [ctypes.c_void_p, ctypes.c_uint16, ctypes.c_bool]
cg.CGEventCreateKeyboardEvent.restype = ctypes.c_void_p
class CGPoint(ctypes.Structure):
    _fields_ = [('x', ctypes.c_double), ('y', ctypes.c_double)]

cg.CGEventCreate.argtypes = [ctypes.c_void_p]
cg.CGEventCreate.restype = ctypes.c_void_p
cg.CGEventGetLocation.argtypes = [ctypes.c_void_p]
cg.CGEventGetLocation.restype = CGPoint
cg.CGEventSetLocation.argtypes = [ctypes.c_void_p, CGPoint]
cg.CGEventCreateMouseEvent.argtypes = [ctypes.c_void_p, ctypes.c_uint32, CGPoint, ctypes.c_uint32]
cg.CGEventCreateMouseEvent.restype = ctypes.c_void_p
cg.CGEventCreateScrollWheelEvent2.argtypes = [ctypes.c_void_p, ctypes.c_uint32, ctypes.c_uint32, ctypes.c_int32, ctypes.c_int32, ctypes.c_int32]
cg.CGEventCreateScrollWheelEvent2.restype = ctypes.c_void_p
cg.CGEventSetFlags.argtypes = [ctypes.c_void_p, ctypes.c_uint64]
cg.CGEventPost.argtypes = [ctypes.c_uint32, ctypes.c_void_p]
cf.CFRelease.argtypes = [ctypes.c_void_p]

def check_input_permission():
    if not cg.CGPreflightPostEventAccess():
        raise RuntimeError('Mac 拒绝发送按键：请在系统设置中允许实际启动本服务的程序控制目标 App。')

def send_key(code, command=False):
    check_input_permission()
    down = cg.CGEventCreateKeyboardEvent(None, code, True)
    up = cg.CGEventCreateKeyboardEvent(None, code, False)
    if not down or not up:
        if down: cf.CFRelease(down)
        if up: cf.CFRelease(up)
        raise RuntimeError('无法创建 Mac 键盘事件')
    try:
        # A default event source can inherit a stale Command modifier from a
        # previous shortcut. Explicitly set both events so Backspace stays a
        # plain Backspace instead of becoming Command-Backspace in Orca.
        flags = (1 << 20) if command else 0
        cg.CGEventSetFlags(down, flags)
        cg.CGEventSetFlags(up, flags)
        cg.CGEventPost(0, down)
        cg.CGEventPost(0, up)
    finally:
        cf.CFRelease(down); cf.CFRelease(up)

def scroll_page(lines):
    check_input_permission()
    event = cg.CGEventCreateScrollWheelEvent2(None, 1, 1, lines, 0, 0)
    if not event:
        raise RuntimeError('无法创建 Mac 滚动事件')
    pointer = cg.CGEventCreate(None)
    if not pointer:
        cf.CFRelease(event)
        raise RuntimeError('无法读取鼠标位置')
    try:
        cg.CGEventSetLocation(event, cg.CGEventGetLocation(pointer))
        cg.CGEventPost(0, event)
    finally:
        cf.CFRelease(pointer)
        cf.CFRelease(event)

def mouse_action(dx=0, dy=0, button=None, phase=None):
    check_input_permission()
    pointer = cg.CGEventCreate(None)
    if not pointer: raise RuntimeError('无法读取鼠标位置')
    try:
        point = cg.CGEventGetLocation(pointer)
    finally:
        cf.CFRelease(pointer)
    point = CGPoint(point.x + dx, point.y + dy)
    if phase == 'move_drag':
        events = [(6, 0)] if button == 'left' else [(7, 1)]
    elif phase == 'down': events = [(1, 0)] if button == 'left' else [(3, 1)]
    elif phase == 'up': events = [(2, 0)] if button == 'left' else [(4, 1)]
    else: events = [(5, 0)] if button is None else ([(1, 0), (2, 0)] if button == 'left' else [(3, 1), (4, 1)])
    for kind, which in events:
        event = cg.CGEventCreateMouseEvent(None, kind, point, which)
        if not event: raise RuntimeError('无法创建鼠标事件')
        try: cg.CGEventPost(0, event)
        finally: cf.CFRelease(event)

def release_drag():
    if DRAG['button']:
        try: mouse_action(button=DRAG['button'], phase='up')
        finally: DRAG.update(button=None, id=None, deadline=0.0)

def drag_watchdog():
    while True:
        time.sleep(0.25)
        with LOCK:
            if DRAG['button'] and time.monotonic() >= DRAG['deadline']:
                try: release_drag()
                except Exception: pass

def parent_watchdog():
    # When launched from the Mac app, exit if that parent disappears so no
    # orphaned server keeps holding the port.
    while True:
        time.sleep(2)
        if os.getppid() != PARENT_PID:
            with LOCK:
                try: release_drag()
                except Exception: pass
            os._exit(0)

def valid_drag_id(value):
    return isinstance(value, str) and bool(re.fullmatch(r'[A-Za-z0-9-]{8,64}', value))

def local_ips():
    result = subprocess.run(['/sbin/ifconfig'], capture_output=True, text=True, timeout=5).stdout
    addresses = []
    for block in re.split(r'(?=^[a-z][a-z0-9]*:)', result, flags=re.M):
        if not re.match(r'^en[0-9]+:', block): continue
        match = re.search(r'\binet (\d+\.\d+\.\d+\.\d+)', block)
        if match: addresses.append(match.group(1))
    return addresses or ['127.0.0.1']

def qr_png(url):
    if url in QR_CACHE:
        return QR_CACHE[url]
    if not QR_HELPER.exists() or QR_HELPER.stat().st_mtime < QR_SOURCE.stat().st_mtime:
        QR_HELPER.parent.mkdir(exist_ok=True)
        result = subprocess.run(['/usr/bin/xcrun', 'swiftc', str(QR_SOURCE), '-o', str(QR_HELPER)],
                                capture_output=True, text=True, timeout=90)
        if result.returncode:
            raise RuntimeError('无法生成二维码')
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / 'qr.png'
        result = subprocess.run([str(QR_HELPER), url, str(out)], capture_output=True, text=True, timeout=15)
        if result.returncode or not out.exists():
            raise RuntimeError('无法生成二维码')
        data = out.read_bytes()
    QR_CACHE[url] = data
    return data

def connect_page():
    ok = cg.CGPreflightPostEventAccess()
    template = (ROOT / 'connect.html').read_text(encoding='utf-8')
    token = current_token()
    return template \
        .replace('{{TOKEN}}', html.escape(token)) \
        .replace('{{TOKEN_JSON}}', json.dumps(token)) \
        .replace('{{IPS_JSON}}', json.dumps(local_ips())) \
        .replace('{{PORT}}', str(PORT)) \
        .replace('{{PERM_CLASS}}', 'ok' if ok else 'no') \
        .replace('{{PERM_TEXT}}', '已授权' if ok else '未授权') \
        .replace('{{PERM_DETAIL}}', '按键、鼠标与滚动指令可正常发送。' if ok else '请在「系统设置 → 隐私与安全性 → 辅助功能」中允许 Vibe 服务（或终端 / Python）控制电脑。').encode('utf-8')

def snapshot():
    # Read only explicitly identified non-secure text controls. Unknown controls fail closed.
    script = r'''tell application "System Events"
    set p to first application process whose frontmost is true
    set appName to name of p
    set sep to ASCII character 30
    try
        set e to value of attribute "AXFocusedUIElement" of p
        set r to value of attribute "AXRole" of e
        set sr to value of attribute "AXSubrole" of e
        if (r is not "AXTextField" and r is not "AXTextArea") or sr is not "AXStandard" then return appName & sep & "unavailable" & sep
        set v to value of attribute "AXValue" of e
        if class of v is not text then return appName & sep & "unavailable" & sep
        return appName & sep & "ok" & sep & v
    on error
        return appName & sep & "unavailable" & sep
    end try
end tell'''
    result = subprocess.run(['/usr/bin/osascript', '-e', script], capture_output=True, text=True, timeout=5)
    if result.returncode:
        raise RuntimeError('无法读取 Mac 状态，请检查辅助功能和自动化权限。')
    parts = result.stdout.rstrip('\n').split('\x1e', 2)
    if len(parts) != 3:
        raise RuntimeError('无法读取 Mac 状态，请检查辅助功能和自动化权限。')
    return {'app': parts[0], 'state': parts[1], 'text': parts[2][:2000] if parts[1] == 'ok' else ''}

def mac_apps(pid=None, bundle=None, quit_app=False):
    if not APP_HELPER.exists() or APP_HELPER.stat().st_mtime < APP_HELPER_SOURCE.stat().st_mtime:
        APP_HELPER.parent.mkdir(exist_ok=True)
        result = subprocess.run(['/usr/bin/xcrun', 'swiftc', str(APP_HELPER_SOURCE), '-o', str(APP_HELPER)],
                                capture_output=True, text=True, timeout=90)
        if result.returncode:
            raise RuntimeError('无法准备 Mac 应用列表，请检查 Xcode 命令行工具。')
    args = [str(APP_HELPER)] + (['quit', str(pid), bundle] if quit_app else ([str(pid), bundle] if pid is not None else []))
    result = subprocess.run(args, capture_output=True, text=True, timeout=10)
    try: data = json.loads(result.stdout)
    except json.JSONDecodeError: raise RuntimeError('无法读取 Mac 应用列表')
    if result.returncode: raise RuntimeError(data.get('error', '无法切换 Mac 应用'))
    return data

class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass
    def send(self, code, data, typ='application/json; charset=utf-8'):
        self.send_response(code)
        self.send_header('Content-Type', typ)
        self.send_header('Cache-Control', 'no-store')
        self.send_header('X-Content-Type-Options', 'nosniff')
        self.send_header('Content-Security-Policy', "default-src 'self'; img-src 'self' data:; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'")
        self.end_headers()
        self.wfile.write(data)
    def is_local(self):
        return self.client_address[0] in ('127.0.0.1', '::1', '::ffff:127.0.0.1')
    def do_GET(self):
        path, _, query = self.path.partition('?')
        if path == '/':
            return self.send(200, PAGE, 'text/html; charset=utf-8')
        # Connection info (including the token) is only served to this Mac.
        if not self.is_local():
            return self.send(404, b'{}')
        if path == '/connect':
            try: return self.send(200, connect_page(), 'text/html; charset=utf-8')
            except Exception as e: return self.send(500, str(e).encode('utf-8'), 'text/plain; charset=utf-8')
        if path == '/api/local-status':
            data = {'ok': True, 'permission': bool(cg.CGPreflightPostEventAccess()),
                    'ips': local_ips(), 'port': PORT}
            return self.send(200, json.dumps(data, ensure_ascii=False).encode('utf-8'))
        if path == '/qr.png':
            try:
                params = dict(p.split('=', 1) for p in query.split('&') if '=' in p)
                index = int(params.get('i', '-1'))
                ips = local_ips()
                if not 0 <= index < len(ips): return self.send(404, b'{}')
                url = f'http://{ips[index]}:{PORT}/#{current_token()}'
                return self.send(200, qr_png(url), 'image/png')
            except (ValueError, RuntimeError):
                return self.send(404, b'{}')
        self.send(404, b'{}')
    def do_POST(self):
        if self.path != '/api/action' or not secrets.compare_digest(self.headers.get('X-Vibe-Token', ''), current_token()):
            return self.send(403, '{"error":"连接码无效，请重新打开 Mac 显示的链接"}'.encode())
        origin = self.headers.get('Origin')
        if origin and origin != 'http://' + self.headers.get('Host', ''):
            return self.send(403, '{"error":"来源不匹配"}'.encode())
        try:
            n = int(self.headers.get('Content-Length', '0'))
            if n < 1 or n > 65536: raise ValueError('内容过长或为空')
            payload = json.loads(self.rfile.read(n))
            action = payload.get('action')
            with LOCK:
                if action == 'text':
                    value = payload.get('text')
                    if not isinstance(value, str) or not value.strip() or len(value) > 20000: raise ValueError('请输入不超过 20000 字符的内容')
                    check_input_permission()
                    p = subprocess.run(['/usr/bin/pbcopy'], input=value.encode(), capture_output=True, timeout=5)
                    if p.returncode: raise RuntimeError('写入 Mac 剪贴板失败')
                    send_key(9, True)
                elif action in KEYS: send_key(*KEYS[action])
                elif action == 'scroll_up': scroll_page(5)
                elif action == 'scroll_down': scroll_page(-5)
                elif action == 'scroll_delta':
                    lines = payload.get('lines')
                    if type(lines) is not int or not -12 <= lines <= 12 or lines == 0: raise ValueError('滚动距离无效')
                    scroll_page(lines)
                elif action == 'mouse_move':
                    dx, dy = payload.get('dx'), payload.get('dy')
                    if any(type(v) not in (int, float) or not math.isfinite(v) or abs(v) > 160 for v in (dx, dy)):
                        raise ValueError('鼠标移动距离无效')
                    drag_id = payload.get('drag_id')
                    if DRAG['button']:
                        if drag_id != DRAG['id']: raise ValueError('拖动已由其他操作占用')
                        mouse_action(dx, dy, button=DRAG['button'], phase='move_drag')
                        DRAG['deadline'] = time.monotonic() + DRAG_TIMEOUT
                    elif drag_id:
                        raise ValueError('拖动已结束，请重新长按鼠标键')
                    else: mouse_action(dx, dy)
                elif action in ('mouse_left', 'mouse_right'):
                    if DRAG['button']: raise ValueError('请先松开拖动')
                    mouse_action(button='left' if action == 'mouse_left' else 'right')
                elif action == 'drag_begin':
                    button, drag_id = payload.get('button'), payload.get('drag_id')
                    if button not in ('left', 'right') or not valid_drag_id(drag_id): raise ValueError('拖动参数无效')
                    if DRAG['button']: raise ValueError('已有拖动进行中，请先松开')
                    mouse_action(button=button, phase='down')
                    DRAG.update(button=button, id=drag_id, deadline=time.monotonic() + DRAG_TIMEOUT)
                elif action == 'drag_keepalive':
                    if not DRAG['button'] or payload.get('drag_id') != DRAG['id']: raise ValueError('拖动已结束，请重新长按鼠标键')
                    DRAG['deadline'] = time.monotonic() + DRAG_TIMEOUT
                elif action == 'drag_end':
                    if DRAG['button'] and payload.get('drag_id') == DRAG['id']: release_drag()
                elif action == 'snapshot':
                    data = snapshot()
                    return self.send(200, json.dumps(data, ensure_ascii=False).encode())
                elif action == 'apps':
                    return self.send(200, json.dumps(mac_apps(), ensure_ascii=False).encode())
                elif action == 'activate_app':
                    pid, bundle = payload.get('pid'), payload.get('bundle')
                    if type(pid) is not int or pid <= 0 or not isinstance(bundle, str) or not 0 < len(bundle) <= 255:
                        raise ValueError('应用信息无效')
                    mac_apps(pid, bundle)
                elif action == 'quit_app':
                    pid, bundle = payload.get('pid'), payload.get('bundle')
                    if type(pid) is not int or pid <= 0 or not isinstance(bundle, str) or not 0 < len(bundle) <= 255:
                        raise ValueError('应用信息无效')
                    return self.send(200, json.dumps(mac_apps(pid, bundle, quit_app=True), ensure_ascii=False).encode())
                elif action == 'ping': pass
                else: raise ValueError('不支持的操作')
            self.send(200, b'{"ok":true}')
        except (ValueError, json.JSONDecodeError) as e:
            self.send(400, json.dumps({'error':str(e)}, ensure_ascii=False).encode())
        except Exception as e:
            self.send(500, json.dumps({'error':str(e)}, ensure_ascii=False).encode())

class Server(http.server.ThreadingHTTPServer):
    daemon_threads = True

def announce_connection():
    # The native Mac app shows its own panel; only terminal launches may opt in
    # to opening the local page in a browser.
    if os.environ.get('VIBE_OPEN_PAGE') != '1':
        return
    try:
        subprocess.run(['/usr/bin/open', f'http://127.0.0.1:{PORT}/connect'],
                       capture_output=True, timeout=10)
    except Exception:
        pass

if __name__ == '__main__':
    try: server = Server(('0.0.0.0', PORT), Handler)
    except OSError as e:
        print('启动失败：', e, file=sys.stderr); sys.exit(1)
    ips = local_ips()
    print('\nVibe 服务已启动。本机连接信息页面：\n', flush=True)
    print(f'  http://127.0.0.1:{PORT}/connect', flush=True)
    print('\n手机和 Mac 连接同一个局域网，在手机浏览器打开：\n', flush=True)
    token = current_token()
    for ip in ips: print(f'  http://{ip}:{PORT}/#{token}', flush=True)
    print(f'\n连接码：{token}', flush=True)
    print('按 Ctrl+C 停止。请勿将链接分享给他人。\n', flush=True)
    threading.Thread(target=drag_watchdog, daemon=True).start()
    if PARENT_PID:
        threading.Thread(target=parent_watchdog, daemon=True).start()
    threading.Timer(0.6, announce_connection).start()
    try: server.serve_forever()
    except KeyboardInterrupt: print('\n已停止。')
    finally:
        with LOCK:
            try: release_drag()
            except Exception: pass
        server.server_close()
