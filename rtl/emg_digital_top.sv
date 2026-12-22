`timescale 1ns/1ps
// ============================================================================
// Module: emg_digital_top
// Purpose: Top-level digital chip (single 64 kHz synchronous clock domain)
//   - Instantiates Akhash's 5-block emg_pipeline directly (no duplicated RTL)
//   - Aligns decision_valid by 1 cycle for registered activation_detector output
//   - Connects pipeline to safety_logic (with ADC watchdog), position_controller,
//     and pwm_gen; forwards 64 kHz adc_clk to the SkyWater 130 nm analog chiplet
// ============================================================================
module emg_digital_top #(
    parameter int POS_W          = 10,
    parameter int DUTY_W         = 8,
    parameter int WDT_MAX_CYCLES = 96  // 3 missed A/B pairs @ 64 kHz (1.5 ms)
) (
    input  logic             clk,            // 64 kHz single digital clock
    input  logic             rst_n,          // Active-low reset

    // Chip-to-chip link to/from Analog Chip (SkyWater 130 nm)
    output logic             adc_clk,        // 64 kHz clock supplied to analog chip
    output logic             adc_rst_n,      // Active-low reset forwarded to analog chip
    input  logic             adc_sdo,        // Serial ADC data
    input  logic             adc_fs,         // 1-clock frame sync aligned with ch bit
    input  logic             notch_en,       // 1 = enable 60 Hz notch in emg_filter

    // Joint feedback, safety, and evaluation hooks
    input  logic [POS_W-1:0] pos_fb,         // 10-bit joint position [0..1023]
    input  logic             ext_fault,      // Optional external/ADC fault (tie 0 if unused)
    input  logic             fault_clear,    // Active-high fault clear
    input  logic             target_load,    // Optional direct target override for eval
    input  logic [POS_W-1:0] target_ext,

    // Motor drive & evaluation status outputs
    output logic             pwm_out,        // Gated 250 Hz PWM drive (0 on fault)
    output logic             motor_dir,      // 1 = FLEX (+pos), 0 = EXTEND (-pos)
    output logic             safe_stop,      // Immediate + latched motor cutoff
    output logic             wdt_fault,      // Missing/stale ADC frame or broken A/B order
    output logic             limit_fault,    // Joint hard-limit violation (<32 or >991)
    output logic [1:0]       command,        // Active detector decision (00/01/10)
    output logic             decision_valid, // 1-cycle pulse aligned with updated command
    output logic [POS_W-1:0] target_pos      // Active position target
);

    // Forward single 64 kHz clock directly to analog chip (zero CDC)
    assign adc_clk = clk;
    assign adc_rst_n = rst_n;

    // Interconnects from Akhash's 5-block emg_pipeline
    logic [1:0]        pipe_command;
    logic              pipe_decision_valid;
    logic              pipe_decision_valid_d1;
    logic [9:0]        pipe_env_a;
    logic [9:0]        pipe_env_b;

    // Control loop interconnects
    logic [DUTY_W-1:0] ctrl_pwm_duty;
    logic              ctrl_motor_dir;
    logic              pwm_period_tick;
    logic              fault_latched;

    // ------------------------------------------------------------------------
    // 1. Existing 5-block EMG front-end pipeline (Akhash's emg_pipeline.sv)
    // ------------------------------------------------------------------------
    emg_pipeline u_pipeline (
        .clk            (clk),
        .rst_n          (rst_n),
        .sdo            (adc_sdo),
        .fs             (adc_fs),
        .notch_en       (notch_en),
        .command        (pipe_command),
        .decision_valid (pipe_decision_valid),
        .envelope_a     (pipe_env_a),
        .envelope_b     (pipe_env_b)
    );

    // Align decision_valid by 1 clock to match registered activation_detector output
    always_ff @(posedge clk) begin
        if (!rst_n)
            pipe_decision_valid_d1 <= 1'b0;
        else
            pipe_decision_valid_d1 <= pipe_decision_valid;
    end

    assign command        = pipe_command;
    assign decision_valid = pipe_decision_valid_d1;

    // ------------------------------------------------------------------------
    // 2. Safety logic (watchdog on decision_valid + hard joint limits + ext_fault)
    // ------------------------------------------------------------------------
    safety_logic #(
        .POS_W          (POS_W),
        .POS_HARD_MIN   (32),
        .POS_HARD_MAX   (991),
        .WDT_MAX_CYCLES (WDT_MAX_CYCLES)
    ) u_safety (
        .clk            (clk),
        .rst_n          (rst_n),
        .adc_fault      (ext_fault),
        .decision_valid (pipe_decision_valid),
        .pos_fb         (pos_fb),
        .fault_clear    (fault_clear),
        .safe_stop      (safe_stop),
        .fault_latched  (fault_latched),
        .wdt_fault      (wdt_fault),
        .limit_fault    (limit_fault)
    );

    // ------------------------------------------------------------------------
    // 3. Closed-loop proportional position controller
    // ------------------------------------------------------------------------
    position_controller #(
        .POS_W        (POS_W),
        .DUTY_W       (DUTY_W),
        .KP_SHIFT     (2),
        .DEADBAND     (2),
        .POS_MIN_SAFE (64),
        .POS_MAX_SAFE (960),
        .POS_REST     (512),
        .POS_FLEX     (768),
        .POS_EXTEND   (256)
    ) u_ctrl (
        .clk           (clk),
        .rst_n         (rst_n),
        .ctrl_tick     (pwm_period_tick),
        .safe_stop     (safe_stop),
        .command_valid (pipe_decision_valid_d1),
        .command       (pipe_command),
        .target_load   (target_load),
        .target_ext    (target_ext),
        .pos_fb        (pos_fb),
        .target_pos    (target_pos),
        .pwm_duty      (ctrl_pwm_duty),
        .motor_dir     (ctrl_motor_dir)
    );

    // ------------------------------------------------------------------------
    // 4. Fail-safe 8-bit PWM generator (250 Hz @ 64 kHz clock)
    // ------------------------------------------------------------------------
    pwm_gen #(
        .DUTY_W (DUTY_W)
    ) u_pwm (
        .clk             (clk),
        .rst_n           (rst_n),
        .safe_stop       (safe_stop),
        .duty_in         (ctrl_pwm_duty),
        .dir_in          (ctrl_motor_dir),
        .pwm_out         (pwm_out),
        .motor_dir       (motor_dir),
        .pwm_period_tick (pwm_period_tick)
    );

endmodule
