//=====================================================================
// Arandu Core
//   32b floating point NPU + 2 SRAM Subsystem (2GB/s)
//---------------------------------------------------------------------
// Author: Lucas Farias Martins
// Email:  lucas.martins@ee.ufcg.edu.br
// Date:   11/05/2026
// Update: 06/11/2026
//=====================================================================

module arandu_core #(
    parameter int  NEURONS  = 4,    
    parameter int  MAX_SIZE = 4,
    parameter int  MUL_LAT  = 9,
    parameter int  ADDR_W   = 14,
    parameter int  DATA_W   = 32,
    parameter int  WORD_W   = 4*DATA_W // 128
) (
    input  logic              sys_clk,
    input  logic              core_clk,
    input  logic              rstn,
    input  logic              enb_i,
    input  logic              mode_i,
    input  logic              we_i,
    input  logic              neuron_done_i,
    input  logic              write_shift_i,
    input  logic [ADDR_W-1:0] addr_i,
    input  logic [DATA_W-1:0] wdata_i,
    input  logic              actv_selx_i,
    input  logic              actv_sely_i
);

    //=========================================================
    //  SIGNALS
    //=========================================================
    logic  [DATA_W-1:0]  weight_rdata [NEURONS];
    logic  [DATA_W-1:0]  weight_wdata;
    logic  [DATA_W-1:0]  actv_rdata;
    logic  [DATA_W-1:0]  actv_wdata;

    logic                sram_sel;
    logic                we_a;
    logic                we_w;
    logic  [NEURONS-1:0] weight_valid;
    logic  [NEURONS-1:0] npu_valids;    
    logic  actv_valid;
    logic  npu_i_valid;
    logic  npu_o_valid;

    always_comb sram_sel     = addr_i[13];
    always_comb weight_wdata = wdata_i;
    always_comb actv_wdata   = wdata_i;

    //=========================================================
    //  NPU INSTANCE
    //=========================================================
    always_comb begin
        npu_valids[0] = actv_valid && weight_valid[0];
        npu_valids[1] = actv_valid && weight_valid[1];
        npu_valids[2] = actv_valid && weight_valid[2];
        npu_valids[3] = actv_valid && weight_valid[3];
        npu_i_valid   = &npu_valids;
    end

    npu_fp32 #(
        .DATA_W       ( DATA_W  ),
        .NEURONS      ( NEURONS ),
        .MUL_LAT      ( MUL_LAT )
    ) NPU (
        .clk          ( core_clk       ),
        .rst_n        ( rstn           ),
        .valid_i      ( npu_i_valid    ),
        .valid_o      ( npu_o_valid    ),
        .neuron_done  ( neuron_done_i  ),
        .write_shift  ( write_shift_i  ),
        .x_i          ( actv_rdata     ),
        .w_i          ( weight_rdata   ),
        .acc_o        (                )
    );

    //=========================================================
    //  Weights Memory
    //=========================================================
    always_comb we_w = we_i && ~sram_sel; 

    mem_weights #(
        .NEURONS      ( NEURONS      ),
        .MAX_SIZE     ( MAX_SIZE     ),
        .ADDR_W       ( ADDR_W-1     ),
        .DATA_W       ( DATA_W       )
    ) WEIGHT (
        .sys_clk      ( sys_clk      ),
        .core_clk     ( core_clk     ),
        .rstn         ( rstn         ),
        .enb_i        ( enb_i        ),
        .mode_i       ( mode_i       ),
        .we_i         ( we_i         ),
        .addr_i       ( addr_i[12:0] ),
        .wdata_i      ( weight_wdata ),
        .valid_o      ( weight_valid ),
        .rdata_o      ( weight_rdata )
    );

    //=========================================================
    //  Activation Memory
    //=========================================================
    always_comb we_a = we_i && sram_sel; 

    mem_actvs #(
        .MAX_SIZE    ( MAX_SIZE     ),
        .ADDR_W      ( ADDR_W-2     ),
        .DATA_W      ( DATA_W       )
    ) ACTV (
        .sys_clk     ( sys_clk      ),
        .core_clk    ( core_clk     ),
        .rstn        ( rstn         ),
        .selx_i      ( actv_selx_i  ),
        .sely_i      ( actv_sely_i  ),
        .enb_i       ( enb_i        ),
        .mode_i      ( mode_i       ),
        .we_i        ( we_a         ),
        .addr_i      ( addr_i[10:0] ),
        .wdata_i     ( actv_wdata   ),
        .rdata_o     ( actv_rdata   ),
        .valid_o     ( actv_valid   )
    );

endmodule