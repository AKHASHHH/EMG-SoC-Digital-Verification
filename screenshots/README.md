# Verification screenshots

These nine captures come from the original academic project. They have been cropped to isolate the relevant waveforms or regression output and remove university usernames, hostnames, local paths and unrelated desktop content. No waveform values or test results have been modified. Verdi time axes in these original captures use picoseconds. Earlier and latest regressions are identified separately.

## 1. Full digital verification — final extended safety regression

![30 passing checks with zero failures](full_digital_extended_safety_30pass.png)

The extended test checks movement commands and target tracking, external faults, missing-frame watchdog behavior, hard limits, fault latching and recovery. All 30 checks pass. See the [final regression log](../results/final_full_digital_regression.log).

## 2. Full digital FLEX to EXTEND transition

![FLEX to EXTEND transition](full_digital_flex_to_extend_transition.png)

The command changes from FLEX through REST to EXTEND, target position changes from 768 through 512 to 256, and position feedback begins moving toward the new target while the safety flags remain inactive.

## 3. EXTEND position tracking

![EXTEND target tracking](full_digital_extend_tracking.png)

The target is 256 and the simulated position approaches 258 as PWM pulses narrow and disappear in this displayed interval. The archived full regression confirms the endpoint.

## 4. Integrated digital safety shutdown

![Integrated safety and watchdog shutdown](full_digital_safety_shutdown.png)

ADC serial traffic, decision validity, PWM and safety signals show the simulated system responding to fault conditions and missing frames.

## 5. Activation detector verification

![Activation detector waveforms](activation_detector_waveform.png)

Randomized EMG A/B inputs, valid cycles, expected command and registered DUT command are visible. The standalone testbench compares the DUT with its expected command at the appropriate sampling point.

## 6. EMG pipeline and crosstalk scenario

![Digital EMG pipeline crosstalk waveforms](emg_pipeline_crosstalk_waveform.png)

Filtered and rectified data, channel envelopes, decision-valid and the classifier command show the transition as the two envelopes diverge.

## 7. Earlier full digital regression

![Earlier full digital regression: 19 passing checks](full_digital_regression_pass.png)

This earlier development run passed 19 checks with zero failures and 1,980 paired decisions. It predates the final extended 30-check regression and should not be interpreted as the final run.

## 8. Control-loop fault shutdown

![Fault PWM shutdown](wave_fault_pwm_shutdown.png)

The control-loop testbench captures fault signals, the safety stop and PWM gating.

## 9. Control-loop tracking

![Control-loop position target and feedback](wave_tracking_target_vs_actual.png)

During a transition from EXTEND to REST, the target moves from 256 to 512 and the simulated feedback begins increasing. Captures 8 and 9 reflect the team's control-loop verification work, credited to Vincent G. Capone.

## Reconstructed regression plot

![Logged target versus actual endpoint positions](endpoint_tracking.svg)

This plot is reconstructed from the state checkpoints in the archived full-digital regression log. It is not a waveform database or continuous trace.

The corresponding sanitized simulation outputs are available in [results](../results/). Foundry-specific backend screenshots, physical data and original simulator databases are not included.
