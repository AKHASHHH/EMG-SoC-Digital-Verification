# Mixed-Signal EMG SoC — Digital Integration & Verification

**NYU ECE-GY 9433 · Agile System-on-Chip Design · Group 8 | Academic portfolio edition**

**Akhash Krishna** — Digital RTL integration and verification  
Team contributors: Vincent G. Capone (control RTL and physical implementation), Abhishek Bharadwaj (analog front end and serial stimulus).

A two-chiplet electromyography (EMG) sensing and motor-assistance prototype. An analog front end serializes 10-bit ADC samples from opposing muscle channels. The digital subsystem reconstructs samples, processes them, classifies movement (REST/FLEX/EXTEND), selects a position target and drives a behavioral motor model through PWM and safety logic.

**Focus:** SystemVerilog RTL · UVM · SVA · directed/randomized tests · fault injection · analog waveform replay · functional gate-level simulation (GLS).

This portfolio contains technology-independent design and verification sources and sanitized evidence from the academic project. The prototype was simulated and physically implemented at the digital core level; it was not fabricated or clinically validated. Proprietary PDK and foundry artifacts are intentionally omitted.

## Verification results at a glance

| Workstream | Archived result | Evidence |
| --- | --- | --- |
| Full digital RTL | **30/30 checks**, 0 failures, 3,395 paired decisions | [Testbench](tb/tb_emg_digital_top.sv) · [Log](results/final_full_digital_regression.log) |
| Block-level RTL + SVA | **2,019 clean checks**, 11 bound assertions | [ADC](results/adc_final_clean.log) · [Rectifier](results/rectifier_final_clean.log) · [Classifier](results/final_clean_regression.log) |
| Extended pipeline | **12/12 scenario checks**, 2,700 classification comparisons | [Testbench](tb/tb_emg_pipeline_extended.sv) · [Log](results/pipeline_extended_regression.log) |
| UVM movement | **6,760/6,760 frames**, 25/25 checks; 3/3 movement bins | [Testbench](uvm/emg_multi_uvm_tb.sv) · [Log](results/final_emg_multi_uvm_regression.log) |
| UVM safety | **84/84 frames**, 18/18 checks | [Testbench](uvm/emg_safety_uvm_tb.sv) · [Log](results/final_emg_safety_uvm_regression.log) |
| Analog-originated replay | **10/10 frames**, 4/4 classification checks | [ADC log](results/final_adc_analog_replay.log) · [Pipeline log](results/final_analog_pipeline_replay.log) |
| Routed functional GLS | **30/30 checks**, 0 failures, 3,395 paired decisions | [Sanitized log](results/final_gls_regression.log) |

Movement and safety UVM reported zero runtime warnings, errors or fatals. The 100% functional coverage claim applies only to the three movement-command bins. No full-design functional or code coverage closure is claimed. All figures above are historical archived runs in Synopsys VCS; this portfolio release has not independently rerun them.

## Verification screenshots

Original Synopsys Verdi waveforms and VCS regression-output screenshots from the project are included, cropped to remove personal login details and environment paths. Signal values, timings and test results remain unchanged.

### Full digital regression — 30 checks passed, 0 failed

![Full digital regression: 30 PASS, 0 FAIL](screenshots/full_digital_extended_safety_30pass.png)

### FLEX to EXTEND transition

![Full digital command transition and position feedback](screenshots/full_digital_flex_to_extend_transition.png)

The trace shows commands transitioning from FLEX (1) through REST (0) to EXTEND (2), the target moving from 768 to 256 via 512, and the simulated joint responding through PWM. The safety flags stay inactive in this view.

[View all nine original verification screenshots with captions](screenshots/README.md).

## System architecture

```mermaid
flowchart LR
    A["Analog EMG front end + 10-bit ADC"] -->|FS / SDO| B["Serial ADC receiver"]
    B --> C["DC filter / optional notch"]
    C --> D["Rectifier"]
    D --> E["Envelope smoother"]
    E --> F["Activation classifier"]
    F --> G["Position controller"]
    G --> H["PWM"]
    H --> I["Behavioral motor model"]
    I -->|Position feedback| G
    I --> J["Safety logic"]
    F -->|Valid decisions| J
    J -->|Stop / gate PWM| H
```

### RTL modules

