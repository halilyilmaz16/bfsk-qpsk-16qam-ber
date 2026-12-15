"""Build the A -> B breadboard sketch with Python 3.9+ (standard library)."""
from pathlib import Path
import xml.etree.ElementTree as ET
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

MODULE = "ModemDOITESP32V1_30"
PINS = ("EN VP VN D34 D35 D32 D33 D25 D26 D27 D14 D12 D13 GND VIN "
        "D23 D22 TX0 RX0 D21 D19 D18 D5 TX2 RX2 D4 D2 D15 GND 3V3").split()


def add(parent, tag, content=None, **attrs):
    node = ET.SubElement(parent, tag, {k: str(v) for k, v in attrs.items()})
    node.text = content
    return node


def xml(root):
    ET.indent(root)
    return ET.tostring(root, encoding="utf-8", xml_declaration=True)


def pin(i):
    return (5 + 100 * (i // 15), 35 + 10 * (i % 15))


def esp32():
    part = ET.Element("module", moduleId=MODULE, fritzingVersion="1.0.1")
    add(part, "version", "1")
    add(part, "title", "DOIT ESP32 DevKit V1 (30 pins)")
    add(part, "label", "ESP")
    props = add(part, "properties")
    add(props, "property", "ESP32 DevKit V1 modem", name="family")
    add(props, "property", "30 pin", name="package")
    views = add(part, "views")
    images = {}
    for view in ("icon", "breadboard", "schematic", "pcb"):
        kind = "breadboard" if view == "icon" else view
        layers = add(add(views, view+"View"), "layers", image=f"{kind}/{MODULE}.svg")
        for layer in (["silkscreen", "copper0", "copper1"] if view == "pcb" else [view]):
            add(layers, "layer", layerId=layer)
        if view != "icon":
            images[view] = ET.Element("svg", xmlns="http://www.w3.org/2000/svg",
                                      width="1.1in", height="2in", viewBox="0 0 110 200")

    def rect(g, x, y, w, h, color, **attrs):
        return add(g, "rect", x=x, y=y, width=w, height=h, fill=color, **attrs)

    def label(g, x, y, text, size=5, color="white", anchor="middle"):
        add(g, "text", text, x=x, y=y, fill=color,
            **{"font-family": "Arial", "font-size": size, "text-anchor": anchor})

    bb = add(add(images["breadboard"], "g", id="icon"), "g", id="breadboard")
    rect(bb, 0, 0, 110, 200, "#142733", rx=5)
    for x in (6, 104):
        for y in (6, 194):
            add(bb, "circle", cx=x, cy=y, r=3, fill="#eee", stroke="#ab955c")
    rect(bb, 23, 0, 64, 24, "#165046")
    add(bb, "path", d="M30 21V5H40V15H50V5H60V15H70V5H80V21",
        stroke="#c3a252", fill="none", **{"stroke-width": 2})
    rect(bb, 23, 24, 64, 65, "#bac2c6", rx=2)
    label(bb, 55, 54, "ESP32", 12, "#27353b")
    label(bb, 55, 65, "WROOM-32", 6, "#27353b")
    label(bb, 55, 108, "DOIT", 10)
    label(bb, 55, 118, "DEVKIT V1", 6)
    rect(bb, 44, 133, 22, 22, "#080e12")
    label(bb, 55, 146, "UART", 5, "#ccc")
    for x, text in [(30, "EN"), (80, "BOOT")]:
        rect(bb, x-6, 164, 12, 13, "#ccc")
        add(bb, "circle", cx=x, cy=170, r=4, fill="#333")
        label(bb, x, 184, text)
    rect(bb, 40, 178, 30, 22, "#b7babe")
    rect(bb, 43, 197, 24, 3, "#444")
    sch = add(images["schematic"], "g", id="schematic")
    rect(sch, 10, 15, 90, 170, "white", stroke="black")
    label(sch, 55, 100, "ESP32", 8, "black")
    silk = add(images["pcb"], "g", id="silkscreen")
    rect(silk, 1, 1, 108, 198, "none", stroke="white")
    rect(silk, 40, 178, 30, 21, "none", stroke="white")
    pads = add(add(images["pcb"], "g", id="copper1"), "g", id="copper0")
    connectors = add(part, "connectors")
    for i, name in enumerate(PINS):
        cid = f"connector{i}"
        x, y = pin(i)
        side = 1 if i < 15 else -1
        cv = add(add(connectors, "connector", id=cid, name=name, type="male"), "views")
        for view in images:
            v = add(cv, view+"View")
            for layer in (["copper0", "copper1"] if view == "pcb" else [view]):
                add(v, "p", layer=layer, svgId=cid+"pin")
        rect(bb, x-3, y-3, 6, 6, "#d9b65c", id=cid+"pin")
        rect(bb, x-1.5, y-1.5, 3, 3, "#443b27")
        rect(sch, x-5, y-.5, 10, 1, "black", id=cid+"pin")
        for g, color in [(bb, "white"), (sch, "black")]:
            label(g, x+side*7, y+1.7, name, 5, color, "start" if side == 1 else "end")
        add(pads, "circle", id=cid+"pin", cx=x, cy=y, r=2.9, stroke="#f7bd13",
            fill="none", **{"stroke-width": 1.8})
    bus = add(add(part, "buses"), "bus", id="ground")
    for i in (13, 28):
        add(bus, "nodeMember", connectorId=f"connector{i}")
    yield f"part.{MODULE}.fzp", xml(part)
    for view, svg in images.items():
        yield f"svg.{view}.{MODULE}.svg", xml(svg)


# Positions use the 0.1 inch hole grid, with column 1 at x=1 and Z at y=0.
ROWS = dict(zip("ZYJIHGFEDCBAXW", [0, 1, 4, 5, 6, 7, 8, 11, 12, 13, 14, 15, 18, 19]))
root = ET.Element("module", fritzingVersion="1.0.1")
add(add(root, "views"), "view", name="breadboardView", backgroundColor="#ffffff",
    gridSize="0.1in", showGrid=0, alignToGrid=1)
instances = add(root, "instances")
parts = {}
ports = {}
positions = {}


def xy(x, y):
    return dict(x=round(9*x, 5), y=round(9*y, 5))


def place(name, module, x, y, props=None, **geometry):
    index = len(parts)+1
    item = add(instances, "instance", moduleIdRef=module, modelIndex=index)
    for k, v in (props or {}).items():
        add(item, "property", name=k, value=v)
    add(item, "title", name)
    level = 1 if name == "BB" else 3 if module == "WireModuleID" else 2
    layer = ["", "breadboardbreadboard", "breadboard", "breadboardWire"][level]
    view = add(add(item, "views"), "breadboardView", layer=layer)
    add(view, "geometry", **xy(x, y), z=level+.5+index/10000, **geometry)
    parts[name] = (index, layer, view)
    return view


def port(key, leg=None):
    if key in ports:
        return ports[key]
    name, n = key if isinstance(key, tuple) else ("BB", key)
    index, layer, view = parts[name]
    cs = view.find("connectors")
    if cs is None:
        cs = add(view, "connectors")
    cid = "pin"+n if name == "BB" else f"connector{n}"
    attrs = dict(connectorId=cid, layer=layer)
    c = add(cs, "connector", **attrs)
    add(c, "geometry", **xy(*(leg[:2] if leg else (0, 0))))
    if leg:
        path = add(c, "leg")
        for point in [(0, 0), leg[2:]]:
            add(path, "point", **xy(*point))
            add(path, "bezier")
    ports[key] = (add(c, "connects"), dict(modelIndex=index, **attrs))
    return ports[key]


def connect(a, b, leg=None):
    if any(isinstance(k, str) and k in ports for k in (a, b)):
        raise ValueError(f"Occupied hole: {a}, {b}")
    ca, aa = port(a, leg)
    cb, ab = port(b)
    add(ca, "connect", **ab)
    add(cb, "connect", **aa)


def pos(key):
    if isinstance(key, tuple):
        return positions[key]
    x, row = int(key[:-1]), key[-1]
    if row in "WXYZ":
        assert 3 <= x <= 61 and x % 6 != 2
    assert 1 <= x <= 63
    return x, ROWS[row]


def jumper(a, b, color, *bends):
    points = [pos(a), *bends, pos(b)]
    for (x, y), (u, v) in zip(points, points[1:]):
        name = f"Wire{len(parts)}"
        view = place(name, "WireModuleID", x, y, x1=0, y1=0,
                     x2=9*(u-x), y2=9*(v-y), wireFlags=64)
        add(view, "wireExtras", mils="22.2222", color=color, opacity=1, banded=0)
        connect(a, (name, 0))
        a = (name, 1)
    connect(a, b)


# Flexible lead origins measured from the core SVGs, in tenths of an inch.
LEADS = {
    "R": ("ResistorModuleID", .291, 4.0007, .5045),
    "D": ("145554CBFC44diode", 2.094/7.2, 27.785/7.2, 3.63/7.2),
    "C": ("100milCeramicCapacitorModuleID", .441, 1.4433, 2.4827),
    "L": ("5mmColorLEDModuleID", .6287, 1.629, 4.0565),
}


def pair(name, a, b, value=None, offset=(0, 0)):
    kind = name[0]
    module, left, right, y = LEADS[kind]
    props = {}
    if kind == "R":
        props = {"resistance": value, "pin spacing": "400 mil"}
    if kind == "C":
        props = {"capacitance": value}
    x0 = (pos(a)[0]+pos(b)[0]-left-right)/2 + offset[0]
    y0 = pos(a)[1]-y + offset[1]
    place(name, module, x0, y0, props)
    for i, (x, hole) in enumerate([(left, a), (right, b)]):
        u, v = pos(hole)
        connect((name, i), hole, (x, y, u-x0-x, v-y0-y))


place("BB", "Breadboard-RSR03MB102-ModuleID", 1-10.92/7.2, -1)
for board, x in [("A", -20), ("B", 73)]:
    place(board, MODULE, x-.5, -.5)
    for i in range(30):
        u, v = pin(i)
        positions[board, i] = (x+u/10-.5, v/10-.5)

place("U1", "a59353bd0db0225dc22770e292c622f3", 24.5, 7.85)
for i, h in enumerate("25E 26E 27E 28E 28F 27F 26F 25F".split()):
    connect(("U1", i), h)
place("RV1", "alps-starter-pot9mm", 5-7.41/7.2, 6-59.47/7.2,
      {"maximum resistance": "10kΩ"})
for i in range(3):
    connect(("RV1", i), f"{5+i}H")

red, black, orange = "#df3032", "#292f37", "#ed8119"
green, blue, violet, cyan = "#148450", "#215cc6", "#8b3cb0", "#009ca7"

# Rails Y = +5 V, W = A's 3V3, Z/X = ground.
jumper(("A", 14), "11Y", red, (-24, 17), (-24, -3), (11, -3))
jumper(("A", 28), "3X", black, (-5, 16), (-5, 18))
jumper(("A", 29), "3W", orange, (-7, 17), (-7, 19))
jumper(("B", 13), "61X", black, (69, 16), (69, 18))
jumper("3Z", "4X", black, (2, 0), (2, 18))
jumper("5F", "5X", black)
jumper("7F", "7W", orange)
jumper(("A", 4), "6G", violet, (-22, 7), (-22, -2), (-3, -2), (-3, 7))
jumper(("A", 21), ("B", 20), cyan, (-6, 9), (-6, -5), (86, -5), (86, 8))

pair("C4", "24J", "25J", "100nF", (0, -.4))
jumper("24I", "23Z", black, (23, 5))
jumper("25I", "25Y", red, (26, 5), (26, 1))
jumper("28D", "28X", black)
pair("R6", "16H", "22H", "10000")
pair("R7", "10F", "22F", "10000")
pair("C3", "21J", "22J", "1µF", (0, -.4))
jumper("16G", "16W", orange, (9, 7), (9, 19))
jumper("10G", "10Z", black)
jumper("21I", "21Z", black, (20, 5), (20, 0))
jumper("22G", "28G", green)
jumper("26H", "27H", green)
jumper("27I", "27D", green, (30, 5), (30, 12))

pair("R2", "12D", "18D", "10000")
pair("R3", "13A", "18A", "10000")
jumper(("A", 7), "12B", blue, (-23, 10), (-23, 22), (12, 22))
jumper(("A", 8), "13C", violet, (-22, 11), (-22, 21), (11, 21), (11, 13))
jumper("18B", "21B", blue)
pair("Rf", "20A", "26A", "10000")
jumper("20C", "25B", green, (20, 13.5), (25, 13.5))
pair("Cf", "20D", "21D", "3.3nF", (0, -.5))
jumper("21C", "26C", blue)
jumper("25D", "32C", green, (25, 12.5), (31, 12.5), (31, 13))
pair("R8", "32A", "37A", "1000")
pair("D1", "33E", "37E")
jumper(("B", 29), "33D", orange, (86, 17), (86, 23), (33, 23))
jumper("37C", ("B", 3), blue, (38, 13), (38, 2), (70, 2), (70, 6))

for bit, (col, pin_id) in enumerate(zip([60, 54, 48, 42], [25, 24, 23, 22])):
    pair(f"LED{bit}", f"{col}G", f"{col+1}G", offset=(0, -.6))
    jumper(f"{col}F", f"{col+1}Z", black, (col-1, 8), (col-1, 0))
    jumper(f"{col+1}F", f"{col+1}E", green)
    pair(f"RL{bit}", f"{col-3}C", f"{col+1}C", "330")
    y = 24+bit
    jumper(("B", pin_id), f"{col-3}A", violet,
           (88+bit, 13-bit), (88+bit, y), (col-3, y))


if __name__ == "__main__":
    with ZipFile(Path(__file__).with_name("esp32_modem.fzz"), "w") as out:
        for filename, data in [("esp32_modem.fz", xml(root)), *esp32()]:
            out.writestr(ZipInfo(filename), data, compress_type=ZIP_DEFLATED)
