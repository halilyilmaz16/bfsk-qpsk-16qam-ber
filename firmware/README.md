# firmware — ESP32 kodları (Arduino IDE ile yüklenir)

İki sketch var. Her kart kendi sketch'ini alıyor:

| Klasör | Kart | Ne yapar |
|---|---|---|
| `esp32_tx/` | **ESP32 A (verici)** | PRBS9 → BFSK / QPSK / 16-QAM, 8 kHz'de DAC1'den (GPIO25) sinyal ve DAC2'den (GPIO26) Gauss gürültü üretir. Potu (GPIO35) okur ve gürültüyü ona göre ayarlar. Sembol saatini GPIO18'den verir |
| `esp32_rx/` | **ESP32 B (alıcı)** | GPIO34'ü 8 kHz'de örnekler, korelatörlerle karar verir, PRBS'i bildiği için bit hatalarını sayar ve her çerçevede seri porta yazar |
| `esp32_jammer/` | **ESP32 C (bozucu, isteğe bağlı)** | Sadece 3 kartlı kurulumda (`hardware/fritzing/esp32_modem_jammer.fzz`). A'nın GPIO17'den gönderdiği σ değerini GPIO32'den alır ve DAC1'den (GPIO25) aynı güçte Gauss gürültü, ton ya da darbe (burst) bozucu üretir. Bu kurulumda LM358 yok: A ve C'nin DAC çıkışları 10k + 10k dirençle toplanıp B'nin GPIO34'üne gider |

`modem.h` iki klasörde de aynı dosya: modülasyon, eşleme, korelatör ve kanal kestirimi burada. `test/host_test.cpp` aynı kodu PC'de TX → DAC → LM358 → ADC → RX zinciriyle çalıştırıp BER'i teoriyle karşılaştırıyor (`g++ -O2 -std=c++17 -I../esp32_tx host_test.cpp && ./a.out`).

## 1. Arduino IDE kurulumu (bir kere)

1. [Arduino IDE 2](https://www.arduino.cc/en/software)'yi kur.
2. **File → Preferences → Additional boards manager URLs** kutusuna şunu yapıştır:
   `https://espressif.github.io/arduino-esp32/package_esp32_index.json`
3. **Tools → Board → Boards Manager**'da `esp32` diye ara ve **esp32 by Espressif Systems** paketini kur (3.x sürümü).
4. Kartı USB data kablosuyla tak. Aygıt Yöneticisi'nde COM portu görünmüyorsa kartın üstündeki USB çipine göre sürücüyü kur: **CP2102** (Silicon Labs CP210x) ya da **CH340** (WCH CH341SER).

## 2. Yükleme (her kart için)

| Ayar (Tools menüsü) | Değer |
|---|---|
| Board | **ESP32 Dev Module** |
| Port | kartın COM portu |
| Upload Speed | 921600 (hata verirse 115200) |
| Diğerleri | varsayılan |

1. **ESP32 A**'yı tak, `firmware/esp32_tx/esp32_tx.ino` dosyasını aç ve Upload'a bas.
2. **ESP32 B**'yi tak, `firmware/esp32_rx/esp32_rx.ino` dosyasını aç ve Upload'a bas.
3. Upload "Connecting...." yazıp takılırsa kartın **BOOT** düğmesine basılı tut, yükleme başlayınca bırak.

Hangi kartın hangi COM portunda olduğunu not et, GUI'de seçeceksin.

## 3. Kontrol (Serial Monitor, 921600 baud)

- **TX:** her saniye `T,0,10.0,0` gibi bir satır yazar (sırasıyla mod, Eb/N0, kaynak: 0 = pot). Potu çevirince Eb/N0 değeri 0–12 dB arasında 0.5 dB adımlarla değişir.
- **RX:** her saniye bir `R,...` satırı yazar: mod, çerçeve no, hata sayısı, bit sayısı ve ölçülen Eb/N0. Arkasından `Z,...` satırında takımyıldız noktaları gelir.
- RX hiçbir şey yazmıyorsa **saat kablosunu (A GPIO18 → B GPIO19)** ve **ortak GND**'yi kontrol et. RX, çerçeve başlangıcını ve modu bu kablodan anlıyor.
- Serial Monitor'de `M1` yazıp gönderirsen (TX portunda) QPSK'ya, `M2` ile 16-QAM'e geçer. RX modu kendiliğinden takip eder.

**GUI'yi açmadan önce Serial Monitor'ü kapat.** Bir COM portunu aynı anda tek program açabilir.

## 3b. Bozucu kart (ESP32 C, isteğe bağlı)

1. **ESP32 C**'yi tak, `firmware/esp32_jammer/esp32_jammer.ino` dosyasını yükle (ayarlar A ve B ile aynı).
2. Kablolar `hardware/fritzing/esp32_modem_jammer.fzz` şemasındaki gibi: A `D25` → R1 10k ve C `D25` → R2 10k aynı sütunda birleşir, oradan B `D34`'e gider (3.3 nF GND'ye). A `TX2` (GPIO17) → C `D32` (GPIO32), saat A `D18` → B `D19`, üç kartın GND'si ortak. LM358 kullanılmaz. B ve C kendi USB kablolarından beslenir.
3. Serial Monitor'de C'nin portunu **115200 baud** ile aç. Her saniye `C,G,12.34,10.0,1` gibi bir satır yazar: bozucu tipi, kullandığı σ, etkin Eb/N0 ve A'dan veri gelip gelmediği (1/0). Son değer 0 ise A `TX2` → C `D32` kablosunu ve ortak GND'yi kontrol et. C'nin kart üstündeki LED'i (GPIO2) bağlantı varken yanar.
4. C'ye gönderilen komutlar: `G` Gauss gürültü (varsayılan), `T1500` 1500 Hz ton bozucu, `B` darbeli gürültü (4 sembolde 1), `O` kapalı, `K3` gürültüyü A'ya göre +3 dB artır, `S20` A'yı yok say ve σ = 20 kod sabit kullan (`S-1` ile geri dönülür).
5. Ton ve darbe bozucu, Gauss gürültüyle aynı ortalama güçtedir. Böylece GUI'deki Eb/N0 bu durumlarda sinyal/bozucu oranı (SIR) olarak okunur. `K` kullanılırsa GUI'deki değer C'nin satırındaki etkin Eb/N0 kadar düşük demektir.

