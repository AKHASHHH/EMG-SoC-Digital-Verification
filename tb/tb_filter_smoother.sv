`timescale 1ns/1ps

module tb_filter_smoother;

    localparam int DATA_W  = 10;
    localparam real FS_CH  = 2000.0; // 2 kS/s per channel (Abhishek ADC spec)
    localparam real PI     = 3.14159265358979323846;

    logic                     clk;
    logic                     rst_n;
    logic                     notch_en;
    logic                     adc_valid;
    logic                     adc_ch;
    logic [DATA_W-1:0]        adc_in;

    logic                     filt_valid;
    logic                     filt_ch;
    logic signed [DATA_W-1:0] filt_out;

    // Simple behavioral full-wave rectifier (placeholder for Akhash's rectifier)
    logic [DATA_W-1:0]        rect_mag;
    assign rect_mag = (filt_out < 0) ? (-filt_out) : filt_out;

    logic                     env_valid;
    logic                     env_ch;
    logic [DATA_W-1:0]        env_out;
    logic [DATA_W-1:0]        env_ch_a;
    logic [DATA_W-1:0]        env_ch_b;

    emg_filter #(
        .DATA_W(DATA_W),
        .HP_SHIFT(4),
        .FRAC_W(6)
    ) u_filter (
        .clk       (clk),
        .rst_n     (rst_n),
        .notch_en  (notch_en),
        .valid_in  (adc_valid),
        .ch_in     (adc_ch),
        .adc_in    (adc_in),
        .valid_out (filt_valid),
        .ch_out    (filt_ch),
        .filt_out  (filt_out)
    );

    emg_smoother #(
        .DATA_W(DATA_W),
        .SHIFT_K(6)
    ) u_smoother (
        .clk       (clk),
        .rst_n     (rst_n),
        .valid_in  (filt_valid),
        .ch_in     (filt_ch),
        .rect_in   (rect_mag),
        .valid_out (env_valid),
        .ch_out    (env_ch),
        .env_out   (env_out),
        .env_ch_a  (env_ch_a),
        .env_ch_b  (env_ch_b)
    );

    // 1 MHz digital test clock (1000 ns period)
    initial clk = 1'b0;
    always #500 clk = ~clk;

    // Helper task: send one alternating pair (Ch A then Ch B)
    task automatic send_pair(input int code_a, input int code_b);
        int ca, cb;
        ca = (code_a < 0) ? 0 : ((code_a > 1023) ? 1023 : code_a);
        cb = (code_b < 0) ? 0 : ((code_b > 1023) ? 1023 : code_b);

        // Channel A slot
        @(negedge clk);
        adc_valid = 1'b1;
        adc_ch    = 1'b0;
        adc_in    = ca[DATA_W-1:0];
        @(negedge clk);
        adc_valid = 1'b0;
        repeat (4) @(negedge clk);

        // Channel B slot
        adc_valid = 1'b1;
        adc_ch    = 1'b1;
        adc_in    = cb[DATA_W-1:0];
        @(negedge clk);
        adc_valid = 1'b0;
        repeat (4) @(negedge clk);
    endtask

    int n;
    int burst_detect_sample;
    real t_sec;
    int sig_a, sig_b;

    initial begin
        rst_n     = 1'b0;
        notch_en  = 1'b1;
        adc_valid = 1'b0;
        adc_ch    = 1'b0;
        adc_in    = 10'd512;

        repeat (5) @(negedge clk);
        rst_n = 1'b1;

        // ------------------------------------------------------------
        // Test 1: DC Offset Rejection (Ch A = +200, Ch B = -200)
        // ------------------------------------------------------------
        for (n = 0; n < 400; n++) begin
            send_pair(512 + 200, 512 - 200);
        end
        $display("[TEST 1 - DC Rejection] env_ch_a=%0d, env_ch_b=%0d", env_ch_a, env_ch_b);
        if (env_ch_a > 5 || env_ch_b > 5) begin
            $display("ERROR: DC offset was not sufficiently blocked.");
            $display("@@@FAIL");
            $finish;
        end

        // ------------------------------------------------------------
        // Test 2: 60 Hz Powerline Interference Rejection (Amp=250 on Ch A)
        // ------------------------------------------------------------
        for (n = 0; n < 600; n++) begin
            t_sec = n / FS_CH;
            sig_a = 512 + 200 + int'(250.0 * $sin(2.0 * PI * 60.0 * t_sec));
            sig_b = 512 - 200;
            send_pair(sig_a, sig_b);
        end
        $display("[TEST 2 - 60 Hz Notch]  env_ch_a=%0d, env_ch_b=%0d", env_ch_a, env_ch_b);
        if (env_ch_a > 15 || env_ch_b > 5) begin
            $display("ERROR: 60 Hz interference not sufficiently attenuated.");
            $display("@@@FAIL");
            $finish;
        end

        // ------------------------------------------------------------
        // Test 3: 150 Hz EMG Burst on Ch A (Amp=300) + DC + 60 Hz, Ch B Rest
        // Check detection latency (< 200 ms = 400 samples @ 2 kS/s)
        // ------------------------------------------------------------
        burst_detect_sample = -1;
        for (n = 0; n < 400; n++) begin
            t_sec = n / FS_CH;
            sig_a = 512 + 150
                  + int'(150.0 * $sin(2.0 * PI * 60.0 * t_sec))
                  + int'(300.0 * $sin(2.0 * PI * 150.0 * t_sec));
            sig_b = 512 - 150;
            send_pair(sig_a, sig_b);
            if (burst_detect_sample < 0 && env_ch_a >= 100)
                burst_detect_sample = n;
        end
        $display("[TEST 3 - EMG Burst]    env_ch_a=%0d, env_ch_b=%0d, detect_latency=%.1f ms",
                 env_ch_a, env_ch_b, (burst_detect_sample >= 0) ? (burst_detect_sample * 0.5) : -1.0);

        if (env_ch_a < 150 || env_ch_b > 10 || burst_detect_sample < 0 || burst_detect_sample >= 400) begin
            $display("ERROR: EMG burst envelope or channel isolation failed.");
            $display("@@@FAIL");
            $finish;
        end

        $display("@@@PASS");
        $finish;
    end

endmodule