| Block | Source | Function |
| --- | --- | --- |
| ADC serial receiver | [adc_serial_receiver.sv](rtl/adc_serial_receiver.sv) | Reconstruct channel bit and 10-bit MSB-first sample |
| Filter | [emg_filter.sv](rtl/emg_filter.sv) | Per-channel DC rejection, optional 60 Hz notch |
| Rectifier | [emg_rectifier.sv](rtl/emg_rectifier.sv) | Signed absolute value including −512 corner case |
| Smoother | [emg_smoother.sv](rtl/emg_smoother.sv) | Per-channel exponential moving average |
| Classifier | [activation_detector.sv](rtl/activation_detector.sv) | Threshold/margin rule for REST/FLEX/EXTEND |
| Integration | [emg_pipeline.sv](integration/emg_pipeline.sv) | Carry channel/valid metadata and pair A/B decisions |
| Controller | [position_controller.sv](rtl/position_controller.sv) | Map commands to position targets and regulate drive |
| PWM | [pwm_gen.sv](rtl/pwm_gen.sv) | Generate duty-cycle signal (nominal 250 Hz) |
| Safety | [safety_logic.sv](rtl/safety_logic.sv) | External fault, watchdog, limits, latched shutdown/recovery |
| Digital top | [emg_digital_top.sv](rtl/emg_digital_top.sv) | Connect signal pipeline, controller, PWM and safety |
| Testbench model | [motor_joint_model.sv](tb/motor_joint_model.sv) | Deterministic simulated joint feedback |

## Serial ADC protocol

| Property | Implementation |
| --- | --- |
| Clock | Shared 64 kHz (15.625 µs period) |
| Slot | 16 clocks, alternating channels A and B |
| Slot 0 | FS asserted; SDO carries channel bit |
| Slots 1–10 | D9 through D0, MSB first |
| Slots 11–15 | Idle |
| Sample encoding | 10-bit offset binary; midpoint 512 |
| Edge convention | TX rising edge, RX falling edge (inverted clock mapping) |
| Throughput | 4,000 frames/s; 2 kS/s per channel |

The receiver discards incomplete frames on an unexpected FS, restarts cleanly and pulses sample_valid after the tenth data bit. The pipeline commits a fresh paired decision only on a valid A followed by B. The digital top aligns the registered classifier command with decision_valid. The verified scope is logic-level timing under a shared ideal clock; electrical voltage translation and chip-to-chip pad timing require separate validation.

## Verification methodology

### 1. Block-level verification and SVA

- **ADC receiver:** framing, bit order, channel flag, partial frames, unexpected FS and reset. Four bound SVA properties; 1,786 checks.
- **Rectifier:** positive/negative/zero, full-scale negative input, randomized arithmetic and hold behavior under invalid cycles. Four bound SVA properties; 115 checks.
- **Activation detector:** threshold and margin boundaries, balanced activity, legal commands and invalid-cycle hold. Three bound SVA properties; 118 checks.

The standalone testbenches compare expected results with independently calculated integer or behavioral functions. The SVA files are in [sva/](sva/), with bind statements in each file.

### 2. Deliberate fault injection

| Block | Clean checks | Fault example | Failing checks |
| --- | ---: | --- | ---: |
| ADC receiver | 1,786/1,786 | Corrupted decoded data | [1,763](results/adc_fault_injection.log) |
| Rectifier | 115/115 | Off-by-one channel A magnitude | [113](results/rectifier_fault_injection.log) |
| Classifier | 118/118 | Illegal FLEX encoding | [39](results/fault_injection_evidence.log) |

These intentional failures demonstrate detection of the tested defects. The checked-in RTL is the restored reference implementation.

### 3. UVM environment

The [full UVM environment](uvm/emg_full_uvm_tb.sv) defines transaction items, sequences, driver, monitor, scoreboard, agent, environment and tests. The monitor reconstructs serial transactions and the scoreboard compares decoded samples and channels against the expected traffic.

```mermaid
flowchart LR
    S["Sequence"] --> Q["Sequencer"]
    Q --> D["Driver"]
    D --> T["Digital DUT"]
    D --> M["Serial monitor"]
    T --> M
    M --> B["Scoreboard"]
```

The [movement regression](uvm/emg_multi_uvm_tb.sv) reuses the environment to execute REST → FLEX → EXTEND → REST, validate frame/decision counts, movement, targets, position and safety, and cover all three command bins. The [safety regression](uvm/emg_safety_uvm_tb.sv) checks external fault shutdown, missing-frame watchdog, hard limits, fault latching and recovery. The watchdog threshold is 96 clocks (1.5 ms nominal). Broader transitions, fault-cross and code coverage were not collected.

