//================================================================
// Subsistema de Memoria SRAM para Pesos
//----------------------------------------------------------------
// Autor: Lucas Farias Martins
// Email: lucas.martins@ee.ufcg.edu.br
// Data:  09-11-2026
//================================================================

module mem_weights #(
    parameter int  NEURONS     = 4,
    parameter int  ADDR_W      = 9,
    parameter int  DATA_W      = 32,
    parameter int  DEPTH       = 512,
    parameter int  MAX_SIZE    = 4,
    parameter time SYS_CLOCK   = 2ns,
    parameter time MEM_LATENCY = 8ns,
    parameter time V_TIME      = 2ns
)(
    input  logic               sys_clk,
    input  logic               core_clk,
    input  logic               rstn,
    input  logic               enb_i,
    input  logic               mode_i,
    input  logic               we_i,
    input  logic [ADDR_W-1:0]  addr_i,
    input  logic [DATA_W-1:0]  wdata_i,
    output logic [NEURONS-1:0] valid_o,
    output logic [DATA_W-1:0]  rdata_o [NEURONS]
);

    //===================================================
    //  Memory Arrangement
    //===================================================
    generate
    for (genvar j=0; j<4; j++) begin : weight_gen
        sram_subsystem #(
            .ADDR_W       ( ADDR_W      ),
            .DATA_W       ( DATA_W      ),
            .DEPTH        ( DEPTH       ),
            .MAX_SIZE     ( MAX_SIZE    ),
            .SYS_CLOCK    ( SYS_CLOCK   ),
            .MEM_LATENCY  ( MEM_LATENCY ),
            .V_TIME       ( V_TIME      )
        ) WEIGHT_SRAM (
            .sys_clk      ( sys_clk     ),
            .core_clk     ( core_clk    ),
            .rstn         ( rstn        ),
            .enb_i        ( enb_i       ),
            .mode_i       ( mode_i      ),
            .we_i         ( we_i        ),
            .addr_i       ( addr_i      ),
            .wdata_i      ( wdata_i     ),
            .vld_o        ( valid_o[j]  ),
            .rdata_o      ( rdata_o[j]  )
        );
    end
    endgenerate

endmodule
