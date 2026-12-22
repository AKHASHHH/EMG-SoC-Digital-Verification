
`timescale 1ns/1ps

module tb_adc_serial_receiver;

    logic clk = 0;
    logic rst_n = 0;
    logic sdo = 0;
    logic fs = 0;

    wire [9:0] sample_data;
    wire sample_channel;
    wire sample_valid;

    logic [9:0] expected_data = 0;
    logic expected_channel = 0;

    int passed = 0;
    int failed = 0;

    // 100 MHz simulated clock.
    // Functional behavior is cycle-based.
    // Final chip-level timing uses the 64 kHz clock.
    always #5 clk = ~clk;

    adc_serial_receiver dut (
        .clk(clk),
        .rst_n(rst_n),
        .sdo(sdo),
        .fs(fs),
        .sample_data(sample_data),
        .sample_channel(sample_channel),
        .sample_valid(sample_valid)
    );

    task automatic compare(
        input string name,
        input bit expected_valid
    );
        if ((sample_valid === expected_valid) &&
            (sample_data === expected_data) &&
            (sample_channel === expected_channel)) begin

            passed++;

            if (expected_valid)
                $display(
                    "PASS: %s | CH=%0d DATA=%0d VALID=%b",
                    name, sample_channel, sample_data,
                    sample_valid
                );
        end
        else begin
            failed++;
            $error(
                "FAIL: %s | Expected CH=%0d DATA=%0d V=%b | Actual CH=%0d DATA=%0d V=%b",
                name,
                expected_channel, expected_data,
                expected_valid,
                sample_channel, sample_data,
                sample_valid
            );
        end
    endtask

    // Analog transmitter updates signals after rising edge.
    // Digital receiver samples on falling edge.
    task automatic send_bit(
        input bit bit_value,
        input bit frame_start,
        input string name,
        input bit expected_valid
    );
        @(posedge clk);
        #1;
        sdo = bit_value;
        fs = frame_start;

        @(negedge clk);
        #1;

        compare(name, expected_valid);
    endtask

    // Send one complete 16-clock ADC slot.
    task automatic send_slot(
        input bit channel,
        input logic [9:0] data,
        input string name
    );
        // Clock 0: channel flag and FS.
        send_bit(channel, 1'b1, name, 1'b0);

        // Clocks 1..10: D9 down to D0.
        for (int i = 9; i >= 0; i--) begin

            // Update reference model before checking
            // the edge that completes the frame.
            if (i == 0) begin
                expected_data = data;
                expected_channel = channel;
            end

            send_bit(
                data[i],
                1'b0,
                name,
                (i == 0)
            );
        end

        // Clocks 11..15: idle SDO=0.
        for (int i = 0; i < 5; i++)
            send_bit(1'b0, 1'b0, name, 1'b0);
    endtask

    initial begin
        $dumpfile("results/adc_serial_receiver.vcd");
        $dumpvars(0, tb_adc_serial_receiver);

        // Initial reset
        repeat (2) @(negedge clk);
        #1;
        compare("Initial reset", 1'b0);

        rst_n = 1'b1;

        // Directed full-frame tests
        send_slot(0, 10'd0,    "A minimum");
        send_slot(1, 10'd1023, "B maximum");
        send_slot(0, 10'd512,  "A midscale");
        send_slot(1, 10'd511,  "B below midscale");
        send_slot(0, 10'd1,    "A one");
        send_slot(1, 10'd2,    "B two");
        send_slot(0, 10'd341,  "A pattern");
        send_slot(1, 10'd682,  "B pattern");

        // Interrupted frame: send channel and 3 data bits,
        // then restart using the next FS.
        send_bit(0, 1, "Interrupted CH", 0);
        send_bit(1, 0, "Interrupted D9", 0);
        send_bit(0, 0, "Interrupted D8", 0);
        send_bit(1, 0, "Interrupted D7", 0);

        // The following new FS should discard that frame.
        send_slot(1, 10'd777, "Restart after unexpected FS");

        // Start another frame and reset before completion.
        send_bit(0, 1, "Reset test CH", 0);
        send_bit(1, 0, "Reset test D9", 0);
        send_bit(1, 0, "Reset test D8", 0);

        // Assert asynchronous reset between clock edges.
        #1;
        rst_n = 0;
        expected_data = 0;
        expected_channel = 0;

        #1;
        compare("Asynchronous reset mid-frame", 0);

        @(posedge clk);
        #1;
        sdo = 0;
        fs = 0;

        @(negedge clk);
        #1;
        compare("Hold reset", 0);

        rst_n = 1;

        // Confirm recovery after reset.
        send_slot(0, 10'd246, "Recovery after reset");
        send_slot(1, 10'd888, "Next channel after reset");

        // 100 randomized frames, alternating A and B.
        for (int i = 0; i < 100; i++) begin
            send_slot(
                (i % 2) == 1,
                $urandom_range(0, 1023),
                $sformatf("Random frame %0d", i)
            );
        end

        $display("================================");
        $display("ADC RECEIVER: %0d PASS, %0d FAIL",
                 passed, failed);
        $display("================================");

        if (failed != 0)
            $fatal(1, "ADC receiver verification FAILED");
        else
            $display("ADC receiver verification PASSED");

        $finish;
    end

endmodule

