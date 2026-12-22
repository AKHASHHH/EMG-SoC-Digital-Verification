`timescale 1ns/1ps
module position_controller #(
    parameter int POS_W        = 10,  // 10-bit unsigned position: 0..1023 (0 deg .. 90 deg)
    parameter int DUTY_W       = 8,   // 8-bit PWM duty: 0..255 (0% .. 100%)
    parameter int KP_SHIFT     = 2,   // Proportional gain Kp = 4
    parameter int DEADBAND     = 2,   // +/-2 counts (~0.20% of full scale -> duty = 0)
    parameter int POS_MIN_SAFE = 64,  // Soft lower clamp (safely inside hard limit 32)
    parameter int POS_MAX_SAFE = 960, // Soft upper clamp (safely inside hard limit 991)
    parameter int POS_REST     = 512, // 00=REST   -> 50% neutral safe rest position (45.0 deg)
    parameter int POS_FLEX     = 768, // 01=FLEX   -> 75% flexion target (67.5 deg)
    parameter int POS_EXTEND   = 256  // 10=EXTEND -> 25% extension target (22.5 deg)
) (
    input  logic              clk,           // 64 kHz single digital clock
    input  logic              rst_n,         // Active-low synchronous reset
    input  logic              ctrl_tick,     // 1-cycle update pulse from pwm_gen (250 Hz)
    input  logic              safe_stop,     // From safety_logic
    input  logic              command_valid, // 1-cycle decision_valid pulse from activation detector
    input  logic [1:0]        command,       // 00=REST, 01=FLEX, 10=EXTEND (11=unused -> REST)
    input  logic              target_load,   // Optional direct target override for eval sweeps
    input  logic [POS_W-1:0]  target_ext,    // External target when target_load=1
    input  logic [POS_W-1:0]  pos_fb,        // Current joint position feedback [0..1023]

    output logic [POS_W-1:0]  target_pos,    // Active target setpoint [POS_MIN_SAFE..POS_MAX_SAFE]
    output logic [DUTY_W-1:0] pwm_duty,      // Commanded PWM duty [0..255]
    output logic              motor_dir      // 1 = FLEX (+pos), 0 = EXTEND (-pos)
);

    localparam logic [1:0] CMD_REST   = 2'b00;
    localparam logic [1:0] CMD_FLEX   = 2'b01;
    localparam logic [1:0] CMD_EXTEND = 2'b10;
    localparam int         MAX_DUTY   = (1 << DUTY_W) - 1;

    logic [POS_W-1:0]        target_next;
    logic signed [POS_W:0]   err;
    logic [POS_W:0]          abs_err;
    logic [POS_W+KP_SHIFT:0] scaled_cmd;
    logic [DUTY_W-1:0]       duty_next;
    logic                    dir_next;

    // 1. Target setpoint selection (latched on command_valid or target_load)
    always_comb begin
        target_next = target_pos;
        if (target_load) begin
            if (target_ext < POS_W'(POS_MIN_SAFE))
                target_next = POS_W'(POS_MIN_SAFE);
            else if (target_ext > POS_W'(POS_MAX_SAFE))
                target_next = POS_W'(POS_MAX_SAFE);
            else
                target_next = target_ext;
        end else if (command_valid && !safe_stop) begin
            unique case (command)
                CMD_FLEX:   target_next = POS_W'(POS_FLEX);
                CMD_EXTEND: target_next = POS_W'(POS_EXTEND);
                CMD_REST:   target_next = POS_W'(POS_REST);
                default:    target_next = POS_W'(POS_REST); // Safe fallback for unused 2'b11
            endcase
        end
    end

    // 2. Proportional control law with deadband
    always_comb begin
        err        = $signed({1'b0, target_pos}) - $signed({1'b0, pos_fb});
        dir_next   = (err >= 0) ? 1'b1 : 1'b0;
        abs_err    = (err < 0) ? $unsigned(-err) : $unsigned(err);
        scaled_cmd = {{KP_SHIFT{1'b0}}, abs_err} << KP_SHIFT;

        if (safe_stop || (abs_err <= (POS_W+1)'(DEADBAND))) begin
            duty_next = '0;
        end else if (scaled_cmd >= (POS_W+KP_SHIFT+1)'(MAX_DUTY)) begin
            duty_next = DUTY_W'(MAX_DUTY);
        end else begin
            duty_next = scaled_cmd[DUTY_W-1:0];
        end
    end

    // 3. Output and target registers
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            target_pos <= POS_W'(POS_REST);
            pwm_duty   <= '0;
            motor_dir  <= 1'b0;
        end else begin
            target_pos <= target_next;
            if (safe_stop) begin
                pwm_duty  <= '0;
                motor_dir <= 1'b0;
            end else if (ctrl_tick) begin
                pwm_duty  <= duty_next;
                motor_dir <= dir_next;
            end
        end
    end

endmodule
