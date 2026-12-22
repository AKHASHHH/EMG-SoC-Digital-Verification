`timescale 1ns/1ps
// ============================================================================
// Module: emg_filter
// Purpose: 2-channel time-multiplexed EMG digital front-end filter
//   - Converts 10-bit offset-binary ADC codes (0..1023, mid=512) to signed
//   - Stage 1: Per-channel 1st-order HPF / DC blocker (fc ~ 20 Hz @ fs=2 kHz)
//   - Stage 2: Optional 2nd-order 60 Hz IIR notch (Q12.8 internal feedback)
// Latency: 1 clock cycle from valid_in to valid_out
// ============================================================================
module emg_filter #(
    parameter int DATA_W   = 10, // 10-bit ADC width
    parameter int HP_SHIFT = 4,  // alpha = 1/16 -> fc ~ 19.9 Hz @ 2 kS/s
    parameter int FRAC_W   = 6   // Fractional bits for DC baseline accumulator
) (
    input  logic                     clk,
    input  logic                     rst_n,     // Active-low synchronous reset
    input  logic                     notch_en,  // 1 = enable 60 Hz notch, 0 = HPF only
    input  logic                     valid_in,  // 1-cycle pulse from ADC receiver
    input  logic                     ch_in,     // 0 = Channel A, 1 = Channel B
    input  logic [DATA_W-1:0]        adc_in,    // 10-bit unsigned offset-binary (zero=512)

    output logic                     valid_out,
    output logic                     ch_out,
    output logic signed [DATA_W-1:0] filt_out   // 10-bit signed filtered EMG [-512, +511]
);

    // Saturation bounds for signed DATA_W
    localparam logic signed [DATA_W-1:0] MAX_VAL = (1 << (DATA_W - 1)) - 1;  // +511
    localparam logic signed [DATA_W-1:0] MIN_VAL = -(1 << (DATA_W - 1));     // -512

    // 60 Hz IIR Notch coefficients @ fs = 2000 Hz, r = 15/16 (0.9375), Q2.13 (scale = 8192)
    // H(z) = (b0 + b1*z^-1 + b2*z^-2) / (1 + a1*z^-1 + a2*z^-2)
    localparam logic signed [15:0] B0 =  16'sd7696;   //  0.93945 * 8192
    localparam logic signed [15:0] B1 = -16'sd15120;  // -2*0.93945*cos(2*pi*60/2000)*8192
    localparam logic signed [15:0] B2 =  16'sd7696;   //  0.93945 * 8192
    localparam logic signed [15:0] A1 = -16'sd15088;  // -2*0.9375*cos(2*pi*60/2000)*8192
    localparam logic signed [15:0] A2 =  16'sd7200;   //  0.9375^2 * 8192

    // Per-channel state registers (index 0 = Ch A, index 1 = Ch B)
    logic signed [DATA_W+FRAC_W-1:0] dc_acc [0:1];
    logic signed [39:0]              s1     [0:1];
    logic signed [39:0]              s2     [0:1];

    // High-pass / DC blocker datapath signals
    logic signed [DATA_W-1:0]        x_signed;
    logic signed [DATA_W+FRAC_W-1:0] x_scaled;
    logic signed [DATA_W+FRAC_W:0]   dc_err;
    logic signed [DATA_W+FRAC_W:0]   dc_step;
    logic signed [DATA_W+FRAC_W-1:0] dc_next;
    logic signed [DATA_W+FRAC_W:0]   dc_round;
    logic signed [DATA_W:0]          hp_raw;
    logic signed [DATA_W-1:0]        hp_sat;

    // Notch datapath signals (Q12.8 internal feedback to eliminate deadband)
    logic signed [19:0]              x_q;
    logic signed [39:0]              y_notch_full;
    logic signed [39:0]              y_q_wide;
    logic signed [19:0]              y_q;
    logic signed [39:0]              s1_next;
    logic signed [39:0]              s2_next;
    logic signed [39:0]              y_out_int;
    logic signed [DATA_W-1:0]        notch_sat;

    // 1. Offset-binary (mid=512) -> signed two's complement [-512, +511]
    assign x_signed = {~adc_in[DATA_W-1], adc_in[DATA_W-2:0]};

    // 2. High-pass / DC blocker math for active channel
    always_comb begin
        x_scaled = $signed({x_signed, {FRAC_W{1'b0}}});
        dc_err   = $signed({x_scaled[DATA_W+FRAC_W-1], x_scaled})
                 - $signed({dc_acc[ch_in][DATA_W+FRAC_W-1], dc_acc[ch_in]});
        dc_step  = dc_err >>> HP_SHIFT;
        dc_next  = dc_acc[ch_in] + $signed(dc_step[DATA_W+FRAC_W-1:0]);

        // Round DC estimate to nearest integer LSB before subtraction
        dc_round = ($signed({dc_next[DATA_W+FRAC_W-1], dc_next})
                 + $signed(1 << (FRAC_W - 1))) >>> FRAC_W;
        hp_raw   = $signed({x_signed[DATA_W-1], x_signed})
                 - $signed(dc_round[DATA_W:0]);

        if (hp_raw > $signed({1'b0, MAX_VAL}))
            hp_sat = MAX_VAL;
        else if (hp_raw < $signed({1'b1, MIN_VAL}))
            hp_sat = MIN_VAL;
        else
            hp_sat = hp_raw[DATA_W-1:0];
    end

    // 3. Direct Form II Transposed 60 Hz IIR Notch (Q12.8 internal feedback)
    always_comb begin
        x_q          = {{(12-DATA_W){hp_sat[DATA_W-1]}}, hp_sat, 8'b0};
        y_notch_full = (B0 * x_q) + s1[ch_in];
        y_q_wide     = (y_notch_full + 40'sd4096) >>> 13;

        // Clamp internal Q12.8 state to +/-1024 to prevent wrap-around
        if (y_q_wide > 40'sd262143)
            y_q = 20'sd262143;
        else if (y_q_wide < -40'sd262144)
            y_q = -20'sd262144;
        else
            y_q = y_q_wide[19:0];

        s1_next   = (B1 * x_q) - (A1 * y_q) + s2[ch_in];
        s2_next   = (B2 * x_q) - (A2 * y_q);

        // Round Q12.8 back to integer 10-bit signed output
        y_out_int = (y_q_wide + 40'sd128) >>> 8;

        if (y_out_int > $signed({{(40-DATA_W){1'b0}}, MAX_VAL}))
            notch_sat = MAX_VAL;
        else if (y_out_int < $signed({{(40-DATA_W){1'b1}}, MIN_VAL}))
            notch_sat = MIN_VAL;
        else
            notch_sat = y_out_int[DATA_W-1:0];
    end

    // 4. Sequential state & output registers
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            dc_acc[0] <= '0;
            dc_acc[1] <= '0;
            s1[0]     <= '0;
            s1[1]     <= '0;
            s2[0]     <= '0;
            s2[1]     <= '0;
            valid_out <= 1'b0;
            ch_out    <= 1'b0;
            filt_out  <= '0;
        end else begin
            valid_out <= valid_in;
            if (valid_in) begin
                dc_acc[ch_in] <= dc_next;
                if (notch_en) begin
                    s1[ch_in] <= s1_next;
                    s2[ch_in] <= s2_next;
                    filt_out  <= notch_sat;
                end else begin
                    filt_out  <= hp_sat;
                end
                ch_out <= ch_in;
            end
        end
    end

endmodule
