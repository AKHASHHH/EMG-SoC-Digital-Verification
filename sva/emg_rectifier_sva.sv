
module emg_rectifier_sva #(
    parameter int WIDTH = 10
)(
    input logic clk,
    input logic rst_n,
    input logic valid_in,
    input logic signed [WIDTH-1:0] emg_a_in,
    input logic signed [WIDTH-1:0] emg_b_in,
    input logic [WIDTH:0] emg_a_out,
    input logic [WIDTH:0] emg_b_out,
    input logic valid_out
);

    // Valid-out reflects the most recently sampled valid-in.
    ap_valid_pipeline: assert property (
        @(posedge clk) disable iff (!rst_n)
        1'b1 |=> (valid_out == $past(valid_in))
    ) else $error("Rectifier valid pipeline mismatch");

    // Output data must stay constant after an invalid sample.
    ap_hold_data: assert property (
        @(posedge clk) disable iff (!rst_n)
        !valid_in |=> $stable(emg_a_out) && $stable(emg_b_out)
    ) else $error("Rectifier outputs changed during invalid input");

    // On valid inputs, registered outputs must match absolute values.
    ap_rectify_a: assert property (
        @(posedge clk) disable iff (!rst_n)
        valid_in |=> emg_a_out ==
            (($signed($past(emg_a_in)) < 0) ?
             -$signed({$past(emg_a_in[WIDTH-1]),
                       $past(emg_a_in)}) :
             $unsigned($past(emg_a_in)))
    ) else $error("Channel A rectification mismatch");

    ap_rectify_b: assert property (
        @(posedge clk) disable iff (!rst_n)
        valid_in |=> emg_b_out ==
            (($signed($past(emg_b_in)) < 0) ?
             -$signed({$past(emg_b_in[WIDTH-1]),
                       $past(emg_b_in)}) :
             $unsigned($past(emg_b_in)))
    ) else $error("Channel B rectification mismatch");

endmodule

bind emg_rectifier emg_rectifier_sva #(
    .WIDTH(WIDTH)
) sva_inst (
    .clk(clk),
    .rst_n(rst_n),
    .valid_in(valid_in),
    .emg_a_in(emg_a_in),
    .emg_b_in(emg_b_in),
    .emg_a_out(emg_a_out),
    .emg_b_out(emg_b_out),
    .valid_out(valid_out)
);

