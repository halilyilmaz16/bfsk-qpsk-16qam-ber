#!/usr/bin/env python3
"""Generate esp32_modem.fzz: Fritzing breadboard view of the A -> B channel.

Run:  python3 gen_fzz.py            (writes esp32_modem.fzz next to this file)
      python3 gen_fzz.py --jammer   (writes esp32_modem_jammer.fzz: 3 boards, no
                                     op-amp; ESP32 C makes the noise and a passive
                                     resistor summer adds it to A's signal)

The sketch uses Fritzing 1.0 core parts (830-hole breadboard, LM358, resistors,
ceramic capacitors, 1N5817-style Schottky, 5 mm LEDs, 9 mm pot) plus a custom
30-pin ESP32 DevKit part that is written into the .fzz itself, because the core
library has no ESP32 DevKit.

All coordinates are Fritzing scene pixels (90 px per inch, 0.1 in = 9 px).
The pin offsets below were measured from the core part SVGs of Fritzing 1.0.1.
"""
import io
import os
import sys
import zipfile
from xml.sax.saxutils import escape

HERE = os.path.dirname(os.path.abspath(__file__))
JAMMER = "--jammer" in sys.argv[1:]
NAME = "esp32_modem_jammer" if JAMMER else "esp32_modem"
OUT = os.path.join(HERE, NAME + ".fzz")

# --------------------------------------------------------------------------
# Custom ESP32 part (DOIT ESP32 DEVKIT V1, 30 pins, USB at the bottom)
# --------------------------------------------------------------------------
ESP_MID = "EE451_ESP32_DevKit_30pin"
ESP_FILE = "ee451_esp32_devkit_30pin"
ESP_LEFT = ["EN", "VP", "VN", "D34", "D35", "D32", "D33", "D25", "D26", "D27",
            "D14", "D12", "D13", "GND", "VIN"]
ESP_RIGHT = ["D23", "D22", "TX0", "RX0", "D21", "D19", "D18", "D5", "TX2", "RX2",
             "D4", "D2", "D15", "GND", "3V3"]
ESP_PINS = ESP_LEFT + ESP_RIGHT          # connector0..29
ESP_DESC = {"VP": "GPIO36", "VN": "GPIO39", "TX0": "GPIO1", "RX0": "GPIO3",
            "TX2": "GPIO17", "RX2": "GPIO16"}
ESP_W, ESP_H = 99.0, 198.0               # 1.1 in x 2.2 in
ESP_X = (9.0, 90.0)                      # pin columns, 0.9 in apart
ESP_Y0 = 36.0                            # first pin row, then 9 px pitch


def esp_pin_xy(i):
    """Breadboard-view pin centre of connector i, part-local px."""
    side, row = divmod(i, 15)
    return ESP_X[side], ESP_Y0 + 9.0 * row


def esp_label(name):
    return ESP_DESC.get(name, name)


def esp_breadboard_svg():
    s = [f'<?xml version="1.0" encoding="UTF-8"?>\n'
         f'<svg xmlns="http://www.w3.org/2000/svg" width="{ESP_W/90}in" height="{ESP_H/90}in" '
         f'viewBox="0 0 {ESP_W} {ESP_H}">\n<g id="breadboard">\n'
         f'<rect x="0" y="0" width="{ESP_W}" height="{ESP_H}" rx="3" fill="#1b1b1b"/>\n'
         # WROOM module with antenna on top
         f'<rect x="27" y="3" width="45" height="70" rx="1.5" fill="#9a9a9a" stroke="#6b6b6b" stroke-width="0.8"/>\n'
         f'<rect x="29" y="5" width="41" height="14" fill="#2f2f2f"/>\n'
         f'<path d="M31 8 h6 v8 h5 v-8 h5 v8 h5 v-8 h5 v8 h5 v-8 h4" stroke="#c9a23c" stroke-width="1.2" fill="none"/>\n'
         f'<rect x="30" y="23" width="39" height="47" fill="#b8b8b8"/>\n'
         f'<text x="49.5" y="47" font-family="Droid Sans" font-size="7" fill="#333" text-anchor="middle">ESP32</text>\n'
         f'<text x="49.5" y="57" font-family="Droid Sans" font-size="5" fill="#333" text-anchor="middle">WROOM-32</text>\n'
         # USB connector and buttons
         f'<rect x="36" y="180" width="27" height="18" fill="#c8c8c8" stroke="#888" stroke-width="0.8"/>\n'
         f'<rect x="18" y="182" width="9" height="7" fill="#555"/><rect x="72" y="182" width="9" height="7" fill="#555"/>\n'
         f'<text x="22.5" y="195" font-family="Droid Sans" font-size="4" fill="#fff" text-anchor="middle">EN</text>\n'
         f'<text x="76.5" y="195" font-family="Droid Sans" font-size="4" fill="#fff" text-anchor="middle">BOOT</text>\n'
         f'<text x="49.5" y="168" font-family="Droid Sans" font-size="5.5" fill="#fff" text-anchor="middle">ESP-32S</text>\n'
         f'<text x="49.5" y="175" font-family="Droid Sans" font-size="4" fill="#ccc" text-anchor="middle">30 pin DevKit</text>\n']
    for i, name in enumerate(ESP_PINS):
        x, y = esp_pin_xy(i)
        s.append(f'<rect x="{x-3.6}" y="{y-3.6}" width="7.2" height="7.2" fill="#d4af37"/>\n'
                 f'<circle id="connector{i}pin" cx="{x}" cy="{y}" r="2.2" fill="#3a3a3a"/>\n')
        tx, anchor = (x + 6.0, "start") if i < 15 else (x - 6.0, "end")
        s.append(f'<text x="{tx}" y="{y+1.8}" font-family="Droid Sans" font-size="4.2" '
                 f'fill="#ffffff" text-anchor="{anchor}">{name}</text>\n')
    s.append('</g>\n</svg>\n')
    return "".join(s)


