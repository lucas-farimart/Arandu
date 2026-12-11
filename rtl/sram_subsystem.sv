//================================================================
// SUbsistema de SRAMs com Defasagem do Clock do Sistema
//  - Gera um stream de dados sys_clk -> core_clk
//----------------------------------------------------------------
// Autor:  Lucas Farias Martins
// Email:  lucas.martins@ee.ufcg.edu.br
// Data:   25-11-2026
// Update: 08-12-2026
//================================================================

module sram_subsystem #(
    parameter int  MAX_SIZE = 4,
    parameter int  ADDR_W   = 11,
    parameter int  DATA_W   = 32
)(
    input  logic              sys_clk,
    input  logic              core_clk,
    input  logic              rstn,
    input  logic              enb_i,
    input  logic              mode_i,
    input  logic              we_i,
    input  logic [ADDR_W-1:0] addr_i,
    input  logic [DATA_W-1:0] wdata_i,
    output logic [DATA_W-1:0] rdata_o,
    output logic              vld_o
);

    //==========================================================
    //  Internos
    //==========================================================
    logic                 enb_r;
    logic                 vld_r;
    logic [MAX_SIZE-1:0]  req;
    logic [MAX_SIZE-1:0]  we;
    logic [MAX_SIZE-1:0]  clk_phased;
    logic [MAX_SIZE-1:0]  clk_mem;
    logic [DATA_W-1:0]    rdata [MAX_SIZE];
    logic [DATA_W-1:0]    wdata [MAX_SIZE];

    typedef enum logic [2:0] { IDLE_REQ, REQ0, REQ1, REQ2, REQ3       } state_req;
    typedef enum logic [2:0] { IDLE_RSP, GET0, GET1, GET2, GET3, WAIT } state_rsp;
    typedef enum logic [2:0] { IDLE_LAT, DS0,  DS1,  DS2,  DS3,  WORK } state_lat;
    
    state_req CS_REQ, NS_REQ; 
    state_rsp CS_RSP, NS_RSP; 
    state_lat CS_LAT, NS_LAT; 

    always_ff @(posedge core_clk or negedge rstn) begin
        if (!rstn) enb_r <= 0;
        else       enb_r <= enb_i; 
        // else       enb_r <= enb_i && ~(CS_LAT==IDLE_LAT); 
    end

    //==========================================================
    //  Write Data Assignment
    //==========================================================
    always_comb begin : wdata_gen
        we[0] = (addr_i[10:9]==2'b00) ? we_i : 1;
        we[1] = (addr_i[10:9]==2'b01) ? we_i : 1;
        we[2] = (addr_i[10:9]==2'b10) ? we_i : 1;
        we[3] = (addr_i[10:9]==2'b11) ? we_i : 1;
        wdata[0] = (~we[0]) ? wdata_i : 'z;
        wdata[1] = (~we[1]) ? wdata_i : 'z;
        wdata[2] = (~we[2]) ? wdata_i : 'z;
        wdata[3] = (~we[3]) ? wdata_i : 'z;
    end

    //==========================================================
    //  Quadratura do clock rapido
    //==========================================================
    clk_quadrature clk_ph_gen (
        .clk_4x   ( core_clk      ),
        .rstn     ( rstn          ),
        .enb_i    ( enb_r         ),
        .clk_0    ( clk_phased[0] ),
        .clk_90   ( clk_phased[1] ),
        .clk_180  ( clk_phased[2] ),
        .clk_270  ( clk_phased[3] )
    );

    //==========================================================
    //  Clock efetivo para as Memorias
    //==========================================================
    always_comb begin : clk_mems
        clk_mem[0] = (mode_i) ? clk_phased[0] : sys_clk;
        clk_mem[1] = (mode_i) ? clk_phased[1] : sys_clk;
        clk_mem[2] = (mode_i) ? clk_phased[2] : sys_clk;
        clk_mem[3] = (mode_i) ? clk_phased[3] : sys_clk;
    end

    //==========================================================
    //  Maquina de estados para REQUISICAO (req) 
    //==========================================================
    always_ff @(posedge core_clk or negedge rstn) begin
        if (!rstn) CS_REQ <= IDLE_REQ;
        else       CS_REQ <= NS_REQ;
    end

    always_comb begin
        case (CS_REQ)
            IDLE_REQ: NS_REQ = (enb_r) ? REQ0 : IDLE_REQ;
            REQ0:     NS_REQ = (enb_r) ? REQ1 : IDLE_REQ;
            REQ1:     NS_REQ = (enb_r) ? REQ2 : IDLE_REQ;
            REQ2:     NS_REQ = (enb_r) ? REQ3 : IDLE_REQ;
            REQ3:     NS_REQ = (enb_r) ? REQ0 : IDLE_REQ;
            default:  NS_REQ = IDLE_REQ;
        endcase
    end

    always_comb begin
        req[0] = (mode_i) ? (CS_LAT < DS0) : we[0]; 
        req[1] = (mode_i) ? (CS_LAT < DS1) : we[1]; 
        req[2] = (mode_i) ? (CS_LAT < DS2) : we[2]; 
        req[3] = (mode_i) ? (CS_LAT < DS3) : we[3];
        // req[0] = we[0] || ~(CS_REQ == REQ0 || CS_REQ == REQ1); 
        // req[1] = we[1] || ~(CS_REQ == REQ1 || CS_REQ == REQ2); 
        // req[2] = we[2] || ~(CS_REQ == REQ2 || CS_REQ == REQ3); 
        // req[3] = we[3] || ~(CS_REQ == REQ3 || CS_REQ == REQ0 && CS_RSP != WAIT) ; 
    end

    //==========================================================
    //  Maquina de estados para RESPOSTA (rsp) 
    //==========================================================
    always_ff @(posedge core_clk or negedge rstn) begin
        if (!rstn) CS_RSP <= IDLE_RSP;
        else       CS_RSP <= NS_RSP;
    end

    always_comb begin
        case (CS_RSP)
            IDLE_RSP: NS_RSP = (enb_r) ? WAIT : IDLE_RSP;
            GET0:     NS_RSP = (enb_r) ? GET1 : IDLE_RSP;
            GET1:     NS_RSP = (enb_r) ? GET2 : IDLE_RSP;
            GET2:     NS_RSP = (enb_r) ? GET3 : IDLE_RSP;
            GET3:     NS_RSP = (enb_r) ? GET0 : IDLE_RSP;
            WAIT:     NS_RSP = (vld_r) ? GET0 : WAIT;
            default:  NS_RSP = IDLE_RSP;
        endcase
    end  

    //==========================================================
    //  Maquina de estados para DELAY INICIAL (dly) 
    //==========================================================
    always_comb vld_r = (NS_LAT==WORK);

    always_ff @(posedge core_clk or negedge rstn) begin
       if(!rstn) vld_o <= 0; 
       else      vld_o <= vld_r; 
    end

    always_ff @(posedge core_clk or negedge rstn) begin
        if (!rstn) CS_LAT <= IDLE_LAT;
        else       CS_LAT <= NS_LAT;
    end

    always_comb begin
        case (CS_LAT)
            IDLE_LAT: NS_LAT = (enb_r) ? DS0 : IDLE_LAT;
            DS0:      NS_LAT = DS1;
            DS1:      NS_LAT = DS2;
            DS2:      NS_LAT = DS3;
            DS3:      NS_LAT = WORK;
            WORK:     NS_LAT = (~enb_r) ? IDLE_LAT : WORK;
            default:  NS_LAT = IDLE_LAT;
        endcase
    end  

    //===================================================
    //  Arranjo das Memoria
    //===================================================
    generate
    for (genvar j=0; j<MAX_SIZE; j++) begin : mem_gen
        sram_32x512_1rw u_mem (
            .clk0  ( clk_mem[j]  ),
            .csb0  ( req[j]      ),
            .web0  ( we[j]       ),
            .addr0 ( addr_i[8:0] ),
            .din0  ( wdata[j]    ),
            .dout0 ( rdata[j]    ) 
        );
    end
    endgenerate

    //===================================================
    //  Dado de Leitura Valido
    //===================================================
    always_comb begin
        case (CS_RSP)
            GET0:    rdata_o = rdata[0];
            GET1:    rdata_o = rdata[1];
            GET2:    rdata_o = rdata[2];
            GET3:    rdata_o = rdata[3];
            default: rdata_o = '1;
        endcase
    end

endmodule