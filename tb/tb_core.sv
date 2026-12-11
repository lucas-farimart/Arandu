//================================================================
// TESTBENCH: Controlador de memoria & Gerador de burst
//----------------------------------------------------------------
// Autor: Lucas Farias Martins
// Email: lucas.martins@ee.ufcg.edu.br
// Data:  15-10-2026
//================================================================

module tb_core;

    localparam int NEURONS  = 4;
    localparam int MAX_SIZE = 4;
    localparam int MUL_LAT  = 9;
    localparam int ADDR_W   = 14;
    localparam int DATA_W   = 32;
    localparam int WORD_W   = 128;
    localparam int DEPTH    = 512;     // palavras por banco

    parameter time CORE_CLOCK = 2ns;   // 500 MHz
    parameter time SYS_CLOCK  = 8ns;   // 125 MHz
    parameter time TIME_OUT   = 20us;  // Max simulation time
    parameter time SETUP_SYS  = 4ns;
    parameter time HOLD_SYS   = 3ns;
    parameter time SETUP_CORE = 1ns;
    parameter time HOLD_CORE  = 1ns;

    localparam ACTV_WRITE   = 1;
    localparam WEIGHT_WRITE = 0;

    logic              sys_clk;
    logic              core_clk;
    logic              rstn;
    logic              enb_i;
    logic              mode_i;
    logic              we_i;
    logic              neuron_done_i;
    logic              write_shift_i;
    logic [ADDR_W-1:0] addr_i, addr_incr;
    logic [DATA_W-1:0] wdata_i;
    logic              actv_selx_i;
    logic              actv_sely_i;

    //====================================================
    //  Address fields
    //====================================================
    parameter BANK0 = 2'd0;    parameter MEM0 = 2'd0; 
    parameter BANK1 = 2'd1;    parameter MEM1 = 2'd1; 
    parameter BANK2 = 2'd2;    parameter MEM2 = 2'd2; 
    parameter BANK3 = 2'd3;    parameter MEM3 = 2'd3; 

    logic        sram_sel;    // SRAM selector: actv or weights
    logic [1:0]  bank_id;     // Bank Number
    logic [1:0]  mem_id;      // Memory on subsystem
    logic [8:0]  addr_eff;    // Effective address

    logic [DATA_W-1:0] mem_model [2][2][DEPTH];

    //====================================================
    //  DUT instance
    //====================================================
    arandu_core #(
        .NEURONS  ( NEURONS  ),
        .MAX_SIZE ( MAX_SIZE ),
        .MUL_LAT  ( MUL_LAT  ),
        .ADDR_W   ( ADDR_W   ),
        .DATA_W   ( DATA_W   ),
        .WORD_W   ( WORD_W   )
    ) DUT (
        .sys_clk        ( sys_clk       ),
        .core_clk       ( core_clk      ),
        .rstn           ( rstn          ),
        .enb_i          ( enb_i         ),
        .mode_i         ( mode_i        ),
        .we_i           ( we_i          ),
        .neuron_done_i  ( neuron_done_i ),
        .write_shift_i  ( write_shift_i ),
        .addr_i         ( addr_i        ),
        .wdata_i        ( wdata_i       ),
        .actv_selx_i    ( actv_selx_i   ),
        .actv_sely_i    ( actv_sely_i   )

    );

    //====================================================
    //  Effective Test
    //====================================================
    initial begin

        $display("\n");
        $display("============================================================================");
        $display("          _                    _         ___                                ");
        $display("         /_\\  _ _ __ _ _ _  __| |_  _   / __|___ _ _ ___                   ");
        $display("        / _ \\| '_/ _` | ' \\/ _` | || | | (__/ _ \\ '_/ -_)                ");
        $display("       /_/ \\_\\_| \\__,_|_||_\\__,_|\\_,_|  \\___\\___/_| \\___|           ");
        $display("============================================================================");              
        $display("\n");

        //-------------------------------------------
        //  Writing Weights with setup/hold
        //-------------------------------------------
        repeat(2) @(negedge sys_clk);  rstn = 1;
        repeat(2) @(negedge core_clk); 

        for (int bank=BANK0; bank<BANK3; bank++) begin
            write_rotine( WEIGHT_WRITE, bank, MEM0, 16 );
            write_rotine( WEIGHT_WRITE, bank, MEM1, 16 );
            write_rotine( WEIGHT_WRITE, bank, MEM2, 16 );
            write_rotine( WEIGHT_WRITE, bank, MEM3, 16 );
        end

        //-------------------------------------------
        //  Writing Activations with setup/hold
        //-------------------------------------------
        repeat(2) @(negedge sys_clk); 
        
        actv_selx_i = 1; 

        write_rotine( ACTV_WRITE, 0, MEM0, 16 );
        write_rotine( ACTV_WRITE, 0, MEM1, 16 );
        write_rotine( ACTV_WRITE, 0, MEM2, 16 );
        write_rotine( ACTV_WRITE, 0, MEM3, 16 );

        actv_selx_i = 0; 

        //-------------------------------------------
        //  Starts Reading
        //-------------------------------------------
        repeat(5) @(negedge core_clk); 
        #(SETUP_CORE) 
        enb_i  = 1;
        mode_i = 1;
        we_i   = 1;

        read_rotine( BANK0, MEM0, 16 );

    end

    // Clock/Reset Generation & Timeout Handler
    initial begin 
        sys_clk   = 0;     enb_i  = 0;   
        core_clk  = 0;     mode_i = 0;   
        rstn      = 0;     we_i   = 1;
        wdata_i   = '1; 
        addr_i    = '0; 
        addr_incr = '0;

        sram_sel = 0;
        actv_selx_i = 0;
        actv_sely_i = 0;
        neuron_done_i = 0;
        write_shift_i = 0;
    end

    always #(SYS_CLOCK)  sys_clk  = ~sys_clk;
    always #(CORE_CLOCK) core_clk = ~core_clk;

    initial begin
        #(TIME_OUT) $finish(1);
    end

    //====================================================
    //  Tasks & Functions
    //====================================================
    task write_rotine (
        input logic       sram_sel,
        input logic [1:0] bank,
        input logic [1:0] mem,
        input int         num_writes
    );
        addr_i = 0; addr_incr = 0;
        // $display("\n");

        bank_id = bank;
        mem_id  = mem;

        for (int i=0; i<num_writes; ++i) begin
            @(negedge sys_clk); 
            #(SETUP_SYS) 
            we_i = 0;
            addr_eff = i[8:0];
            addr_i = {sram_sel,bank_id,mem_id,addr_eff}; 
            wdata_i = i + 32;  
            mem_model[bank][mem][i] = wdata_i; 
            // $display("[%0t] WRITING ON bank %h, mem %h ( addr = %h | wdata_i = %h )",
            //     $time,bank,mem,i,wdata_i);
            @(posedge sys_clk); 
            #(HOLD_SYS)
            we_i = 1;
            addr_incr += 1;
            wdata_i = '1;
        end

    endtask

    task read_rotine (
        input logic [1:0] bank,
        input logic [1:0] mem,
        input int num_reads
    );
        bank_id = bank;
        mem_id  = mem;
        for (int i=0; i<num_reads; ++i) begin
            addr_i = {bank,mem,i[8:0]}; 
            @(negedge core_clk);
        end
    endtask

    // task mult_rotine (
    //     input logic [1:0] bank,
    //     input logic [1:0] mem,
    //     input int num_reads
    // );
    //     bank_id = bank;
    //     mem_id  = mem;
    //     for (int i=0; i<num_reads; ++i) begin
    //         addr_i = {bank,mem,i[8:0]}; 
    //         @(negedge core_clk);
    //     end
    // endtask

endmodule