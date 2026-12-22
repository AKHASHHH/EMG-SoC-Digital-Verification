
`timescale 1ns/1ps

module tb_emg_pipeline_extended;

    localparam logic [1:0] REST   = 2'b00;
    localparam logic [1:0] FLEX   = 2'b01;
    localparam logic [1:0] EXTEND = 2'b10;

    // Real ADC clock: 64 kHz, period = 15,625 ns.
    // 16 clocks/frame = 4 kS/s total, 2 kS/s/channel.
    localparam realtime HALF_CLK_NS = 7812.5;

    logic clk = 0;
    logic rst_n = 0;
    logic sdo = 0;
    logic fs = 0;
    logic notch_en = 0;

    wire [1:0] command;
    wire decision_valid;
    wire [9:0] envelope_a;
    wire [9:0] envelope_b;

    int pass_count = 0;
    int fail_count = 0;
    int checked_decisions = 0;
    int adc_a_count = 0;
    int adc_b_count = 0;
    int paired_count = 0;

    logic compare_pending = 0;
    logic [1:0] expected_command;

    // Latency measurements.
    bit measure_latency = 0;
    bit latency_found = 0;
    logic [1:0] latency_target = REST;
    realtime onset_time_ns = 0;
    realtime latency_ms = 0;
    realtime flex_latency_ms = 0;
    realtime extend_latency_ms = 0;

    always #(HALF_CLK_NS) clk = ~clk;

    emg_pipeline dut (
        .clk(clk),
        .rst_n(rst_n),
        .sdo(sdo),
        .fs(fs),
        .notch_en(notch_en),
        .command(command),
        .decision_valid(decision_valid),
        .envelope_a(envelope_a),
        .envelope_b(envelope_b)
    );

    // -------------------------------------------------------
    // Serial ADC stimulus
    // The analog-side link changes SDO/FS after posedge.
    // The receiver samples on negedge.
    // -------------------------------------------------------
    task automatic send_bit(
        input bit data_bit,
        input bit frame_start
    );
        @(posedge clk);
        #1;
        sdo = data_bit;
        fs = frame_start;
        @(negedge clk);
        #1;
    endtask

    task automatic send_slot(
        input bit channel,
        input logic [9:0] sample
    );
        send_bit(channel, 1'b1);
        for (int k = 9; k >= 0; k--)
            send_bit(sample[k], 1'b0);
        repeat (5)
            send_bit(1'b0, 1'b0);
    endtask

    task automatic send_pair(
        input int value_a,
        input int value_b
    );
        send_slot(1'b0, value_a[9:0]);
        send_slot(1'b1, value_b[9:0]);
    endtask

    // Alternating polarity around offset-binary midpoint.
    // This is a deterministic EMG-like activity stimulus,
    // not a measured physiological EMG recording.
    task automatic send_activity(
        input int amplitude_a,
        input int amplitude_b,
        input int pairs
    );
        int sample_a;
        int sample_b;
        for (int n = 0; n < pairs; n++) begin
            sample_a = (n % 2 == 0)
                     ? (512 + amplitude_a)
                     : (512 - amplitude_a);
            sample_b = (n % 2 == 0)
                     ? (512 + amplitude_b)
                     : (512 - amplitude_b);
            send_pair(sample_a, sample_b);
        end
    endtask

    // -------------------------------------------------------
    // Independent activation-rule checker.
    // Checks every decision against the envelope values
    // presented to the activation detector.
    // -------------------------------------------------------
    function automatic logic [1:0] classify(
        input logic [9:0] a,
        input logic [9:0] b
    );
        int ai;
        int bi;
        ai = int'(a);
        bi = int'(b);

        if (ai < 20 && bi < 20)
            return REST;
        else if (ai >= 20 && ai >= bi && (ai-bi) >= 5)
            return FLEX;
        else if (bi >= 20 && bi >= ai && (bi-ai) >= 5)
            return EXTEND;
        else
            return REST;
    endfunction

    // Record the expected output immediately before the
    // detector processes a valid decision at posedge.
    always @(posedge clk) begin
        compare_pending = 1'b0;
        if (rst_n && decision_valid) begin
            expected_command = classify(envelope_a, envelope_b);
            compare_pending = 1'b1;
            checked_decisions++;
        end
    end

    // Compare after nonblocking RTL register updates.
    always @(negedge clk) begin
        if (rst_n) begin
            if (dut.adc_valid) begin
                if (dut.adc_ch == 1'b0)
                    adc_a_count++;
                else
                    adc_b_count++;
            end

            if (compare_pending) begin
                paired_count++;
                if (command !== expected_command) begin
                    fail_count++;
                    if (fail_count <= 10)
                        $display(
                            "FAIL decision: A=%0d B=%0d exp=%b got=%b",
                            envelope_a, envelope_b,
                            expected_command, command
                        );
                end
            end

            if (command === 2'b11) begin
                fail_count++;
                if (fail_count <= 10)
                    $display("FAIL: illegal command 11");
            end

            if (measure_latency && !latency_found &&
                command === latency_target) begin
                latency_found = 1'b1;
                latency_ms = ($realtime - onset_time_ns) / 1.0e6;
            end
        end
    end

    task automatic start_latency(
        input logic [1:0] target
    );
        latency_target = target;
        onset_time_ns = $realtime;
        latency_ms = 0.0;
        latency_found = 0;
        measure_latency = 1;
    endtask

    task automatic stop_latency(
        input string name,
        output realtime result_ms
    );
        measure_latency = 0;
        result_ms = latency_ms;

        if (!latency_found) begin
            fail_count++;
            $display("FAIL: %s latency target never reached", name);
        end
        else if (latency_ms > 200.0) begin
            fail_count++;
            $display("FAIL: %s latency %0.3f ms exceeds 200 ms",
                     name, latency_ms);
        end
        else begin
            pass_count++;
            $display("PASS: %s detection latency = %0.3f ms",
                     name, latency_ms);
        end
    endtask

    task automatic check_phase(
        input string name,
        input logic [1:0] expected
    );
        repeat (3) @(negedge clk);
        #1;
        if (command === expected) begin
            pass_count++;
            $display(
                "PASS: %-27s A=%0d B=%0d CMD=%b",
                name, envelope_a, envelope_b, command
            );
        end
        else begin
            fail_count++;
            $display(
                "FAIL: %-27s A=%0d B=%0d EXP=%b GOT=%b",
                name, envelope_a, envelope_b,
                expected, command
            );
        end
    endtask

    initial begin
        $dumpfile("results/emg_pipeline_extended.vcd");
        $dumpvars(0, tb_emg_pipeline_extended);

        // Reset, then let both channels initialize.
        repeat (5) @(negedge clk);
        #1;
        rst_n = 1;

        // 1: Baseline
        send_activity(0, 0, 300);
        check_phase("Baseline REST", REST);

        // 2: A activation + measured latency
        start_latency(FLEX);
        send_activity(250, 0, 320);
        stop_latency("FLEX", flex_latency_ms);
        check_phase("A active -> FLEX", FLEX);

        // 3: B activation + measured latency
        start_latency(EXTEND);
        send_activity(0, 250, 320);
        stop_latency("EXTEND", extend_latency_ms);
        check_phase("B active -> EXTEND", EXTEND);

        // 4: Return to rest
        send_activity(0, 0, 400);
        check_phase("Return to REST", REST);

        // 5: Similar activation on both channels.
        // Neither dominates by the configured margin.
        send_activity(200, 200, 320);
        check_phase("Balanced dual activation", REST);

        // 6: Moderate activity on B while A dominates.
        send_activity(250, 100, 320);
        check_phase("A dominant with crosstalk", FLEX);

        // 7: Moderate activity on A while B dominates.
        send_activity(100, 250, 320);
        check_phase("B dominant with crosstalk", EXTEND);

        // 8: Decay back to rest
        send_activity(0, 0, 400);
        check_phase("Final REST", REST);

        // Basic traffic accounting.
        if (adc_a_count != adc_b_count) begin
            fail_count++;
            $display("FAIL: ADC channel count mismatch A=%0d B=%0d",
                     adc_a_count, adc_b_count);
        end
        else begin
            pass_count++;
            $display("PASS: ADC channel balance A=%0d B=%0d",
                     adc_a_count, adc_b_count);
        end

        if (checked_decisions == 0) begin
            fail_count++;
            $display("FAIL: no paired decisions observed");
        end
        else begin
            pass_count++;
            $display("PASS: paired decision count=%0d",
                     checked_decisions);
        end

        $display("");
        $display("========== EXTENDED EMG REGRESSION ==========");
        $display("Scenario/metric checks: %0d PASS", pass_count);
        $display("All reported failures: %0d", fail_count);
        $display("Per-decision classifications checked: %0d",
                 checked_decisions);
        $display("FLEX latency:   %0.3f ms", flex_latency_ms);
        $display("EXTEND latency: %0.3f ms", extend_latency_ms);
        $display("Clock: 64 kHz; nominal ADC rate: 2 kS/s/ch");
        $display("=============================================");

        if (fail_count != 0)
            $fatal(1, "EXTENDED EMG PIPELINE FAILED");

        $display("@@@EXTENDED_PASS");
        $finish;
    end

endmodule

