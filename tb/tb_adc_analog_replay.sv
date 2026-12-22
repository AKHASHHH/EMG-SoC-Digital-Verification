
`timescale 1ns/1ps

module tb_adc_analog_replay;

    logic clk = 0;
    logic rst_n = 0;
    logic fs = 0;
    logic sdo = 0;

    wire [9:0] sample_data;
    wire sample_channel;
    wire sample_valid;

    // Use the existing digital receiver without modification.
    adc_serial_receiver dut (
        .clk(clk),
        .rst_n(rst_n),
        .sdo(sdo),
        .fs(fs),
        .sample_data(sample_data),
        .sample_channel(sample_channel),
        .sample_valid(sample_valid)
    );

    // Reference samples from Abhishek's CSV.
    bit expected_channel [0:31];
    logic [9:0] expected_data [0:31];

    integer expected_count = 0;
    integer received_count = 0;
    integer pass_count = 0;
    integer fail_count = 0;

    integer reference_fd;
    integer waveform_fd;
    integer scan_result;
    integer frame_id;
    integer channel_value;
    integer code_value;
    integer clock_value;
    integer fs_value;
    integer sdo_value;
    integer waveform_rows;
    integer sample_index;

    real frame_time_us;
    real waveform_time_us;

    string line;

    // --------------------------------------------------------
    // Compare actual receiver outputs with analog reference.
    // sample_valid is updated by the DUT after a falling edge.
    // --------------------------------------------------------

    always @(posedge sample_valid) begin
        #1ps;

        if (received_count >= expected_count) begin
            fail_count++;

            $display(
                "FAIL: Extra ADC frame CH=%0d DATA=%0d",
                sample_channel, sample_data
            );
        end
        else if (
            sample_channel === expected_channel[received_count] &&
            sample_data === expected_data[received_count]
        ) begin
            pass_count++;

            $display(
                "PASS: Frame=%0d Channel=%0d ADC=%0d",
                received_count,
                sample_channel,
                sample_data
            );
        end
        else begin
            fail_count++;

            $display(
                "FAIL: Frame=%0d Expected CH=%0d DATA=%0d Got CH=%0d DATA=%0d",
                received_count,
                expected_channel[received_count],
                expected_data[received_count],
                sample_channel,
                sample_data
            );
        end

        received_count++;
    end

    // --------------------------------------------------------
    // Load expected ADC samples.
    // The reference CSV has an unquoted comma in its header.
    // Skip the header and read the first four numeric columns.
    // --------------------------------------------------------

    initial begin

        reference_fd = $fopen(
            "analog_vectors/expected_samples.csv", "r"
        );

        if (reference_fd == 0)
            $fatal(1, "Cannot open expected_samples.csv");

        scan_result = $fgets(line, reference_fd);

        while (!$feof(reference_fd)) begin
            line = "";
            scan_result = $fgets(line, reference_fd);

            if (scan_result == 0)
                break;

            scan_result = $sscanf(
                line,
                "%d,%f,%d,%d",
                frame_id,
                frame_time_us,
                channel_value,
                code_value
            );

            if (scan_result == 4) begin

                if (expected_count >= 32)
                    $fatal(1, "Reference buffer overflow");

                if (frame_id != expected_count)
                    $fatal(1, "Unexpected frame numbering");

                if (channel_value < 0 ||
                    channel_value > 1 ||
                    code_value < 0 ||
                    code_value > 1023)
                    $fatal(1, "Invalid reference ADC value");

                expected_channel[expected_count] =
                    channel_value[0];

                expected_data[expected_count] =
                    code_value[9:0];

                expected_count++;

            end
        end

        $fclose(reference_fd);

        if (expected_count != 10)
            $fatal(1,
                "Expected exactly 10 reference frames; got %0d",
                expected_count);

        $display(
            "Loaded %0d analog reference frames",
            expected_count
        );

        // ----------------------------------------------------
        // Replay Abhishek's exported analog waveform.
        //
        // CSV columns: time_us, CLK, FS, SDO
        // Sampling period: 0.25 us = 250 ns
        // Reset release: t = 1000 us
        //
        // Drive the exact sampled clock and serial signals.
        // No synthetic serial frames are generated here.
        // ----------------------------------------------------

        waveform_fd = $fopen(
            "analog_vectors/adc_serial_waveform.csv", "r"
        );

        if (waveform_fd == 0)
            $fatal(1, "Cannot open adc_serial_waveform.csv");

        scan_result = $fgets(line, waveform_fd);

        waveform_rows = 0;

        while (!$feof(waveform_fd)) begin

            line = "";
            scan_result = $fgets(line, waveform_fd);

            if (scan_result == 0)
                break;

            scan_result = $sscanf(
                line,
                "%f,%d,%d,%d",
                waveform_time_us,
                clock_value,
                fs_value,
                sdo_value
            );

            if (scan_result == 4) begin

                // Each subsequent CSV row is 250 ns later.
                if (waveform_rows != 0)
                    #250ns;

                // Analog reset was released at 1.000 ms.
                if (waveform_rows == 4000)
                    rst_n = 1'b1;

                // Replay actual digitized analog signals.
                clk = clock_value[0];
                fs  = fs_value[0];
                sdo = sdo_value[0];

                waveform_rows++;
            end
        end

        $fclose(waveform_fd);

        // Allow the final receiver update to settle.
        #1ns;

        $display("");
        $display("========== ANALOG TO DIGITAL REPLAY ==========");
        $display("Waveform rows: %0d", waveform_rows);
        $display("Expected frames: %0d", expected_count);
        $display("Received frames: %0d", received_count);
        $display("PASS frames: %0d", pass_count);
        $display("FAIL frames: %0d", fail_count);
        $display("==============================================");

        if (waveform_rows != 16001 ||
            received_count != expected_count ||
            pass_count != expected_count ||
            fail_count != 0)
            $fatal(1, "ANALOG DIGITAL INTERFACE FAILED");

        $display("@@@ANALOG_DIGITAL_REPLAY_PASS");

        $finish;

    end

endmodule

