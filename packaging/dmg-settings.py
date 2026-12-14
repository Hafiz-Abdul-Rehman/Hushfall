# dmgbuild layout for the Hushfall installer window.
# Used by package.sh:  dmgbuild -s packaging/dmg-settings.py -D app=... -D background=... -D icon=... "Hushfall" out.dmg
app = defines["app"]
format = "UDZO"
filesystem = "HFS+"
files = [app]
symlinks = {"Applications": "/Applications"}
icon = defines["icon"]                 # the disk's own icon in Finder
background = defines["background"]     # retina TIFF (1x + 2x)
window_rect = ((200, 140), (660, 440))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
show_icon_preview = False
icon_size = 112
text_size = 13
arrange_by = None
icon_locations = {
    "Hushfall.app": (170, 222),
    "Applications": (490, 222),
}
