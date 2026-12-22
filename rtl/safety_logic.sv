`timescale 1ns/1ps
module safety_logic #(
    parameter int POS_W          = 10,  // 10-bit joint position (0..1023)
    parameter int POS_HARD_MIN   = 32,  // Hard lower limit (~3.1% FS)
    parameter int POS_HARD_MAX   = 991, // Hard upper limit (~96.9% FS)
    parameter int WDT_MAX_CYCLES = 96   // 3 paired A/B frames @ 64 kHz (3 * 32 = 96 clks = 1.5 ms)
) (
    input  logic             clk,            // 64 kHz single digital clock
    input  logic             rst_n,          // Active-low synchronous reset
    input  logic             adc_fault,      // Explicit link/frame fault from emg_pipeline
    input  logic             decision_valid, // 1-cycle pulse per A/B sample pair (every 32 clks)
    input  logic [POS_W-1:0] pos_fb,         // Current joint position feedback
    input  logic             fault_clear,    // Active-high clear (ignored while any fault persists)

    output logic             safe_stop,      // Immediate + latched motor cutoff
    output logic             fault_latched,  // Latched fault status
    output logic             wdt_fault,      // Active watchdog timeout (missing/stale ADC frames)
    output logic             limit_fault     // Active joint hard-limit violation
);

    localparam int WDT_W = $clog2(WDT_MAX_CYCLES + 1);

    logic [WDT_W-1:0] wdt_cnt;
    logic             any_fault;

    assign limit_fault = (pos_fb < POS_W'(POS_HARD_MIN)) || (pos_fb > POS_W'(POS_HARD_MAX));
    assign wdt_fault   = (wdt_cnt >= WDT_W'(WDT_MAX_CYCLES));
    assign any_fault   = adc_fault || wdt_fault || limit_fault;

    // Zero-cycle immediate cutoff on any fault + latched hold until safe and cleared
    assign safe_stop   = fault_latched || any_fault;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            wdt_cnt       <= '0;
            fault_latched <= 1'b0;
        end else begin
            // Watchdog resets on every valid paired-channel decision
            if (decision_valid) begin
                wdt_cnt <= '0;
            end else if (wdt_cnt < WDT_W'(WDT_MAX_CYCLES)) begin
                wdt_cnt <= wdt_cnt + 1'b1;
            end

            // Fault latch: cannot be cleared while any fault source remains active
            if (any_fault) begin
                fault_latched <= 1'b1;
            end else if (fault_clear) begin
                fault_latched <= 1'b0;
            end
        end
    end

endmodule
