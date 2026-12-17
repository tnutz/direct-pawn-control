"""A picture of the game's window only, without bringing it to the front: PrintWindow with PW_RENDERFULLCONTENT copies the
window's own image from the desktop compositor, so nothing lying over it (other windows, the Alt+Tab switcher) is ever in it.
Use this instead of shot.py whenever the person is at the PC. python winshot.py out.png [width]"""
import ctypes
import ctypes.wintypes as W
import sys
import time

from PIL import Image, ImageStat

import dpctest as T
import shot

u, g = ctypes.windll.user32, ctypes.windll.gdi32
for f, res, args in ((u.GetDC, W.HDC, [W.HWND]), (u.ReleaseDC, ctypes.c_int, [W.HWND, W.HDC]), (g.CreateCompatibleDC, W.HDC, [W.HDC]),
                     (g.CreateCompatibleBitmap, W.HBITMAP, [W.HDC, ctypes.c_int, ctypes.c_int]), (g.SelectObject, W.HGDIOBJ, [W.HDC, W.HGDIOBJ]),
                     (u.PrintWindow, W.BOOL, [W.HWND, W.HDC, W.UINT]), (g.DeleteObject, W.BOOL, [W.HGDIOBJ]), (g.DeleteDC, W.BOOL, [W.HDC]),
                     (g.GetDIBits, ctypes.c_int, [W.HDC, W.HBITMAP, W.UINT, W.UINT, ctypes.c_void_p, ctypes.c_void_p, W.UINT])):
    f.restype, f.argtypes = res, args


def grab(width=None, tries=20):
    w = shot.window()
    if not w:
        raise T.TestError("no game window")
    h, _, _, cw, ch = w
    dc = u.GetDC(h)
    mem = g.CreateCompatibleDC(dc)
    bmp = g.CreateCompatibleBitmap(dc, cw, ch)
    old = g.SelectObject(mem, bmp)
    try:
        ok = u.PrintWindow(h, mem, 3)  # client area | full content
        head = (ctypes.c_uint32 * 10)(40, cw, ctypes.c_uint32(-ch & 0xFFFFFFFF).value, 1 | (32 << 16), 0, 0, 0, 0, 0, 0)
        buf = ctypes.create_string_buffer(cw * ch * 4)
        g.SelectObject(mem, old)
        g.GetDIBits(mem, bmp, 0, ch, buf, head, 0)
    finally:
        g.DeleteObject(bmp)
        g.DeleteDC(mem)
        u.ReleaseDC(h, dc)
    im = Image.frombuffer("RGB", (cw, ch), buf, "raw", "BGRX", 0, 1)
    if not ok or max(ImageStat.Stat(im.resize((320, 90))).stddev) < 3:
        # up to two of three copies come back all black while the screen itself never is (ddagrab + blackdetect, 2026-12-16): again
        if tries > 1:
            time.sleep(0.3)
            return grab(width, tries - 1)
        raise T.TestError("the window gave no picture")
    return im.resize((width, ch * width // cw), Image.LANCZOS) if width else im.copy()


if __name__ == "__main__":
    im = grab(int(sys.argv[2]) if len(sys.argv) > 2 else None)
    im.save(sys.argv[1], quality=92)
    print(im.size)
