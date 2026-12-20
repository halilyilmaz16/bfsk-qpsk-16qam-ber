# Fritzing breadboard sketch

`esp32_modem.fzz` is the Fritzing (1.0.x) breadboard drawing of the A → B channel described in [`../README.md`](../README.md). Open it with **File → Open** in Fritzing.

![Breadboard view](esp32_modem_breadboard.png)

- Fritzing's core library has no ESP32 DevKit, so a custom **30-pin ESP32 DevKit** part (DOIT pin order, USB at the bottom) is stored inside the `.fzz`. Fritzing puts it in the *Temp* bin when the file is opened; right-click → *Save* adds it to *My Parts*.
- Rails: top `+` = 3V3 of ESP32 A, top `−` = GND; bottom `+` = 5 V from ESP32 A `VIN`, bottom `−` = GND. Both GND rails are bridged at column 61.
- U1 (LM358, pin 1 at column 20 row E): summer with R2, R3, Rf = 10 kΩ and Cf = 3.3 nF; U1B buffers VREF = 1.65 V from R6/R7 (10 kΩ) and C3 (1 µF); C4 100 nF on pin 8.
- Output → R8 1 kΩ → ESP32 B `D34`; D1 (1N5819, anode on D34) clamps to ESP32 B `3V3`.
- B10K pot on ESP32 A: ends to 3V3 / GND, wiper → `D35`. Clock wire A `D18` → B `D19`. LEDs on B `D4`, `RX2` (16), `TX2` (17), `D5` through 330 Ω.
- Only one direction is drawn; the buttons on A are not drawn.
- The core Schottky and pot parts are generic Fritzing parts (1N5817 body, 9 mm pot); build with the 1N5819 and B10K from the parts list.

## Three boards: ESP32 C as jammer (`esp32_modem_jammer.fzz`)

![Breadboard view, 3 boards](esp32_modem_jammer_breadboard.png)

Same breadboard as above, with a third ESP32 **C** that makes the noise / interference instead of A's DAC2:

| From | To | Wire | Note |
|---|---|---|---|
| C `D25` (GPIO25, DAC1) | R3 left end (column 14, row A) | green | replaces the A `D26` → R3 wire; A `D26` stays open |
| C `GND` | bottom `−` rail (column 5) | black | common ground with A and B |
| A `TX2` (GPIO17) | C `D32` (GPIO32) | white | UART, 115200 baud: once per frame A sends `J,<mode>,<Eb/N0>,<σ>` |

C is powered from its own USB cable; do **not** connect its `VIN` or `3V3` to the rails. Everything else (pot on A, clock A → B, LM358 summer, R8 + D1, LEDs) is unchanged. C runs `firmware/esp32_jammer`, A runs the normal `firmware/esp32_tx` (it now also sends the σ line on GPIO17).

The schematic and PCB views only have the parts placed on a grid (the connections show as ratsnest lines); the breadboard view is the one to build from.

## Regenerating

```
python3 gen_fzz.py              # esp32_modem.fzz (2 boards)
python3 gen_fzz.py --jammer     # esp32_modem_jammer.fzz (3 boards)
```

The script writes the `.fzz` (sketch + custom part) and checks its own netlist (21 nets, 22 with the jammer, no opens, no shorts) before writing. To re-render the picture: `xvfb-run -a fritzing -svg DIR` exports every `.fzz` in `DIR` to SVG.
