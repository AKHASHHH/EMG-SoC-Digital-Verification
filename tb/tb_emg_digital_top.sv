
`timescale 1ns/1ps

module tb_emg_digital_top;

    localparam logic [1:0] REST   = 2'b00;
    localparam logic [1:0] FLEX   = 2'b01;
    localparam logic [1:0] EXTEND = 2'b10;

    // 64 kHz ADC/digital clock
    logic clk = 0;
    always #7812.5 clk = ~clk;

    logic rst_n = 0;
    logic adc_sdo = 0;
    logic adc_fs = 0;
    logic notch_en = 0;
    logic ext_fault = 0;
    logic fault_clear = 0;
    logic target_load = 0;
    logic [9:0] target_ext = 512;

    logic force_pos_en = 0;
    logic [9:0] force_pos_val = 512;

    wire adc_clk;
    wire pwm_out;
    wire motor_dir;
    wire safe_stop;
    wire wdt_fault;
    wire limit_fault;
    wire [1:0] command;
    wire decision_valid;
    wire [9:0] target_pos;
    wire [9:0] pos_fb;

    int passes = 0;
    int failures = 0;
    int decisions = 0;
    int pos_after_flex;

    // Complete digital SoC
    emg_digital_top dut (
        .clk(clk),
        .rst_n(rst_n),
        .adc_clk(adc_clk),
        .adc_rst_n(),
        .adc_sdo(adc_sdo),
        .adc_fs(adc_fs),
        .notch_en(notch_en),
        .pos_fb(pos_fb),
        .ext_fault(ext_fault),
        .fault_clear(fault_clear),
        .target_load(target_load),
        .target_ext(target_ext),
        .pwm_out(pwm_out),
        .motor_dir(motor_dir),
        .safe_stop(safe_stop),
        .wdt_fault(wdt_fault),
        .limit_fault(limit_fault),
        .command(command),
        .decision_valid(decision_valid),
        .target_pos(target_pos)
    );

    // Behavioral motor connected to real PWM output
    motor_joint_model motor (
        .clk(clk),
        .rst_n(rst_n),
        .pwm_in(pwm_out),
        .dir_in(motor_dir),
        .force_pos_en(force_pos_en),
        .force_pos_val(force_pos_val),
        .pos_fb(pos_fb)
    );

    always @(posedge clk) begin
        if (rst_n && decision_valid)
            decisions++;
    end

    task automatic check(
        input string name,
        input bit condition
    );
        if (condition) begin
            passes++;
            $display("PASS: %s", name);
        end else begin
            failures++;
            $display("FAIL: %s", name);
        end
    endtask

    // Transmitter changes data after rising edge;
    // ADC receiver samples on falling edge.
    task automatic send_bit(
        input bit data_bit,
        input bit start_frame
    );
        @(posedge clk);
        #1;
        adc_sdo = data_bit;
        adc_fs = start_frame;
        @(negedge clk);
        #1;
    endtask

    task automatic send_slot(
        input bit channel,
        input logic [9:0] sample
    );
        send_bit(channel, 1'b1);
        for (int i = 9; i >= 0; i--)
            send_bit(sample[i], 1'b0);
        repeat (5)
            send_bit(1'b0, 1'b0);
    endtask

    task automatic send_pair(
        input int a,
        input int b
    );
        send_slot(0, a[9:0]);
        send_slot(1, b[9:0]);
    endtask

    // Synthetic alternating-polarity EMG samples.
    // Not measured human EMG.
    task automatic send_activity(
        input int amplitude_a,
        input int amplitude_b,
        input int pairs
    );
        int a, b;
        for (int n = 0; n < pairs; n++) begin
            a = (n % 2 == 0)
              ? 512 + amplitude_a
              : 512 - amplitude_a;

            b = (n % 2 == 0)
              ? 512 + amplitude_b
              : 512 - amplitude_b;

            send_pair(a, b);
        end
    endtask

    task automatic check_movement(
        input string name,
        input logic [1:0] expected_cmd,
        input logic [9:0] expected_target
    );
        repeat (3) @(negedge clk);
        #1;

        $display(
            "STATE %s: command=%b target=%0d pos=%0d safe=%b decisions=%0d",
            name, command, target_pos,
            pos_fb, safe_stop, decisions
        );

        check(
            {name, " command"},
            command === expected_cmd
        );

        check(
            {name, " target"},
            target_pos === expected_target
        );

        check(
            {name, " no fault"},
            safe_stop === 1'b0
        );
    endtask

    initial begin
        $dumpfile("results/full_digital_top.vcd");
        $dumpvars(1, tb_emg_digital_top);

        // Hold reset for >2 ms, as required by the
        // analog interface power-up specification.
        repeat (140) @(negedge clk);
        rst_n = 1;

        // Test 1: No muscle activity
        send_activity(0, 0, 180);
        check_movement("REST", REST, 512);
        check("REST position within 1pct FS", ((pos_fb > 512) ? (pos_fb - 512) : (512 - pos_fb)) <= 10);

        // Test 2: Channel A dominance -> FLEX
        send_activity(250, 0, 900);
        check_movement("FLEX", FLEX, 768);
        check("FLEX position within 1pct FS", ((pos_fb > 768) ? (pos_fb - 768) : (768 - pos_fb)) <= 10);

        pos_after_flex = int'(pos_fb);
        check(
            "Motor moved toward FLEX target",
            pos_after_flex > 512
        );

        // Test 3: Channel B dominance -> EXTEND
        send_activity(0, 250, 1400);
        check_movement("EXTEND", EXTEND, 256);
        check("EXTEND position within 1pct FS", ((pos_fb > 256) ? (pos_fb - 256) : (256 - pos_fb)) <= 10);

        check(
            "Motor moved toward EXTEND target",
            int'(pos_fb) < pos_after_flex
        );

        // Test 4: Return to REST
        send_activity(0, 0, 900);
        check_movement("RETURN REST", REST, 512);
        check("RETURN REST position within 1pct FS", ((pos_fb > 512) ? (pos_fb - 512) : (512 - pos_fb)) <= 10);

        // Test 5: External fault must immediately
        // shut down motor output.
        @(negedge clk);
        ext_fault = 1;
        #1;
        check(
            "Immediate external fault shutdown",
            safe_stop && pwm_out === 1'b0
        );

        repeat (3) @(negedge clk);
        ext_fault = 0;

        check(
            "Fault remains latched",
            safe_stop === 1'b1
        );

        // Clear fault while serial stream is healthy.
        fault_clear = 1;
        @(negedge clk);
        #1;
        fault_clear = 0;

        check(
            "Fault clears after recovery",
            safe_stop === 1'b0
        );

        // Test 6: Stop ADC serial frames.
        // Watchdog must detect missing paired decisions.
        repeat (110) @(negedge clk);
        #1;

        check(
            "Watchdog detects missing frames",
            wdt_fault === 1'b1
        );

        check(
            "Watchdog forces PWM shutdown",
            safe_stop && pwm_out === 1'b0
        );
        
                // Watchdog recovery: resume paired ADC frames.
        // The fault remains latched until explicitly cleared.
        send_activity(0, 0, 10);

        check(
            "Watchdog clears after ADC resumes",
            wdt_fault === 1'b0
        );

        check(
            "Watchdog fault stays latched",
            safe_stop === 1'b1
        );

        @(negedge clk);
        fault_clear = 1'b1;
        @(negedge clk);
        #1;
        fault_clear = 1'b0;

        check(
            "Watchdog recovery allows fault clear",
            safe_stop === 1'b0
        );

        // Force the behavioral motor above the hard limit.
        @(negedge clk);
        force_pos_en = 1'b1;
        force_pos_val = 10'd1010;

        @(negedge clk);
        #1;
        force_pos_en = 1'b0;

        check(
            "Hard limit triggers immediate shutdown",
            limit_fault === 1'b1 &&
            safe_stop === 1'b1 &&
            pwm_out === 1'b0
        );

        // Clearing must fail while position remains unsafe.
        fault_clear = 1'b1;
        @(negedge clk);
        #1;
        fault_clear = 1'b0;

        check(
            "Hard limit cannot be cleared while active",
            safe_stop === 1'b1
        );

        // Restore motor to a safe position.
        force_pos_en = 1'b1;
        force_pos_val = 10'd512;

        @(negedge clk);
        #1;
        force_pos_en = 1'b0;

        check(
            "Hard limit condition removed",
            limit_fault === 1'b0
        );

        // Restart healthy ADC traffic before clearing.
        send_activity(0, 0, 5);

        fault_clear = 1'b1;
        @(negedge clk);
        #1;
        fault_clear = 1'b0;

        check(
            "Hard limit latch clears after recovery",
            safe_stop === 1'b0
        );

        $display("");
        $display("========== FULL DIGITAL TOP ==========");
        $display("PASS checks: %0d", passes);
        $display("FAIL checks: %0d", failures);
        $display("Paired decisions observed: %0d", decisions);
        $display("Final position: %0d", pos_fb);
        $display("======================================");

        if (failures != 0)
            $fatal(1, "FULL DIGITAL TOP FAILED");

        $display("@@@FULL_DIGITAL_PASS");
        $finish;
    end

endmodule

