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

## Three boards, no op-amp: ESP32 C as jammer (`esp32_modem_jammer.fzz`)

![Breadboard view, 3 boards](esp32_modem_jammer_breadboard.png)

ESP32 C makes the noise / interference. Because it is a separate board, the LM358 is not needed: a passive resistor summer adds the two DAC outputs.

```
A GPIO25 (signal) ── R1 10k ──┬── B GPIO34 (ADC)
C GPIO25 (noise)  ── R2 10k ──┤
                              └── C1 3.3 nF ── GND
```

The node voltage is the average of the two DACs, so it always stays inside 0–3.3 V (no 5 V, no clamp diode, no VREF) and the signal-to-noise ratio is the same as with the op-amp summer. The signal reaches the ADC at half amplitude and not inverted; the RX estimates gain and phase from the training symbols, so the firmware does not change. R1 ∥ R2 with C1 is a 9.6 kHz low-pass.

| From | To | Note |
|---|---|---|
| A `D25` (GPIO25, DAC1) | R1 → column 44 | signal |
| C `D25` (GPIO25, DAC1) | R2 → column 44 (top half, purple jumper to the bottom half) | noise |
| column 44 | B `D34` (GPIO34) | ADC input; C1 3.3 nF from column 44 to GND |
| A `TX2` (GPIO17) | C `D32` (GPIO32) | UART 115200: once per frame A sends `J,<mode>,<Eb/N0>,<σ>` |
| A `D18` | B `D19` | symbol clock |
| A `D35` | pot wiper | pot ends to 3V3 (bottom `+` rail, from A `3V3`) and GND |
| A `GND` (both), B `GND`, C `GND` | `−` rails | common ground; A's two GND pins join the top and bottom `−` rails |

B and C are powered from their own USB cables; only A's `3V3` goes to a rail. All wires are drawn horizontal / vertical, and wires that come from outside the breadboard enter at the gap columns of the power rails. The LEDs on B (GPIO4/16/17/5 through 330 Ω) and the buttons on A are left out of this drawing; add them as in `esp32_modem.fzz` if you want them.

The schematic and PCB views only have the parts placed on a grid (the connections show as ratsnest lines); the breadboard view is the one to build from.

## Regenerating

```
python3 gen_fzz.py              # esp32_modem.fzz (2 boards)
python3 gen_fzz.py --jammer     # esp32_modem_jammer.fzz (3 boards)
```

The script writes the `.fzz` (sketch + custom part) and checks its own netlist (21 nets; 8 for the jammer drawing; no opens, no shorts) before writing. To re-render the picture: `xvfb-run -a fritzing -svg DIR` exports every `.fzz` in `DIR` to SVG.