def esp_schematic_svg():
    # 0.1 in grid, pins 0.3 in long, body 1.0 in wide
    W, H = 1.6, 1.8
    vb = lambda v: v * 100  # viewBox in 1/100 in
    s = [f'<?xml version="1.0" encoding="UTF-8"?>\n'
         f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}in" height="{H}in" viewBox="0 0 {vb(W)} {vb(H)}">\n'
         f'<g id="schematic">\n'
         f'<rect x="30" y="10" width="100" height="160" fill="#ffffff" stroke="#000" stroke-width="3"/>\n'
         f'<text x="80" y="8" font-family="Droid Sans" font-size="9" text-anchor="middle">ESP32 DevKit</text>\n']
    for i, name in enumerate(ESP_PINS):
        side, row = divmod(i, 15)
        y = 20 + 10 * row
        if side == 0:
            x0, x1, tx, a = 0, 30, 33, "start"
        else:
            x0, x1, tx, a = 160, 130, 127, "end"
        s.append(f'<line id="connector{i}pin" x1="{x0}" y1="{y}" x2="{x1}" y2="{y}" stroke="#000" stroke-width="2"/>\n'
                 f'<rect id="connector{i}terminal" x="{x0 if side == 0 else x0-1}" y="{y-1}" width="1" height="2" fill="none"/>\n'
                 f'<text x="{tx}" y="{y+3}" font-family="Droid Sans" font-size="7" text-anchor="{a}">{name}</text>\n')
    s.append('</g>\n</svg>\n')
    return "".join(s)


def esp_pcb_svg():
    s = [f'<?xml version="1.0" encoding="UTF-8"?>\n'
         f'<svg xmlns="http://www.w3.org/2000/svg" width="{ESP_W/90}in" height="{ESP_H/90}in" viewBox="0 0 {ESP_W} {ESP_H}">\n'
         f'<g id="silkscreen"><rect x="0.5" y="0.5" width="{ESP_W-1}" height="{ESP_H-1}" fill="none" stroke="#fff" stroke-width="0.9"/></g>\n']
    for layer in ("copper0", "copper1"):
        s.append(f'<g id="{layer}">\n')
        for i in range(30):
            x, y = esp_pin_xy(i)
            s.append(f'<circle id="connector{i}pin" cx="{x}" cy="{y}" r="3.2" fill="none" stroke="#F7BD13" stroke-width="1.8"/>\n')
        s.append('</g>\n')
    s.append('</svg>\n')
    return "".join(s)


def esp_fzp():
    con = []
    for i, name in enumerate(ESP_PINS):
        con.append(f'''  <connector id="connector{i}" name="{name}" type="male">
   <description>{esp_label(name)}</description>
   <views>
    <breadboardView><p layer="breadboard" svgId="connector{i}pin"/></breadboardView>
    <schematicView><p layer="schematic" svgId="connector{i}pin" terminalId="connector{i}terminal"/></schematicView>
    <pcbView><p layer="copper0" svgId="connector{i}pin"/><p layer="copper1" svgId="connector{i}pin"/></pcbView>
   </views>
  </connector>
''')
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<module fritzingVersion="1.0.1" moduleId="{ESP_MID}">
 <version>1</version>
 <title>ESP32 DevKit (30 pin, ESP-32S)</title>
 <label>ESP</label>
 <author>EE451 project</author>
 <tags><tag>ESP32</tag><tag>DevKit</tag><tag>WROOM-32</tag></tags>
 <properties>
  <property name="family">microcontroller board (esp32)</property>
  <property name="type">ESP32 DevKit V1 30 pin</property>
 </properties>
 <description>Classic ESP32 (WROOM-32) DevKit, DOIT 30-pin layout, USB at the bottom. DAC1 = D25, DAC2 = D26.</description>
 <views>
  <iconView><layers image="breadboard/{ESP_FILE}_breadboard.svg"><layer layerId="icon"/></layers></iconView>
  <breadboardView><layers image="breadboard/{ESP_FILE}_breadboard.svg"><layer layerId="breadboard"/></layers></breadboardView>
  <schematicView><layers image="schematic/{ESP_FILE}_schematic.svg"><layer layerId="schematic"/></layers></schematicView>
  <pcbView><layers image="pcb/{ESP_FILE}_pcb.svg"><layer layerId="copper0"/><layer layerId="silkscreen"/><layer layerId="copper1"/></layers></pcbView>
 </views>
 <connectors>
{"".join(con)} </connectors>
 <buses>
  <bus id="gnd"><nodeMember connectorId="connector13"/><nodeMember connectorId="connector28"/></bus>
 </buses>
