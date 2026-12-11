//================================================================
// TESTBENCH: Controlador de memoria & Gerador de burst
//----------------------------------------------------------------
// Autor: Lucas Farias Martins
// Email: lucas.martins@ee.ufcg.edu.br
// Data:  15-10-2026
//================================================================

module tb_weight;

    localparam int NEURONS  = 4;
    localparam int MAX_SIZE = 4;
    localparam int ADDR_W   = 13;
    localparam int DATA_W   = 32;
    localparam int DEPTH    = 512;           // palavras por banco

    parameter time CORE_CLOCK = 2ns;   // 400 MHz
    parameter time SYS_CLOCK  = 8ns;   // 100 MHz
    parameter time TIME_OUT   = 10us;  // Max simulation time
    parameter time SETUP_SYS  = 4ns;
    parameter time HOLD_SYS   = 3ns;
    parameter time SETUP_CORE = 1ns;
    parameter time HOLD_CORE  = 1ns;

    logic               sys_clk;
    logic               core_clk;
    logic               rstn;
    logic               enb_i;
    logic               mode_i;
    logic               we_i;
    logic [ADDR_W-1:0]  addr_i, addr_incr;
    logic [DATA_W-1:0]  wdata_i;
    logic [NEURONS-1:0] valid_o;
    logic [DATA_W-1:0]  rdata_o [NEURONS];

    //====================================================
    //  Address fields
    //====================================================
    parameter BANK0 = 2'd0;    parameter MEM0 = 2'd0; 
    parameter BANK1 = 2'd1;    parameter MEM1 = 2'd1; 
    parameter BANK2 = 2'd2;    parameter MEM2 = 2'd2; 
    parameter BANK3 = 2'd3;    parameter MEM3 = 2'd3; 

    logic [1:0]  bank_id;     // Bank Number
    logic [1:0]  mem_id;      // Memory on subsystem
    logic [8:0]  addr_eff;    // Effective address

    logic [DATA_W-1:0] mem_model [2][2][DEPTH];

    //====================================================
    //  DUT instance
    //====================================================
    mem_weights #(
        .NEURONS  ( NEURONS  ),
        .MAX_SIZE ( MAX_SIZE ),
        .ADDR_W   ( ADDR_W   ),
        .DATA_W   ( DATA_W   )
    ) DUT (
        .sys_clk  ( sys_clk  ),
        .core_clk ( core_clk ),
        .rstn     ( rstn     ),
        .enb_i    ( enb_i    ),
        .mode_i   ( mode_i   ),
        .we_i     ( we_i     ),
        .addr_i   ( addr_i   ),
        .wdata_i  ( wdata_i  ),
        .valid_o  ( valid_o  ),
        .rdata_o  ( rdata_o  )
    );

    //====================================================
    //  Effective Test
    //====================================================
    initial begin

        $display("\n");
        $display("============================================================================");
        $display("       __      __   _      _   _         ___         _                      ");
        $display("       \\ \\    / /__(_)__ _| |_| |_ ___  / __|_  _ __| |_ ___ _ __         ");
        $display("        \\ \\/\\/ / -_) / _` | ' \\  _(_-<  \\__ \\ || (_-<  _/ -_) '  \\   ");
        $display("         \\_/\\_/\\___|_\\__, |_||_\\__/__/  |___/\\_, /__/\\__\\___|_|_|_| ");
        $display("==================== |___/ ================= |__/ ==========================");
        $display("\n");
                                        
        //-------------------------------------------
        //  Writing with setup/hold
        //-------------------------------------------
        repeat(2) @(negedge sys_clk);  rstn = 1;
        repeat(2) @(negedge core_clk); 

        write_rotine( BANK0, MEM0, 16 );
        write_rotine( BANK0, MEM1, 16 );
        write_rotine( BANK0, MEM2, 16 );
        write_rotine( BANK0, MEM3, 16 );

        write_rotine( BANK1, MEM0, 16 );
        write_rotine( BANK1, MEM1, 16 );
        write_rotine( BANK1, MEM2, 16 );
        write_rotine( BANK1, MEM3, 16 );

        //-------------------------------------------
        //  Starts Reading
        //-------------------------------------------
        repeat(5) @(negedge core_clk); 
        #(SETUP_CORE) 
        enb_i  = 1;
        mode_i = 1;
        we_i   = 1;

        read_rotine( BANK0, MEM0, 16 );
        read_rotine( BANK0, MEM1, 16 );
        read_rotine( BANK0, MEM2, 16 );
        read_rotine( BANK0, MEM3, 16 );

        read_rotine( BANK1, MEM0, 16 );
        read_rotine( BANK1, MEM1, 16 );
        read_rotine( BANK1, MEM2, 16 );
        read_rotine( BANK1, MEM3, 16 );

    end

    // Clock/Reset Generation & Timeout Handler
    initial begin 
        sys_clk   = 0;     enb_i  = 0;   
        core_clk  = 0;     mode_i = 0;   
        rstn      = 0;     we_i   = 1;
        wdata_i   = '1; 
        addr_i    = '0; 
        addr_incr = '0;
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
        input logic [1:0] bank,
        input logic [1:0] mem,
        input int         num_writes
    );
        addr_i = 0; addr_incr = 0;
        $display("\n");

        bank_id = bank;
        mem_id  = mem;

        for (int i=0; i<num_writes; ++i) begin
            @(negedge sys_clk); 
            #(SETUP_SYS) 
            we_i = 0;
            addr_eff = i[8:0];
            addr_i = {bank_id,mem_id,addr_eff}; 
            wdata_i = i + 32;  
            mem_model[bank][mem][i] = i + 32; 
            $display("[%0t] WRITING ON bank %h, mem %h ( addr = %h | wdata_i = %h )",
                $time,bank,mem,i,wdata_i);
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

endmodule