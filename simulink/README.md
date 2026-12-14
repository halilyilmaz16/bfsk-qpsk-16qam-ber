# simulink — ESP32 BFSK modeminin Simulink modeli

Amaç: `hardware/` altındaki ESP32 devresini (DAC → MCP6002 toplayıcı → ADC) donanıma geçmeden Simulink'te kurmak, BER eğrisini görmek ve sonra aynı modeli **Simulink Support Package for Arduino Hardware** ile ESP32'ye yüklemek.

Model elle kurulur (aşağıdaki adımlar). Bu klasördeki dosyalar modele yardımcıdır:

| Dosya | Ne işe yarar |
|---|---|
| `bfsk_params.m` | Bütün sayılar (fs, SPS, genlik, filtre, Eb/N0 → gürültü std). Modelden önce çalıştırılır |
| `bfsk_tx.m` | "BFSK TX" MATLAB Function bloğunun kodu: PRBS9 + ton seçimi, her çağrıda bir DAC örneği |
| `bfsk_rx.m` | "BFSK RX" MATLAB Function bloğunun kodu: sin/cos korelatör bankası, `|z1|` vs `|z0|` kararı, kendi PRBS9'u ile hata sayacı |
| `bfsk_ber_sweep.m` | Modeli Eb/N0 = 0…12 dB için çalıştırıp BER'i teoriyle aynı grafikte çizer |

TX ve RX kodu bilerek "örnek örnek" yazıldı (persistent sayaçlar, `%#codegen`). Böylece aynı bloklar ESP32'ye yüklenirken değişmeden C koduna çevrilebilir.

## 0. Hazırlık

```matlab
cd simulink
bfsk_params          % FS, TS, SIGMA_DAC, T_STOP ... workspace'e gelir
```

Yeni boş model aç, `bfsk_esp32_sim.slx` adıyla bu klasöre kaydet.

**Model Settings (Ctrl+E):**
- Solver → Type: *Variable-step*, Solver: *auto* (filtre sürekli zamanlı olduğu için)
- Stop time: `T_STOP`

**Model Properties → Callbacks → PreLoadFcn:** `bfsk_params`

> İpucu: Bir blok eklemek için tuvale tıklayıp adını yazmak yeterli (ör. `Saturation`).

## 1. ESP32 A (verici)

| # | Blok (kütüphane) | Ayar |
|---|---|---|
| 1 | MATLAB Function (User-Defined Functions), adı **BFSK TX** | İçine `bfsk_tx.m`'nin tamamını yapıştır. Girişi yok, 2 çıkışı var: `dac_code`, `bit`. Sample time: `TS` (bloğa sağ tık → Block Parameters veya Property Inspector) |
| 2 | Rounding Function (Math Operations) | `round` |
| 3 | Saturation (Discontinuities) | Lower `0`, Upper `255` → bu nokta **DAC1 kodu** |
| 4 | Gain | `VREF/255` → çıkış **V_sig** (volt) |

Gürültü DAC'ı (DAC2, GPIO26):

| # | Blok | Ayar |
|---|---|---|
| 5 | Random Number (Sources) | Mean `0`, Variance `1`, Seed `23341`, Sample time `TS` |
| 6 | Gain | `SIGMA_DAC` |
| 7 | Bias (Math Operations) | `128` |
| 8 | Rounding Function | `round` |
| 9 | Saturation | `0` / `255` → **DAC2 kodu** |
| 10 | Gain | `VREF/255` → çıkış **V_noise** |

1–10'u seçip Ctrl+G ile alt sisteme çevir, adını **ESP32 A** koy.

## 2. Kanal (MCP6002 toplayıcı)

Devre: `Vout = 1.65 − (V_sig − 1.65) − (V_noise − 1.65)` ve Rf‖Cf birinci dereceden alçak geçiren (fc ≈ 4.8 kHz).

