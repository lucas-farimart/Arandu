module clk_quadrature (
    input  logic clk_4x,
    input  logic rstn,
    input  logic enb_i,
    output logic clk_0,
    output logic clk_90,
    output logic clk_180,
    output logic clk_270
);

    logic q0, q1;

    always_ff @(posedge clk_4x or negedge rstn) begin
        if (!rstn) 
            {q1,q0} <= 2'b00;
        else begin
            q0 <= ~q1;   // Johnson de 2 bits:
            q1 <=  q0;   // 00 → 01 → 11 → 10 → 00 ...
        end
    end

    // always_comb begin
    //     clk_0   = (enb_i) ? ~q0 : 0; 
    //     clk_90  = (enb_i) ? ~q1 : 0; 
    //     clk_180 = (enb_i) ?  q0 : 0; 
    //     clk_270 = (enb_i) ?  q1 : 0;
    // end

    always_ff @(posedge clk_4x or negedge rstn) begin
        if (!rstn) begin
            clk_0   <= 0; 
            clk_90  <= 0; 
            clk_180 <= 0; 
            clk_270 <= 0;
        end
        else begin
            clk_0   <= (enb_i) ? ~q1 : 0; 
            clk_90  <= (enb_i) ?  q0 : 0; 
            clk_180 <= (enb_i) ?  q1 : 0; 
            clk_270 <= (enb_i) ? ~q0 : 0;
        end
    end

endmodule