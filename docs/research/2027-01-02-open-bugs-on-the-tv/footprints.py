#!/usr/bin/env python3
"""The footprints in an Instruments recording (Activity Monitor template, all processes): one line a sample,

  m <seconds since 1970> <app> <GPU process> <network process> <DTServiceHub> <pid>:<web content process> ...

in megabytes of physical footprint, the kernel's number, which the memory limit counts. DTServiceHub is the
service on the TV that records: it keeps memory after each recording. Otherwise as
../2027-01-01-fewer-pixels/footprints.py.

  python3 footprints.py <recording.trace>
"""
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from collections import defaultdict
from datetime import datetime

trace = sys.argv[1]
WANTED = {"Browser": 0, "com.apple.WebKit.GPU": 1, "com.apple.WebKit.Networking": 2, "DTServiceHub": 3}


def export(*arguments):
    return subprocess.run(["xcrun", "xctrace", "export", "--input", trace, *arguments], check=True, capture_output=True, text=True).stdout


toc = ET.fromstring(export("--toc"))
began = datetime.fromisoformat(toc.findtext(".//start-date")).timestamp()
samples = defaultdict(lambda: [0, 0, 0, 0, {}])
with tempfile.TemporaryFile() as file:
    subprocess.run(["xcrun", "xctrace", "export", "--input", trace, "--xpath",
                    '/trace-toc/run[@number="1"]/data/table[@schema="sysmon-process"]'], check=True, stdout=file, stderr=subprocess.DEVNULL)
    file.seek(0)
    known, columns = {}, []
    for _, element in ET.iterparse(file):
        if "id" in element.attrib:
            known[element.attrib["id"]] = (element.attrib.get("fmt"), element.text)
        if element.tag == "col":
            columns.append(element.findtext("mnemonic"))
        elif element.tag == "row":
            values = [known[c.attrib["ref"]] if "ref" in c.attrib else (c.attrib.get("fmt"), c.text) for c in element]
            row = dict(zip(columns, values))
            name, _, pid = row["process"][0].rpartition(" (")
            bytes_ = row["memory-physical-footprint"][1]
            if bytes_ and (name in WANTED or "WebContent" in name):
                sample = samples[round(int(row["time"][1]) / 1e9, 1)]
                if name in WANTED:
                    sample[WANTED[name]] += int(bytes_) / 1048576
                else:
                    sample[4][pid.rstrip(")")] = int(bytes_) / 1048576
            element.clear()
for at, (app, gpu, network, service, pages) in sorted(samples.items()):
    print("\t".join(["m", f"{began + at:.1f}", f"{app:.0f}", f"{gpu:.0f}", f"{network:.0f}", f"{service:.0f}"] + [f"{p}:{mb:.0f}" for p, mb in pages.items()]))
