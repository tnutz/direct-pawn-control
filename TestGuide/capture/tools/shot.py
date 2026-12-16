"""One screenshot of the game's window only (never the rest of the desktop). python shot.py out.png

Brings the game to the front first and checks it is, then copies its client area with ffmpeg's ddagrab (desktop
duplication: sees a borderless DX12 game, where GDI often gives black). Refuses a black picture.
"""
import ctypes
import ctypes.wintypes as W
import os
import subprocess
import sys
import tempfile
import time

from PIL import Image, ImageStat

import bench
import dpctest as T

u = ctypes.windll.user32
try:
    ctypes.windll.shcore.SetProcessDpiAwareness(2)
except OSError:
    pass


def window():
    pid, found = T.game_pid(), []

    @ctypes.WINFUNCTYPE(ctypes.c_bool, ctypes.c_void_p, ctypes.c_void_p)
    def cb(h, _):
        p = ctypes.c_ulong()
        u.GetWindowThreadProcessId(ctypes.c_void_p(h), ctypes.byref(p))
        if p.value == pid and u.IsWindowVisible(ctypes.c_void_p(h)):
            r = W.RECT()
            u.GetClientRect(ctypes.c_void_p(h), ctypes.byref(r))
            if r.right > 600:
                pt = W.POINT(0, 0)
                u.ClientToScreen(ctypes.c_void_p(h), ctypes.byref(pt))
                found.append((h, pt.x, pt.y, r.right, r.bottom))
        return True
    u.EnumWindows(cb, 0)
    return found[0] if found else None


def front():
    p = ctypes.c_ulong()
    u.GetWindowThreadProcessId(ctypes.c_void_p(u.GetForegroundWindow()), ctypes.byref(p))
    return p.value == T.game_pid()


def close_menu():
    """REFramework's own menu opens after a restart; the game must be in front."""
    if T.lua("return tostring(reframework:is_drawing_ui())") == "true":
        bench.press("INSERT")
        time.sleep(1.0)


def shot(out, width=None):
    if not front():
        bench.focus_game(T.game_pid())
        time.sleep(0.6)
    if not front():
        raise T.TestError("the game is not in front: no picture taken")
    close_menu()
    w = window()
    if not w:
        raise T.TestError("no game window")
    _, x, y, cw, ch = w
    raw = os.path.join(tempfile.gettempdir(), "dpc_shot.png")
    why = []
    for idx in range(3):
        mon = monitors()
        if idx >= len(mon):
            break
        mx, my, mw, mh = mon[idx]
        if not (mx <= x < mx + mw and my <= y < my + mh):
            continue
        for out_i in [idx] + [i for i in range(len(mon)) if i != idx]:
            p = subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "lavfi", "-i",
                                "ddagrab=output_idx=%d:draw_mouse=0:framerate=10:video_size=%dx%d:offset_x=%d:offset_y=%d,hwdownload,format=bgra"
                                % (out_i, cw & ~1, ch & ~1, x - mx, y - my), "-frames:v", "1", raw], capture_output=True, text=True, timeout=30)
            if p.returncode == 0:
                im = Image.open(raw).convert("RGB")
                if max(ImageStat.Stat(im).stddev) > 3:
                    if width:
                        im = im.resize((width, im.height * width // im.width), Image.LANCZOS)
                    im.save(out, quality=92)
                    os.remove(raw)
                    return im.size
                why.append("output %d black" % out_i)
            else:
                why.append("output %d: %s" % (out_i, p.stderr.strip()[-160:]))
    raise T.TestError("no picture: %s" % why)


def record(out, secs, fps=15, width=2560):
    """Starts a clip of the game's window (the game must fill its monitor); returns the process: call .wait()."""
    if not front():
        bench.focus_game(T.game_pid())
        time.sleep(0.6)
    if not front():
        raise T.TestError("the game is not in front: no clip recorded")
    close_menu()
    _, x, y, cw, ch = window()
    if (x, y, cw, ch) not in monitors():
        raise T.TestError("the game does not fill its monitor: no clip recorded")
    return subprocess.Popen(["ffmpeg", "-y", "-loglevel", "error", "-f", "lavfi", "-i",
                             "ddagrab=output_idx=0:draw_mouse=0:framerate=%d,hwdownload,format=bgra,scale=%d:-2" % (fps, width),
                             "-t", str(secs), "-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-pix_fmt", "yuv420p",
                             "-movflags", "+faststart", out])


def frames(clip, times, out, width=1600):
    """One picture with the clip's frames at these seconds, under each other."""
    ims = []
    for t in times:
        p = os.path.join(tempfile.gettempdir(), "dpc_frame.png")
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-ss", str(t), "-i", clip, "-frames:v", "1", p], check=True)
        im = Image.open(p).convert("RGB")
        ims.append(im.resize((width, im.height * width // im.width), Image.LANCZOS))
    sheet = Image.new("RGB", (width, sum(i.height + 8 for i in ims)))
    y = 0
    for i in ims:
        sheet.paste(i, (0, y))
        y += i.height + 8
    sheet.save(out, quality=92)


def monitors():
    out = []

    @ctypes.WINFUNCTYPE(ctypes.c_bool, ctypes.c_void_p, ctypes.c_void_p, ctypes.POINTER(W.RECT), ctypes.c_void_p)
    def cb(_h, _d, r, _l):
        out.append((r[0].left, r[0].top, r[0].right - r[0].left, r[0].bottom - r[0].top))
        return True
    u.EnumDisplayMonitors(None, None, cb, 0)
    return out


if __name__ == "__main__":
    try:
        print(monitors(), window(), shot(sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else None))
    except T.TestError as e:
        print("FAILED:", e)
        sys.exit(1)
