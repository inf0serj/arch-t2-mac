#!/usr/bin/env python3
"""Make text consoles visible.

On a MacBookPro16,1 the kernel leaves text consoles on the "dummy" device when the Intel
driver replaces the boot-time screen driver, so they work but draw nothing. This runs as
root before the login prompt: it attaches the consoles to the screen, then asks for a
redraw until the console's picture is shown. Gives up after about 10 seconds.
Usage: console-redraw.py ttyN
"""
import fcntl, glob, re, sys, syslog, time

KDSETMODE, KD_TEXT, KD_GRAPHICS = 0x4B3A, 0, 1
FBIOBLANK, BLANK_OFF, BLANK_POWERDOWN = 0x4611, 0, 4


def read(path):
    try:
        with open(path) as f:
            return f.read()
    except OSError:
        return ''


def owners():
    """Programs whose pictures are on active screens."""
    found = set()
    for path in glob.glob('/sys/kernel/debug/dri/*:*/state'):
        for part in re.split(r'\n(?=\w)', read(path)):
            if part.startswith('plane') and not re.search(r'crtc=\(null\)', part):
                found.update(re.findall(r'allocated by = (.+)', part))
    return found


def ioctl(path, request, value):
    try:
        with open(path, 'w') as f:
            fcntl.ioctl(f, request, value)
    except OSError as e:
        syslog.syslog(f'{path}: {e.strerror}')


def attach():
    for folder in glob.glob('/sys/class/vtconsole/vtcon*'):
        if 'frame buffer' in read(f'{folder}/name') and read(f'{folder}/bind').strip() == '0':
            try:
                with open(f'{folder}/bind', 'w') as f:
                    f.write('1')
            except OSError as e:
                syslog.syslog(f'{folder}: {e.strerror}')
            syslog.syslog(f'attached consoles to the screen, bind={read(f"{folder}/bind").strip()}')


def redraw(tty, attempt):
    if attempt % 2:
        for mode in (BLANK_POWERDOWN, BLANK_OFF):
            for fb in glob.glob('/dev/fb*'):
                ioctl(fb, FBIOBLANK, mode)
            time.sleep(.3)
    else:
        ioctl(f'/dev/{tty}', KDSETMODE, KD_GRAPHICS)
        ioctl(f'/dev/{tty}', KDSETMODE, KD_TEXT)


def main():
    tty = sys.argv[1]
    syslog.openlog('console-redraw')
    time.sleep(.5)
    attach()
    for attempt in range(1, 11):
        if read('/sys/class/tty/tty0/active').strip() != tty:
            return
        now = owners()
        syslog.syslog(f'{tty}, try {attempt}, on screen: {", ".join(sorted(now)) or "unknown"}')
        if '[fbcon]' in now:
            return
        redraw(tty, attempt)
        time.sleep(.7)
    syslog.syslog(f'{tty}: gave up')


if __name__ == '__main__':
    main()
