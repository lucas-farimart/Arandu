//=====================================================================
// Testbench: Arandu's processing core 
// Description:
//   Verifies the NPU processing
//---------------------------------------------------------------------
//  Mapa de endereços (13b):
//     [12:11] -> 1a camada do subsistema (4)   => índice do neurônio
//     [10:9]  -> 2a camada do subsistema (4)
//     [8:0]   -> endereço efetivo (SRAM 512 x 32b)
//  Total: 4 x 4 x 512 = 8192 palavras de 32b (32 KB)
//
//  Como arandu_core não tem portas de saída, a checagem é feita
//  por referência hierárquica: dut.weight_rdata / dut.weight_valid.
//
//  Pontos a ajustar conforme mem_weights (marcados com AJUSTAR):
//    - codificação de mode_i para escrita e leitura
//    - CHECK_ALL_LANES: 1 = uma leitura devolve os 4 neurônios em
//      paralelo (rdata[n] = mem[n][L2][off]); 0 = só a lane addr[12:11]
//---------------------------------------------------------------------
// Author: Lucas Farias Martins
// Email:  lucas.martins@ee.ufcg.edu.br
// Date:   08/12/2026
//=====================================================================

module tb_core;

    //=========================================================
    //  PARÂMETROS
    //=========================================================
    localparam int NEURONS  = 4;
    localparam int MAX_SIZE = 4;
    localparam int MUL_LAT  = 9;
    localparam int ADDR_W   = 13;
    localparam int DATA_W   = 32;

    localparam int L1_N  = 4;
    localparam int L2_N  = 4;
    localparam int DEPTH = 512;

    // 32b @ 500 MHz = 2 GB/s
    parameter realtime SYS_PERIOD  = 8.0;
    parameter realtime CORE_PERIOD = 2.0;

    // AJUSTAR: codificação de mode_i
    parameter logic MODE_LOAD = 1'b0;
    parameter logic MODE_READ = 1'b1;

    // AJUSTAR: 1 = leitura paralela das 4 lanes
    parameter bit CHECK_ALL_LANES = 1'b1;

    parameter int      N_RAND_WRITES = 4000;
    parameter int      N_RAND_READS  = 1000;
    parameter int      DRAIN_TIMEOUT = 200;   // ciclos de core_clk
    parameter realtime SIM_TIMEOUT   = 5ms;

    //=========================================================
    //  SINAIS
    //=========================================================
    logic              sys_clk  = 1'b0;
    logic              core_clk = 1'b0;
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

    always #(SYS_PERIOD/2)  sys_clk  = ~sys_clk;
    always #(CORE_PERIOD/2) core_clk = ~core_clk;

    //=========================================================
    //  DUT
    //=========================================================
    arandu_core #(
        .NEURONS        ( NEURONS       ),
        .MAX_SIZE       ( MAX_SIZE      ),
        .MUL_LAT        ( MUL_LAT       ),
        .ADDR_W         ( ADDR_W        ),
        .DATA_W         ( DATA_W        )
    ) dut (
        .sys_clk        ( sys_clk       ),
        .core_clk       ( core_clk      ),
        .rst_n          ( rst_n         ),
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

    //=========================================================
    //  MODELO DE REFERÊNCIA / SCOREBOARD
    //=========================================================
    logic [DATA_W-1:0] golden [L1_N][L2_N][DEPTH];

    typedef struct packed {
        logic [ADDR_W-1:0] addr;
        logic [DATA_W-1:0] data;
    } exp_t;

    exp_t exp_q [NEURONS][$];

    int n_err     = 0;
    int n_wr      = 0;
    int n_rd_chk  = 0;
    int n_rd_skip = 0;
    int n_npu_out = 0;

    //=========================================================
    //  COBERTURA
    //=========================================================
`ifndef VERILATOR
    covergroup cg_wr_addr with function sample(logic [1:0] l1, logic [1:0] l2, logic [8:0] off);
        option.per_instance = 1;
        cp_l1  : coverpoint l1;
        cp_l2  : coverpoint l2;
        cp_off : coverpoint off {
            bins first = {0};
            bins mid   = {[1:510]};
            bins last  = {511};
        }
        cx_sub : cross cp_l1, cp_l2;
        cx_all : cross cp_l1, cp_l2, cp_off;
    endgroup

    cg_wr_addr cg_wr = new();
`endif

    //=========================================================
    //  FUNÇÕES AUXILIARES
    //=========================================================
    function automatic logic [ADDR_W-1:0] mk_addr(logic [1:0] l1, logic [1:0] l2, logic [8:0] off);
        return {l1, l2, off};
    endfunction

    // fp32 aleatório em [-1.0, 1.0]
    function automatic logic [DATA_W-1:0] rand_fp32();
        shortreal r;
        r = shortreal'(int'($urandom_range(2_000_000)) - 1_000_000) / 1.0e6;
        return $shortrealtobits(r);
    endfunction

    function automatic bit pending();
        foreach (exp_q[n])
            if (exp_q[n].size() != 0) return 1'b1;
        return 1'b0;
    endfunction

    //=========================================================
    //  DRIVERS
    //=========================================================
    task automatic idle_cycles(int n);
        @(negedge sys_clk);
        enb_i = 1'b0;
        we_i  = 1'b0;
        repeat (n) @(negedge core_clk);
    endtask

    // Escrita de uma palavra de 32b por ciclo de sys_clk
    task automatic write_word(input logic [1:0] l1, input logic [1:0] l2,
                              input logic [8:0] off, input logic [DATA_W-1:0] data);
        @(negedge sys_clk);
        enb_i   = 1'b1;
        we_i    = 1'b1;
        mode_i  = MODE_LOAD;
        addr_i  = mk_addr(l1, l2, off);
        wdata_i = data;
        golden[l1][l2][off] = data;
