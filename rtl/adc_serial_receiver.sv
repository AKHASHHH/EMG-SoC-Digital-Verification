
module adc_serial_receiver (
    input  logic       clk,
    input  logic       rst_n,
    input  logic       sdo,
    input  logic       fs,

    output logic [9:0] sample_data,
    output logic       sample_channel,
    output logic       sample_valid
);

    // 0 = waiting for frame start.
    // 1..10 = number of data bits collected so far.
    logic [3:0] bit_count;

    logic [9:0] shift_reg;
    logic       channel_reg;

    // SDO and FS change on rising edges.
    // Sample on falling edges for half-cycle settling time.
    logic clk_n;
    assign clk_n = ~clk;

    always_ff @(posedge clk_n or negedge rst_n) begin
        if (!rst_n) begin
            bit_count      <= 4'd0;
            shift_reg      <= 10'd0;
            channel_reg    <= 1'b0;
            sample_data    <= 10'd0;
            sample_channel <= 1'b0;
            sample_valid   <= 1'b0;
        end
        else begin
            // Default: sample_valid is a one-clock pulse.
            sample_valid <= 1'b0;

            if (fs) begin
                // Frame start: first bit contains channel ID.
                // An unexpected FS abandons the incomplete frame.
                channel_reg <= sdo;
                bit_count   <= 4'd1;
                shift_reg   <= 10'd0;
            end
            else if (bit_count != 0) begin
                // Receive D9 first, then D8 ... D0.
                shift_reg <= {shift_reg[8:0], sdo};

                if (bit_count == 4'd10) begin
                    // The 10th data bit completes the frame.
                    sample_data    <= {shift_reg[8:0], sdo};
                    sample_channel <= channel_reg;
                    sample_valid   <= 1'b1;
                    bit_count      <= 4'd0;
                end
                else begin
                    bit_count <= bit_count + 4'd1;
                end
            end
            // Otherwise ignore idle clocks.
        end
    end

endmodule
