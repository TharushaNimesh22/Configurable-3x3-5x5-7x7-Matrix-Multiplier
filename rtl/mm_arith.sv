// FUSED (the critical-path option):
//   FUSED = 0 : "separate"  - every multiplier finishes with its own
//               carry-propagate adder (CPA), then the products are added by
//               a tree of CPAs.        Critical path = mult + log2(N) CPAs
//   FUSED = 1 : "fused"     - the Booth rows of ALL products go into ONE big
//               Wallace tree and only ONE CPA is used at the very end.
//               Critical path = Booth + one Wallace tree + ONE CPA
// Unsigned operands.

//   mm_csa          carry-save adder (3:2 compressor)
module mm_csa #(parameter W = 16)(
    input  wire [W-1:0] x, y, z,
    output wire [W-1:0] s, c
);
    assign s = x ^ y ^ z;
    assign c = ((x & y) | (x & z) | (y & z)) << 1;
endmodule

//   mm_booth_ppgen      radix-4 Booth partial-product generator (output width PW)
// WIDTH/2+2 rows of PW bits; their sum = a*b (mod 2^PW). PW >= 2*WIDTH.
// A wider PW lets several products share one tree without overflow.
module mm_booth_ppgen #(
    parameter WIDTH = 8,
    parameter PW    = 2*WIDTH
)(
    input  wire [WIDTH-1:0]               a, b,
    output wire [(WIDTH/2+2)*PW-1:0]      rows
);
    localparam ND = WIDTH/2 + 1;
    localparam M  = 2*ND;

    wire [M:0]    bx = {{(M-WIDTH){1'b0}}, b, 1'b0};
    wire [PW-1:0] a1 = {{(PW-WIDTH){1'b0}}, a};
    wire [PW-1:0] a2 = a1 << 1;

    wire [PW-1:0] corr [0:ND];
    assign corr[0] = {PW{1'b0}};

    genvar i;
    generate
        for (i = 0; i < ND; i = i + 1) begin : g_digit
            wire [2:0]    t   = bx[2*i+2 : 2*i];
            wire          one = t[1] ^ t[0];
            wire          two = (t[2] ^ t[1]) & ~(t[1] ^ t[0]);
            wire          neg = t[2];
            wire [PW-1:0] mag = one ? a1 : (two ? a2 : {PW{1'b0}});
            assign rows[i*PW +: PW] = (mag ^ {PW{neg}}) << (2*i);
            assign corr[i+1] = corr[i] | ({{(PW-1){1'b0}}, neg} << (2*i));
        end
    endgenerate
    assign rows[ND*PW +: PW] = corr[ND];
endmodule

//   mm_wallace_tree     Wallace tree: N rows -> 2 rows using 3:2 compressors
module mm_wallace_tree #(
    parameter N   = 4,
    parameter WID = 16
)(
    input  wire [N*WID-1:0] rows,
    output wire [WID-1:0]   s, c
);
    generate
        if (N == 1) begin : g_one
            assign s = rows[WID-1:0];
            assign c = {WID{1'b0}};
        end else if (N == 2) begin : g_two
            assign s = rows[WID-1:0];
            assign c = rows[2*WID-1:WID];
        end else begin : g_level
            localparam G  = N / 3;
            localparam R  = N % 3;
            localparam NN = 2*G + R;
            wire [NN*WID-1:0] nxt;
            genvar g;
            for (g = 0; g < G; g = g + 1) begin : g_csa
                mm_csa #(.W(WID)) u_csa (
                    .x(rows[(3*g  )*WID +: WID]),
                    .y(rows[(3*g+1)*WID +: WID]),
                    .z(rows[(3*g+2)*WID +: WID]),
                    .s(nxt [(2*g  )*WID +: WID]),
                    .c(nxt [(2*g+1)*WID +: WID]));
            end
            if (R == 1) begin : g_p1
                assign nxt[(2*G)*WID +: WID]   = rows[(3*G)*WID +: WID];
            end else if (R == 2) begin : g_p2
                assign nxt[(2*G)*WID +: 2*WID] = rows[(3*G)*WID +: 2*WID];
            end
            mm_wallace_tree #(.N(NN), .WID(WID)) u_next (.rows(nxt), .s(s), .c(c));
        end
    endgenerate
endmodule

//   mm_mult         scalar multiplier  = Booth + Wallace + one adder
module mm_mult #(parameter DW = 8)(
    input  wire [DW-1:0]   a, b,
    output wire [2*DW-1:0] p
);
    localparam NR = DW/2 + 2;
    wire [NR*2*DW-1:0] rows;
    wire [2*DW-1:0]    s, c;
    mm_booth_ppgen  #(.WIDTH(DW), .PW(2*DW))   u_pp (.a(a), .b(b), .rows(rows));
    mm_wallace_tree #(.N(NR),     .WID(2*DW))  u_wt (.rows(rows), .s(s), .c(c));
    assign p = s + c;                                  // CPA
endmodule

//   mm_add_tree     binary tree of ordinary adders
// Adds N numbers with a balanced binary tree of CPAs: depth = ceil(log2 N)
module mm_add_tree #(
    parameter N = 4,
    parameter W = 16
)(
    input  wire [N*W-1:0] x,
    output wire [W-1:0]   y
);
    generate
        if (N == 1) begin : g_one
            assign y = x[W-1:0];
        end else begin : g_split
            localparam NL = N / 2;
            localparam NH = N - NL;
            wire [W-1:0] yl, yh;
            mm_add_tree #(.N(NL), .W(W)) u_l (.x(x[0      +: NL*W]), .y(yl));
            mm_add_tree #(.N(NH), .W(W)) u_h (.x(x[NL*W   +: NH*W]), .y(yh));
            assign y = yl + yh;                         // CPA
        end
    endgenerate
endmodule

//   mm_dot          dot product of two N-element vectors  (FUSED option)
// y = a[0]*b[0] + a[1]*b[1] + ... + a[N-1]*b[N-1]
// element k of a vector is at [k*DW +: DW]
module mm_dot #(
    parameter N     = 3,
    parameter DW    = 8,
    parameter CW    = 2*DW + 2,
    parameter FUSED = 1
)(
    input  wire [N*DW-1:0] a, b,
    output wire [CW-1:0]   y
);
    localparam NR = DW/2 + 2;          // Booth rows per product
    genvar k;
    generate
        if (FUSED) begin : g_fused
            // all N*NR Booth rows -> one Wallace tree -> one CPA
            wire [N*NR*CW-1:0] rows;
            for (k = 0; k < N; k = k + 1) begin : g_pp
                mm_booth_ppgen #(.WIDTH(DW), .PW(CW)) u_pp (
                    .a(a[k*DW +: DW]), .b(b[k*DW +: DW]),
                    .rows(rows[k*NR*CW +: NR*CW]));
            end
            wire [CW-1:0] s, c;
            mm_wallace_tree #(.N(N*NR), .WID(CW)) u_wt (.rows(rows), .s(s), .c(c));
            assign y = s + c;                           // the only CPA
        end else begin : g_sep
            // N complete multipliers -> binary tree of CPAs
            wire [N*CW-1:0] prods;
            for (k = 0; k < N; k = k + 1) begin : g_m
                wire [2*DW-1:0] p;
                mm_mult #(.DW(DW)) u_m (.a(a[k*DW +: DW]), .b(b[k*DW +: DW]), .p(p));
                assign prods[k*CW +: CW] = {{(CW-2*DW){1'b0}}, p};
            end
            mm_add_tree #(.N(N), .W(CW)) u_at (.x(prods), .y(y));
        end
    endgenerate
endmodule

//   mm_mac          multiplier-accumulator (FUSED option)
// y = acc + a*b
module mm_mac #(
    parameter DW    = 8,
    parameter CW    = 2*DW + 2,
    parameter FUSED = 1
)(
    input  wire [CW-1:0] acc,
    input  wire [DW-1:0] a, b,
    output wire [CW-1:0] y
);
    localparam NR = DW/2 + 2;
    generate
        if (FUSED) begin : g_fused
            // Booth rows + accumulator row -> Wallace tree -> one CPA
            wire [NR*CW-1:0] pp;
            mm_booth_ppgen #(.WIDTH(DW), .PW(CW)) u_pp (.a(a), .b(b), .rows(pp));
            wire [CW-1:0] s, c;
            mm_wallace_tree #(.N(NR+1), .WID(CW)) u_wt (
                .rows({acc, pp}), .s(s), .c(c));
            assign y = s + c;
        end else begin : g_sep
            wire [2*DW-1:0] p;
            mm_mult #(.DW(DW)) u_m (.a(a), .b(b), .p(p));      // CPA #1
            assign y = acc + {{(CW-2*DW){1'b0}}, p};           // CPA #2
        end
    endgenerate
endmodule
