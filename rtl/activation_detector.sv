
module activation_detector #(
    parameter int WIDTH     = 10,
    parameter int THRESHOLD = 20,
    parameter int MARGIN    = 5
)(
    input  logic             clk,
    input  logic             rst_n,
    input  logic             valid,
    input  logic [WIDTH-1:0] emg_a,
    input  logic [WIDTH-1:0] emg_b,
    output logic [1:0]       command
);

    // Movement command encoding
    localparam logic [1:0] REST   = 2'b00;
    localparam logic [1:0] FLEX   = 2'b01;
    localparam logic [1:0] EXTEND = 2'b10;

    // Widen values before arithmetic to avoid overflow.
    localparam int unsigned ARITH_WIDTH = (WIDTH > 32) ? WIDTH + 1 : 33;

    logic [ARITH_WIDTH-1:0] a_ext;
    logic [ARITH_WIDTH-1:0] b_ext;
    logic [ARITH_WIDTH-1:0] threshold_ext;
    logic [ARITH_WIDTH-1:0] margin_ext;

    assign a_ext         = {{(ARITH_WIDTH-WIDTH){1'b0}}, emg_a};
    assign b_ext         = {{(ARITH_WIDTH-WIDTH){1'b0}}, emg_b};
    assign threshold_ext = THRESHOLD;
    assign margin_ext    = MARGIN;

    // Registered activation decision
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            command <= REST;
        end
        else if (valid) begin

            if ((a_ext < threshold_ext) &&
                (b_ext < threshold_ext)) begin
                command <= REST;
            end

            else if ((a_ext >= threshold_ext) &&
                     (a_ext >= b_ext) &&
                     ((a_ext - b_ext) >= margin_ext)) begin
                command <= FLEX;
            end

            else if ((b_ext >= threshold_ext) &&
                     (b_ext >= a_ext) &&
                     ((b_ext - a_ext) >= margin_ext)) begin
                command <= EXTEND;
            end

            else begin
                command <= REST;
            end

        end
        // When valid = 0, retain the previous command.
    end

endmodule

