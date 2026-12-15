"""Check the saved sketch against the real core breadboard buses."""
from collections import defaultdict
from pathlib import Path
import sys
import xml.etree.ElementTree as ET
from zipfile import ZipFile

with ZipFile(Path(__file__).with_name("esp32_modem.fzz")) as archive:
    sketch = ET.fromstring(archive.read("esp32_modem.fz"))
    esp = ET.fromstring(archive.read("part.ModemDOITESP32V1_30.fzp"))
    pins = {c.get("id"): c.get("name") for c in esp.findall("connectors/connector")}
    assert len(pins) == 30
    for view in ("breadboard", "pcb", "schematic"):
        svg = ET.fromstring(archive.read(f"svg.{view}.ModemDOITESP32V1_30.svg"))
        assert {p+"pin" for p in pins} <= {e.get("id") for e in svg.iter()}

items = {i.get("modelIndex"): i.findtext("title") for i in sketch.find("instances")}
edges = set()
graph = defaultdict(set)
board = ET.parse(Path(sys.argv[1]) / "core/breadboard2.fzp")
holes = set()
for bus in board.findall("buses/bus"):
    for m in bus:
        hole = m.get("connectorId")
        holes.add(hole)
        graph["BB", hole].add(("BB", bus.get("id")))
        graph["BB", bus.get("id")].add(("BB", hole))

for item in sketch.find("instances"):
    name = item.findtext("title")
    if name.startswith("Wire"):
        for i in range(2):
            graph[name, f"connector{i}"].add((name, f"connector{1-i}"))
    for c in item.findall("views/breadboardView/connectors/connector"):
        a = name, c.get("connectorId")
        if name == "BB":
            assert a[1] in holes and len(c.find("connects")) == 1, a
        for link in c.find("connects"):
            b = items[link.get("modelIndex")], link.get("connectorId")
            edges.add((a, b))
            graph[a].add(b)
assert edges == {(b, a) for a, b in edges}

# Connector numbers are zero-based except for U1, which uses DIP pin numbers.
nets = set()
seen = set()
for start in graph:
    todo = [start]
    net = set()
    while todo:
        a = todo.pop()
        if a in seen:
            continue
        seen.add(a)
        todo.extend(graph[a])
        name, cid = a
        if name == "BB" or name.startswith("Wire"):
            continue
        pin = pins[cid] if name in ("A", "B") else int(cid[9:]) + (name == "U1")
        net.add(f"{name}.{pin}")
    if net:
        nets.add(" ".join(sorted(net)))

expected = [
    "A.VIN U1.8 C4.1",
    "A.GND B.GND U1.4 C4.0 R7.0 C3.0 RV1.0 LED0.0 LED1.0 LED2.0 LED3.0",
    "A.3V3 R6.0 RV1.2", "A.D35 RV1.1", "A.D18 B.D19",
    "A.D25 R2.0", "A.D26 R3.0", "R2.1 R3.1 Rf.1 Cf.1 U1.2",
    "R6.1 R7.1 C3.1 U1.5", "U1.6 U1.7 U1.3", "U1.1 Rf.0 Cf.0 R8.0",
    "R8.1 D1.1 B.D34", "D1.0 B.3V3",
]
for bit, gpio in enumerate(["D4", "RX2", "TX2", "D5"]):
    expected.extend([f"B.{gpio} RL{bit}.0", f"RL{bit}.1 LED{bit}.1"])
wanted = {" ".join(sorted(line.split())) for line in expected}
assert nets == wanted, (nets - wanted, wanted - nets)
print(f"Verified {len(nets)} nets and {len(edges)//2} reciprocal connections.")
