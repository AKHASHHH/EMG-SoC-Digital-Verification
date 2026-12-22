
`timescale 1ns/1ps

module emg_pipeline (
    input  logic       clk,
    input  logic       rst_n,
    input  logic       sdo,
    input  logic       fs,
    input  logic       notch_en,

    output logic [1:0] command,
    output logic       decision_valid,
    output logic [9:0] envelope_a,
    output logic [9:0] envelope_b
);

    // ADC receiver outputs
    logic [9:0] adc_data;
    logic adc_ch;
    logic adc_valid;

    // Filter outputs
    logic signed [9:0] filt_data;
    logic filt_ch;
    logic filt_valid;

    // Rectifier interface
    logic signed [9:0] rect_a_in;
    logic signed [9:0] rect_b_in;
    logic [10:0] rect_a_out;
    logic [10:0] rect_b_out;
    logic rect_valid;
    logic rect_ch;

    logic [9:0] rect_stream;

    // Smoother outputs
    logic smooth_valid;
    logic smooth_ch;
    logic [9:0] smooth_stream;

    // Channel A received since last paired decision
    logic seen_a;

    // 1. Serial receiver
    adc_serial_receiver u_adc_receiver (
        .clk(clk),
        .rst_n(rst_n),
        .sdo(sdo),
        .fs(fs),
        .sample_data(adc_data),
        .sample_channel(adc_ch),
        .sample_valid(adc_valid)
    );

    // 2. Digital filter
    emg_filter #(
        .DATA_W(10),
        .HP_SHIFT(4),
        .FRAC_W(6)
    ) u_filter (
        .clk(clk),
        .rst_n(rst_n),
        .notch_en(notch_en),
        .valid_in(adc_valid),
        .ch_in(adc_ch),
        .adc_in(adc_data),
        .valid_out(filt_valid),
        .ch_out(filt_ch),
        .filt_out(filt_data)
    );

    // 3. Adapt single-channel stream to the
    // existing dual-channel rectifier interface.
    assign rect_a_in = (filt_ch == 1'b0) ?
                       filt_data : 10'sd0;

    assign rect_b_in = (filt_ch == 1'b1) ?
                       filt_data : 10'sd0;

    emg_rectifier #(
        .WIDTH(10)
    ) u_rectifier (
        .clk(clk),
        .rst_n(rst_n),
        .valid_in(filt_valid),
        .emg_a_in(rect_a_in),
        .emg_b_in(rect_b_in),
        .emg_a_out(rect_a_out),
        .emg_b_out(rect_b_out),
        .valid_out(rect_valid)
    );

    // Delay channel ID by the rectifier stage.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            rect_ch <= 1'b0;
        else if (filt_valid)
            rect_ch <= filt_ch;
    end

    // Filter output range: -512 to +511.
    // Rectified magnitude range: 0 to 512.
    // Therefore 10 unsigned bits are sufficient.
    assign rect_stream = rect_ch ?
                         rect_b_out[9:0] :
                         rect_a_out[9:0];

    // 4. Per-channel smoothing
    emg_smoother #(
        .DATA_W(10),
        .SHIFT_K(6)
    ) u_smoother (
        .clk(clk),
        .rst_n(rst_n),
        .valid_in(rect_valid),
        .ch_in(rect_ch),
        .rect_in(rect_stream),
        .valid_out(smooth_valid),
        .ch_out(smooth_ch),
        .env_out(smooth_stream),
        .env_ch_a(envelope_a),
        .env_ch_b(envelope_b)
    );

    // 5. Pair the A and B channel updates.
    // Make a decision after both channel
    // envelopes have received fresh samples.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            seen_a <= 1'b0;
        end
        else if (smooth_valid) begin
            if (smooth_ch == 1'b0)
                seen_a <= 1'b1;
            else
                seen_a <= 1'b0;
        end
    end

    assign decision_valid = smooth_valid &&
                            smooth_ch &&
                            seen_a;

    // 6. Activation decision
    activation_detector #(
        .WIDTH(10),
        .THRESHOLD(20),
        .MARGIN(5)
    ) u_detector (
        .clk(clk),
        .rst_n(rst_n),
        .valid(decision_valid),
        .emg_a(envelope_a),
        .emg_b(envelope_b),
        .command(command)
    );

endmodule

