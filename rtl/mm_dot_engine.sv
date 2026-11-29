module mm_dot_engine #(
    parameter N     = 3,
    parameter DW    = 8,
    parameter CW    = 2*DW + 2,
    parameter FUSED = 1
)(
    input  wire              clk,
    input  wire              rst_n,
    input  wire              start,
    input  wire [N*N*DW-1:0] A,
    input  wire [N*N*DW-1:0] B,
    output reg               busy,
    output reg               done,
    output reg  [N*N*CW-1:0] C
);
    localparam IW = $clog2(N);
    localparam EW = $clog2(N*N);

    reg [N*N*DW-1:0] A_r, B_r;
    reg [IW-1:0]     ii, jj;             // which element is being issued
    reg              issuing;

    // stage 1: operand selection (one-hot muxes, constant indices)
    wire [N*DW-1:0] arow_sel, bcol_sel;
    genvar r, k, e;
    generate
        wire [N*DW-1:0] ra [0:N];
        assign ra[0] = {(N*DW){1'b0}};
        for (r = 0; r < N; r = r + 1) begin : g_ra
            assign ra[r+1] = ra[r] | ((ii == r) ? A_r[r*N*DW +: N*DW] : {(N*DW){1'b0}});
        end
        assign arow_sel = ra[N];

        for (k = 0; k < N; k = k + 1) begin : g_cb
            wire [DW-1:0] cb [0:N];
            assign cb[0] = {DW{1'b0}};
            for (r = 0; r < N; r = r + 1) begin : g_c
                assign cb[r+1] = cb[r] | ((jj == r) ? B_r[(k*N + r)*DW +: DW] : {DW{1'b0}});
            end
            assign bcol_sel[k*DW +: DW] = cb[N];
        end
    endgenerate

    reg [N*DW-1:0] arow_r, bcol_r;
    reg [EW-1:0]   idx, idx1;
    reg            v1, last1;

    // stage 2: the dot-product unit
    wire [CW-1:0] dot_y;
    mm_dot #(.N(N), .DW(DW), .CW(CW), .FUSED(FUSED)) u_dot (
        .a(arow_r), .b(bcol_r), .y(dot_y));

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            busy <= 1'b0; done <= 1'b0; issuing <= 1'b0; v1 <= 1'b0;
            ii <= 0; jj <= 0; idx <= 0; idx1 <= 0; last1 <= 1'b0;
        end else begin
            done <= 1'b0;
            if (start && !busy) begin
                A_r <= A;  B_r <= B;
                ii <= 0;  jj <= 0;  idx <= 0;
                issuing <= 1'b1;  busy <= 1'b1;  v1 <= 1'b0;
            end else begin
                // stage 1
                v1 <= issuing;
                if (issuing) begin
                    arow_r <= arow_sel;
                    bcol_r <= bcol_sel;
                    idx1   <= idx;
                    last1  <= (ii == N-1) && (jj == N-1);
                    idx    <= idx + 1'b1;
                    if (jj == N-1) begin
                        jj <= 0;
                        if (ii == N-1) issuing <= 1'b0;
                        else           ii <= ii + 1'b1;
                    end else
                        jj <= jj + 1'b1;
                end
                // stage 2
                if (v1 && last1) begin busy <= 1'b0; done <= 1'b1; end
            end
        end
    end

    // C write: each element has its own enable (no runtime index arithmetic)
    generate
        for (e = 0; e < N*N; e = e + 1) begin : g_w
            always @(posedge clk)
                if (v1 && idx1 == e) C[e*CW +: CW] <= dot_y;
        end
    endgenerate
endmodule
