#!/usr/bin/env python3
"""Web Inspector for a page of a Debug build in a tvOS simulator, from the command line.

Talks to the simulator's webinspectord socket (the protocol Safari's Develop menu uses), so an
agent can read what the page and its frames do without driving Safari. Debug builds are
inspectable; a Release build is with -WBInspectable YES (docs/testing.md, "Diagnosing a site").
It prints full addresses, tokens included: keep its output out of the repository.

usage: web-inspector.py <sim-udid> <url-substring> <command> [args] [--frame <url-substring>]
  frames                      the page's frame tree, with each frame's address
  eval <file>                 evaluate the file's JavaScript (an expression; no await) and print
                              its value; --frame picks a frame, another origin's included
  net <seconds> [file]        print requests (with Referer, Origin, Cookie, Range), responses and
                              failures for <seconds>, after evaluating <file> if given
  console <seconds>           print console messages for <seconds>
"""
import json, plistlib, socket, struct, subprocess, sys, time, uuid

udid, want, cmd = sys.argv[1], sys.argv[2], sys.argv[3]
args = sys.argv[4:]
sock_path = subprocess.run(
    ['xcrun', 'simctl', 'spawn', udid, 'launchctl', 'getenv', 'RWI_LISTEN_SOCKET'],
    capture_output=True, text=True, check=True).stdout.strip()
sock = socket.socket(socket.AF_UNIX)
sock.connect(sock_path)
sock.settimeout(0.2)
conn = str(uuid.uuid4()).upper()
sender = str(uuid.uuid4()).upper()
buf = b''


def send(sel, arg):
    data = plistlib.dumps({'__selector': sel, '__argument': arg}, fmt=plistlib.FMT_BINARY)
    sock.sendall(struct.pack('>I', len(data)) + data)


def recv(seconds):
    global buf
    end = time.time() + seconds
    while time.time() < end:
        try:
            d = sock.recv(1 << 20)
        except socket.timeout:
            continue
        if not d:
            return
        buf += d
        while len(buf) >= 4:
            n = struct.unpack('>I', buf[:4])[0]
            if len(buf) < 4 + n:
                break
            m = plistlib.loads(buf[4:4 + n])
            buf = buf[4 + n:]
            yield m


send('_rpc_reportIdentifier:', {'WIRConnectionIdentifierKey': conn})
send('_rpc_getConnectedApplications:', {'WIRConnectionIdentifierKey': conn})
apps = []
for m in recv(2.5):
    if m['__selector'] == '_rpc_reportConnectedApplicationList:':
        apps += list(m['__argument'].get('WIRApplicationDictionaryKey', {}).keys())
    if m['__selector'] == '_rpc_applicationConnected:':
        apps.append(m['__argument']['WIRApplicationIdentifierKey'])
for a in apps:
    send('_rpc_forwardGetListing:', {'WIRConnectionIdentifierKey': conn, 'WIRApplicationIdentifierKey': a})
page = None
for m in recv(2.5):
    if m['__selector'] == '_rpc_applicationSentListing:':
        for pid, p in m['__argument'].get('WIRListingKey', {}).items():
            if want in (p.get('WIRURLKey') or ''):
                page = (m['__argument']['WIRApplicationIdentifierKey'], p['WIRPageIdentifierKey'])
if not page:
    sys.exit('no page matching ' + want)
app, pid = page
send('_rpc_forwardSocketSetup:', {
    'WIRConnectionIdentifierKey': conn, 'WIRApplicationIdentifierKey': app, 'WIRPageIdentifierKey': pid,
    'WIRSenderKey': sender, 'WIRAutomaticallyPause': False})
target = None
next_id = [1]


def raw(obj):
    send('_rpc_forwardSocketData:', {
        'WIRConnectionIdentifierKey': conn, 'WIRApplicationIdentifierKey': app, 'WIRPageIdentifierKey': pid,
        'WIRSenderKey': sender, 'WIRSocketDataKey': json.dumps(obj).encode()})


def call(method, params=None):
    i = next_id[0]
    next_id[0] += 1
    msg = {'id': i, 'method': method, 'params': params or {}}
    if target:
        raw({'id': 10000 + i, 'method': 'Target.sendMessageToTarget',
             'params': {'targetId': target, 'message': json.dumps(msg)}})
    else:
        raw(msg)
    return i


