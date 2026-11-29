module mm_top #(
    parameter N     = 3,
    parameter DW    = 8,
    parameter ARCH  = 0,
    parameter FUSED = 1,
    parameter CW    = 2*DW + $clog2(N)
)(
    input  wire              clk,
    input  wire              rst_n,
    input  wire              in_valid,
    output wire              in_ready,
    input  wire [N*N*DW-1:0] A,
    input  wire [N*N*DW-1:0] B,
    output wire              out_valid,
    output wire [N*N*CW-1:0] C
);
    generate
        if (ARCH == 0) begin : g_par
            mm_parallel #(.N(N), .DW(DW), .CW(CW), .FUSED(FUSED)) u_core (
                .clk(clk), .rst_n(rst_n), .in_valid(in_valid),
                .A(A), .B(B), .out_valid(out_valid), .C(C));
            assign in_ready = 1'b1;
        end else begin : g_seq
            wire busy, done;
            if (ARCH == 1) begin : g_sys
                mm_systolic   #(.N(N), .DW(DW), .CW(CW), .FUSED(FUSED)) u_core (
                    .clk(clk), .rst_n(rst_n), .start(in_valid), .A(A), .B(B),
                    .busy(busy), .done(done), .C(C));
            end else begin : g_dot
                mm_dot_engine #(.N(N), .DW(DW), .CW(CW), .FUSED(FUSED)) u_core (
                    .clk(clk), .rst_n(rst_n), .start(in_valid), .A(A), .B(B),
                    .busy(busy), .done(done), .C(C));
            end
            assign in_ready  = ~busy;
            assign out_valid = done;
        end
    endgenerate
endmodule
