# Verification results

The logs in this directory are sanitized excerpts from the original academic simulations. Test output and reported pass/fail counts are preserved; private paths, tool banners and unrelated diagnostics have been removed. The deliberately failing fault-injection logs show representative failures plus the original final summary.

The December 12 RTL/UVM logs preceded a port-only testbench cleanup (the unused reset-forwarding output was explicitly left open). The functional GLS was run with the updated full-top testbench. No new simulator runs are claimed for this portfolio export. The UVM runs had zero reported warnings, errors and fatals at runtime. The GLS compile had six omitted-port warnings, and the simulation did not annotate SDF.

## Clean vs. fault-injection runs

| Block | Clean checks | Deliberate fault | Detected failing checks |
| --- | ---: | --- | ---: |
| ADC receiver | 1,786/1,786 | Corrupted decoded sample | 1,763 |
| Rectifier | 115/115 | Channel A magnitude off by one | 113 |
| Activation detector | 118/118 | Illegal command encoding for FLEX | 39 |

The 2,019 check total is the sum of executed clean block-level checks. These are not unique requirements or a coverage percentage. Fault-injection failures are intentional and show checker sensitivity to the tested defects.

## Reproduction limits

The technology-independent RTL, UVM, SVA and analog replay sources are retained. Original simulator binaries, licensed libraries, backend artifacts and compile logs are excluded. Test commands in the root README are examples for an appropriately licensed simulator, not a new validated run.
