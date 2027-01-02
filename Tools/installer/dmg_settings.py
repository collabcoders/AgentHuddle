"""dmgbuild settings for the Agent Huddle drag-to-Applications disk image.

Invoked by `Tools/make-installer.sh` as:

    dmgbuild -s Tools/installer/dmg_settings.py -D app=<path> -D installer_dir=<path> "Agent Huddle" <out.dmg>

`-D app=`/`-D installer_dir=` are the only things the shell script passes in (`defines['app']`/
`defines['installer_dir']`) — dmgbuild `exec()`s this file without `__file__` being defined, so
the background image's own directory has to come in as a define, not be derived here. No
AppleScript/Finder scripting anywhere — dmgbuild writes the .DS_Store and the volume icon
directly.
"""
import os

app = defines.get("app")  # noqa: F821 - `defines` is injected by dmgbuild itself
installer_dir = defines.get("installer_dir")  # noqa: F821
if not app:
    raise SystemExit("dmg_settings.py needs -D app=<path to Agent Huddle.app>")
if not installer_dir:
    raise SystemExit("dmg_settings.py needs -D installer_dir=<path to Tools/installer>")

app_name = os.path.basename(app)

volume_name = "Agent Huddle"
format = "UDZO"
filesystem = "APFS"

files = [app]
symlinks = {"Applications": "/Applications"}

# A plain, fixed window — no toolbar, no sidebar, no status bar.
window_rect = ((100, 100), (600, 400))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
sidebar_width = 0

icon_size = 128
icon_locations = {
    app_name: (150, 190),
    "Applications": (450, 190),
}

background = os.path.join(installer_dir, "background.tiff")
if not os.path.exists(background):
    # Fallback when `tiffutil` wasn't available to combine the @1x/@2x pair into one retina TIFF
    # (make-installer.sh tries that first) — Finder still shows a correct, just non-retina, image.
    background = os.path.join(installer_dir, "background.png")