### 4. Analog-originated waveform replay

[Analog vectors](analog_vectors/) contain the digitized CLK/FS/SDO waveforms and independent expected decoded samples from a 4 ms pre-layout analog simulation. Ten frames decode correctly, and four A/B paired decisions remain below the activation threshold, producing REST. This verifies serial format and decoding at logic level for that particular vector. Synthetic digital tests separately exercise FLEX and EXTEND.

### 5. Full digital top and functional GLS

The routed-netlist historical simulation uses the same full-top testbench as the RTL run. Both records match the following endpoints.

![Logged target versus actual position](screenshots/endpoint_tracking.svg)

| Movement | Target | Observed | Error (LSB) |
| --- | ---: | ---: | ---: |
| Initial REST | 512 | 512 | 0 |
| FLEX | 768 | 766 | 2 |
| EXTEND | 256 | 258 | 2 |
| Return REST | 512 | 508 | 4 |

Maximum endpoint tracking error = 4/1023 = **0.39% full scale**, in the deterministic behavioral plant. The GLS run was functional (no SDF, timing checks disabled), with six omitted-port compile warnings. Historical logs and [scope notes](digital_physical/README.md) are included; foundry-dependent files are excluded. No full-chip tapeout readiness or electrical mixed-signal signoff is claimed.

## Repository structure

```text
.
├── analog/              Analog chiplet overview and interface scope
├── analog_vectors/      Digital waveform and expected sample CSVs
├── digital_physical/    Historical functional GLS scope
├── integration/         Pipeline RTL
├── rtl/                 Technology-independent digital RTL
├── sva/                 Bound SystemVerilog assertions
├── tb/                  Block, integration, replay and full-top testbenches
├── uvm/                 UVM agent/environment and regression tests
├── results/             Sanitized historical evidence
└── screenshots/         Original verification captures and reconstructed plot
```

## Running RTL tests

Examples for Synopsys VCS with UVM installed (run from repository root, with a valid simulator license). Original commercial tool binaries and model files are not bundled. Build outputs go into build/ and are excluded from version control.

```bash
mkdir -p build
# Block-level ADC receiver with bound SVA
vcs -full64 -sverilog -timescale=1ns/1ps \
  -top tb_adc_serial_receiver -o build/simv_adc \
  rtl/adc_serial_receiver.sv sva/adc_serial_receiver_sva.sv tb/tb_adc_serial_receiver.sv
./build/simv_adc

# Full digital RTL
vcs -full64 -sverilog -timescale=1ns/1ps \
  -top tb_emg_digital_top -o build/simv_full \
  rtl/*.sv integration/emg_pipeline.sv tb/motor_joint_model.sv tb/tb_emg_digital_top.sv
./build/simv_full

# Analog-originated pipeline replay
vcs -full64 -sverilog -timescale=1ns/1ps \
  -top tb_analog_pipeline_replay -o build/simv_replay \
  rtl/*.sv integration/emg_pipeline.sv tb/tb_analog_pipeline_replay.sv
./build/simv_replay

# Movement UVM (the movement TB includes the shared full UVM TB)
vcs -full64 -sverilog -ntb_opts uvm -timescale=1ns/1ps +incdir+uvm \
  -top tb_emg_multi_uvm -o build/simv_uvm \
  rtl/*.sv integration/emg_pipeline.sv tb/motor_joint_model.sv uvm/emg_multi_uvm_tb.sv
./build/simv_uvm +UVM_NO_RELNOTES
```

For the safety UVM, replace the UVM top with tb_emg_safety_uvm and the UVM input file with uvm/emg_safety_uvm_tb.sv. The analog replay uses relative CSV paths. These are example commands based on the retained sources and have not been independently rerun in this export environment.

## Limitations and future work

- Broaden constrained-random frame timing and corruption cases, transition and fault-cross coverage.
- Develop an independent bit-accurate DSP model.
- Exercise longer analog-generated vectors with noise, process variation and interface timing.
- Separate core-level results from full electrical mixed-signal integration.
- The UVM archive predates a port-only testbench cleanup; the latest source explicitly leaves the unused reset output open. No new UVM rerun is claimed.

This repository is a portfolio snapshot of the team project, with individual contributions credited. The original team archive, physical design IP, vendor models, foundry-specific reports and backend EDA screenshots are intentionally excluded. See [results/README.md](results/README.md) for evidence provenance.
