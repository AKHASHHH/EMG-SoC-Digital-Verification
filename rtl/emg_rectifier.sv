
module emg_rectifier #(
    parameter int WIDTH = 10
)(
    input  logic                    clk,
    input  logic                    rst_n,
    input  logic                    valid_in,
    input  logic signed [WIDTH-1:0] emg_a_in,
    input  logic signed [WIDTH-1:0] emg_b_in,
    output logic [WIDTH:0]          emg_a_out,
    output logic [WIDTH:0]          emg_b_out,
    output logic                    valid_out
);

    logic signed [WIDTH:0] a_extended;
    logic signed [WIDTH:0] b_extended;
    logic [WIDTH:0] a_magnitude;
    logic [WIDTH:0] b_magnitude;

    assign a_extended = {emg_a_in[WIDTH-1], emg_a_in};
    assign b_extended = {emg_b_in[WIDTH-1], emg_b_in};

    always_comb begin
        if (a_extended < 0)
            a_magnitude = $unsigned(-a_extended);
        else
            a_magnitude = $unsigned(a_extended);

        if (b_extended < 0)
            b_magnitude = $unsigned(-b_extended);
        else
            b_magnitude = $unsigned(b_extended);
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            emg_a_out <= '0;
            emg_b_out <= '0;
            valid_out <= 1'b0;
        end
        else begin
            valid_out <= valid_in;

            if (valid_in) begin
                emg_a_out <= a_magnitude;
                emg_b_out <= b_magnitude;
            end
        end
    end

endmodule