| # | Blok | Ayar |
|---|---|---|
| 11 | Constant | `3*VMID` |
| 12 | Sum | List of signs: `+--` (girişler: Constant, V_sig, V_noise) |
| 13 | Transfer Fcn (Continuous) | Numerator `1`, Denominator `[1/(2*pi*FC_LPF) 1]` |
| 14 | Saturation | `0` / `VREF` (op-amp rail-to-rail, 3.3 V besleme) |

11–14 → Ctrl+G → **Kanal**.

## 3. ESP32 B (alıcı)

| # | Blok | Ayar |
|---|---|---|
| 15 | Zero-Order Hold (Discrete) | Sample time `[TS TS/2]` (ADC, DAC güncellemesinden yarım örnek sonra okur) |
| 16 | Gain | `4095/VREF` |
| 17 | Rounding Function | `round` |
| 18 | Saturation | `0` / `4095` → **ADC kodu (12 bit)** |
| 19 | Bias | `-ADC_MID` (DC ofset çıkar) |
| 20 | MATLAB Function, adı **BFSK RX** | İçine `bfsk_rx.m`'yi yapıştır. 1 giriş `x`, 3 çıkış: `bit_hat`, `nerr`, `nbits`. Sample time: `-1` (inherited) |

15–20 → Ctrl+G → **ESP32 B**.

## 4. Çıkışlar ve ölçüm

| Blok | Bağlantı |
|---|---|
| To Workspace, Variable name `nerr_out`, Save format *Array*, Limit data points `1` | `nerr` |
| To Workspace, `nbits_out`, aynı ayarlar | `nbits` |
| Divide + Display | `nerr / nbits` → anlık BER |
| Display × 2 | `nerr`, `nbits` |
| Scope (3 giriş) | V_sig, Kanal çıkışı (Vout), ADC kodu → dalga şekilleri |
| Scope (2 giriş) + Delay (`32`, sample time TS) | TX `bit` (32 örnek geciktirilmiş) ve RX `bit_hat` → bitleri üst üste gör |

## 5. Çalıştır ve kontrol et

Varsayılan: Eb/N0 = 10 dB, 10 000 bit. Beklenen sonuç: yaklaşık **30–40 hata**, BER ≈ 3.4·10⁻³ (teori `0.5·exp(−Eb/2N0)` = 3.37·10⁻³).

Python ile aynı zinciri (DAC yuvarlama, filtre, ADC) çalıştırdığımda bulduğum değerler, karşılaştırmak için:

| Eb/N0 [dB] | 4 | 6 | 8 | 10 | 12 |
|---|---|---|---|---|---|
| Model (20 000 bit) | 0.109 | 0.057 | 0.020 | 3.4·10⁻³ | 1.5·10⁻⁴ |
| Teori | 0.142 | 0.068 | 0.021 | 3.4·10⁻³ | 1.8·10⁻⁴ |

8 dB'nin altında model teoriden biraz iyi çıkar: gürültü std'si 48 kodu geçince DAC2 0–255 sınırında kırpılıyor, gerçek gürültü gücü ayarlanandan düşük kalıyor. Aynı şey breadboard'da da olacak, raporda bunu not etmek lazım.

Eğri için:

```matlab
bfsk_ber_sweep
```

## 6. Sonraki adım: ESP32'ye yükleme

Simülasyon modeli çalışınca iki ayrı model türetilecek: **TX** (Gain 4 ve 10 yerine Arduino *Analog Output* blokları, DAC1 ve DAC2) ve **RX** (Zero-Order Hold yerine Arduino *Analog Input*, pin 34; çıkışlar LED'lere ve seri porta). Hardware Implementation → Hardware board: **ESP32-WROOM (Arduino Compatible)**. Analog Output bloğu ESP32'de 0–255 aralığında `uint16` kod alır, yani Saturation 3/9 çıkışı doğrudan bağlanır. Pin numaraları bloğun *View pin map* bağlantısından kontrol edilmeli.

Kaynaklar: [Analog Output bloğu](https://www.mathworks.com/help/simulink/supportpkg/arduino_ref/analogoutput.html), [Arduino System Peripherals blok listesi](https://www.mathworks.com/help/simulink/arduino-system-peripherals.html).
