`timescale 1ns/1ps
module pwm_gen #(
    parameter int DUTY_W = 8
) (
    input  logic              clk,
    input  logic              rst_n,
    input  logic              safe_stop,
    input  logic [DUTY_W-1:0] duty_in,
    input  logic              dir_in,

    output logic              pwm_out,
    output logic              motor_dir,
    output logic              pwm_period_tick // Pulses 1 cycle every 2^DUTY_W clocks
);

    logic [DUTY_W-1:0] cnt;
    logic              pwm_reg;
    logic              dir_reg;

    assign pwm_period_tick = (cnt == '0);

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            cnt     <= '0;
            pwm_reg <= 1'b0;
            dir_reg <= 1'b0;
        end else begin
            cnt <= cnt + 1'b1;
            if (safe_stop) begin
                pwm_reg <= 1'b0;
                dir_reg <= 1'b0;
            end else begin
                pwm_reg <= (duty_in == {DUTY_W{1'b1}}) ? 1'b1 : (cnt < duty_in);
                dir_reg <= dir_in;
            end
        end
    end

    // Combinational fail-safe gate guarantees zero-cycle shutdown on fault
    assign pwm_out   = safe_stop ? 1'b0 : pwm_reg;
    assign motor_dir = safe_stop ? 1'b0 : dir_reg;

endmodule
