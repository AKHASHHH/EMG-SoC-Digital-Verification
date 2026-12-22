Simulated, technology-independent serial stimulus exported from the team's analog front end (ngspice, pre-layout). No PDK, models or schematics are included.
Clock 64 kHz (15.625 us). Run length 4.0 ms. Digital waveform sampled every 0.25 us. Reset was released at 1.0 ms.
At 1.05 ms, a differential step drove channel A positive and B negative.
Frame: [channel][D9..D0], MSB first; FS high with the channel bit. Transmitter launches on rising edges; receiver samples falling edges. Alternating channels use a 16-clock slot. Code is 10-bit offset binary; midpoint 512.
expected_samples.csv contains the ten expected decoded samples. These are simulated signals, with no fabricated-hardware measurements, noise or pad-loading validation.
