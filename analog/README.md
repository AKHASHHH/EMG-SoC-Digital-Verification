# Analog chiplet — interface scope

The team analog front end (Abhishek Bharadwaj) contains two EMG acquisition channels, amplification/filtering, a multiplexer, 10-bit SAR ADC and a serial transmitter. The portfolio includes only the exported logic-level test vector in [analog_vectors](../analog_vectors/), which is sufficient to run the digital waveform replay tests.

The analog schematics, third-party ADC source, layout, extraction and foundry-dependent evidence are intentionally excluded. The original work used an adapted open-source SAR ADC from https://github.com/chrische-xx/mpw7 (Apache-2.0); no upstream source is included here.

The replay proves decoding and below-threshold classification for the ten simulated frames, without establishing physical voltage compatibility, signal integrity, pad timing or silicon performance.
