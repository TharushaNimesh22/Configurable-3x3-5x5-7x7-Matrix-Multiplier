`timescale 1ns/1ps
module tb_mm;
    parameter N     = 3;
    parameter DW    = 8;
    parameter ARCH  = 0;
    parameter FUSED = 1;
    parameter NTEST = 300;

    localparam CW     = 2*DW + $clog2(N);
    localparam NDIR   = 5;
    localparam NTOTAL = NDIR + NTEST;
    localparam AW     = N*N*DW;
    localparam OW     = N*N*CW;

    reg           clk = 1'b0, rst_n = 1'b0, in_valid = 1'b0;
    reg  [AW-1:0] A = 0, B = 0;
    wire          in_ready, out_valid;
    wire [OW-1:0] C;

    always #5 clk = ~clk;

    mm_top #(.N(N), .DW(DW), .ARCH(ARCH), .FUSED(FUSED)) dut (
        .clk(clk), .rst_n(rst_n), .in_valid(in_valid), .in_ready(in_ready),
        .A(A), .B(B), .out_valid(out_valid), .C(C));

    // reference
    function [OW-1:0] ref_mm(input [AW-1:0] fa, input [AW-1:0] fb);
        integer i, j, k;
        reg [63:0] s;
        begin
            ref_mm = 0;
            for (i = 0; i < N; i = i + 1)
                for (j = 0; j < N; j = j + 1) begin
                    s = 0;
                    for (k = 0; k < N; k = k + 1)
                        s = s + fa[(i*N + k)*DW +: DW] * fb[(k*N + j)*DW +: DW];
                    ref_mm[(i*N + j)*CW +: CW] = s[CW-1:0];
                end
        end
    endfunction

    //  vectors
    function [AW-1:0] ident(input dummy);
        integer i;
        begin
            ident = 0;
            for (i = 0; i < N; i = i + 1) ident[(i*N + i)*DW +: DW] = 1;
        end
    endfunction

    function [AW-1:0] rnd(input dummy);
        integer i;
        begin
            for (i = 0; i < N*N; i = i + 1) rnd[i*DW +: DW] = $random;
        end
    endfunction

    task get_vec(input integer t, output [AW-1:0] va, output [AW-1:0] vb);
        begin
            case (t)
                0: begin va = 0;           vb = 0;           end
                1: begin va = {AW{1'b1}};  vb = {AW{1'b1}};  end  // max overflow case
                2: begin va = ident(0);    vb = rnd(0);      end
                3: begin va = rnd(0);      vb = ident(0);    end
                4: begin va = {AW{1'b1}};  vb = ident(0);    end
                default: begin va = rnd(0); vb = rnd(0);     end
            endcase
        end
    endtask

    // scoreboard
    reg [OW-1:0] exp_q [0:NTOTAL-1];
    integer sent = 0, acc = 0, got = 0, errors = 0;
    integer cycle = 0, first_in = -1, first_out = -1;
    reg [AW-1:0] va_, vb_;
    integer e;

    always @(posedge clk) begin
        cycle <= cycle + 1;
        if (rst_n) begin
            if (in_valid && in_ready) begin
                exp_q[acc] <= ref_mm(A, B);
                acc <= acc + 1;
                if (first_in < 0) first_in <= cycle;
            end
            if (!in_valid || in_ready) begin
                if (sent < NTOTAL && (($random & 3) != 0)) begin
                    get_vec(sent, va_, vb_);
                    A <= va_;  B <= vb_;  in_valid <= 1'b1;  sent <= sent + 1;
                end else
                    in_valid <= 1'b0;
            end
            if (out_valid) begin
                if (first_out < 0) first_out <= cycle;
                if (C !== exp_q[got]) begin
                    errors <= errors + 1;
                    if (errors < 3)
                        for (e = 0; e < N*N; e = e + 1)
                            if (C[e*CW +: CW] !== exp_q[got][e*CW +: CW])
                                $display("ERROR test %0d: C[%0d][%0d] got %0d expected %0d",
                                         got, e / N, e % N, C[e*CW +: CW], exp_q[got][e*CW +: CW]);
                end
                got <= got + 1;
            end
        end
    end

    initial begin
        repeat (3) @(posedge clk);
        rst_n <= 1'b1;
        wait (got == NTOTAL);
        @(posedge clk);
        $display("N=%0d DW=%0d ARCH=%0d FUSED=%0d : %0d tests, %0d errors, latency=%0d cycles -> %s",
                 N, DW, ARCH, FUSED, NTOTAL, errors, first_out - first_in,
                 (errors == 0) ? "PASS" : "FAIL");
        $finish;
    end

    initial begin
        #(64'd100_000_000);
        $display("TIMEOUT: only %0d of %0d results received", got, NTOTAL);
        $finish;
    end
endmodule
