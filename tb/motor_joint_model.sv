`timescale 1ns/1ps
module motor_joint_model #(
    parameter int POS_W    = 10,  // 10-bit unsigned joint angle (0..1023)
    parameter int FRAC_W   = 8,   // 8 fractional sub-bits (256 sub-counts/LSB)
    parameter int VEL_STEP = 4,   // 4 sub-counts/clk = 4 LSB per 4 ms PWM period at 100% duty
    parameter int POS_INIT = 512  // Mid-range neutral start (45.0 deg)
) (
    input  logic             clk,
    input  logic             rst_n,
    input  logic             pwm_in,
    input  logic             dir_in,
    input  logic             force_pos_en,  // Testbench hook to inject limit faults
    input  logic [POS_W-1:0] force_pos_val,

    output logic [POS_W-1:0] pos_fb
);

    localparam int FP_W = POS_W + FRAC_W;
    localparam logic [FP_W-1:0] MAX_FP = {{POS_W{1'b1}}, {FRAC_W{1'b0}}};

    logic [FP_W-1:0] pos_fp;

    assign pos_fb = pos_fp[FP_W-1:FRAC_W];

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            pos_fp <= {POS_W'(POS_INIT), {FRAC_W{1'b0}}};
        end else if (force_pos_en) begin
            pos_fp <= {force_pos_val, {FRAC_W{1'b0}}};
        end else if (pwm_in) begin
            if (dir_in) begin
                if (pos_fp <= (MAX_FP - FP_W'(VEL_STEP)))
                    pos_fp <= pos_fp + FP_W'(VEL_STEP);
                else
                    pos_fp <= MAX_FP;
            end else begin
                if (pos_fp >= FP_W'(VEL_STEP))
                    pos_fp <= pos_fp - FP_W'(VEL_STEP);
                else
                    pos_fp <= '0;
            end
        end
    end

endmodule
