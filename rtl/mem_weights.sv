//================================================================
// Subsistema de Memoria SRAM para Pesos
//----------------------------------------------------------------
// Autor: Lucas Farias Martins
// Email: lucas.martins@ee.ufcg.edu.br
// Data:  09-11-2026
//================================================================

module mem_weights #(
    parameter int  NEURONS  = 4,
    parameter int  MAX_SIZE = 4,
    parameter int  ADDR_W   = 13,
    parameter int  DATA_W   = 32
)(
    input  logic                sys_clk,
    input  logic                core_clk,
    input  logic                rstn,
    input  logic                enb_i,
    input  logic                mode_i,
    input  logic                we_i,
    input  logic [ADDR_W-1:0]   addr_i,
    input  logic [DATA_W-1:0]   wdata_i,
    output logic [NEURONS-1:0]  valid_o,
    output logic [DATA_W-1:0]   rdata_o [NEURONS]
);

    logic [NEURONS-1:0] we_w;

    always_comb begin
        we_w[0] = (addr_i[12:11]==2'b00) ? we_i : 1;
        we_w[1] = (addr_i[12:11]==2'b01) ? we_i : 1;
        we_w[2] = (addr_i[12:11]==2'b10) ? we_i : 1;
        we_w[3] = (addr_i[12:11]==2'b11) ? we_i : 1;
    end

    //===================================================
    //  Memory Arrangement
    //===================================================
    generate
    for (genvar j=0; j<MAX_SIZE; j++) begin : weight_gen
        sram_subsystem #(
            .MAX_SIZE     ( MAX_SIZE     ),
            .ADDR_W       ( ADDR_W-2     ), // 11b to 4mem arrange
            .DATA_W       ( DATA_W       )
        ) WEIGHT_SRAM (
            .sys_clk      ( sys_clk      ),
            .core_clk     ( core_clk     ),
            .rstn         ( rstn         ),
            .enb_i        ( enb_i        ),
            .mode_i       ( mode_i       ),
            .we_i         ( we_w[j]      ),
            .addr_i       ( addr_i[10:0] ),
            .wdata_i      ( wdata_i      ),
            .vld_o        ( valid_o[j]   ),
            .rdata_o      ( rdata_o[j]   )
        );
    end
    endgenerate

endmodule
