# LTspice: LM358 kanal devresi

| Dosya | İçerik |
|---|---|
| `lm358_kanal.asc` | Şematik. LTspice'ta aç ve Run'a bas |
| `lm358_kanal.cir` | Aynı devrenin netlist hali. Şematik açılmazsa bunu aç, aynı şekilde çalışır |
| `lm358s.lib` | Basit LM358 modeli (GBW 1 MHz, çıkış 0 … VCC−1.5 V) ve 1N5819 modeli. İki dosya da bunu kullanıyor, aynı klasörde durmalı |

Devre `hardware/sema/esp32_opamp.svg` ile aynı: R2 = R3 = Rf = 10 kΩ, Cf = 3.3 nF, R6 = R7 = 10 kΩ (3V3'ten), C3 = 1 µF, R8 = 1 kΩ, D1 1N5819 (GPIO34 → 3V3), LM358 5 V'tan besleniyor.

- **B1 (DAC1):** 1 kHz BFSK tonu, 8 kHz'de basamaklı (ZOH). Genliği 48 kod, yani 0.621 V. Bit "1" tonunu görmek için `1000` yerine `2000` yaz.
- **B2 (DAC2):** gürültü. `EbN0` parametresi firmware ve Simulink'teki formülle std'yi ayarlıyor. LTspice'ın `white()` fonksiyonu düzgün dağılımlı olduğu için std aynı, dağılım Gauss değil.
- Bakılacak düğümler: `DAC1`, `DAC2`, `VOUT` (1.65 V etrafında ve ters), `ADC` (GPIO34), `VREF`.
- Filtreyi görmek için gürültüyü kapat (`sig=0`) ve VOUT'u FFT ile incele. 1 kHz ve 2 kHz tonları geçiyor, 8 kHz basamakları zayıflıyor.

`lm358s.lib` TI'nin resmi modeli değil. Kazanç, bant genişliği ve çıkış sınırı için yeterli. Daha ayrıntılı bir simülasyon istersen TI'nin LM358 PSpice modelini indirip `.include` satırını ona çevirebilirsin.
