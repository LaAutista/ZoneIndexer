"""Fluorine and MO2 pre-launch catalog integration."""
import logging
import os
from pathlib import Path
import shutil

import mobase

from .discovery import refresh, DATA, HEADER


class ZoneIndexerDiscovery(mobase.IPlugin):
    def init(self, organizer):
        self.organizer = organizer
        organizer.onAboutToRun(self.before_launch)
        return True

    def name(self):
        return "Zone Indexer Discovery"

    def localizedName(self):
        return self.name()

    def author(self):
        return "Zone Indexer"

    def description(self):
        return "Discover inventory records in the selected S.T.A.L.K.E.R. 2 profile."

    def version(self):
        return mobase.VersionInfo(1, 0, 0)

    def settings(self):
        return [mobase.PluginSetting("repak", "Path to the repak executable", "")]

    def before_launch(self, executable, *args):
        game = self.organizer.managedGame()
        if game.gameShortName() != "stalker2heartofchornobyl":
            return True
        filename = str(executable).replace("\\", "/").rsplit("/", 1)[-1].lower()
        if filename not in ("stalker2.exe", "stalker2-win64-shipping.exe"):
            return True
        mods = self.organizer.modList()
        folders = []
        for name in mods.allModsByProfilePriority():
            if mods.state(name) & mobase.ModState.ACTIVE:
                mod = mods.getMod(name)
                if mod:
                    folders.append(Path(mod.absolutePath()))
        overwrite = Path(self.organizer.overwritePath())
        folders = [folder for folder in folders if folder != overwrite]
        if not any((folder / DATA).is_file() for folder in folders):
            return True
        try:
            program = self.organizer.pluginSetting(self.name(), "repak") or shutil.which("repak")
            if not program:
                bundled = Path(__file__).with_name("repak.exe" if os.name == "nt" else "repak")
                program = str(bundled)
            refresh(Path(game.gameDirectory().absolutePath()), folders, overwrite, program)
        except Exception:
            logging.getLogger(__name__).exception("Zone Indexer could not refresh the profile catalog")
            # Keep an unrelated catalog or a user-owned overwrite untouched.
            target = overwrite / DATA
            if target.is_file():
                with target.open(encoding="utf-8", errors="replace") as stream:
                    owned = stream.readline().startswith(HEADER)
                if owned:
                    target.unlink()
        return True


def createPlugin():
    return ZoneIndexerDiscovery()
