"""Regenerate the Finder layout with 'uv run --with ds-store==1.3.4 scripts/dmg-layout.py'.

Keep the template in Git so packaging needs neither Finder automation nor pip.
"""

from pathlib import Path

from ds_store import DSStore


with DSStore.open(str(Path(__file__).with_suffix(".DS_Store")), "w+") as layout:
    layout["."]["vSrn"] = ("long", 1)
    layout["."]["bwsp"] = {
        "WindowBounds": "{{200, 160}, {480, 320}}",
        "ShowToolbar": False,
        "ShowSidebar": False,
        "ShowStatusBar": False,
        "ShowPathbar": False,
        "ShowTabView": False,
    }
    layout["."]["icvp"] = {
        "viewOptionsVersion": 1,
        "backgroundType": 0,
        "backgroundColorRed": 1.0,
        "backgroundColorGreen": 1.0,
        "backgroundColorBlue": 1.0,
        "gridOffsetX": 0.0,
        "gridOffsetY": 0.0,
        "gridSpacing": 100.0,
        "scrollPositionX": 0.0,
        "scrollPositionY": 0.0,
        "arrangeBy": "none",
        "iconSize": 80.0,
        "textSize": 13.0,
        "labelOnBottom": True,
        "showIconPreview": True,
        "showItemInfo": False,
    }
    layout["."]["icvl"] = ("type", b"icnv")
    layout["NotchPilot.app"]["Iloc"] = (124, 72)
    layout["Applications"]["Iloc"] = (356, 72)
    layout["安装说明.txt"]["Iloc"] = (240, 202)
