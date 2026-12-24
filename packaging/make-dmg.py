#!/usr/bin/env python3
"""Wraps Hushfall.app in its installer window. Needs nothing but macOS and Xcode's command line tools.

    packaging/make-dmg.py build/Hushfall.app packaging/background.tiff Resources/Icon/AppIcon.icns dist/Hushfall.dmg
"""
import ctypes, os, plistlib, shutil, struct, subprocess, sys, tempfile

VOLUME = "Hushfall"
WINDOW = (660, 440)          # what the background covers
TITLE_BAR = 28
ICON, TEXT = 112, 13
PLACES = {"Hushfall.app": (170, 222), "Applications": (490, 222)}


def alias(path):
    """The kind of file reference Finder keeps for a window's background."""
    cs = ctypes.CDLL("/System/Library/Frameworks/CoreServices.framework/CoreServices")
    ref, handle, folder = ctypes.create_string_buffer(80), ctypes.c_void_p(), ctypes.c_ubyte()
    if cs.FSPathMakeRef(path.encode(), ref, ctypes.byref(folder)) or cs.FSNewAlias(None, ref, ctypes.byref(handle)):
        raise SystemExit("could not make a reference to the background")
    cs.GetHandleSize.restype = ctypes.c_long
    cs.GetHandleSize.argtypes = [ctypes.c_void_p]
    size = cs.GetHandleSize(handle)
    return ctypes.string_at(ctypes.cast(handle, ctypes.POINTER(ctypes.c_void_p))[0], size)


def record(name, code, kind, data):
    if kind == b"blob":
        data = struct.pack(">I", len(data)) + data
    return (name.lower(), code), struct.pack(">I", len(name)) + name.encode("utf-16-be") + code + kind + data


def ds_store(records):
    """A .DS_Store with one leaf: a buddy allocated file holding a B-tree of records."""
    records = [r for _, r in sorted(records)]
    leaf = struct.pack(">II", 0, len(records)) + b"".join(records)
    page = 12
    while 1 << page < len(leaf):
        page += 1
    tree = struct.pack(">IIIII", 2, 0, len(records), 1, 0x1000)
    # block 0 is the table of blocks, 1 the head of the tree, 2 its only leaf
    blocks = [(2048, 11), (32, 5), (1 << page, page)]
    table = struct.pack(">II", len(blocks), 0)
    table += b"".join(struct.pack(">I", at | bits) for at, bits in blocks).ljust(1024, b"\0")
    table += struct.pack(">IB4sI", 1, 4, b"DSDB", 1)
    free = {n: [1 << n] for n in range(6, 31)}
    for at, bits in blocks[::2]:
        free[bits].remove(at)
    for n in range(32):
        spots = free.get(n, [])
        table += struct.pack(">I", len(spots)) + b"".join(struct.pack(">I", s) for s in spots)
    out = bytearray((1 << page) * 2)
    out[0:32] = struct.pack(">4sIII16s", b"Bud1", 2048, 2048, 2048, b"\0\0\x10\x0c\0\0\0\x87\0\0\x20\x0b\0\0\0\0")
    out[32:32 + len(tree)] = tree
    out[2048:2048 + len(table)] = table
    out[1 << page:(1 << page) + len(leaf)] = leaf
    return struct.pack(">I", 1) + bytes(out)


def layout(background):
    window = {
        "WindowBounds": "{{200, 140}, {%d, %d}}" % (WINDOW[0], WINDOW[1] + TITLE_BAR),
        "ShowSidebar": False, "ShowStatusBar": False, "ShowTabView": False, "ShowToolbar": False, "ShowPathbar": False,
        "ContainerShowSidebar": False, "PreviewPaneVisibility": False, "SidebarWidth": 0,
    }
    view = {
        "viewOptionsVersion": 1, "arrangeBy": "none", "backgroundType": 2, "backgroundImageAlias": alias(background),
        "backgroundColorRed": 1.0, "backgroundColorGreen": 1.0, "backgroundColorBlue": 1.0,
        "gridOffsetX": 0.0, "gridOffsetY": 0.0, "gridSpacing": 100.0, "iconSize": float(ICON), "textSize": float(TEXT),
        "labelOnBottom": True, "showIconPreview": False, "showItemInfo": False, "scrollPositionX": 0.0, "scrollPositionY": 0.0,
    }
    binary = lambda d: plistlib.dumps(d, fmt=plistlib.FMT_BINARY)
    rows = [record(".", b"bwsp", b"blob", binary(window)), record(".", b"icvp", b"blob", binary(view)),
            record(".", b"vSrn", b"long", struct.pack(">I", 1))]
    for name, (x, y) in PLACES.items():
        rows.append(record(name, b"Iloc", b"blob", struct.pack(">IIII", x, y, 0xFFFFFFFF, 0xFFFF0000)))
    return ds_store(rows)


def main(app, background, icon, out):
    run = lambda *c: subprocess.run(c, check=True, stdout=subprocess.PIPE).stdout
    with tempfile.TemporaryDirectory() as tmp:
        tmp = os.path.realpath(tmp)
        rough = os.path.join(tmp, "rough.dmg")
        size = int(run("du", "-sk", app).split()[0]) // 1024 + 24
        run("hdiutil", "create", "-size", f"{size}m", "-fs", "HFS+", "-volname", VOLUME, "-ov", rough)
        # out of the way of a copy that may be open in Finder
        disk = os.path.join(tmp, VOLUME)
        os.mkdir(disk)
        run("hdiutil", "attach", rough, "-nobrowse", "-noautoopen", "-mountpoint", disk)
        try:
            run("ditto", app, os.path.join(disk, "Hushfall.app"))
            os.symlink("/Applications", os.path.join(disk, "Applications"))
            os.mkdir(os.path.join(disk, ".background"))
            picture = os.path.join(disk, ".background", "background.tiff")
            shutil.copyfile(background, picture)
            shutil.copyfile(icon, os.path.join(disk, ".VolumeIcon.icns"))
            run("xcrun", "SetFile", "-a", "C", disk)
            with open(os.path.join(disk, ".DS_Store"), "wb") as f:
                f.write(layout(picture))
            shutil.rmtree(os.path.join(disk, ".fseventsd"), ignore_errors=True)
            run("sync")
        finally:
            run("hdiutil", "detach", disk)
        os.makedirs(os.path.dirname(out) or ".", exist_ok=True)
        run("hdiutil", "convert", rough, "-format", "ULFO", "-ov", "-o", out)


if __name__ == "__main__":
    if len(sys.argv) != 5:
        raise SystemExit(__doc__)
    main(*sys.argv[1:])
