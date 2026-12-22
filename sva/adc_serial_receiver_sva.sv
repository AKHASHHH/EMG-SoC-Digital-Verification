
module adc_serial_receiver_sva (
    input logic       clk,
    input logic       rst_n,
    input logic       fs,
    input logic [9:0] sample_data,
    input logic       sample_channel,
    input logic       sample_valid,
    input logic [3:0] bit_count
);

    // Valid is a single-sample pulse.
    ap_valid_one_cycle: assert property (
        @(negedge clk) disable iff (!rst_n)
        sample_valid |=> !sample_valid
    ) else $error("sample_valid stayed high");

    // A completed frame returns the receiver to IDLE.
    ap_return_to_idle: assert property (
        @(negedge clk) disable iff (!rst_n)
        sample_valid |-> (bit_count == 0)
    ) else $error("Receiver not idle after completed frame");

    // A data register update requires a completed sample.
    ap_data_change_only_valid: assert property (
        @(negedge clk) disable iff (!rst_n)
        $changed(sample_data) |-> sample_valid
    ) else $error("ADC data changed without sample_valid");

    // Channel output also updates only with a complete sample.
    ap_channel_change_only_valid: assert property (
        @(negedge clk) disable iff (!rst_n)
        $changed(sample_channel) |-> sample_valid
    ) else $error("ADC channel changed without sample_valid");

endmodule

bind adc_serial_receiver adc_serial_receiver_sva
    sva_inst (
        .clk(clk),
        .rst_n(rst_n),
        .fs(fs),
        .sample_data(sample_data),
        .sample_channel(sample_channel),
        .sample_valid(sample_valid),
        .bit_count(bit_count)
    );

