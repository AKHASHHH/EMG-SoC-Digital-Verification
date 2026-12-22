# Digital physical implementation — verification scope

The academic team completed a technology-specific digital core implementation. Vincent G. Capone led the backend design, including synthesis, place and route, and physical verification.

Akhash performed a functional gate-level simulation on the routed digital netlist using the same [full-top testbench](../tb/tb_emg_digital_top.sv) and [behavioral motor model](../tb/motor_joint_model.sv). The [sanitized GLS evidence](../results/final_gls_regression.log) records 30 passing checks, zero failures and 3,395 paired decisions, matching the reported RTL movement and safety checkpoints.

The historical run used zero-delay functional simulation (no SDF, timing checks and specify blocks disabled). It had omitted-port compile warnings; this does not establish timing correctness or formal equivalence. The core and pad-wrapper signoff scopes are separate, and full electrical integration was not demonstrated.

Proprietary foundry models, standard-cell and pad definitions, mapped/routed netlists, physical design data, PDK-specific scripts, raw signoff reports and layouts are excluded. The historical GLS cannot be reproduced from this repository alone. RTL simulations can be built with the technology-independent sources.
