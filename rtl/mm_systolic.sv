// one PE
module mm_pe #(
    parameter DW    = 8,
    parameter CW    = 2*DW + 2,
    parameter FUSED = 1
)(
    input  wire          clk,
    input  wire          clr,        // clear everything (new matrix)
    input  wire          en,         // compute this cycle
    input  wire [DW-1:0] a_in,       // from the left
    input  wire [DW-1:0] b_in,       // from the top
    output reg  [DW-1:0] a_out,      // to the right
    output reg  [DW-1:0] b_out,      // to the bottom
    output reg  [CW-1:0] acc         // C[i][j]
);
    wire [CW-1:0] acc_nx;
    mm_mac #(.DW(DW), .CW(CW), .FUSED(FUSED)) u_mac (
        .acc(acc), .a(a_in), .b(b_in), .y(acc_nx));

    always @(posedge clk) begin
        if (clr) begin
            a_out <= 0; b_out <= 0; acc <= 0;
        end else if (en) begin
            a_out <= a_in; b_out <= b_in; acc <= acc_nx;
        end
    end
endmodule

// the array
module mm_systolic #(
    parameter N     = 3,
    parameter DW    = 8,
    parameter CW    = 2*DW + 2,
    parameter FUSED = 1
)(
    input  wire              clk,
    input  wire              rst_n,
    input  wire              start,      // accepted when !busy
    input  wire [N*N*DW-1:0] A,
    input  wire [N*N*DW-1:0] B,
    output reg               busy,
    output reg               done,       // 1-cycle pulse, C valid while done=1
    output wire [N*N*CW-1:0] C
);
    localparam LAST = 3*N - 2;           // last compute cycle (feeders add 1)
    localparam TW   = $clog2(3*N);

    reg [N*N*DW-1:0] A_r, B_r;
    reg [TW-1:0]     t;
    wire             clr = start & ~busy;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            busy <= 1'b0; done <= 1'b0; t <= 0;
        end else begin
            done <= 1'b0;
            if (clr) begin
                busy <= 1'b1; t <= 0;
            end else if (busy) begin
                t <= t + 1'b1;
                if (t == LAST) begin busy <= 1'b0; done <= 1'b1; end
            end
        end
    end
    always @(posedge clk) if (clr) begin A_r <= A; B_r <= B; end

    // horizontal wires ah[i][0..N], vertical wires bv[0..N][j]
    wire [DW-1:0] ah [0:N*(N+1)-1];
    wire [DW-1:0] bv [0:(N+1)*N-1];

    genvar i, j, k;
    generate
        // skewed feeders: at time t, row i gets A[i][t-i], col j gets B[t-j][j]
        for (i = 0; i < N; i = i + 1) begin : g_fa
            wire [DW-1:0] sel [0:N];
            assign sel[0] = {DW{1'b0}};
            for (k = 0; k < N; k = k + 1) begin : g_k
                assign sel[k+1] = sel[k] |
                    ((t == i + k) ? A_r[(i*N + k)*DW +: DW] : {DW{1'b0}});
            end
            reg [DW-1:0] f_r;                       // feeder register
            always @(posedge clk)
                if (clr) f_r <= {DW{1'b0}}; else if (busy) f_r <= sel[N];
            assign ah[i*(N+1)] = f_r;
        end
        for (j = 0; j < N; j = j + 1) begin : g_fb
            wire [DW-1:0] sel [0:N];
            assign sel[0] = {DW{1'b0}};
            for (k = 0; k < N; k = k + 1) begin : g_k
                assign sel[k+1] = sel[k] |
                    ((t == j + k) ? B_r[(k*N + j)*DW +: DW] : {DW{1'b0}});
            end
            reg [DW-1:0] f_r;
            always @(posedge clk)
                if (clr) f_r <= {DW{1'b0}}; else if (busy) f_r <= sel[N];
            assign bv[j] = f_r;
        end

        // the PE grid
        for (i = 0; i < N; i = i + 1) begin : g_r
            for (j = 0; j < N; j = j + 1) begin : g_c
                mm_pe #(.DW(DW), .CW(CW), .FUSED(FUSED)) u_pe (
                    .clk(clk), .clr(clr), .en(busy),
                    .a_in (ah[i*(N+1) + j]),     .b_in (bv[i*N + j]),
                    .a_out(ah[i*(N+1) + j + 1]), .b_out(bv[(i+1)*N + j]),
                    .acc  (C[(i*N + j)*CW +: CW]));
            end
        end
    endgenerate
endmodule