</module>
'''


# --------------------------------------------------------------------------
# Core parts: moduleIds and measured geometry (scene px)
# --------------------------------------------------------------------------
BB_MID = "Breadboard-RSR03MB102-ModuleID"     # breadboard2.fzp, 830 holes
LM358_MID = "a59353bd0db0225dc22770e292c622f3"
RES_MID = "ResistorModuleID"
CAP_MID = "100milCeramicCapacitorModuleID"
DIODE_MID = "145554CBFC44diode"               # connector0 cathode, connector1 anode
LED_MID = "5mmColorLEDModuleID"               # connector0 cathode, connector1 anode
POT_MID = "alps-starter-pot9mm"               # connector1 = wiper

BB_ROW_Y = {"A": 115.2, "B": 108.0, "C": 100.8, "D": 93.6, "E": 86.4,
            "F": 64.8, "G": 57.6, "H": 50.4, "I": 43.2, "J": 36.0,
            "W": 144.0, "X": 136.8, "Y": 14.4, "Z": 7.2}   # svg units (72 dpi)
BB_SCALE = 1.25                                   # breadboard2.svg is 72 dpi


def hole(name):
    """'pin12C' -> scene xy of that hole (breadboard at the origin)."""
    col, row = int(name[3:-1]), name[-1]
    if row in "WXYZ":
        assert (col - 2) % 6 != 0 and 3 <= col <= 61, f"no rail hole {name}"
    return ((10.92 + 7.2 * (col - 1)) * BB_SCALE, BB_ROW_Y[row] * BB_SCALE)


# Legged parts: body-end of each leg (part-local px), and part size.
LEGS = {
    RES_MID: {"size": (38.63, 8.74), "connector0": (2.619, 4.54), "connector1": (36.006, 4.54)},
    CAP_MID: {"size": (16.95, 22.34), "connector0": (3.969, 22.344), "connector1": (12.99, 22.344)},
    DIODE_MID: {"size": (37.35, 9.0), "connector0": (2.617, 4.537), "connector1": (34.731, 4.537)},
    LED_MID: {"size": (19.32, 36.51), "connector0": (5.658, 36.508), "connector1": (14.661, 36.508)},
}
POT_PIN = [(9.27, 73.99), (18.27, 73.99), (27.28, 73.99)]

SCH = {"breadboard": "breadboardbreadboard", "part": "breadboard", "wire": "breadboardWire"}

# --------------------------------------------------------------------------
# Sketch model
# --------------------------------------------------------------------------
parts = []      # dicts: title, mid, idx, x, y, props, conns{cid: [targets]}, legs{cid: (geom, end)}
wires = []
_next = [1000]


def new_idx():
    _next[0] += 1
    return _next[0]


BREADBOARD = {"title": "Breadboard1", "mid": BB_MID, "idx": new_idx(), "x": 0.0, "y": 0.0,
              "props": {}, "conns": {}, "legs": {}, "layer": "breadboardbreadboard", "z": 1.5}
parts.append(BREADBOARD)


def link(a, ac, alayer, b, bc, blayer):
    a["conns"].setdefault(ac, []).append((b, bc, blayer))
    b["conns"].setdefault(bc, []).append((a, ac, alayer))


def add_part(title, mid, x, y, props=None):
    p = {"title": title, "mid": mid, "idx": new_idx(), "x": x, "y": y, "props": props or {},
         "conns": {}, "legs": {}, "layer": "breadboard", "z": 2.5 + len(parts) * 1e-3}
    parts.append(p)
    return p


def legged(title, mid, h0, h1, props=None, lift=0.0):
    """Two-leg part; connector0 into hole h0, connector1 into hole h1.
    The body is centred between the holes and lifted `lift` px."""
    g = LEGS[mid]
    (x0, y0), (x1, y1) = hole(h0), hole(h1)
    b0, b1 = g["connector0"], g["connector1"]
    mx, my = (x0 + x1) / 2, (y0 + y1) / 2 - lift
    bx, by = (b0[0] + b1[0]) / 2, (b0[1] + b1[1]) / 2
    if mid in (CAP_MID, LED_MID):       # legs hang below the body
        by = b0[1]
        my = (y0 + y1) / 2 - lift
    p = add_part(title, mid, mx - bx, my - by, props)
    for cid, (hx, hy), b in (("connector0", (x0, y0), b0), ("connector1", (x1, y1), b1)):
        p["legs"][cid] = (b, (hx - (p["x"] + b[0]), hy - (p["y"] + b[1])))
        link(p, cid, "breadboard", BREADBOARD, h0 if cid == "connector0" else h1, "breadboardbreadboard")
    return p


def lm358(title, col):
    """DIP-8 straddling the gap, pin 1 at column `col` row E."""
    x, _ = hole(f"pin{col}E")
    yF = hole(f"pin{col}F")[1]
    p = add_part(title, LM358_MID, x - 4.5, yF - 1.35, {"chip label": "LM358"})
    for k in range(4):
        link(p, f"connector{k}", "breadboard", BREADBOARD, f"pin{col+k}E", "breadboardbreadboard")
        link(p, f"connector{7-k}", "breadboard", BREADBOARD, f"pin{col+k}F", "breadboardbreadboard")
    return p


def pot(title, col, row):
    x, y = hole(f"pin{col}{row}")
    p = add_part(title, POT_MID, x - POT_PIN[0][0], y - POT_PIN[0][1], {"Maximum Resistance": "10kΩ"})
    for k in range(3):
        link(p, f"connector{k}", "breadboard", BREADBOARD, f"pin{col+k}{row}", "breadboardbreadboard")
    return p


def esp32(title, x, y):
    return add_part(title, ESP_MID, x, y)


def esp_xy(p, pin):
    i = ESP_PINS.index(pin)          # first match: GND -> left-side GND (connector13)
    px, py = esp_pin_xy(i)
    return p["x"] + px, p["y"] + py, f"connector{i}"


COLORS = {"red": "#cc1414", "orange": "#ef6100", "black": "#404040", "yellow": "#ffe24d",
          "green": "#47cc79", "blue": "#418dd9", "purple": "#ab58a2", "white": "#ffffff",
          "grey": "#999999", "brown": "#8c3b00"}


def wire(color, a, b, title=None):
    """a, b: 'pinNX' hole name or (esp_part, pin_name)."""
    def end(e):
        if isinstance(e, str):
            x, y = hole(e)
            return x, y, BREADBOARD, e, "breadboardbreadboard"
        p, pin = e
        x, y, cid = esp_xy(p, pin)
        return x, y, p, cid, "breadboard"
    xa, ya, pa, ca, la = end(a)
    xb, yb, pb, cb, lb = end(b)
    w = {"title": title or f"Wire{len(wires)+1}", "idx": new_idx(), "x": xa, "y": ya,
         "dx": xb - xa, "dy": yb - ya, "color": COLORS[color], "conns": {}, "z": 3.5 + len(wires) * 1e-3}
    wires.append(w)
    link(w, "connector0", "breadboardWire", pa, ca, la)
    link(w, "connector1", "breadboardWire", pb, cb, lb)
    return w


def route(color, a, b, via, title):
    """Wire from a to b with bendpoints `via` (scene xy). Fritzing stores a bent
    wire as a chain of straight wires joined end to end."""
    def end(e):
        if isinstance(e, str):
            x, y = hole(e)
            return x, y, BREADBOARD, e, "breadboardbreadboard"
        p, pin = e
        x, y, cid = esp_xy(p, pin)
        return x, y, p, cid, "breadboard"
    xa, ya, pa, ca, la = end(a)
    xb, yb, pb, cb, lb = end(b)
    pts = [(xa, ya)] + list(via) + [(xb, yb)]
    segs = []
    for k in range(len(pts) - 1):
        (x0, y0), (x1, y1) = pts[k], pts[k + 1]
        w = {"title": f"{title}_{k+1}" if len(pts) > 2 else title, "idx": new_idx(), "x": x0, "y": y0,
             "dx": x1 - x0, "dy": y1 - y0, "color": COLORS[color], "conns": {}, "z": 3.5 + len(wires) * 1e-3}
        wires.append(w)
        if segs:
            link(segs[-1], "connector1", "breadboardWire", w, "connector0", "breadboardWire")
        segs.append(w)
    link(segs[0], "connector0", "breadboardWire", pa, ca, la)
    link(segs[-1], "connector1", "breadboardWire", pb, cb, lb)
    return segs


if not JAMMER:
    # --------------------------------------------------------------------------
    # Layout.  Rails: top Y = 3V3 (from ESP32 A), top Z = GND,
    #                 bottom W = 5V (ESP32 A VIN), bottom X = GND.
    # U1 pin 1 at column 20 row E. Pin map: 1 OUTA, 2 IN-A, 3 IN+A, 4 GND,
    # 5 IN+B, 6 IN-B, 7 OUTB, 8 VCC.
    # --------------------------------------------------------------------------
    A = esp32("ESP32_A (TX)", -150.0, -4.5)
    B = esp32("ESP32_B (RX)", 640.0, -4.5)

    U1 = lm358("U1", 20)

    # power and ground
    wire("red", (A, "VIN"), "pin3W", "5V")
    wire("black", (A, "GND"), "pin3X", "GND_A")
    wire("orange", (A, "3V3"), "pin4Y", "3V3_A")
    wire("black", "pin61Z", "pin61X", "GND_bridge")
    wire("black", (B, "GND"), "pin59X", "GND_B")
    wire("red", "pin20J", "pin17W", "VCC_U1")            # U1 pin 8 -> 5V
    wire("black", "pin23A", "pin23X", "GND_U1")          # U1 pin 4 -> GND
    legged("C4", CAP_MID, "pin20I", "pin19Z", {"capacitance": "100nF"}, lift=0)

    # 1.65 V reference: R6 3V3 -> VREF, R7 VREF -> GND, C3 VREF -> GND, U1B follower
    legged("R6", RES_MID, "pin27Y", "pin23J", {"resistance": "10kΩ"})
    legged("R7", RES_MID, "pin23I", "pin29Z", {"resistance": "10kΩ"})
    legged("C3", CAP_MID, "pin23H", "pin25Z", {"capacitance": "1µF"})
    wire("white", "pin21G", "pin22G", "U1B_follower")    # pin 7 -> pin 6
    wire("purple", "pin21H", "pin22D", "VREF_to_IN+A")   # pin 7 -> pin 3

    # summer: DAC1 (signal) and DAC2 (noise) into IN-A (column 21, rows A-D)
    wire("yellow", (A, "D25"), "pin12A", "DAC1_signal")
    wire("green", (A, "D26"), "pin14A", "DAC2_noise")
    legged("R2", RES_MID, "pin12C", "pin21C", {"resistance": "10kΩ"})
    legged("R3", RES_MID, "pin14B", "pin21B", {"resistance": "10kΩ"})
    wire("blue", "pin20A", "pin26A", "OUT_extend")       # U1 pin 1 -> column 26
    legged("Rf", RES_MID, "pin21D", "pin26D", {"resistance": "10kΩ"}, lift=0)
    legged("Cf", CAP_MID, "pin21A", "pin26B", {"capacitance": "3.3nF"}, lift=-6)

    # output: R8 1k -> GPIO34 node (column 32), D1 clamp to B 3V3
    legged("R8", RES_MID, "pin26C", "pin32C", {"resistance": "1kΩ"})
    legged("D1", DIODE_MID, "pin28B", "pin32B", {"part number": "1N5819"})   # cathode, anode
    wire("yellow", "pin32A", (B, "D34"), "ADC_GPIO34")
    wire("orange", "pin28A", (B, "3V3"), "D1_to_3V3_B")

    # Eb/N0 pot on A: ends to 3V3 and GND, wiper to GPIO35
    pot("POT1 B10K", 5, "J")
    wire("orange", "pin5G", "pin9Y", "POT_3V3")
    wire("black", "pin7G", "pin10Z", "POT_GND")
    wire("brown", "pin6H", (A, "D35"), "POT_wiper_GPIO35")

    # symbol clock A GPIO18 -> B GPIO19
    wire("blue", (A, "D18"), (B, "D19"), "CLOCK_18_to_19")

    # LEDs on B: GPIO4, 16 (RX2), 17 (TX2), 5 -> 330 ohm -> LED -> GND
    for k, pin in enumerate(["D4", "RX2", "TX2", "D5"]):
        c = 36 + 6 * k
        wire("grey", (B, pin), f"pin{c}J", f"LED{k}_{pin}")
        legged(f"R{9+k}", RES_MID, f"pin{c}I", f"pin{c+5}I", {"resistance": "330Ω"})
        legged(f"LED{k+1}", LED_MID, f"pin{c+4}G", f"pin{c+5}G", {"color": "Red (633nm)"})  # cathode, anode
        wire("black", f"pin{c+4}H", f"pin{c+4}Z", f"LED{k}_GND")

# --------------------------------------------------------------------------
# Jammer layout (--jammer): three boards, no op-amp.
#   A DAC1 (GPIO25) -> R1 10k -+-> B GPIO34 (ADC)
#   C DAC1 (GPIO25) -> R2 10k -+
#                              +-> C1 3.3 nF -> GND
# The node is the average of the two DAC voltages, so it always stays inside
# 0..3.3 V (no clamp, no 5 V) and the signal-to-noise ratio is the same as with
# the op-amp summer. R1 || R2 with C1 is a 9.6 kHz low-pass.
# Rails: bottom W (red, +) = 3V3 of A, bottom X (blue, -) = GND,
#        top Z (blue, -) = GND; top Y unused. Both GND pins of A are used, so
#        A's board joins the two GND rails.
# All wires are horizontal / vertical. Wires that come from outside the board
# enter at the gap columns of the power rails (2, 8, 14, ...), so they do not
# pass over a rail hole.
# --------------------------------------------------------------------------
if JAMMER:
    def cx(col):
        return hole(f"pin{col}A")[0]

    A = esp32("ESP32_A (TX)", -160.0, -4.5)
    B = esp32("ESP32_B (RX)", 640.0, -4.5)
    C = esp32("ESP32_C (JAMMER)", 292.65, -250.0)

    def py(p, pin):
        return esp_xy(p, pin)[1]

    # --- A, left-side pins: around the bottom of A, nested lanes ---------
    route("black", (A, "GND"), "pin4X", [(-169, py(A, "GND")), (-169, 205), (cx(4), 205)], "GND_A_bottom")
    route("yellow", (A, "D25"), "pin38A", [(-178, py(A, "D25")), (-178, 214), (cx(38), 214)], "A_DAC1_signal")
    route("brown", (A, "D35"), "pin50A", [(-187, py(A, "D35")), (-187, 223), (cx(50), 223)], "POT_wiper_GPIO35")

    # --- A, right-side pins --------------------------------------------------
    route("orange", (A, "3V3"), "pin3W", [(-28, py(A, "3V3")), (-28, hole("pin3W")[1])], "3V3_A")
    k28 = ESP_PINS.index("GND", 15)                    # right-side GND of A
    ax, ay = A["x"] + esp_pin_xy(k28)[0], A["y"] + esp_pin_xy(k28)[1]
    # right GND of A -> top GND rail (Z); written by hand because it is the 2nd GND pin
    segs = []
    for (x0, y0), (x1, y1) in zip([(ax, ay), (-37, ay), (-37, -11), (cx(3), -11)],
                                  [(-37, ay), (-37, -11), (cx(3), -11), hole("pin3Z")]):
        w = {"title": f"GND_A_top_{len(segs)+1}", "idx": new_idx(), "x": x0, "y": y0, "dx": x1 - x0,
             "dy": y1 - y0, "color": COLORS["black"], "conns": {}, "z": 3.5 + len(wires) * 1e-3}
        wires.append(w)
        if segs:
            link(segs[-1], "connector1", "breadboardWire", w, "connector0", "breadboardWire")
        segs.append(w)
    link(segs[0], "connector0", "breadboardWire", A, f"connector{k28}", "breadboard")
    link(segs[-1], "connector1", "breadboardWire", BREADBOARD, "pin3Z", "breadboardbreadboard")

    c_rx_y, c_dac_y = py(C, "D32"), py(C, "D25")
    route("white", (A, "TX2"), (C, "D32"), [(-46, py(A, "TX2")), (-46, -20), (cx(32) - 9, -20),
                                            (cx(32) - 9, c_rx_y)], "UART_A17_to_C32")
    route("blue", (A, "D18"), (B, "D19"), [(-55, py(A, "D18")), (-55, -270), (760, -270),
                                           (760, py(B, "D19"))], "CLOCK_18_to_19")

    # --- C (jammer) ----------------------------------------------------------
    route("green", (C, "D25"), "pin32J", [(cx(32), c_dac_y)], "C_DAC1_noise")
    kc = ESP_PINS.index("GND", 15)
    cgx, cgy = C["x"] + esp_pin_xy(kc)[0], C["y"] + esp_pin_xy(kc)[1]
    segs = []
    for (x0, y0), (x1, y1) in zip([(cgx, cgy), (cx(43), cgy)], [(cx(43), cgy), hole("pin43Z")]):
        w = {"title": f"GND_C_{len(segs)+1}", "idx": new_idx(), "x": x0, "y": y0, "dx": x1 - x0,
             "dy": y1 - y0, "color": COLORS["black"], "conns": {}, "z": 3.5 + len(wires) * 1e-3}
        wires.append(w)
        if segs:
            link(segs[-1], "connector1", "breadboardWire", w, "connector0", "breadboardWire")
        segs.append(w)
    link(segs[0], "connector0", "breadboardWire", C, f"connector{kc}", "breadboard")
    link(segs[-1], "connector1", "breadboardWire", BREADBOARD, "pin43Z", "breadboardbreadboard")

    # --- passive summer, node = column 44 (both halves, joined by a jumper) --
    legged("R2", RES_MID, "pin32H", "pin44H", {"resistance": "10kΩ"})
    wire("purple", "pin44F", "pin44E", "NODE_jumper")
    legged("R1", RES_MID, "pin38C", "pin44C", {"resistance": "10kΩ"})
    legged("C1", CAP_MID, "pin44A", "pin45X", {"capacitance": "3.3nF"}, lift=8)
    route("yellow", "pin44J", (B, "D34"), [(cx(44), -8), (620, -8), (620, py(B, "D34"))], "NODE_to_B_GPIO34")

    # --- B ground ------------------------------------------------------------
    route("black", (B, "GND"), "pin61X", [(600, py(B, "GND")), (600, hole("pin61X")[1])], "GND_B")

    # --- Eb/N0 pot: 3V3 end col 49, wiper col 50, GND end col 51 --------------
    pot("POT1 B10K", 49, "E")
    wire("orange", "pin49A", "pin49W", "POT_3V3")     # hops over the GND rail
    wire("black", "pin51A", "pin51X", "POT_GND")

    NOTE_XY, NOTE_WH = (-160, 245), (420, 95)

    def EXPECTED_JAMMER(e, t):
        return {
            "GND": [e(A, "GND"), e(B, "GND"), e(C, "GND"), t("C1", 1), t("POT1 B10K", 2)],
            "3V3_A": [e(A, "3V3"), t("POT1 B10K", 0)],
            "SIG": [e(A, "D25"), t("R1", 0)],
            "NOISE": [e(C, "D25"), t("R2", 0)],
            "NODE": [e(B, "D34"), t("R1", 1), t("R2", 1), t("C1", 0)],
            "POT": [e(A, "D35"), t("POT1 B10K", 1)],
            "CLK": [e(A, "D18"), e(B, "D19")],
            "UART": [e(A, "TX2"), e(C, "D32")],
        }
else:
    NOTE_XY, NOTE_WH = (0, 215), (585, 70)


# --------------------------------------------------------------------------
# Write .fz
# --------------------------------------------------------------------------
PATHS = {BB_MID: "breadboard2.fzp", LM358_MID: "lm358.fzp", RES_MID: "resistor.fzp",
         CAP_MID: "capacitor_ceramic_100mil.fzp", DIODE_MID: "diode_schottky_1N5817_300mil.fzp",
         LED_MID: "LED-generic-5mm.fzp", POT_MID: "alps-starter-pot9mm.fzp"}


def connects_xml(lst):
    return "".join(f'<connect connectorId="{c}" modelIndex="{p["idx"]}" layer="{l}"/>' for p, c, l in lst)


def part_xml(p, n):
    path = f":/resources/parts/core/{PATHS[p['mid']]}" if p["mid"] in PATHS else f"part.{ESP_FILE}.fzp"
    props = "".join(f'<property name="{escape(k)}" value="{escape(v)}"/>' for k, v in p["props"].items())
    cons = []
    for cid, lst in sorted(p["conns"].items()):
        if cid in p["legs"]:
            (gx, gy), (ex, ey) = p["legs"][cid]
            geom = (f'<geometry x="{gx:.4f}" y="{gy:.4f}"/><leg><point x="0" y="0"/><bezier/>'
                    f'<point x="{ex:.4f}" y="{ey:.4f}"/><bezier/></leg>')
        else:
            geom = '<geometry x="0" y="0"/>'
        cons.append(f'<connector connectorId="{cid}" layer="{p["layer"]}">{geom}'
                    f'<connects>{connects_xml(lst)}</connects></connector>')
    other = ""
    if p["mid"] != BB_MID:   # place schematic / pcb copies on a simple grid
        if p["mid"] == ESP_MID:
            sx, sy = {"ESP32_A (TX)": (0, 0), "ESP32_B (RX)": (720, 0)}.get(p["title"], (0, 220))
        else:
            k = n - 3
            sx, sy = 220 + 120 * (k % 4), 0 + 110 * (k // 4)
        other = (f'<schematicView layer="schematic"><geometry z="2.5" x="{sx}" y="{sy}"/></schematicView>'
                 f'<pcbView layer="copper0"><geometry z="2.5" x="{sx}" y="{sy}"/></pcbView>')
    return (f'<instance moduleIdRef="{p["mid"]}" modelIndex="{p["idx"]}" path="{path}">{props}'
            f'<title>{escape(p["title"])}</title><views>'
            f'<breadboardView layer="{p["layer"]}"><geometry z="{p["z"]:.4f}" x="{p["x"]:.4f}" y="{p["y"]:.4f}"/>'
            f'<connectors>{"".join(cons)}</connectors></breadboardView>{other}</views></instance>\n')


def wire_xml(w):
    cons = "".join(f'<connector connectorId="{cid}" layer="breadboardWire"><geometry x="0" y="0"/>'
                   f'<connects>{connects_xml(lst)}</connects></connector>' for cid, lst in w["conns"].items())
    return (f'<instance moduleIdRef="WireModuleID" modelIndex="{w["idx"]}" path=":/resources/parts/core/wire.fzp">'
            f'<title>{escape(w["title"])}</title><views><breadboardView layer="breadboardWire">'
            f'<geometry z="{w["z"]:.4f}" x="{w["x"]:.4f}" y="{w["y"]:.4f}" x1="0" y1="0" '
            f'x2="{w["dx"]:.4f}" y2="{w["dy"]:.4f}" wireFlags="64"/>'
            f'<wireExtras mils="22.2222" color="{w["color"]}" opacity="1" banded="0"/>'
            f'<connectors>{cons}</connectors></breadboardView></views></instance>\n')


NOTE = ("EE451 ESP32 modem, A -> B direction only (B -> A is the mirror copy with a second LM358). "
        "Rails: top + = 3V3 of ESP32 A, bottom + = 5V from ESP32 A VIN, both - rails GND. "
        "U1 LM358: summer (R2, R3, Rf 10k, Cf 3.3n), U1B buffers VREF 1.65 V (R6/R7 10k, C3 1u). "
        "Output -> R8 1k -> B GPIO34, D1 1N5819 clamp to B 3V3. Pot wiper -> A GPIO35. "
        "Clock A GPIO18 -> B GPIO19. Buttons on A (GPIO32/33/27/14/13) are not drawn.")
if JAMMER:
    NOTE = ("EE451 ESP32 modem, 3 boards, no op-amp. ESP32 C (jammer) makes the noise. "
            "A GPIO25 -> R1 10k and C GPIO25 -> R2 10k meet at column 44 -> B GPIO34, "
            "C1 3.3 nF to GND. A TX2 (GPIO17) -> C GPIO32: UART 115200, noise level. "
            "Pot on A GPIO35, clock A GPIO18 -> B GPIO19. Bottom + rail = 3V3 of A, "
            "both - rails = GND. B and C are powered from their own USB. "
            "LEDs on B and buttons on A are not drawn.")


def fz():
    body = "".join(part_xml(p, n) for n, p in enumerate(parts)) + "".join(wire_xml(w) for w in wires)
    note = (f'<instance moduleIdRef="NoteModuleID" modelIndex="{new_idx()}" path=":/resources/parts/core/note.fzp">'
            f'<title>Note1</title><text>{escape(NOTE)}</text><views><breadboardView layer="breadboardNote">'
            f'<geometry z="5" x="{NOTE_XY[0]}" y="{NOTE_XY[1]}" width="{NOTE_WH[0]}" height="{NOTE_WH[1]}"/></breadboardView></views></instance>\n')
    return (f'<?xml version="1.0" encoding="UTF-8"?>\n<module fritzingVersion="1.0.1">\n'
            f'<views><view name="breadboardView" backgroundColor="#ffffff" gridSize="0.1in" showGrid="1" alignToGrid="1" viewFromBelow="0"/>'
            f'<view name="schematicView" backgroundColor="#ffffff" gridSize="0.1in" showGrid="1" alignToGrid="1" viewFromBelow="0"/>'
            f'<view name="pcbView" backgroundColor="#333333" gridSize="0.05in" showGrid="1" alignToGrid="1" viewFromBelow="0"/></views>\n'
            f'<instances>\n{body}{note}</instances>\n</module>\n')


def check_nets():
    """Union-find over breadboard strips, rails, wires and legs; compare with the schematic."""
    parent = {}

    def find(a):
        parent.setdefault(a, a)
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    def union(a, b):
        parent[find(a)] = find(b)

    def bb_bus(h):
        col, row = int(h[3:-1]), h[-1]
        if row in "WXYZ":
            return ("rail", row)
        return ("strip", col, "AE" if row in "ABCDE" else "FJ")

    for item in parts + wires:
        for cid, lst in item["conns"].items():
            for other, ocid, _ in lst:
                a = (item["title"], cid)
                b = (other["title"], ocid)
                if other is BREADBOARD:
                    b = bb_bus(ocid)
                if item is BREADBOARD:
                    a = bb_bus(cid)
                union(a, b)
        if item.get("mid") == ESP_MID:   # the two GND pins are joined on the board
            union((item["title"], "connector13"), (item["title"], "connector28"))
        if "dx" in item:   # a wire joins its two ends
            union((item["title"], "connector0"), (item["title"], "connector1"))

    def e(p, pin):
        return (p["title"], f"connector{ESP_PINS.index(pin)}")

    def u(pin):      # LM358 pin number 1..8
        return ("U1", f"connector{pin-1}")

    def t(title, c):
        return (title, f"connector{c}")

    expected = EXPECTED_JAMMER(e, t) if JAMMER else {
        "5V": [e(A, "VIN"), u(8), t("C4", 0)],
        "GND": [e(A, "GND"), e(B, "GND"), u(4), t("C4", 1), t("R7", 1), t("C3", 1), t("POT1 B10K", 2)]
               + [t(f"LED{k}", 0) for k in range(1, 5)],
        "3V3_A": [e(A, "3V3"), t("R6", 0), t("POT1 B10K", 0)],
        "SIG": [e(A, "D25"), t("R2", 0)],
        "NOISE": [e(A, "D26"), t("R3", 0)],
        "SUMJ": [u(2), t("R2", 1), t("R3", 1), t("Rf", 0), t("Cf", 0)],
        "OUT": [u(1), t("Rf", 1), t("Cf", 1), t("R8", 0)],
        "VREF": [u(5), t("R6", 1), t("R7", 0), t("C3", 0)],
        "BUF": [u(6), u(7), u(3)],
        "ADC": [e(B, "D34"), t("R8", 1), t("D1", 1)],
        "3V3_B": [e(B, "3V3"), t("D1", 0)],
        "POT": [e(A, "D35"), t("POT1 B10K", 1)],
        "CLK": [e(A, "D18"), e(B, "D19")],
    }
    for k, pin in ([] if JAMMER else enumerate(["D4", "RX2", "TX2", "D5"])):
        expected[f"LED{k}"] = [e(B, pin), t(f"R{9+k}", 0)]
        expected[f"LED{k}_A"] = [t(f"R{9+k}", 1), t(f"LED{k+1}", 1)]
    roots = {}
    for name, nodes in expected.items():
        rs = {find(n) for n in nodes}
        assert len(rs) == 1, f"net {name} is split: {nodes}"
        r = rs.pop()
        assert r not in roots, f"nets {name} and {roots[r]} are shorted"
        roots[r] = name
    print(f"netlist OK: {len(expected)} nets, no opens, no shorts")


def main():
    check_nets()
    with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr(NAME + ".fz", fz())
        z.writestr(f"part.{ESP_FILE}.fzp", esp_fzp())
        z.writestr(f"svg.breadboard.{ESP_FILE}_breadboard.svg", esp_breadboard_svg())
        z.writestr(f"svg.schematic.{ESP_FILE}_schematic.svg", esp_schematic_svg())
        z.writestr(f"svg.pcb.{ESP_FILE}_pcb.svg", esp_pcb_svg())
    print("wrote", OUT, f"({len(parts)} parts, {len(wires)} wires)")


if __name__ == "__main__":
    main()
