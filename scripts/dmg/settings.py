# The disk image's window, read by dmgbuild (scripts/make-dmg.sh). Its size and the
# icon places go together with scripts/dmg/background.swift.
import os

app = defines["app"]  # noqa: F821
link = defines["link"]  # noqa: F821

files = [app, link]
symlinks = {"Applications": "/Applications"}  # drag-to-install; Sparkle ignores the symlink

format = "UDZO"
filesystem = "HFS+"

background = defines["background"]  # noqa: F821
window_rect = ((200, 200), (600, 346))
default_view = "icon-view"
show_status_bar = show_tab_view = show_toolbar = show_pathbar = show_sidebar = False
arrange_by = None
icon_size = 128
text_size = 13
# Room is left at the bottom: Finder keeps its path bar there for those who turned it on.
icon_locations = {
    "Trove.app": (180, 100),
    "Applications": (420, 100),
    os.path.basename(link): (300, 198),
}
