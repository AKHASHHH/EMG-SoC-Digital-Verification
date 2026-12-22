
`timescale 1ns/1ps

module tb_activation_detector;

    localparam int WIDTH = 10;
    localparam int THRESHOLD = 20;
    localparam int MARGIN = 5;

    localparam logic [1:0] REST   = 2'b00;
    localparam logic [1:0] FLEX   = 2'b01;
    localparam logic [1:0] EXTEND = 2'b10;

    logic clk = 0;
    logic rst_n = 0;
    logic valid = 0;
    logic [WIDTH-1:0] emg_a = 0;
    logic [WIDTH-1:0] emg_b = 0;
    wire [1:0] command;

    logic [1:0] expected_cmd = REST;

    int passed = 0;
    int failed = 0;

    always #5 clk = ~clk;

    activation_detector #(
        .WIDTH(WIDTH),
        .THRESHOLD(THRESHOLD),
        .MARGIN(MARGIN)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .valid(valid),
        .emg_a(emg_a),
        .emg_b(emg_b),
        .command(command)
    );

    // Independent behavioral reference model
    function automatic logic [1:0] predict(
        input int a,
        input int b
    );
        if (a >= THRESHOLD && (a - b) >= MARGIN)
            return FLEX;
        else if (b >= THRESHOLD && (b - a) >= MARGIN)
            return EXTEND;
        else
            return REST;
    endfunction

    task automatic compare(input string name);
        if (command === expected_cmd) begin
            passed++;
            $display("PASS: %s | A=%0d B=%0d VALID=%b CMD=%b",
                     name, emg_a, emg_b, valid, command);
        end
        else begin
            failed++;
            $error("FAIL: %s | Expected=%b Actual=%b",
                   name, expected_cmd, command);
        end
    endtask

    task automatic check_case(
        input string name,
        input int a,
        input int b,
        input logic sample_valid
    );
        @(negedge clk);

        emg_a = a;
        emg_b = b;
        valid = sample_valid;

        if (sample_valid)
            expected_cmd = predict(a, b);

        @(posedge clk);
        #1;
        compare(name);
    endtask

    initial begin
        $dumpfile("results/activation_detector.vcd");
        $dumpvars(0, tb_activation_detector);

        // Initial reset
        repeat (2) @(negedge clk);
        #1;
        compare("Initial reset");

        @(negedge clk);
        rst_n = 1;

        // Original directed tests
        check_case("Low activity",        5,    4, 1);
        check_case("Flex",               30,   10, 1);
        check_case("Extend",             10,   30, 1);
        check_case("Ambiguous",          25,   23, 1);
        check_case("Below threshold",    12,    3, 1);
        check_case("Flex boundary",      20,   15, 1);
        check_case("Extend boundary",    15,   20, 1);
        check_case("Below margin",       20,   16, 1);
        check_case("Maximum flex",     1023,    0, 1);
        check_case("Maximum extend",      0, 1023, 1);

        // Invalid samples must not update command
        check_case("Set FLEX",           80,   10, 1);
        check_case("Hold FLEX",          10,   80, 0);
        check_case("Hold FLEX again",     0,    0, 0);
        check_case("Update EXTEND",      10,   80, 1);
        check_case("Hold EXTEND",        80,   10, 0);

        // Reset after non-REST activity
        @(negedge clk);
        rst_n = 0;
        expected_cmd = REST;
        #1;
        compare("Asynchronous reset");

        @(negedge clk);
        rst_n = 1;

        check_case("Recover after reset", 40, 5, 1);

        // Randomized input verification
        for (int i = 0; i < 100; i++) begin
            check_case(
                $sformatf("Random test %0d", i),
                $urandom_range(0, 1023),
                $urandom_range(0, 1023),
                $urandom_range(0, 1)
            );
        end

        $display("================================");
        $display("TEST SUMMARY: %0d PASS, %0d FAIL",
                 passed, failed);
        $display("================================");

        if (failed != 0)
            $fatal(1, "Verification FAILED");
        else
            $display("Activation detector verification PASSED");

        $finish;
    end

endmodule

