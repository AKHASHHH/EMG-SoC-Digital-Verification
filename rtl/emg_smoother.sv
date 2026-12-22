`timescale 1ns/1ps
// ============================================================================
// Module: emg_smoother
// Purpose: 2-channel EMG linear envelope detector (Exponential Moving Average)
//   - Multiplier-free: env_acc <= env_acc - (env_acc >> SHIFT_K) + rect_in
//   - Default SHIFT_K = 6 @ fs = 2 kS/s/ch -> fc ~ 5.0 Hz, tau = 32 ms
//   - Provides both streaming (env_out/ch_out/valid_out) and parallel
//     (env_ch_a, env_ch_b) outputs for easy connection to activation detector
// Latency: 1 clock cycle from valid_in to valid_out
// ============================================================================
module emg_smoother #(
    parameter int DATA_W  = 10, // Unsigned rectified sample width
    parameter int SHIFT_K = 6   // alpha = 1/64 -> fc ~ 5 Hz, tau = 32 ms @ 2 kS/s
) (
    input  logic              clk,
    input  logic              rst_n,     // Active-low synchronous reset
    input  logic              valid_in,  // 1-cycle pulse from rectifier
    input  logic              ch_in,     // 0 = Channel A, 1 = Channel B
    input  logic [DATA_W-1:0] rect_in,   // Unsigned rectified EMG magnitude

    output logic              valid_out,
    output logic              ch_out,
    output logic [DATA_W-1:0] env_out,   // Streaming smoothed level for ch_out
    output logic [DATA_W-1:0] env_ch_a,  // Latest Channel A envelope (continuous)
    output logic [DATA_W-1:0] env_ch_b   // Latest Channel B envelope (continuous)
);

    localparam int ACC_W = DATA_W + SHIFT_K;

    logic [ACC_W-1:0] env_acc [0:1];
    logic [ACC_W-1:0] env_next;

    // Exact fixed-point EMA update (cannot overflow unsigned ACC_W bits)
    assign env_next = env_acc[ch_in] - (env_acc[ch_in] >> SHIFT_K)
                    + {{SHIFT_K{1'b0}}, rect_in};

    assign env_ch_a = env_acc[0][ACC_W-1:SHIFT_K];
    assign env_ch_b = env_acc[1][ACC_W-1:SHIFT_K];

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            env_acc[0] <= '0;
            env_acc[1] <= '0;
            valid_out  <= 1'b0;
            ch_out     <= 1'b0;
            env_out    <= '0;
        end else begin
            valid_out <= valid_in;
            if (valid_in) begin
                env_acc[ch_in] <= env_next;
                env_out        <= env_next[ACC_W-1:SHIFT_K];
                ch_out         <= ch_in;
            end
        end
    end

endmodule
