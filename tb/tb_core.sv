//=====================================================================
// Testbench: Arandu's processing core 
// Description:
//   Verifies the NPU processing
//---------------------------------------------------------------------
//  y = W * x     W: NEURONS x 3     x: 3
//
//  W = [  1.0   2.0   3.0 ]      x = [ 1.0 ]      y = [ 14.0 ]
//      [  0.5  -1.0   2.0 ]          [ 2.0 ]          [  4.5 ]
//      [  2.0   2.0   2.0 ]          [ 3.0 ]          [ 12.0 ]
//      [ -1.0   0.0   4.0 ]                           [ 11.0 ]
//
//---------------------------------------------------------------------
// Author: Lucas Farias Martins
// Email:  lucas.martins@ee.ufcg.edu.br
// Date:   08/12/2026
//=====================================================================

`timescale 1ns/10ps

module tb_core;

    //-----------------------------------------------------------------
    // Parametros
    //-----------------------------------------------------------------
    parameter int  NEURONS     = 4;    
    parameter int  MAX_SIZE    = 4;
    parameter int  MUL_LAT     = 9;
    parameter int  ADDR_W      = 13;
    parameter int  DATA_W      = 32;
    parameter int  WORD_W      = 4*DATA_W; // 128 from DRAM

    parameter time CORE_CLK_PER = 2ns;     // 500 MHz
    parameter time SYS_CLK_PER  = 8ns;     // 125 MHz

    //-----------------------------------------------------------------
    //    ___  _   _ _____ 
    //   |   \| | | |_   _|
    //   | |) | |_| | | |  
    //   |___/ \___/  |_|  
    //-----------------------------------------------------------------
    logic              sys_clk;
    logic              core_clk;
    logic              rst_n;
    logic              enb_i;
    logic              mode_i;
    logic              we_i;
    logic              neuron_done_i;
    logic              write_shift_i;
    logic [ADDR_W-1:0] addr_i;
    logic [DATA_W-1:0] wdata_i;
    logic              actv_selx_i;
    logic              actv_sely_i;

    arandu_core #(
        .NEURONS       ( NEURONS       ),    
        .MAX_SIZE      ( MAX_SIZE      ),
        .MUL_LAT       ( MUL_LAT       ),
        .ADDR_W        ( ADDR_W        ),
        .DATA_W        ( DATA_W        ),
        .WORD_W        ( WORD_W        )
    ) DUT (
        .sys_clk       ( sys_clk       ),
        .core_clk      ( core_clk      ),
        .rst_n         ( rst_n         ),
        .enb_i         ( enb_i         ),
        .mode_i        ( mode_i        ),
        .we_i          ( we_i          ),
        .neuron_done_i ( neuron_done_i ),
        .write_shift_i ( write_shift_i ),
        .addr_i        ( addr_i        ),
        .wdata_i       ( wdata_i       ),
        .actv_selx_i   ( actv_selx_i   ),
        .actv_sely_i   ( actv_sely_i   )
    );

    //-----------------------------------------------------------------
    // Clocks
    //-----------------------------------------------------------------
    initial sys_clk = 1'b0;
    initial core_clk = 1'b0;

    always #(SYS_CLK_PER/2.0)  sys_clk  = ~sys_clk;
    always #(CORE_CLK_PER/2.0) core_clk = ~core_clk;


endmodule