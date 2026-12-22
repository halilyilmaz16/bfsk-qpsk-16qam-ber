# Monte Carlo BER, 0.01 dB steps

1201 Eb/N0 points per scheme (0 to 12 dB), 200 errors or 10⁶ bits per point, new bits and noise at every point.

![Monte Carlo BER](monte_carlo_ber.png)

| Scheme | Bits | Errors | Errors / expected by theory | Points with 0 errors | Eb/N0 at BER = 10⁻³ (simulated / theory) |
|---|---|---|---|---|---|
| BFSK (coherent) | 2.13e8 | 1,165,151 | 0.9999 | 0 | 9.80 / 9.80 dB |
| QPSK | 5.09e8 | 458,826 | 1.0012 | 139 | 6.79 / 6.79 dB |
| 16-QAM | 1.41e8 | 1,153,719 | 0.9993 | 0 | 10.52 / 10.52 dB |

Produced by running the Monte Carlo functions of `gui/ee451_ber_app.m` in GNU Octave with Octave's random generator; the plot was drawn from the CSV. A run in the app uses MATLAB's generator, so individual counts will differ. Data: [`monte_carlo_ber.csv`](monte_carlo_ber.csv).
