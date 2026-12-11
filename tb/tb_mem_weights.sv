//=============================================================================
// Testbench auto-verificavel para o modulo de topo  mem_weights
//
// Como o DUT funciona (deduzido do RTL):
//   * 4 "neuronios" (NEURONS) -> 4 sram_subsystem, cada um com 4 bancos de
//     SRAM 32x512 (MAX_SIZE).
//   * addr_i[12:11] = neuronio, addr_i[10:9] = banco, addr_i[8:0] = palavra.
//   * we_i e ATIVO-BAIXO (0 = escreve, 1 = le), pois liga direto em web0.
//
//   mode_i = 0 (escrita/debug, clock = sys_clk)
//       Uma palavra por ciclo de sys_clk: we_i=0 + addr_i + wdata_i.
//
//   mode_i = 1 (leitura em stream, clock = core_clk)
//       we_i = 1 e enb_i = 1.  valid_o sobe 5 bordas de core_clk depois de
//       enb_i ser aplicado.  A partir do 1o ciclo com valid_o=1, rdata_o[n]
//       entrega, um por ciclo, as palavras dos bancos 0,1,2,3 do neuronio n
//       (mesmo endereco addr_i[8:0] nos 4 bancos), repetindo a cada 4 ciclos.
//       addr_i[12:9] e ignorado na leitura (todos os neuronios/bancos leem).
//       Para o grupo m de 4 palavras, addr_i precisa estar estavel nas bordas
//       4m-2 ... 4m+1 (borda 0 = 1o ciclo com valid_o=1); por isso o endereco
//       do proximo grupo troca logo apos a borda 4m-3.
//       Com enb_i=0: valid_o=0 e rdata_o = '1 (todos os bits em 1).
//
// Uso:  +seed=<n>   semente do $urandom        (default 1)
//       -DDUMP_VCD  gera tb_mem_weights.vcd
//=============================================================================

