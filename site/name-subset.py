"""Give the reduced studio webfont its own family name under SIL OFL 1.1."""
from fontTools.ttLib import TTFont
from pathlib import Path
import sys

source, dest = map(Path, sys.argv[1:])
font = TTFont(source, recalcTimestamp=False)
names = font["name"]
labels = {1: "DeskCamp", 2: "Bold", 3: "DeskCamp-Bold-1.89-subset",
          4: "DeskCamp Bold", 6: "DeskCamp-Bold", 16: "DeskCamp",
          17: "Bold", 18: "DeskCamp Bold", 21: "DeskCamp", 22: "Bold", 25: "DeskCamp"}
for record in list(names.names):
    if record.nameID in labels:
        names.setName(labels[record.nameID], record.nameID, record.platformID, record.platEncID, record.langID)
font.save(dest)
