
`timescale 1ns/1ps

module tb_emg_rectifier;

    localparam int WIDTH = 10;

    logic clk = 0;
    logic rst_n = 0;
    logic valid_in = 0;
    logic signed [WIDTH-1:0] emg_a_in = 0;
    logic signed [WIDTH-1:0] emg_b_in = 0;

    wire [WIDTH:0] emg_a_out;
    wire [WIDTH:0] emg_b_out;
    wire valid_out;

    int passed = 0;
    int failed = 0;

    int expected_a = 0;
    int expected_b = 0;

    always #5 clk = ~clk;

    emg_rectifier #(.WIDTH(WIDTH)) dut (
        .clk(clk),
        .rst_n(rst_n),
        .valid_in(valid_in),
        .emg_a_in(emg_a_in),
        .emg_b_in(emg_b_in),
        .emg_a_out(emg_a_out),
        .emg_b_out(emg_b_out),
        .valid_out(valid_out)
    );

    // Independent arithmetic reference model
    function automatic int magnitude(input int value);
        return (value < 0) ? -value : value;
    endfunction

    task automatic compare(
        input string test_name,
        input bit expected_valid
    );
        if ((emg_a_out === expected_a) &&
            (emg_b_out === expected_b) &&
            (valid_out === expected_valid)) begin
            passed++;
            $display("PASS: %s | A=%0d B=%0d OUT_A=%0d OUT_B=%0d VALID=%b",
                     test_name, emg_a_in, emg_b_in,
                     emg_a_out, emg_b_out, valid_out);
        end
        else begin
            failed++;
            $error("FAIL: %s | Expected A=%0d B=%0d V=%b | Actual A=%0d B=%0d V=%b",
                   test_name, expected_a, expected_b,
                   expected_valid, emg_a_out, emg_b_out, valid_out);
        end
    endtask

    task automatic check_case(
        input string test_name,
        input int a,
        input int b,
        input bit sample_valid
    );
        @(negedge clk);
        emg_a_in = a;
        emg_b_in = b;
        valid_in = sample_valid;

        if (sample_valid) begin
            expected_a = magnitude(a);
            expected_b = magnitude(b);
        end

        @(posedge clk);
        #1;
        compare(test_name, sample_valid);
    endtask

    initial begin
        $dumpfile("results/emg_rectifier.vcd");
        $dumpvars(0, tb_emg_rectifier);

        // Reset initialization
        repeat (2) @(negedge clk);
        #1;
        compare("Initial reset", 0);

        @(negedge clk);
        rst_n = 1;

        // Directed tests
        check_case("Both positive",       100,  200, 1);
        check_case("Both negative",      -100, -200, 1);
        check_case("Mixed signs",        -123,  456, 1);
        check_case("Opposite signs",      321, -321, 1);
        check_case("Both zero",             0,    0, 1);
        check_case("Minimum signed",     -512, -512, 1);
        check_case("Maximum signed",      511,  511, 1);
        check_case("Minimum and maximum",-512,  511, 1);
        check_case("Negative one",         -1,   -1, 1);

        // Verify invalid inputs do not update data
        check_case("Set valid values",   -200,  150, 1);
        check_case("Invalid holds data",  300, -300, 0);
        check_case("Invalid again",        0,    0, 0);

        // Asynchronous reset after active data
        @(negedge clk);
        rst_n = 0;
        expected_a = 0;
        expected_b = 0;
        #1;
        compare("Asynchronous reset", 0);

        @(negedge clk);
        rst_n = 1;

        check_case("Recovery after reset", -400, 400, 1);

        // 100 randomized tests
        for (int i = 0; i < 100; i++) begin
            check_case(
                $sformatf("Random test %0d", i),
                $urandom_range(0, 1023) - 512,
                $urandom_range(0, 1023) - 512,
                $urandom_range(0, 1)
            );
        end

        $display("================================");
        $display("TEST SUMMARY: %0d PASS, %0d FAIL",
                 passed, failed);
        $display("================================");

        if (failed != 0)
            $fatal(1, "Rectifier verification FAILED");
        else
            $display("Rectifier verification PASSED");

        $finish;
    end

endmodule

