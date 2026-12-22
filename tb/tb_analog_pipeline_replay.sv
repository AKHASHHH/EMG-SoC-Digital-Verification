
`timescale 1ns/1ps

module tb_analog_pipeline_replay;

    logic clk = 0;
    logic rst_n = 0;
    logic fs = 0;
    logic sdo = 0;
    logic notch_en = 0;

    wire [1:0] command;
    wire decision_valid;
    wire [9:0] envelope_a, envelope_b;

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

    bit expected_ch [0:31];
    logic [9:0] expected_code [0:31];

    integer expected_count = 0;
    integer received = 0;
    integer adc_pass = 0;
    integer fail_count = 0;

    integer filter_count = 0;
    integer rect_count = 0;
    integer smooth_count = 0;
    integer decision_count = 0;

    integer a_count = 0;
    integer b_count = 0;
    integer decision_checks = 0;

    integer ref_fd, wave_fd;
    integer scan_result;
    integer frame_id, channel_value, code_value;
    integer clock_value, fs_value, sdo_value;
    integer waveform_rows = 0;

    real frame_time_us, waveform_time_us;
    string line;

    // Independent implementation of the activation rule.
    function automatic logic [1:0] classify(
        input logic [9:0] a,
        input logic [9:0] b
    );
        integer ai, bi;
        ai = int'(a);
        bi = int'(b);

        if (ai < 20 && bi < 20)
            return 2'b00;
        else if (ai >= 20 && ai >= bi &&
                 (ai-bi) >= 5)
            return 2'b01;
        else if (bi >= 20 && bi >= ai &&
                 (bi-ai) >= 5)
            return 2'b10;
        else
            return 2'b00;
    endfunction

    // The detector consumes decision_valid at the
    // rising edge and updates command with an NBA.
    always @(posedge clk) begin
        if (rst_n && decision_valid) begin
            logic [1:0] predicted;

            predicted = classify(envelope_a, envelope_b);

            #1ps;

            decision_count++;
            decision_checks++;

            $display(
                "DECISION %0d: A_ENV=%0d B_ENV=%0d EXPECT=%b ACTUAL=%b",
                decision_count,
                envelope_a, envelope_b,
                predicted, command
            );

            if (command !== predicted) begin
                fail_count++;
                $display("FAIL: Activation rule mismatch");
            end
        end
    end

    // Check the ADC values and count propagation
    // through each pipeline stage.
    always @(posedge clk) begin
        #1ps;

        if (rst_n) begin
            if (dut.adc_valid) begin

                if (received >= expected_count) begin
                    fail_count++;
                    $display("FAIL: Extra ADC frame");
                end
                else if (
                    dut.adc_ch === expected_ch[received] &&
                    dut.adc_data === expected_code[received]
                ) begin
                    adc_pass++;

                    $display(
                        "ADC PASS %0d: CH=%0d DATA=%0d",
                        received, dut.adc_ch, dut.adc_data
                    );
                end
                else begin
                    fail_count++;
                    $display(
                        "FAIL: ADC frame %0d expected CH=%0d DATA=%0d got CH=%0d DATA=%0d",
                        received,
                        expected_ch[received],
                        expected_code[received],
                        dut.adc_ch, dut.adc_data
                    );
                end

                if (dut.adc_ch === 1'b0)
                    a_count++;
                else if (dut.adc_ch === 1'b1)
                    b_count++;
                else begin
                    fail_count++;
                    $display("FAIL: Unknown ADC channel");
                end

                received++;
            end

            if (dut.filt_valid)
                filter_count++;

            if (dut.rect_valid)
                rect_count++;

            if (dut.smooth_valid) begin
                smooth_count++;

                if ($isunknown({
                    dut.smooth_ch,
                    dut.smooth_stream,
                    envelope_a,
                    envelope_b
                })) begin
                    fail_count++;
                    $display("FAIL: Unknown smoother data");
                end
            end

            if ($isunknown(command) ||
                command === 2'b11) begin
                fail_count++;
                $display("FAIL: Invalid movement command");
            end
        end
    end

    initial begin

        // Load reference data, ignoring the malformed
        // channel-name header in the supplied CSV.
        ref_fd = $fopen(
            "analog_vectors/expected_samples.csv", "r"
        );

        if (ref_fd == 0)
            $fatal(1, "Reference CSV missing");

        scan_result = $fgets(line, ref_fd);

        while (!$feof(ref_fd)) begin
            line = "";
            scan_result = $fgets(line, ref_fd);

            if (scan_result == 0)
                break;

            scan_result = $sscanf(
                line, "%d,%f,%d,%d",
                frame_id, frame_time_us,
                channel_value, code_value
            );

            if (scan_result == 4) begin

                if (expected_count >= 32 ||
                    frame_id != expected_count ||
                    channel_value < 0 ||
                    channel_value > 1 ||
                    code_value < 0 ||
                    code_value > 1023)
                    $fatal(1, "Invalid reference CSV row");

                expected_ch[expected_count] =
                    channel_value[0];

                expected_code[expected_count] =
                    code_value[9:0];

                expected_count++;
            end
        end

        $fclose(ref_fd);

        if (expected_count != 10)
            $fatal(1, "Expected 10 ADC frames");

        // Replay original analog-simulation samples.
        wave_fd = $fopen(
            "analog_vectors/adc_serial_waveform.csv", "r"
        );

        if (wave_fd == 0)
            $fatal(1, "Waveform CSV missing");

        scan_result = $fgets(line, wave_fd);

        while (!$feof(wave_fd)) begin

            line = "";
            scan_result = $fgets(line, wave_fd);

            if (scan_result == 0)
                break;

            scan_result = $sscanf(
                line, "%f,%d,%d,%d",
                waveform_time_us,
                clock_value, fs_value, sdo_value
            );

            if (scan_result == 4) begin

                if (waveform_rows != 0)
                    #250ns;

                // Reset released at 1 ms.
                if (waveform_rows == 4000)
                    rst_n = 1'b1;

                clk = clock_value[0];
                fs  = fs_value[0];
                sdo = sdo_value[0];

                waveform_rows++;
            end
        end

        $fclose(wave_fd);
        #1ns;

        $display("");
        $display("========= ANALOG PIPELINE REPLAY =========");
        $display("Waveform rows: %0d", waveform_rows);
        $display("ADC received: %0d / %0d",
                 received, expected_count);
        $display("ADC correct: %0d", adc_pass);
        $display("Channel A frames: %0d", a_count);
        $display("Channel B frames: %0d", b_count);
        $display("Filter outputs: %0d", filter_count);
        $display("Rectifier outputs: %0d", rect_count);
        $display("Smoother outputs: %0d", smooth_count);
        $display("Paired decisions: %0d", decision_count);
        $display("Decision checks: %0d", decision_checks);
        $display("Final envelope A: %0d", envelope_a);
        $display("Final envelope B: %0d", envelope_b);
        $display("Final command: %b", command);
        $display("Failures: %0d", fail_count);
        $display("=========================================");

        // With B,A,B,A,...,B,A there are four
        // completed A->B classification decisions.
        if (
            waveform_rows != 16001 ||
            received != 10 ||
            adc_pass != 10 ||
            a_count != 5 ||
            b_count != 5 ||
            filter_count != 10 ||
            rect_count != 10 ||
            smooth_count != 10 ||
            decision_count != 4 ||
            decision_checks != 4 ||
            fail_count != 0
        )
            $fatal(1, "ANALOG PIPELINE REPLAY FAILED");

        $display("@@@ANALOG_PIPELINE_REPLAY_PASS");
        $finish;

    end

endmodule

