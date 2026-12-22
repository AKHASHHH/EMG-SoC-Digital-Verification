`timescale 1ns/1ps
module tb_control_loop;

    localparam int POS_W          = 10;
    localparam int DUTY_W         = 8;
    localparam int WDT_MAX_CYCLES = 96; // 3 paired A/B frames @ 64 kHz (1.5 ms)

    logic              clk;
    logic              rst_n;
    logic              adc_stream_en;
    logic [4:0]        pair_cnt;
    logic              decision_valid;
    logic [1:0]        command;
    logic              adc_fault;
    logic              fault_clear;
    logic              target_load;
    logic [POS_W-1:0]  target_ext;

    logic [POS_W-1:0]  pos_fb;
    logic [POS_W-1:0]  target_pos;
    logic [DUTY_W-1:0] pwm_duty;
    logic              ctrl_dir;
    logic              pwm_out;
    logic              motor_dir;
    logic              pwm_tick;
    logic              safe_stop;
    logic              fault_latched;
    logic              wdt_fault;
    logic              limit_fault;

    logic              force_pos_en;
    logic [POS_W-1:0]  force_pos_val;

    // Single 64 kHz digital clock (T = 15.624 us -> 64.004 kHz)
    initial clk = 1'b0;
    always #7812 clk = ~clk;

    // Emulates Akhash's emg_pipeline decision_valid (1-cycle pulse every 32 clks = 2 kS/s/ch)
    always_ff @(posedge clk) begin
        if (!rst_n || !adc_stream_en) begin
            pair_cnt       <= 5'd0;
            decision_valid <= 1'b0;
        end else if (pair_cnt == 5'd31) begin
            pair_cnt       <= 5'd0;
            decision_valid <= 1'b1;
        end else begin
            pair_cnt       <= pair_cnt + 5'd1;
            decision_valid <= 1'b0;
        end
    end

    safety_logic #(
        .POS_W          (POS_W),
        .POS_HARD_MIN   (32),
        .POS_HARD_MAX   (991),
        .WDT_MAX_CYCLES (WDT_MAX_CYCLES)
    ) u_safety (
        .clk            (clk),
        .rst_n          (rst_n),
        .adc_fault      (adc_fault),
        .decision_valid (decision_valid),
        .pos_fb         (pos_fb),
        .fault_clear    (fault_clear),
        .safe_stop      (safe_stop),
        .fault_latched  (fault_latched),
        .wdt_fault      (wdt_fault),
        .limit_fault    (limit_fault)
    );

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
        .ctrl_tick     (pwm_tick),
        .safe_stop     (safe_stop),
        .command_valid (decision_valid),
        .command       (command),
        .target_load   (target_load),
        .target_ext    (target_ext),
        .pos_fb        (pos_fb),
        .target_pos    (target_pos),
        .pwm_duty      (pwm_duty),
        .motor_dir     (ctrl_dir)
    );

    pwm_gen #(.DUTY_W(DUTY_W)) u_pwm (
        .clk             (clk),
        .rst_n           (rst_n),
        .safe_stop       (safe_stop),
        .duty_in         (pwm_duty),
        .dir_in          (ctrl_dir),
        .pwm_out         (pwm_out),
        .motor_dir       (motor_dir),
        .pwm_period_tick (pwm_tick)
    );

    motor_joint_model #(
        .POS_W    (POS_W),
        .FRAC_W   (8),
        .VEL_STEP (4),
        .POS_INIT (512)
    ) u_motor (
        .clk           (clk),
        .rst_n         (rst_n),
        .pwm_in        (pwm_out),
        .dir_in        (motor_dir),
        .force_pos_en  (force_pos_en),
        .force_pos_val (force_pos_val),
        .pos_fb        (pos_fb)
    );

    // Dump waveform for Verdi / GTKWave / progress report
    initial begin
        $dumpfile("control_loop_wave.vcd");
        $dumpvars(0, tb_control_loop);
    end

    task automatic wait_pwm_periods(input int n);
        repeat (n) begin
            @(posedge clk);
            while (!pwm_tick) @(posedge clk);
        end
    endtask

    int  err_counts;
    real err_pct;

    initial begin
        rst_n         = 1'b0;
        adc_stream_en = 1'b1;
        command       = 2'b00; // REST
        adc_fault     = 1'b0;
        fault_clear   = 1'b0;
        target_load   = 1'b0;
        target_ext    = 10'd512;
        force_pos_en  = 1'b0;
        force_pos_val = 10'd512;

        repeat (10) @(negedge clk);
        rst_n = 1'b1;

        // ------------------------------------------------------------
        // Test 1: FLEX command (512 -> 768)
        // ------------------------------------------------------------
        command = 2'b01;
        wait_pwm_periods(160);
        err_counts = (pos_fb > target_pos) ? (pos_fb - target_pos) : (target_pos - pos_fb);
        err_pct    = (err_counts * 100.0) / 1023.0;
        $display("[TEST 1 - FLEX]         target=%0d, pos_fb=%0d, err=%.2f%%, pwm_duty=%0d",
                 target_pos, pos_fb, err_pct, pwm_duty);
        if (target_pos != 10'd768 || err_pct > 5.0 || safe_stop) begin
            $display("@@@FAIL");
            $finish;
        end

        // ------------------------------------------------------------
        // Test 2: FLEX -> EXTEND transition (768 -> 256)
        // ------------------------------------------------------------
        command = 2'b10;
        wait_pwm_periods(220);
        err_counts = (pos_fb > target_pos) ? (pos_fb - target_pos) : (target_pos - pos_fb);
        err_pct    = (err_counts * 100.0) / 1023.0;
        $display("[TEST 2 - FLEX->EXTEND] target=%0d, pos_fb=%0d, err=%.2f%%, pwm_duty=%0d",
                 target_pos, pos_fb, err_pct, pwm_duty);
        if (target_pos != 10'd256 || err_pct > 5.0 || safe_stop) begin
            $display("@@@FAIL");
            $finish;
        end

        // ------------------------------------------------------------
        // Test 3: EXTEND -> REST return to safe neutral (256 -> 512, duty=0)
        // ------------------------------------------------------------
        command = 2'b00;
        wait_pwm_periods(160);
        err_counts = (pos_fb > target_pos) ? (pos_fb - target_pos) : (target_pos - pos_fb);
        err_pct    = (err_counts * 100.0) / 1023.0;
        $display("[TEST 3 - REST Safe]    target=%0d, pos_fb=%0d, err=%.2f%%, pwm_duty=%0d",
                 target_pos, pos_fb, err_pct, pwm_duty);
        if (target_pos != 10'd512 || err_pct > 5.0 || pwm_duty != 8'd0 || safe_stop) begin
            $display("@@@FAIL");
            $finish;
        end

        // ------------------------------------------------------------
        // Test 4: Watchdog Fault when ADC stops while command held at FLEX
        // ------------------------------------------------------------
        command = 2'b01; // Start flexing
        wait_pwm_periods(5);

        // Stop ADC frames while command remains stuck at FLEX (01)
        adc_stream_en = 1'b0;

        // Verify brief decision_valid=0 gap (10 clks) does NOT false-trip
        repeat (10) @(negedge clk);
        if (wdt_fault || safe_stop) begin
            $display("ERROR: Watchdog false-tripped during normal inter-frame gap.");
            $display("@@@FAIL");
            $finish;
        end

        // Wait past WDT_MAX_CYCLES (96 clks total)
        repeat (95) @(negedge clk);
        #1;
        if (!wdt_fault || !safe_stop || pwm_out !== 1'b0 || motor_dir !== 1'b0) begin
            $display("ERROR: Watchdog failed to trigger safe_stop on stopped ADC frames.");
            $display("@@@FAIL");
            $finish;
        end

        // Verify fault_clear is ignored while ADC is still dead
        fault_clear = 1'b1;
        @(negedge clk);
        fault_clear = 1'b0;
        #1;
        if (!safe_stop) begin
            $display("ERROR: safe_stop cleared while ADC stream was still stopped.");
            $display("@@@FAIL");
            $finish;
        end

        // Resume ADC stream -> watchdog counter resets, fault remains latched until cleared
        adc_stream_en = 1'b1;
        repeat (35) @(negedge clk);
        if (wdt_fault || !safe_stop) begin
            $display("ERROR: Watchdog status/latch mismatch after ADC resumed.");
            $display("@@@FAIL");
            $finish;
        end

        fault_clear = 1'b1;
        @(negedge clk);
        fault_clear = 1'b0;
        #1;
        if (safe_stop) begin
            $display("ERROR: fault_clear failed after ADC stream recovered.");
            $display("@@@FAIL");
            $finish;
        end
        $display("[TEST 4 - WDT Fault]    no false trip on normal gaps; latched safe_stop at 96 clks (1.5 ms)");

        // ------------------------------------------------------------
        // Test 5: Direct adc_fault immediate cutoff, latch, and clear
        // ------------------------------------------------------------
        wait_pwm_periods(3);
        @(negedge clk);
        adc_fault = 1'b1;
        #1;
        if (!safe_stop || pwm_out !== 1'b0) begin
            $display("ERROR: PWM did not shut off immediately on adc_fault.");
            $display("@@@FAIL");
            $finish;
        end
        @(negedge clk);
        adc_fault = 1'b0;
        repeat (5) @(negedge clk);
        if (!safe_stop || !fault_latched) begin
            $display("ERROR: adc_fault did not stay latched.");
            $display("@@@FAIL");
            $finish;
        end
        fault_clear = 1'b1;
        @(negedge clk);
        fault_clear = 1'b0;
        #1;
        if (safe_stop) begin
            $display("ERROR: fault_clear failed after adc_fault cleared.");
            $display("@@@FAIL");
            $finish;
        end
        $display("[TEST 5 - ADC Fault]    zero-cycle cutoff, latch, and clear verified");

        // ------------------------------------------------------------
        // Test 6: Joint hard-limit violation (> 991) and guarded clear
        // ------------------------------------------------------------
        @(negedge clk);
        force_pos_en  = 1'b1;
        force_pos_val = 10'd1010;
        @(negedge clk);
        force_pos_en  = 1'b0;
        #1;
        if (!safe_stop || !limit_fault || pwm_out !== 1'b0) begin
            $display("ERROR: Joint limit fault failed to cut off PWM.");
            $display("@@@FAIL");
            $finish;
        end
        fault_clear = 1'b1;
        @(negedge clk);
        fault_clear = 1'b0;
        #1;
        if (!safe_stop) begin
            $display("ERROR: safe_stop cleared while position still out of bounds.");
            $display("@@@FAIL");
            $finish;
        end
        force_pos_en  = 1'b1;
        force_pos_val = 10'd512;
        @(negedge clk);
        force_pos_en  = 1'b0;
        fault_clear   = 1'b1;
        @(negedge clk);
        fault_clear   = 1'b0;
        #1;
        if (safe_stop) begin
            $display("ERROR: safe_stop did not clear after returning in-bounds.");
            $display("@@@FAIL");
            $finish;
        end
        $display("[TEST 6 - Limit Fault]  hard-limit cutoff and guarded clear verified");

        $display("@@@PASS");
        $finish;
    end

endmodule
