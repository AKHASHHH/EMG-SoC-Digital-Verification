
module activation_detector_sva (
    input logic clk,
    input logic rst_n,
    input logic valid,
    input logic [1:0] command
);

    // Only REST, FLEX and EXTEND are permitted.
    ap_legal_command: assert property (
        @(posedge clk) disable iff (!rst_n)
        command inside {2'b00, 2'b01, 2'b10}
    ) else $error("Illegal activation command");

    // Reset must force REST.
    ap_reset: assert property (
        @(posedge clk)
        !rst_n |-> (command == 2'b00)
    ) else $error("Command not REST during reset");

    // Without a valid sample, command must hold.
    ap_hold_invalid: assert property (
        @(posedge clk) disable iff (!rst_n)
        !valid |=> $stable(command)
    ) else $error("Command changed while invalid");

endmodule

bind activation_detector activation_detector_sva
    sva_inst (
        .clk(clk),
        .rst_n(rst_n),
        .valid(valid),
        .command(command)
    );

