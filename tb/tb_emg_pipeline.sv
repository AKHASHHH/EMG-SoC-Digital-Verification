`timescale 1ns/1ps


module tb_emg_pipeline;

localparam logic [1:0] REST   = 2'b00;
localparam logic [1:0] FLEX   = 2'b01;
localparam logic [1:0] EXTEND = 2'b10;

logic clk = 0;
logic rst_n = 0;
logic sdo = 0;
logic fs = 0;
logic notch_en = 0;

wire [1:0] command;
wire decision_valid;
wire [9:0] envelope_a;
wire [9:0] envelope_b;

int passed = 0;
int failed = 0;
int decisions = 0;

always #5 clk = ~clk;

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

// Serial transmitter changes data after rising edge.
// Receiver samples the following falling edge.
task automatic send_bit(
input bit bit_value,
input bit frame_start
);
@(posedge clk);
#1;
sdo = bit_value;
fs = frame_start;
@(negedge clk);
#1;
endtask

// Transmit one complete 16-clock ADC slot.
task automatic send_slot(
input bit channel,
input logic [9:0] data
);
send_bit(channel, 1'b1);

for (int i = 9; i >= 0; i--)
send_bit(data[i], 1'b0);

repeat (5)
send_bit(1'b0, 1'b0);
endtask

task automatic send_pair(
input int data_a,
input int data_b
);
send_slot(1'b0, data_a[9:0]);
send_slot(1'b1, data_b[9:0]);
endtask

// Check final state after a stimulus phase.
task automatic check_command(
input string name,
input logic [1:0] expected
);
// Allow registered decision to settle.
repeat (3) @(negedge clk);
#1;

if (command === expected) begin
passed++;
$display(
"PASS: %s | A_ENV=%0d B_ENV=%0d CMD=%0d",
name, envelope_a, envelope_b, command
);
end
else begin
failed++;
$error(
"FAIL: %s | A_ENV=%0d B_ENV=%0d Expected=%0d Actual=%0d",
name, envelope_a, envelope_b,
expected, command
);
end
endtask

// Monitor legality of all registered commands.
always @(negedge clk) begin
if (rst_n && command === 2'b11) begin
failed++;
$error("Illegal movement command");
end
end

always @(posedge clk) begin
if (rst_n && decision_valid)
decisions++;
end

initial begin
$dumpfile("results/emg_pipeline.vcd");
$dumpvars(0, tb_emg_pipeline);

repeat (5) @(negedge clk);
#1;
rst_n = 1;

// TEST 1: Both muscle channels at midscale.
// Offset-binary 512 represents zero input.
// Use multiple samples to stabilize the filter.
for (int n = 0; n < 300; n++)
send_pair(512, 512);

        check_command("REST baseline", REST);

// TEST 2: Channel A active, channel B resting.
        // Alternating positive/negative EMG-like samples.
        for (int n = 0; n<320; n++) begin
            if (n % 2 == 0)
                send_pair(762, 512);
            else
                send_pair(262, 512);
        end

        check_command("Muscle A -> FLEX", FLEX);

// TEST 3: Channel A resting, B active.
        for (int n = 0; n<320; n++) begin
            if (n % 2 == 0)
                send_pair(512, 762);
            else
                send_pair(512, 262);
        end

        check_command("Muscle B -> EXTEND", EXTEND);

// TEST 4: Both muscles return to rest.
        // Allow the smoothing envelopes to decay.
        for (int n = 0; n<400; n++)
            send_pair(512, 512);

        check_command("Return to REST", REST);

$display("======================================");
        $display("PIPELINE CHECKS: %0d PASS, %0d FAIL",
                 passed, failed);
        $display("Paired decision events: %0d",
                 decisions);
        $display("======================================");

if (decisions == 0)
            $fatal(1, "No paired decision events");

if (failed != 0)
            $fatal(1, "EMG integration FAILED");

$display("EMG PIPELINE INTEGRATION PASSED");
        $finish;
    end

endmodule