module tb_mem_weights;

    //-------------------------------------------------------------------------
    // Parametros
    //-------------------------------------------------------------------------
    localparam int NEURONS  = 4;
    localparam int MAX_SIZE = 4;
    localparam int ADDR_W   = 13;
    localparam int DATA_W   = 32;
    localparam int DEPTH    = 512;           // palavras por banco

    localparam int SYS_T    = 40;            // ns  (periodo de sys_clk)
    localparam int CORE_T   = 10;            // ns  (periodo de core_clk)

    localparam int VALID_LATENCY = 5;        // bordas de core_clk: enb_i -> valid_o

    //-------------------------------------------------------------------------
    // Sinais
    //-------------------------------------------------------------------------
    logic                sys_clk  = 1'b0;
    logic                core_clk = 1'b0;
    logic                rstn     = 1'b0;
    logic                enb_i    = 1'b0;
    logic                mode_i   = 1'b0;
    logic                we_i     = 1'b1;
    logic [ADDR_W-1:0]   addr_i   = '0;
    logic [DATA_W-1:0]   wdata_i  = '0;
    logic [NEURONS-1:0]  valid_o;
    logic [DATA_W-1:0]   rdata_o [NEURONS];

    mem_weights #(
        .NEURONS  ( NEURONS  ),
        .MAX_SIZE ( MAX_SIZE ),
        .ADDR_W   ( ADDR_W   ),
        .DATA_W   ( DATA_W   )
    ) dut (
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

    //-------------------------------------------------------------------------
    // Clocks
    //-------------------------------------------------------------------------
    always #(SYS_T/2)  sys_clk  = ~sys_clk;
    always #(CORE_T/2) core_clk = ~core_clk;

`ifdef DUMP_VCD
    initial begin
        $dumpfile("tb_mem_weights.vcd");
        $dumpvars(0, tb_mem_weights);
    end
`endif

    //-------------------------------------------------------------------------
    // Contagem de erros
    //-------------------------------------------------------------------------
    int errors = 0;
    int checks = 0;

    task automatic check(input bit ok, input string msg);
        checks++;
        if (!ok) begin
            errors++;
            if (errors <= 40) $display("[%0t] ERRO: %s", $time, msg);
        end
    endtask

    //-------------------------------------------------------------------------
    // Modelo de referencia + acesso "backdoor" as 16 SRAMs
    //   model[n][b][a] == conteudo esperado do neuronio n, banco b, palavra a
    //-------------------------------------------------------------------------
    logic [DATA_W-1:0] model [NEURONS][MAX_SIZE][DEPTH];

    event ev_snap, ev_cmp;

    generate
        for (genvar gn = 0; gn < NEURONS; gn++) begin : bd_n
            for (genvar gb = 0; gb < MAX_SIZE; gb++) begin : bd_b
                // copia o conteudo real das SRAMs para o modelo
                always @(ev_snap) begin
                    for (int a = 0; a < DEPTH; a++)
                        model[gn][gb][a] =
                            dut.weight_gen[gn].WEIGHT_SRAM.mem_gen[gb].u_mem.mem[a];
                end
                // compara SRAMs x modelo
                always @(ev_cmp) begin
                    for (int a = 0; a < DEPTH; a++) begin
                        check(dut.weight_gen[gn].WEIGHT_SRAM.mem_gen[gb].u_mem.mem[a]
                                  === model[gn][gb][a],
                              $sformatf("SRAM n%0d b%0d a%0d: obtido=%h esperado=%h",
                                  gn, gb, a,
                                  dut.weight_gen[gn].WEIGHT_SRAM.mem_gen[gb].u_mem.mem[a],
                                  model[gn][gb][a]));
                    end
                end
            end
        end
    endgenerate

    task automatic snap_mem();  -> ev_snap; #1; endtask
    task automatic cmp_mem();   -> ev_cmp;  #1; endtask

    //-------------------------------------------------------------------------
    // Utilitarios
    //-------------------------------------------------------------------------
    function automatic logic [DATA_W-1:0] pat(input int n, input int b, input int a);
        return 32'hC0DE_0000 ^ (n << 20) ^ (b << 16) ^ a;
    endfunction

    function automatic logic [ADDR_W-1:0] full_addr(input int n, input int b, input int a);
        logic [1:0] n2; logic [1:0] b2; logic [8:0] a9;
        n2 = n[1:0]; b2 = b[1:0]; a9 = a[8:0];
        return {n2, b2, a9};
    endfunction

    // endereco de LEITURA: [12:9] e ignorado pelo DUT -> sorteado de proposito
    function automatic logic [ADDR_W-1:0] rd_addr(input int a);
        logic [3:0] up; logic [8:0] a9;
        up = 4'($urandom_range(15, 0));
        a9 = a[8:0];
        return {up, a9};
    endfunction

    //-------------------------------------------------------------------------
    // Escrita (mode_i = 0) : uma palavra por ciclo de sys_clk
    //-------------------------------------------------------------------------
    task automatic wr_word(input int n, input int b, input int a,
                           input logic [DATA_W-1:0] d);
        @(posedge sys_clk); #1;
        addr_i  = full_addr(n, b, a);
        wdata_i = d;
        we_i    = 1'b0;
        model[n][b][a] = d;
    endtask

    // encerra a rajada de escritas (a ultima e capturada na proxima borda)
    task automatic wr_end();
        @(posedge sys_clk); #1;
        we_i    = 1'b1;
        wdata_i = '0;
        repeat (2) @(posedge sys_clk);
        #1;
    endtask

    // escreve as 16 palavras (4 neuronios x 4 bancos) de um endereco
    task automatic wr_addr_all(input int a, input bit random_data);
        for (int n = 0; n < NEURONS; n++)
            for (int b = 0; b < MAX_SIZE; b++)
                wr_word(n, b, a, random_data ? $urandom : pat(n, b, a));
    endtask

    //-------------------------------------------------------------------------
    // Troca de modo (com enb_i = 0 e we_i = 1)
    //-------------------------------------------------------------------------
    task automatic set_mode(input bit m);
        @(posedge core_clk); #1;
        enb_i = 1'b0;
        we_i  = 1'b1;
        repeat (8) @(posedge core_clk);
        #1;
        mode_i = m;
        repeat (8) @(posedge core_clk);
        #1;
    endtask

    //-------------------------------------------------------------------------
    // Leitura em stream (mode_i = 1)
    //   stream_addrs[m] = endereco (palavra 0..511) do grupo m (4 palavras)
    //-------------------------------------------------------------------------
    int stream_addrs [$];

    // liga enb_i e espera valid_o; confere a latencia. Retorna em "ciclo 0".
    task automatic start_burst();
        int lat;
        addr_i = rd_addr(stream_addrs[0]);
        @(posedge core_clk); #1;
        enb_i = 1'b1;
        lat = 0;
        do begin
            @(posedge core_clk); #1;
            lat++;
        end while (valid_o[0] !== 1'b1 && lat < VALID_LATENCY + 6);
        check(lat == VALID_LATENCY,
              $sformatf("latencia enb_i->valid_o = %0d bordas (esperado %0d)",
                        lat, VALID_LATENCY));
    endtask

    // encerra a rajada e confere que o bloco volta ao estado ocioso
    task automatic end_burst();
        @(posedge core_clk); #1;
        enb_i = 1'b0;
        @(posedge core_clk); #1;
        check(valid_o === '0,
              $sformatf("valid_o deveria cair na 1a borda com enb_i=0 (valid_o=%b)", valid_o));
        repeat (3) @(posedge core_clk);
        #1;
        for (int n = 0; n < NEURONS; n++)
            check(rdata_o[n] === '1,
                  $sformatf("rdata_o[%0d] ocioso deveria ser todo 1 (obtido %h)", n, rdata_o[n]));
        repeat (6) @(posedge core_clk);
        #1;
    endtask

    task automatic read_stream();
        int G;
        int a9, k, m;
        G = stream_addrs.size();
        start_burst();
        for (int c = 0; c < 4*G; c++) begin
            if (c != 0) begin @(posedge core_clk); #1; end
            // endereco do grupo seguinte troca logo apos a borda 4m-3
            if ((c % 4) == 1 && ((c + 3) / 4) < G)
                addr_i = rd_addr(stream_addrs[(c + 3) / 4]);
            // amostra 1 ns antes da proxima borda de core_clk
            #(CORE_T - 2);
            m  = c / 4;
            k  = c % 4;
            a9 = stream_addrs[m];
            check(valid_o === '1,
                  $sformatf("ciclo %0d: valid_o=%b (esperado 1111)", c, valid_o));
            for (int n = 0; n < NEURONS; n++)
                check(rdata_o[n] === model[n][k][a9],
                      $sformatf("ciclo %0d (grupo %0d, banco %0d, addr %0d) neuronio %0d: obtido=%h esperado=%h",
                                c, m, k, a9, n, rdata_o[n], model[n][k][a9]));
        end
        end_burst();
    endtask

    //-------------------------------------------------------------------------
    // Sequencia de testes
    //-------------------------------------------------------------------------
    int unsigned seed = 1;
    int dir_addrs [$];
    int rnd_addrs [$];

    initial begin : main
        void'($value$plusargs("seed=%d", seed));
        void'($urandom(seed));
        $display("== tb_mem_weights: inicio (seed=%0d) ==", seed);

        // ---------------- T1: reset -----------------------------------------
        rstn = 1'b0; enb_i = 1'b0; mode_i = 1'b0; we_i = 1'b1;
        repeat (6) @(posedge core_clk);
        #1;
        check(valid_o === '0, $sformatf("T1: valid_o em reset = %b", valid_o));
        for (int n = 0; n < NEURONS; n++)
            check(rdata_o[n] === '1, $sformatf("T1: rdata_o[%0d] em reset = %h", n, rdata_o[n]));
        @(posedge core_clk); #1;
        rstn = 1'b1;
        repeat (4) @(posedge core_clk);
        #1;
        check(valid_o === '0, "T1: valid_o apos reset (sem enb_i) deve ser 0");
        snap_mem();
        $display("T1 reset ............ ok (erros ate aqui: %0d)", errors);

        // ---------------- T2: escrita direcionada + decodificacao -----------
        dir_addrs = '{0, 1, 2, 3, 4, 7, 8, 100, 255, 256, 510, 511};
        foreach (dir_addrs[i]) wr_addr_all(dir_addrs[i], 1'b0);
        wr_end();
        // padroes extremos
        wr_word(0, 0, 5, 32'h0000_0000);
        wr_word(1, 1, 5, 32'hFFFF_FFFF);
        wr_word(2, 2, 5, 32'h5555_5555);
        wr_word(3, 3, 5, 32'hAAAA_AAAA);
        wr_word(0, 3, 5, 32'h8000_0001);
        wr_word(3, 0, 5, 32'h7FFF_FFFE);
        wr_end();
        cmp_mem();
        check(valid_o === '0, "T2: valid_o deve ficar em 0 durante escritas");
        $display("T2 escrita .......... ok (erros ate aqui: %0d)", errors);

        // ---------------- T3: we_i=1 nao pode escrever ----------------------
        repeat (40) begin
            @(posedge sys_clk); #1;
            we_i    = 1'b1;
            addr_i  = $urandom;
            wdata_i = $urandom;
        end
        wr_end();
        cmp_mem();
        $display("T3 we_i=1 sem escrita  ok (erros ate aqui: %0d)", errors);

        // ---------------- T4: leitura, 1 grupo por rajada -------------------
        set_mode(1'b1);
        foreach (dir_addrs[i]) begin
            stream_addrs = {dir_addrs[i]};
            read_stream();
        end
        $display("T4 leitura 1 grupo .. ok (erros ate aqui: %0d)", errors);

        // ---------------- T5: leitura em stream, troca de endereco ----------
        stream_addrs = {0, 1, 2, 3, 4, 7, 8, 100, 255, 256, 510, 511};
        read_stream();
        stream_addrs = {511, 511, 0, 0, 100, 100, 3};      // enderecos repetidos
        read_stream();
        $display("T5 stream multi-grupo ok (erros ate aqui: %0d)", errors);

        // ---------------- T6: aleatorio -------------------------------------
        set_mode(1'b0);
        rnd_addrs = {};
        repeat (24) begin
            int a;
            a = $urandom_range(DEPTH-1, 0);
            rnd_addrs.push_back(a);
            wr_addr_all(a, 1'b1);
        end
        wr_end();
        cmp_mem();
        set_mode(1'b1);
        // stream longo com todos os enderecos sorteados
        stream_addrs = rnd_addrs;
        read_stream();
        // varias rajadas curtas em ordem aleatoria
        repeat (12) begin
            int len;
            len = $urandom_range(3, 1);
            stream_addrs = {};
            repeat (len) stream_addrs.push_back(rnd_addrs[$urandom_range(rnd_addrs.size()-1, 0)]);
            read_stream();
        end
        $display("T6 aleatorio ........ ok (erros ate aqui: %0d)", errors);

        // ---------------- T7: reset assincrono no meio de uma rajada --------
        stream_addrs = rnd_addrs;
        start_burst();
        repeat (6) @(posedge core_clk);
        #3;
        rstn = 1'b0;                                       // assincrono, fora da borda
        #1;
        check(valid_o === '0, $sformatf("T7: valid_o apos reset assincrono = %b", valid_o));
        for (int n = 0; n < NEURONS; n++)
            check(rdata_o[n] === '1, $sformatf("T7: rdata_o[%0d] apos reset assincrono = %h", n, rdata_o[n]));
        enb_i = 1'b0;
        repeat (3) @(posedge core_clk);
        #1;
        rstn = 1'b1;
        repeat (8) @(posedge core_clk);
        #1;
        check(valid_o === '0, "T7: valid_o deve continuar em 0 apos o reset");
        // o bloco precisa voltar a funcionar normalmente
        stream_addrs = {rnd_addrs[0], rnd_addrs[1], rnd_addrs[2]};
        read_stream();
        $display("T7 reset em rajada .. ok (erros ate aqui: %0d)", errors);

        // ---------------- T8: voltar ao modo escrita e conferir -------------
        set_mode(1'b0);
        cmp_mem();                                         // leitura nao pode alterar SRAM

        // ---------------- Resultado -----------------------------------------
        $display("\n====================================="); 
        $display(" %0d Verificacoes", checks);
        $display(" %0d Erro(s)",      errors);
        $display("-------------------------------------");
        if (errors == 0) $display("TESTE PASSOU");
        else             $display("TESTE FALHOU");
        $display("=====================================\n");
        $finish;
    end

    // watchdog
    initial begin
        #5_000_000;
        $display("TIMEOUT: simulacao travada");
        $finish;
    end

endmodule