def messages(seconds):
    global target
    for m in recv(seconds):
        if m['__selector'] != '_rpc_applicationSentData:':
            continue
        o = json.loads(m['__argument']['WIRMessageDataKey'])
        if o.get('method') == 'Target.targetCreated':
            info = o['params']['targetInfo']
            if info.get('type') == 'page' and not target:
                target = info['targetId']
            continue
        if o.get('method') == 'Target.dispatchMessageFromTarget':
            o = json.loads(o['params']['message'])
        yield o


# Wait for the page target (WebKit multiplexes through Target.*).
for _ in messages(1.0):
    pass


FRAME = None
if '--frame' in args:
    k = args.index('--frame')
    FRAME = args[k + 1]
    del args[k:k + 2]


def context_for(frame_sub):
    """The execution context id of the main world of the first frame whose URL contains frame_sub."""
    i = call('Page.getResourceTree')
    j = call('Runtime.enable')
    frames, contexts = {}, []
    def walk(node):
        frames[node['frame']['id']] = node['frame'].get('url', '')
        for c in node.get('childFrames', []):
            walk(c)
    for o in messages(3):
        if o.get('id') == i:
            walk(o['result']['frameTree'])
        if o.get('method') == 'Runtime.executionContextCreated':
            contexts.append(o['params']['context'])
    for c in contexts:
        if c.get('type', 'normal') in ('normal', 'Normal') and frame_sub in frames.get(c.get('frameId'), ''):
            return c['id']
    print('frames:', json.dumps(frames, indent=1)[:2000])
    print('contexts:', json.dumps(contexts)[:2000])
    sys.exit('no context for frame ' + frame_sub)


def evaluate(path):
    src = open(path).read()
    params = {'expression': src, 'returnByValue': True}
    if FRAME:
        params['contextId'] = context_for(FRAME)
    i = call('Runtime.evaluate', params)
    for o in messages(30):
        if o.get('id') == i:
            r = o.get('result', {})
            if r.get('wasThrown'):
                print('THROWN', json.dumps(r.get('result')))
            else:
                v = r.get('result', {}).get('value')
                print(v if isinstance(v, str) else json.dumps(v, indent=1))
            return
    print('no answer')


if cmd == 'eval':
    evaluate(args[0])
elif cmd == 'net':
    seconds = float(args[0])
    call('Network.enable')
    if len(args) > 1:
        evaluate(args[1])
    reqs = {}
    for o in messages(seconds):
        meth, p = o.get('method'), o.get('params', {})
        if meth == 'Network.requestWillBeSent':
            r = p['request']
            reqs[p['requestId']] = r['url']
            h = {k: v for k, v in r.get('headers', {}).items() if k.lower() in ('referer', 'origin', 'range', 'cookie')}
            print('REQ', p.get('type', '-'), r['method'], r['url'][:300], json.dumps(h)[:300],
                  'frame=' + str(p.get('frameId')), 'initiator=' + p.get('initiator', {}).get('type', '-'))
        elif meth == 'Network.responseReceived':
            r = p['response']
            h = {k: v for k, v in r.get('headers', {}).items()
                 if k.lower() in ('content-type', 'access-control-allow-origin', 'location', 'content-length')}
            print('RES', r.get('status'), r['url'][:300], r.get('mimeType'), json.dumps(h)[:200])
        elif meth == 'Network.loadingFailed':
            print('FAIL', reqs.get(p['requestId'], '?')[:300], p.get('errorText'), 'canceled' if p.get('canceled') else '',
                  p.get('blockedReason', ''))
elif cmd == 'frames':
    i = call('Page.getResourceTree')
    for o in messages(3):
        if o.get('id') == i:
            def walk(node, depth):
                print('  ' * depth + node['frame']['id'], node['frame'].get('url', '')[:200])
                for c in node.get('childFrames', []):
                    walk(c, depth + 1)
            walk(o['result']['frameTree'], 0)
elif cmd == 'console':
    call('Console.enable')
    for o in messages(float(args[0])):
        if o.get('method') == 'Console.messageAdded':
            msg = o['params']['message']
            print('CONSOLE', msg.get('level'), msg.get('text', '')[:400], msg.get('url', '')[:120])
