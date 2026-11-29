// ============================================================================
// Architecture 1 : Fully Parallel Matrix Multiplier
//   Search terms  : "fully parallel matrix multiplication hardware",
//                   "spatial matrix multiplier", "unrolled matrix multiply"
//   Latency       : 2 clock cycles (input register -> output register)
//   Throughput    : one full N x N result EVERY clock cycle
//   Multipliers   : N^3  (27 / 125 / 343 for N = 3 / 5 / 7)
//   Critical path : one N-element dot product
//                   FUSED=1 : Booth -> Wallace(N*(DW/2+2) rows) -> 1 CPA
//                   FUSED=0 : multiplier -> ceil(log2 N) CPAs
// ----------------------------------------------------------------------------
// Every output C[i][j] gets its own dot-product unit (row i of A . column j
// of B). All N^2 units work at the same time.
// Matrix layout (row-major): element (r,c) at [(r*N + c)*W +: W]
// ============================================================================
module mm_parallel #(
    parameter N     = 3,
    parameter DW    = 8,
    parameter CW    = 2*DW + 2,
    parameter FUSED = 1
)(
    input  wire              clk,
    input  wire              rst_n,
    input  wire              in_valid,
    input  wire [N*N*DW-1:0] A,
    input  wire [N*N*DW-1:0] B,
    output wire              out_valid,
    output reg  [N*N*CW-1:0] C
);
    reg [N*N*DW-1:0] A_r, B_r;
    always @(posedge clk) begin
        A_r <= A;
        B_r <= B;
    end

    wire [N*N*CW-1:0] C_w;
    genvar i, j, k;
    generate
        for (i = 0; i < N; i = i + 1) begin : g_row
            for (j = 0; j < N; j = j + 1) begin : g_col
                wire [N*DW-1:0] bcol;                  // column j of B
                for (k = 0; k < N; k = k + 1) begin : g_k
                    assign bcol[k*DW +: DW] = B_r[(k*N + j)*DW +: DW];
                end
                mm_dot #(.N(N), .DW(DW), .CW(CW), .FUSED(FUSED)) u_dot (
                    .a(A_r[i*N*DW +: N*DW]),           // row i of A
                    .b(bcol),
                    .y(C_w[(i*N + j)*CW +: CW]));
            end
        end
    endgenerate

    always @(posedge clk) C <= C_w;

    reg v1, v2;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin v1 <= 1'b0; v2 <= 1'b0; end
        else        begin v1 <= in_valid; v2 <= v1; end
    end
    assign out_valid = v2;
endmodule
