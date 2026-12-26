#!/usr/bin/env python3
"""Record 40 seconds of trackpad touches and the gestures libinput sees in them.

Every variant below watches the same fingers, so the results compare directly.
Nothing in the system changes.

Needs root to read the device. Reads only the trackpad, never the keyboard.
Usage: sudo python3 -I fixes/trackpad-record.py > FILE
"""
import ctypes as C
import glob, json, os, select, shutil, struct, subprocess, sys, tempfile, time

SECONDS = 40
ABS = {0x2f: 'slot', 0x30: 'major', 0x31: 'minor', 0x35: 'x', 0x36: 'y', 0x39: 'id'}
GESTURES = {800: 'swipe-begin', 801: 'swipe', 802: 'swipe-end', 803: 'pinch-begin', 804: 'pinch',
            805: 'pinch-end', 806: 'hold-begin', 807: 'hold-end'}
SCROLL_FINGER = 405
# name: (touch size to start:to keep, turn the jump filter off)
VARIANTS = {'jump-filter': ('150:130', 0), 'now': ('150:130', 1), '100:80': ('100:80', 1),
            '60:50': ('60:50', 1), '20:10': ('20:10', 1)}


def find_trackpad():
    for name in sorted(os.listdir('/dev/input')):
        if name.startswith('event'):
            path = f'/dev/input/{name}'
            props = subprocess.run(['udevadm', 'info', '-q', 'property', path], capture_output=True, text=True).stdout
            if 'ID_INPUT_TOUCHPAD=1' in props and 'ID_VENDOR_ID=05ac' in props:
                return path
    sys.exit('Trackpad not found.')


def out(**record):
    print(json.dumps(record, separators=(',', ':')))


OPEN = C.CFUNCTYPE(C.c_int, C.c_char_p, C.c_int, C.c_void_p)
CLOSE = C.CFUNCTYPE(None, C.c_int, C.c_void_p)


class Interface(C.Structure):
    _fields_ = [('open', OPEN), ('close', CLOSE)]


def open_device(path, flags, _):
    try:
        return os.open(path, flags)
    except OSError as e:
        return -e.errno


interface = Interface(OPEN(open_device), CLOSE(lambda fd, _: os.close(fd)))
lib = C.CDLL('libinput.so.10')


def fn(name, result, *args):
    f = getattr(lib, name)
    f.restype, f.argtypes = result, args
    return f


P = C.c_void_p
create = fn('libinput_path_create_context', P, P, P)
add = fn('libinput_path_add_device', P, P, C.c_char_p)
get_fd = fn('libinput_get_fd', C.c_int, P)
dispatch = fn('libinput_dispatch', C.c_int, P)
get_event = fn('libinput_get_event', P, P)
get_type = fn('libinput_event_get_type', C.c_int, P)
destroy = fn('libinput_event_destroy', None, P)
as_gesture = fn('libinput_event_get_gesture_event', P, P)
as_pointer = fn('libinput_event_get_pointer_event', P, P)
g_time = fn('libinput_event_gesture_get_time_usec', C.c_uint64, P)
g_fingers = fn('libinput_event_gesture_get_finger_count', C.c_int, P)
g_cancelled = fn('libinput_event_gesture_get_cancelled', C.c_int, P)
g_dx = fn('libinput_event_gesture_get_dx', C.c_double, P)
g_dy = fn('libinput_event_gesture_get_dy', C.c_double, P)
p_time = fn('libinput_event_pointer_get_time_usec', C.c_uint64, P)
p_has = fn('libinput_event_pointer_has_axis', C.c_int, P, C.c_int)
p_scroll = fn('libinput_event_pointer_get_scroll_value', C.c_double, P, C.c_int)


def make_context(path, size, no_jump_filter):
    # LIBINPUT_QUIRKS_DIR is read when the device is added.
    folder = tempfile.mkdtemp()
    for f in glob.glob('/usr/share/libinput/*.quirks'):
        shutil.copy(f, folder)
    with open(f'{folder}/99-variant.quirks', 'w') as f:
        f.write('[variant]\nMatchUdevType=touchpad\nMatchBus=usb\nMatchVendor=0x05AC\nMatchProduct=0x0340\n'
                f'AttrTouchSizeRange={size}\n' + 'ModelLenovoX1Gen6Touchpad=1\n' * no_jump_filter)
    os.environ['LIBINPUT_QUIRKS_DIR'] = folder
    context = create(C.byref(interface), None)
    device = add(context, path.encode())
    shutil.rmtree(folder)
    if not device:
        sys.exit(f'Cannot open {path}. Run with sudo.')
    return context


def main():
    path = find_trackpad()
    contexts = {name: make_context(path, *v) for name, v in VARIANTS.items()}
    raw = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
    out(device=path)
    print(f'Recording for {SECONDS} seconds. Go!', file=sys.stderr)
    end = time.monotonic() + SECONDS
    poll = select.poll()
    poll.register(raw, select.POLLIN)
    for context in contexts.values():
        poll.register(get_fd(context), select.POLLIN)
    while time.monotonic() < end:
        for fd, _ in poll.poll(200):
            if fd == raw:
                data = os.read(raw, 24 * 256)
                for sec, usec, kind, code, value in struct.iter_unpack('qqHHi', data):
                    if kind == 3 and code in ABS:
                        out(t=sec * 1000000 + usec, k=ABS[code], v=value)
                    elif kind == 0:
                        out(t=sec * 1000000 + usec, k='sync', v=code)
        for name, context in contexts.items():
            dispatch(context)
            while event := get_event(context):
                kind = get_type(event)
                if kind in GESTURES:
                    g = as_gesture(event)
                    record = dict(c=name, g=GESTURES[kind], t=g_time(g), n=g_fingers(g))
                    if GESTURES[kind] in ('swipe', 'pinch'):
                        record.update(dx=round(g_dx(g), 2), dy=round(g_dy(g), 2))
                    if GESTURES[kind].endswith('-end'):
                        record['cancelled'] = g_cancelled(g)
                    out(**record)
                elif kind == SCROLL_FINGER:
                    p = as_pointer(event)
                    out(c=name, g='scroll', t=p_time(p), d=[round(p_scroll(p, a), 2) if p_has(p, a) else None for a in (0, 1)])
                destroy(event)
    print('Done.', file=sys.stderr)


main()