## 4. GUI

```matlab
start_esp32_app        % repo kökünden
```

TX ve RX portlarını seçip **Bağlan**'a bas. Kartlar yokken **Demo** kutusunu işaretleyip GUI'yi deneyebilirsin. Ayrıntılar için `gui/esp32_link_app.m` dosyasının başındaki açıklamaya bak.

| Bölüm | Ne işe yarar |
|---|---|
| Modülasyon | BFSK, QPSK ya da 16-QAM. TX'e gönderilir, RX kendiliğinden takip eder |
| Eb/N0 kaynağı | **Pot**: breadboard'daki pot belirler. **Bilgisayar**: kaydırıcı belirler (0–12 dB) |
| Otomatik tarama | Listedeki her Eb/N0 için belirtilen sayıda bit toplar, sonra bir sonrakine geçer |
| Grafik | Teori (çizgi), Simulink (kare) ve ESP32 ölçümü (dolu daire) aynı eksende |
| Kayıt | `results/esp32/` altına CSV ve PNG kaydeder |

Her ayar değişikliğinden sonraki ilk 2 çerçeve sayılmaz, böylece eski ayarın verisi karışmaz.

**Monte Carlo:** her çerçeve bir deneme sayılıyor. Alttaki grafikte her Eb/N0 adımında çerçeve başına BER'lerin dağılımı (noktalar) ile ortalama ± standart sapma (siyah) görünüyor. Tabloda deneme sayısı, ortalama BER, std, %95 güven aralığı (Wilson, toplam hata/bit üzerinden) ve std/ortalama yer alıyor. "Yazılım MC" ise aynı karar kurallarıyla AWGN kanalında istenen sayıda deneme çalıştırıyor. Böylece donanımın dağılımını saf yazılımın dağılımıyla karşılaştırabilirsin. Kayıt düğmesi Monte Carlo tablolarını da CSV olarak kaydediyor.

## Protokol (seri, 921600 baud, satır sonu `\n`)

| Yön | Satır |
|---|---|
| TX → PC | `T,<mod>,<Eb/N0 dB>,<0 pot \| 1 PC>` (her çerçevede bir) |
| PC → TX | `M0`/`M1`/`M2` (mod), `E8.5` (Eb/N0), `P` (pot), `N` (gürültü yok) |
| TX → C (GPIO17 → GPIO32, 115200) | `J,<mod>,<Eb/N0 dB>,<σ>` (her çerçevede bir) |
| C → PC (115200) | `C,<G/T/B/O>,<σ>,<etkin Eb/N0>,<bağlantı 0/1>` (saniyede bir) |
| RX → PC | `R,<mod>,<çerçeve>,<hata>,<bit>,<ölçülen Eb/N0>` ve `Z,<mod>,x1,y1,...` |

## Çerçeve ve senkron

- 1 çerçeve 256 sembolden oluşuyor: 32 eğitim sembolü ve 224 veri sembolü. Arkasından 1 boş sembol geliyor, RX bu sırada raporunu yazıyor. BFSK'da bir çerçeve yaklaşık 1 s.
- PRBS her çerçevede baştan başlıyor. RX eğitim bloğundan kanal kazancını ve fazını kestiriyor (LM358 sinyali 180° çeviriyor) ve aynı anda Eb/N0'ı ölçüyor.
- Sembol saati her sembolün ilk 16 örneğinde yüksek. Çerçevenin ilk sembolünde ise 20/24/28 örnek yüksek kalıyor, bu da modu (BFSK/QPSK/16-QAM) taşıyor.
- RX her sembolde saatin yükselen kenarını bekliyor ve örnekleri kenardan 40 µs sonra, 125 µs aralıkla alıyor.
- Ölçülen Eb/N0, DAC/ADC kuantalama gürültüsünü de içeriyor. Bu yüzden yüksek Eb/N0 ayarlarında ayarlı değerin biraz altında kalır.
