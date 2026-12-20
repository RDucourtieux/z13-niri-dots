#!/usr/bin/env python3
"""Maintain _NET_CLIENT_LIST on the X root window.

xwayland-satellite (used by niri) does not publish _NET_CLIENT_LIST, and
Dofus 3's ScreenManager needs it to find its own window; without it the game
crashes at startup (ArgumentOutOfRangeException in DisplayConfiguration).
This keeps the property set to the viewable top-level windows.
"""
import ctypes
import ctypes.util
import sys
import time

x = ctypes.CDLL(ctypes.util.find_library("X11") or "libX11.so.6")
c_ulong, c_void_p, c_int, c_uint = ctypes.c_ulong, ctypes.c_void_p, ctypes.c_int, ctypes.c_uint

x.XOpenDisplay.restype = c_void_p
x.XOpenDisplay.argtypes = [ctypes.c_char_p]
x.XDefaultRootWindow.restype = c_ulong
x.XDefaultRootWindow.argtypes = [c_void_p]
x.XInternAtom.restype = c_ulong
x.XInternAtom.argtypes = [c_void_p, ctypes.c_char_p, c_int]
x.XQueryTree.argtypes = [c_void_p, c_ulong, ctypes.POINTER(c_ulong), ctypes.POINTER(c_ulong),
                         ctypes.POINTER(ctypes.POINTER(c_ulong)), ctypes.POINTER(c_uint)]
x.XChangeProperty.argtypes = [c_void_p, c_ulong, c_ulong, c_ulong, c_int, c_int, c_void_p, c_int]
x.XFree.argtypes = [c_void_p]
x.XFlush.argtypes = [c_void_p]
x.XSetErrorHandler.argtypes = [c_void_p]


class XWindowAttributes(ctypes.Structure):
    _fields_ = [("x", c_int), ("y", c_int), ("width", c_int), ("height", c_int),
                ("border_width", c_int), ("depth", c_int), ("visual", c_void_p),
                ("root", c_ulong), ("class_", c_int), ("bit_gravity", c_int),
                ("win_gravity", c_int), ("backing_store", c_int),
                ("backing_planes", c_ulong), ("backing_pixel", c_ulong),
                ("save_under", c_int), ("colormap", c_ulong), ("map_installed", c_int),
                ("map_state", c_int), ("all_event_masks", ctypes.c_long),
                ("your_event_mask", ctypes.c_long), ("do_not_propagate_mask", ctypes.c_long),
                ("override_redirect", c_int), ("screen", c_void_p)]


x.XGetWindowAttributes.argtypes = [c_void_p, c_ulong, ctypes.POINTER(XWindowAttributes)]

# Ignore BadWindow errors from windows that vanish between calls.
ERRHANDLER = ctypes.CFUNCTYPE(c_int, c_void_p, c_void_p)(lambda d, e: 0)
x.XSetErrorHandler(ERRHANDLER)

IS_VIEWABLE = 2


def main():
    dpy = x.XOpenDisplay(None)
    if not dpy:
        sys.exit("cannot open X display")
    root = x.XDefaultRootWindow(dpy)
    prop = x.XInternAtom(dpy, b"_NET_CLIENT_LIST", 0)
    xa_window = 33  # XA_WINDOW
    last = None
    while True:
        r, p, n = c_ulong(), c_ulong(), c_uint()
        kids = ctypes.POINTER(c_ulong)()
        wins = []
        if x.XQueryTree(dpy, root, ctypes.byref(r), ctypes.byref(p), ctypes.byref(kids), ctypes.byref(n)):
            attrs = XWindowAttributes()
            for i in range(n.value):
                w = kids[i]
                if x.XGetWindowAttributes(dpy, w, ctypes.byref(attrs)) and \
                        attrs.map_state == IS_VIEWABLE and not attrs.override_redirect:
                    wins.append(w)
            if kids:
                x.XFree(kids)
        if wins != last:
            arr = (c_ulong * len(wins))(*wins)
            x.XChangeProperty(dpy, root, prop, xa_window, 32, 0, arr, len(wins))
            x.XFlush(dpy)
            last = wins
        time.sleep(0.25)


if __name__ == "__main__":
    main()