`ifndef VERILATOR
        cg_wr.sample(l1, l2, off);
`endif
        n_wr++;
    endtask

    // we_i=1 com enb_i=0: NÃO deve escrever (golden não é atualizado)
    task automatic write_word_disabled(input logic [1:0] l1, input logic [1:0] l2,
                                       input logic [8:0] off, input logic [DATA_W-1:0] data);
        @(negedge sys_clk);
        enb_i   = 1'b0;
        we_i    = 1'b1;
        mode_i  = MODE_LOAD;
        addr_i  = mk_addr(l1, l2, off);
        wdata_i = data;
    endtask

    // Leitura no domínio core_clk; enfileira o esperado por lane
    task automatic read_word(input logic [1:0] l1, input logic [1:0] l2, input logic [8:0] off);
        exp_t e;
        @(negedge core_clk);
        enb_i  = 1'b1;
        we_i   = 1'b0;
        mode_i = MODE_READ;
        addr_i = mk_addr(l1, l2, off);
        for (int n = 0; n < NEURONS; n++) begin
            if (CHECK_ALL_LANES || n == int'(l1)) begin
                e.addr = mk_addr(2'(n), l2, off);
                e.data = golden[n][l2][off];
                exp_q[n].push_back(e);
            end
        end
    endtask

    // Lê (l2, off) em todas as lanes, conforme o modo de checagem
    task automatic read_all_lanes(input logic [1:0] l2, input logic [8:0] off);
        if (CHECK_ALL_LANES)
            read_word(2'd0, l2, off);
        else
            for (int l1 = 0; l1 < L1_N; l1++)
                read_word(2'(l1), l2, off);
    endtask

    task automatic drain_reads(string tag);
        int t = 0;
        @(negedge core_clk);
        enb_i = 1'b0;
        we_i  = 1'b0;
        while (pending() && t < DRAIN_TIMEOUT) begin
            @(posedge core_clk);
            t++;
        end
        if (pending()) begin
            n_err++;
            foreach (exp_q[n])
                if (exp_q[n].size() != 0)
                    $error("[%s] lane %0d: %0d leituras sem weight_valid apos %0d ciclos",
                           tag, n, exp_q[n].size(), DRAIN_TIMEOUT);
            foreach (exp_q[n]) exp_q[n].delete();
        end
    endtask

    //=========================================================
    //  MONITOR / CHECKER DE LEITURA
    //=========================================================
    exp_t mon_e;

    always @(posedge core_clk) begin
        if (rst_n) begin
            for (int n = 0; n < NEURONS; n++) begin
                if (dut.weight_valid[n] === 1'b1) begin
                    if (exp_q[n].size() == 0) begin
                        n_err++;
                        $error("[%0t] weight_valid[%0d] sem leitura pendente", $time, n);
                    end else begin
                        mon_e = exp_q[n].pop_front();
                        if ($isunknown(mon_e.data)) begin
                            n_rd_skip++;   // endereço nunca escrito
                        end else if (dut.weight_rdata[n] !== mon_e.data) begin
                            n_err++;
                            $error("[%0t] MISMATCH lane %0d addr=0x%04h (L1=%0d L2=%0d off=%0d): lido=0x%08h esperado=0x%08h",
                                   $time, n, mon_e.addr, mon_e.addr[12:11], mon_e.addr[10:9],
                                   mon_e.addr[8:0], dut.weight_rdata[n], mon_e.data);
                        end else begin
                            n_rd_chk++;
                        end
                    end
                end
            end
        end
    end

    // Monitor passivo da saída do NPU
    always @(posedge core_clk)
        if (rst_n && dut.npu_o_valid === 1'b1) begin
            n_npu_out++;
            $display("[%0t] NPU valid_o: acc=0x%08h (%f)", $time,
                     dut.actv_wdata, $bitstoshortreal(dut.actv_wdata));
        end

    //=========================================================
    //  ASSERÇÕES
    //=========================================================
    a_wvalid_known: assert property (
        @(posedge core_clk) disable iff (!rst_n) !$isunknown(dut.weight_valid)
    ) else begin n_err++; $error("weight_valid com X/Z"); end

    a_avalid_known: assert property (
        @(posedge core_clk) disable iff (!rst_n) !$isunknown(dut.actv_valid)
    ) else begin n_err++; $error("actv_valid com X/Z"); end

    a_ctrl_known: assert property (
        @(posedge sys_clk) disable iff (!rst_n) !$isunknown({enb_i, we_i, mode_i})
    ) else begin n_err++; $error("controle do TB com X/Z"); end

    //=========================================================
    //  TESTES
    //=========================================================
    task automatic test_reset_state();
        $display("\n=== T0: estado apos reset ===");
        if (dut.weight_valid !== '0) begin
            n_err++; $error("weight_valid != 0 apos reset: %b", dut.weight_valid);
        end
        if (dut.actv_valid !== 1'b0) begin
            n_err++; $error("actv_valid != 0 apos reset");
        end
        if (dut.npu_o_valid !== 1'b0) begin
            n_err++; $error("npu_o_valid != 0 apos reset");
        end
    endtask

    // Cada palavra recebe o próprio endereço: detecta aliasing no decode
    task automatic test_addr_tag();
        $display("\n=== T1: varredura completa com dado = endereco (8192 escritas) ===");
        for (int l1 = 0; l1 < L1_N; l1++)
            for (int l2 = 0; l2 < L2_N; l2++)
                for (int off = 0; off < DEPTH; off++)
                    write_word(2'(l1), 2'(l2), 9'(off),
                               {16'hCAFE, 3'b000, mk_addr(2'(l1), 2'(l2), 9'(off))});
        idle_cycles(8);
        for (int l2 = 0; l2 < L2_N; l2++)
            for (int off = 0; off < DEPTH; off++)
                read_all_lanes(2'(l2), 9'(off));
        drain_reads("T1");
    endtask

    // Fronteiras (off 0 e 511) de cada subsistema com padrões críticos
    task automatic test_corners();
        logic [DATA_W-1:0] pats [8] = '{
            32'h0000_0000, 32'hFFFF_FFFF, 32'h5555_5555, 32'hAAAA_AAAA,
            32'h7F80_0000, 32'hFF80_0000, 32'h7FC0_0000, 32'h0000_0001
        };
        $display("\n=== T2: fronteiras x padroes (0, 1s, 55, AA, +inf, -inf, NaN, denormal) ===");
        foreach (pats[p]) begin
            for (int l1 = 0; l1 < L1_N; l1++)
                for (int l2 = 0; l2 < L2_N; l2++) begin
                    write_word(2'(l1), 2'(l2), 9'd0,   pats[p]);
                    write_word(2'(l1), 2'(l2), 9'd511, ~pats[p]);
                end
            idle_cycles(8);
            for (int l2 = 0; l2 < L2_N; l2++) begin
                read_all_lanes(2'(l2), 9'd0);
                read_all_lanes(2'(l2), 9'd511);
            end
            drain_reads($sformatf("T2.%0d", p));
        end
    endtask

    // we_i=1 com enb_i=0 não pode alterar a memória
    task automatic test_enb_gate();
        $display("\n=== T3: escrita bloqueada por enb_i=0 ===");
        for (int l1 = 0; l1 < L1_N; l1++)
            for (int l2 = 0; l2 < L2_N; l2++)
                write_word(2'(l1), 2'(l2), 9'd100, 32'h1234_0000 | (l1 << 4) | l2);
        for (int l1 = 0; l1 < L1_N; l1++)
            for (int l2 = 0; l2 < L2_N; l2++)
                write_word_disabled(2'(l1), 2'(l2), 9'd100, 32'hDEAD_BEEF);
        idle_cycles(8);
        for (int l2 = 0; l2 < L2_N; l2++)
            read_all_lanes(2'(l2), 9'd100);
        drain_reads("T3");
    endtask

    // Escritas fp32 aleatórias (com sobrescrita) seguidas de leituras aleatórias
    task automatic test_random_fp32();
        logic [1:0] l1, l2;
        logic [8:0] off;
        $display("\n=== T4: %0d escritas fp32 aleatorias + %0d leituras ===",
                 N_RAND_WRITES, N_RAND_READS);
        repeat (N_RAND_WRITES) begin
            l1  = 2'($urandom_range(L1_N-1));
            l2  = 2'($urandom_range(L2_N-1));
            off = 9'($urandom_range(DEPTH-1));
            write_word(l1, l2, off, rand_fp32());
        end
        idle_cycles(8);
        repeat (N_RAND_READS) begin
            l1  = 2'($urandom_range(L1_N-1));
            l2  = 2'($urandom_range(L2_N-1));
            off = 9'($urandom_range(DEPTH-1));
            if (CHECK_ALL_LANES) read_word(2'd0, l2, off);
            else                 read_word(l1,   l2, off);
        end
        drain_reads("T4");
    endtask

    //=========================================================
    //  SEQUÊNCIA PRINCIPAL
    //=========================================================
    initial begin
        rst_n         = 1'b0;
        enb_i         = 1'b0;
        mode_i        = MODE_LOAD;
        we_i          = 1'b0;
        neuron_done_i = 1'b0;
        write_shift_i = 1'b0;
        addr_i        = '0;
        wdata_i       = '0;
        actv_selx_i   = 1'b0;
        actv_sely_i   = 1'b0;

        repeat (10) @(negedge core_clk);
        rst_n = 1'b1;
        idle_cycles(5);

        test_reset_state();
        test_addr_tag();
        test_corners();
        test_enb_gate();
        test_random_fp32();

        idle_cycles(10);
        $display("\n=============================================================");
        $display(" Escritas            : %0d", n_wr);
        $display(" Leituras checadas   : %0d", n_rd_chk);
        $display(" Leituras ignoradas  : %0d (endereco nunca escrito)", n_rd_skip);
        $display(" Saidas do NPU       : %0d", n_npu_out);
// `ifndef VERILATOR
//         $display(" Cobertura endereco  : %0.2f%%", cg_wr.get_inst_coverage());
// `endif
        $display(" Erros               : %0d", n_err);
        $display(" RESULTADO           : %s", (n_err == 0) ? "PASS" : "FAIL");
        $display("=============================================================\n");
        $finish;
    end

    initial begin
        #(SIM_TIMEOUT);
        $fatal(1, "Timeout global de simulacao (%0t)", SIM_TIMEOUT);
    end

endmodule