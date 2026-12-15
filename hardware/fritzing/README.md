# ESP32 modem breadboard · A → B

Open [esp32_modem.fzz](esp32_modem.fzz) in Fritzing and select Breadboard.
The sketch embeds the 30-pin DOIT DevKit V1 part. Only the breadboard is laid out.

![Transmitter on the left, LM358 summer in the middle and receiver on the right](esp32_modem.png)

A is on the left. The top red rail (Y) carries A VIN (5 V), the bottom red
rail (W) carries A 3V3, and the two ground rails are joined. B 3V3 goes
only to the banded end of D1. Keep the two 3V3 supplies separate.
The cyan wire is the symbol clock. LEDs read **3, 2, 1, 0** from left to right.
RX2 and TX2 are GPIO16 and GPIO17.

Use a B10K linear pot. The drawing overrides the ALPS part’s default 100 kΩ
value. D1 uses the Fritzing 1N5817 Schottky part. The [channel plan](../README.md)
and LTspice model specify 1N5819. Check the actual diode and board pinout
before assembly. The wiring has been checked against the intended nets,
without a physical build.

## Rebuild and check

Run from this folder with Python 3.9+ and point the checker at the Fritzing
parts directory containing core/breadboard2.fzp.

```sh
python gen_fzz.py
python verify.py /usr/share/fritzing/parts
```

The checker reads the saved archive and follows the breadboard buses and
wire segments to compare all 21 nets. To refresh the preview, export
the breadboard as SVG in Fritzing and render it to PNG.
