## Configurable Matrix Multiplier (N = 3 / 5 / 7)

C = A × B, unsigned, with DW = 8-bit elements. Output elements are CW = 2·DW + ⌈log₂N⌉ bits wide, so they never overflow: 18 bits for N = 3, 19 bits for N = 5 and 7. No `*` operator is used anywhere in the synthesizable design. Every multiplication is built from a radix-4 Booth partial-product generator and a Wallace tree.

**Test setup.**

- Cyclone IV E EP4CE22F17C6 (DE0-Nano), Quartus Prime Lite 22.1.
- 5 ns timing target, Slow 1200mV 85C model.
- `AUTO_SHIFT_REGISTER_RECOGNITION OFF`.
- A, B and C as virtual pins: 306 / 875 / 1,715 for N = 3 / 5 / 7.
- FUSED = 1: each dot product or multiply-accumulate uses one Wallace tree and a single final adder.

**Metrics.**

- **Latency (ns)** = cycles × clock period at Fmax.
- **Throughput** in matrix products per µs: Fmax for A1, which accepts a new pair of matrices every cycle; Fmax ÷ cycles per product for A2 and A3.
- **Compute rate** in GMAC/s = throughput × N³ multiply-accumulates per matrix product.

| ARCH | Architecture | Multipliers | Latency (cycles) | Critical path |
|---|---|---|---|---|
| 0 | A1 Fully parallel | N³ | 2 | one N-element dot product |
| 1 | A2 Output-stationary systolic array | N² | 3N | one multiply-accumulate |
| 2 | A3 Dot-product engine | N | N² + 2 | one N-element dot product |

### A1: Fully parallel matrix multiplier (ARCH = 0)

Every output element C[i][j] has its own dot-product unit, which multiplies row i of A by column j of B. All N² units work at the same time.

- **Pipeline:** input registers (A_r, B_r) → N² dot products → output register C. Latency is 2 cycles, and a new pair of matrices is accepted every cycle.
- **Dot-product unit (FUSED):** N radix-4 Booth partial-product generators (DW/2 + 2 = 6 rows each), then one Wallace tree of N·6 rows, then **one** final carry-propagate adder.
- **Cost:** N³ multipliers' worth of partial products (27 / 125 / 343).

#### N = 3 (3 × 3)

##### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 5,412 | 22,320 | 24 % |
| Total registers | 308 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 306 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `mm_top` | 5,412 (0) | 308 (0) |
| └ `mm_parallel:g_par.u_core` | 5,412 (307) | 308 (308) |
| &nbsp;&nbsp;&nbsp;└ `mm_dot` × 9 (`g_row[i].g_col[j].u_dot`) | 571 – 592 each (≈ 581 average) | 0 |

**Register count check.** A_r (9 × 8 = 72) + B_r (72) + C (9 × 18 = 162) + 2 valid bits (`v1`, `v2`) = **308**.

The 307 logic cells counted in `mm_parallel` itself are almost exactly the 306 data registers: these registers sit in logic elements of their own. The nine dot-product units use about 581 LEs each: about 194 per 8 × 8 product, including its share of the Wallace tree and the final adder.

##### Timing

| Metric | Value |
|---|---|
| **Fmax** | **122.06 MHz** |
| Restricted Fmax | 122.06 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 8.193 ns |
| Setup slack at the 5 ns target | −3.193 ns (target not met) |
| Latency | **2 cycles** |
| **Latency (ns)** | **2 × 8.193 = 16.4 ns** |
| **Throughput** | **122.06 matrix products/µs** (one 3 × 3 product every cycle) |
| **Compute rate** | **3.30 GMAC/s** (27 MACs per product × 122.06 M products/s) |

##### Critical path

| Item | Value |
|---|---|
| From | `mm_parallel:g_par.u_core\|B_r[37]` (bit 5 of B element 4 = **B(1,1)**) |
| To | `mm_parallel:g_par.u_core\|C[34]` (bit 16 of C element 1 = **C(0,1)**) |
| Data delay | 8.436 ns |
| Clock skew | +0.248 ns |
| Number of logic levels | **8** |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 15 | 3.292 ns | 39 % |
| IC (routing) | 14 | 4.945 ns | **59 %** |
| uTco (register clock-to-output) | 1 | 0.199 ns | 2 % |

The 10 slowest paths all start at `B_r[35]` or `B_r[37]` (B(1,1)) and end in `C[32]`–`C[35]`, the top bits of C(0,1). Their data delays are 8.258–8.436 ns.

**Interpretation.** The path is one complete dot product, C(0,1) = A(0,0)·B(0,1) + A(0,1)·B(1,1) + A(0,2)·B(2,1). It runs from the input register B_r through:

1. Booth digit selection;
2. the Wallace tree: 18 rows reduced to 2 by 3:2 compressors, about 6 levels;
3. the single 18-bit final adder, ending at the top bits of the C register.

Fusing all three products into one tree keeps the path to **8 logic levels**. In a non-fused design, each product would need its own final adder, followed by a tree of further adders.

Unlike the dividers, where the carry chain dominated, **routing is 59 % of the delay**. A Wallace tree is a wide web of small 3-input logic cells, with many long connections between compressor levels and few fast carry-chain links.

##### Functional simulation

| Item | Value |
|---|---|
| Test type | 5 directed cases (all zeros, all maximum values, identity × B, A × identity, maximum × identity) + 300 random matrix pairs; `in_valid` dropped at random about 25 % of the time to test the handshake |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 2 cycles |
| Simulated time | 4,135 ns |

ModelSim transcript:

```
# N=3 DW=8 ARCH=0 FUSED=1 : 305 tests, 0 errors, latency=2 cycles -> PASS
```

#### N = 5 (5 × 5)

**Does not fit the EP4CE22.** Analysis & Synthesis completed, but the Fitter stopped before placement:

```
Error (170011): Design contains 26625 blocks of type combinational node.  However, the device contains only 22320 blocks.
Error (171000): Can't fit design in device
```

##### Resources (Fitter Summary, before placement)

| Resource | Required | Available | Utilization |
|---|---|---|---|
| Total logic elements | **26,152** | 22,320 | **117 %** |
| Combinational nodes | 26,625 | 22,320 | 119 % |
| Total registers | 877 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 875 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |

**Register count check.** A_r (25 × 8 = 200) + B_r (200) + C (25 × 19 = 475) + 2 valid bits = **877**.

**Logic scaling.** There are 25 dot-product units of 5 products each, so 125 8 × 8 multipliers' worth of partial products. That is about 1,011 LEs per dot-product unit, or about 202 per product (194 at N = 3). Logic grew 4.8× from N = 3 (5,412 → 26,152), slightly more than the 4.6× (125 / 27) given by the N³ multiplier count. The extra comes from the wider 19-bit output elements and the larger Wallace trees.

##### Timing (not available; estimated)

No timing analysis was possible, since the design was not placed. Estimate from the N = 3 result:

| Metric | Estimate | Basis |
|---|---|---|
| Wallace-tree depth | 8 levels of 3:2 compressors (30 rows → 2) | 6 levels at N = 3 (18 rows) |
| Clock period | ≈ 9.5 ns (≈ 105 MHz) | 8.193 ns at N = 3 + 2 compressor levels + 1 adder bit |
| Latency | 2 cycles ≈ 19 ns | – |
| Throughput | ≈ 105 matrix products/µs | one product per cycle |
| Compute rate | ≈ 13 GMAC/s | 125 MACs per product |

##### Functional simulation

| Item | Value |
|---|---|
| Test type | 5 directed cases + 300 random matrix pairs, with `in_valid` dropped at random |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 2 cycles |
| Simulated time | 4,095 ns |

ModelSim transcript:

```
# N=5 DW=8 ARCH=0 FUSED=1 : 305 tests, 0 errors, latency=2 cycles -> PASS
```

**Interpretation.** The fully parallel design is limited by **area, not timing**. The tree's logarithmic depth keeps the critical path almost unchanged (estimated 8.2 → 9.5 ns). But N³ multipliers' worth of logic outgrows the Cyclone IV E's 22,320 LEs between N = 3 and N = 5. On this device it is feasible only for N ≤ 4: N = 4 needs 64 products, about 13,000 LEs.

#### N = 7 (7 × 7)

**Does not fit the EP4CE22.** Analysis & Synthesis completed (41 s for the whole flow), but the Fitter stopped before placement:

```
Error (170011): Design contains 72406 blocks of type combinational node.  However, the device contains only 22320 blocks.
Error (171000): Can't fit design in device
```

##### Resources (Fitter Summary, before placement)

| Resource | Required | Available | Utilization |
|---|---|---|---|
| Total logic elements | **71,477** | 22,320 | **320 %** |
| Combinational nodes | 72,406 | 22,320 | 324 % |
| Total registers | 1,717 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 1,715 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |

**Register count check.** A_r (49 × 8 = 392) + B_r (392) + C (49 × 19 = 931) + 2 valid bits = **1,717**.

**Logic scaling.** There are 49 dot-product units of 7 products each, so 343 8 × 8 multipliers' worth of partial products. That is about 1,424 LEs per dot-product unit, or about 203 per product. Logic grew 2.73× from N = 5 (26,152 → 71,477), almost exactly the 2.74× (343 / 125) given by the N³ multiplier count.

##### Timing (not available; estimated)

| Metric | Estimate | Basis |
|---|---|---|
| Wallace-tree depth | 8 levels of 3:2 compressors (42 rows → 2) | the same depth as at N = 5 (30 rows) |
| Clock period | ≈ 9.5–10 ns (≈ 100–105 MHz) | the same tree depth and output width as at N = 5; slightly longer routing |
| Latency | 2 cycles ≈ 19–20 ns | – |
| Throughput | ≈ 100–105 matrix products/µs | one product per cycle |
| Compute rate | ≈ 35 GMAC/s | 343 MACs per product |

##### Functional simulation

| Item | Value |
|---|---|
| Test type | 5 directed cases + 300 random matrix pairs, with `in_valid` dropped at random |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 2 cycles |
| Simulated time | 4,265 ns |

ModelSim transcript:

```
# N=7 DW=8 ARCH=0 FUSED=1 : 305 tests, 0 errors, latency=2 cycles -> PASS
```

### Summary: A1 Fully parallel

| N | Logic elements | Registers | Memory bits | Emb. mult. | Fmax (MHz) | Latency (cycles) | Latency (ns) | Throughput (products/µs) | Compute rate (GMAC/s) | Critical path | Simulation |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 3 | 5,412 (24 %) | 308 | 0 | 0 | 122.06 | 2 | 16.4 | 122.06 | 3.30 | `B_r[37]` → `C[34]` (Booth → 6-level Wallace tree → final adder) | PASS (305 / 305) |
| 5 | does not fit (26,152, 117 %) | 877 | 0 | 0 | est. ≈ 105 | 2 | est. ≈ 19 | est. ≈ 105 | est. ≈ 13 | not placed (est. Booth → 8-level Wallace tree → final adder) | PASS (305 / 305) |
| 7 | does not fit (71,477, 320 %) | 1,717 | 0 | 0 | est. ≈ 100–105 | 2 | est. ≈ 19–20 | est. ≈ 100–105 | est. ≈ 35 | not placed (est. Booth → 8-level Wallace tree → final adder) | PASS (305 / 305) |

**Observations**

1. **Lowest possible latency.** Two cycles at every N (input register → output register). At N = 3, the measured 16.4 ns is the lowest latency of any architecture.
2. **The critical path barely grows with N.** All N products of a dot product share one Wallace tree with a single final adder, and the tree's depth grows only with log(N·6 rows): 6 compressor levels at N = 3, 8 at both N = 5 and N = 7. The measured 8.193 ns path at N = 3 had only 8 logic levels, with routing 59 % of the delay.
3. **Logic grows with N³, and that is the limit.** It takes about 200 LEs per 8 × 8 product, for 27 / 125 / 343 products: 5,412 → 26,152 → 71,477 LEs (×4.8, then ×2.73, matching the multiplier counts). On the EP4CE22 only N = 3 fits; N = 4 (64 products, ≈ 13,000 LEs) would be the largest that could.
4. **Highest throughput per cycle.** A complete N × N product every clock cycle, N³ MACs per cycle. If it fitted, N = 7 would deliver about 35 GMAC/s.
5. **Registers are a small share.** Only the input and output matrices are registered (308 / 877 / 1,717 bits = the virtual pin count + 2). The design is almost entirely combinational logic: 94 % of the LEs at N = 3 are in the dot-product units.

---

### A2: Output-stationary systolic array (ARCH = 1)

An N × N grid of processing elements (PEs). PE(i,j) owns C[i][j] and keeps it in its accumulator ("output-stationary").

- **Data flow:** rows of A enter from the left and move one PE to the right per cycle. Columns of B enter from the top and move down. Row i is delayed by i cycles and column j by j cycles (the "skew"), so A[i][k] meets B[k][j] in PE(i,j) at time i + j + k.
- **Each PE, every cycle:** `acc ← acc + a·b`, then passes `a` to the right and `b` down.
- **Wiring:** every connection is between neighbouring PEs, so wires are short and the critical path is **one multiply-accumulate (MAC)**, whatever N is.
- **MAC (FUSED):** 6 Booth rows plus the accumulator row go into one Wallace tree (7 rows), then one final adder.
- **Feeders:** registered, so no input multiplexer sits in front of the edge PEs' MACs.
- **Cost:** N² MAC units (9 / 25 / 49). **Latency:** 3N cycles. A new pair of matrices is accepted every 3N cycles.

#### N = 3 (3 × 3)

##### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 2,114 | 22,320 | 9 % |
| Total registers | 456 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 306 | – | – |
| Total memory bits | **0** | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `mm_top` | 2,114 (0) | 456 (0) |
| └ `mm_systolic:g_seq.g_sys.u_core` | 2,114 (204) | 456 (198) |
| &nbsp;&nbsp;&nbsp;├ `mm_pe` (0,0) / (0,1) / (1,0) / (1,1) | 220 / 216 / 222 / 223 | 34 each |
| &nbsp;&nbsp;&nbsp;├ `mm_pe` (0,2) / (1,2) (right-hand column) | 212 / 215 | 26 each |
| &nbsp;&nbsp;&nbsp;├ `mm_pe` (2,0) / (2,1) (bottom row) | 212 / 215 | 26 each |
| &nbsp;&nbsp;&nbsp;└ `mm_pe` (2,2) (corner) | 201 | 18 |

**Register count check.**

- **Control and input registers (198):** A_r (72) + B_r (72) + 6 feeder registers (6 × 8 = 48) + step counter `t` (4) + `busy` and `done` (2).
- **PE registers (258):** each PE has an 18-bit accumulator, plus 8-bit `a_out` and `b_out`. The PEs in the right-hand column have no neighbour to pass `a` to, and those in the bottom row have none to pass `b` to, so synthesis removed those unused registers:
  - 4 interior PEs × 34 = 136;
  - 4 edge PEs × 26 = 104;
  - 1 corner PE × 18 = 18.
- **Total:** 198 + 258 = **456**.

Each PE uses about 201–223 LEs, of which about 180 are its MAC. Memory bits are 0, so the `a`/`b` pass-through chains were not moved into RAM.

##### Timing

| Metric | Value |
|---|---|
| **Fmax** | **161.52 MHz** |
| Restricted Fmax | 161.52 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 6.191 ns |
| Setup slack at the 5 ns target | −1.191 ns (target not met) |
| Latency | **9 cycles** (3N) |
| **Latency (ns)** | **9 × 6.191 = 55.7 ns** |
| **Throughput** | **17.95 matrix products/µs** (one product every 9 cycles) |
| **Compute rate** | **0.48 GMAC/s** (27 MACs per product) |

##### Critical path

| Item | Value |
|---|---|
| From | `mm_pe:g_r[0].g_c[0].u_pe\|b_out[2]` (the `b` register PE(0,0) passes down) |
| To | `mm_pe:g_r[1].g_c[0].u_pe\|acc[17]` (top bit of PE(1,0)'s accumulator) |
| Data delay | 6.449 ns |
| Clock skew | +0.263 ns |
| Number of logic levels | **7** |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 18 | 2.750 ns | 43 % |
| IC (routing) | 17 | 3.500 ns | 54 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 3 % |

Nine of the 10 slowest paths run from PE(0,0)'s `b_out` to PE(1,0)'s `acc[15]`–`acc[17]`. The other (#4, 6.380 ns) starts at the row-1 feeder register `g_fa[1].f_r[4]`, the `a` input of the same PE(1,0).

**Interpretation.** The path is exactly one MAC, between neighbouring PEs:

1. the `b` value arrives from the PE above;
2. Booth recoding of `b` and partial-product selection;
3. a 7-row Wallace tree (6 Booth rows + the accumulator): 4 compressor levels;
4. the 18-bit final adder, ending at the top bit of the accumulator.

It starts at `b` rather than `a` because `b` is the Booth-recoded operand, and recoding adds a logic level before the partial-product multiplexers. The feeder multiplexers are not on the path, since the feeders are registered.

**Compared with A1 at N = 3.**

- **Clock period:** 24 % shorter (6.191 against 8.193 ns), with 7 logic levels against 8. The tree has 7 rows instead of 18.
- **Logic:** 61 % less (2,114 against 5,412 LEs), since it uses 9 MACs instead of 27 multipliers.
- **Latency:** 3.4× longer (55.7 against 16.4 ns), because the product takes 9 cycles instead of 2.
- **Throughput:** 6.8× lower (17.95 against 122.06 products/µs).

##### Functional simulation

| Item | Value |
|---|---|
| Test type | 5 directed cases + 300 random matrix pairs, with `in_valid` dropped at random |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 9 cycles |
| Simulated time | 27,515 ns (≈ 305 products × 9 cycles × 10 ns) |

ModelSim transcript:

```
# N=3 DW=8 ARCH=1 FUSED=1 : 305 tests, 0 errors, latency=9 cycles -> PASS
```

#### N = 5 (5 × 5)

##### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 6,033 | 22,320 | 27 % |
| Total registers | 1,281 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 875 | – | – |
| Total memory bits | **0** | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `mm_top` | 6,033 (0) | 1,281 (0) |
| └ `mm_systolic:g_seq.g_sys.u_core` | 6,033 (509) | 1,281 (486) |
| &nbsp;&nbsp;&nbsp;└ `mm_pe` × 25 | ≈ 221 each on average (5,524 in total) | 795 in total |

**Register count check.**

- **Control and input registers (486):** A_r (25 × 8 = 200) + B_r (200) + 10 feeder registers (80) + step counter `t` (4) + `busy` and `done` (2).
- **PE registers (795):** 25 accumulators × 19 bits (475), plus 20 `a_out` and 20 `b_out` registers of 8 bits (320). As at N = 3, the right-hand column and bottom row pass nothing on, so their pass-through registers were removed.
- **Total:** 486 + 795 = **1,281**.

The PEs average about 221 LEs, against about 212 at N = 3; the accumulator is one bit wider (19 against 18 bits).

##### Timing

| Metric | Value |
|---|---|
| **Fmax** | **155.26 MHz** |
| Restricted Fmax | 155.26 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 6.441 ns |
| Setup slack at the 5 ns target | −1.441 ns (target not met) |
| Latency | **15 cycles** (3N) |
| **Latency (ns)** | **15 × 6.441 = 96.6 ns** |
| **Throughput** | **10.35 matrix products/µs** (one product every 15 cycles) |
| **Compute rate** | **1.29 GMAC/s** (125 MACs per product) |

##### Critical path

| Item | Value |
|---|---|
| From | `mm_pe:g_r[0].g_c[4].u_pe\|b_out[3]` (the `b` register PE(0,4) passes down) |
| To | `mm_pe:g_r[1].g_c[4].u_pe\|acc[17]` (accumulator of PE(1,4)) |
| Data delay | 6.730 ns |
| Clock skew | +0.294 ns |
| Number of logic levels | **7** |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 16 | 2.512 ns | 37 % |
| IC (routing) | 15 | 4.019 ns | **60 %** |
| uTco (register clock-to-output) | 1 | 0.199 ns | 3 % |

The 10 slowest paths all run from a PE's `b_out` to the accumulator of the PE directly below it, ending at the top accumulator bits (`acc[17]`, `acc[18]`). Most are between PE(0,4) and PE(1,4); two (#5, #6) are between PE(2,1) and PE(3,1).

**Interpretation.** The same single MAC between neighbouring PEs as at N = 3: Booth recoding of the incoming `b` → 7-row Wallace tree → final adder (now 19 bits) → accumulator. The design has 2.8× as many PEs, yet the critical path still has **7 logic levels**.

**Compared with N = 3.**

- **Clock period:** grew only 4 % (6.191 → 6.441 ns). Logic delay actually fell (2.750 → 2.512 ns), and routing grew (3.500 → 4.019 ns). So the small slowdown comes from placement over a larger area and one more accumulator bit, not from deeper logic.
- **Logic:** grew 2.85× (2,114 → 6,033 LEs), following the PE count N² (9 → 25 = 2.78×).
- **Latency:** grew with 3N (9 → 15 cycles, 55.7 → 96.6 ns).

**Compared with A1 at N = 5.** A1 does not fit at N = 5 (26,152 LEs, 117 %), while A2 uses 27 % of the device. A1's estimated latency (≈ 19 ns) would have been about 5× lower.

##### Functional simulation

| Item | Value |
|---|---|
| Test type | 5 directed cases + 300 random matrix pairs, with `in_valid` dropped at random |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 15 cycles |
| Simulated time | 45,815 ns (≈ 305 products × 15 cycles × 10 ns) |

ModelSim transcript:

```
# N=5 DW=8 ARCH=1 FUSED=1 : 305 tests, 0 errors, latency=15 cycles -> PASS
```

#### N = 7 (7 × 7)

##### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 11,822 | 22,320 | 53 % |
| Total registers | 2,506 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 1,715 | – | – |
| Total memory bits | **0** | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `mm_top` | 11,822 (0) | 2,506 (0) |
| └ `mm_systolic:g_seq.g_sys.u_core` | 11,822 (926) | 2,506 (903) |
| &nbsp;&nbsp;&nbsp;└ `mm_pe` × 49 | ≈ 222 each on average (10,896 in total) | 1,603 in total |

**Register count check.**

- **Control and input registers (903):** A_r (49 × 8 = 392) + B_r (392) + 14 feeder registers (112) + step counter `t` (5) + `busy` and `done` (2).
- **PE registers (1,603):** 49 accumulators × 19 bits (931), plus 42 `a_out` and 42 `b_out` registers of 8 bits (672). The pass-through registers of the right-hand column and bottom row were removed, as at N = 3 and 5.
- **Total:** 903 + 1,603 = **2,506**.

##### Timing

| Metric | Value |
|---|---|
| **Fmax** | **156.03 MHz** |
| Restricted Fmax | 156.03 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 6.409 ns |
| Setup slack at the 5 ns target | −1.409 ns (target not met) |
| Latency | **21 cycles** (3N) |
| **Latency (ns)** | **21 × 6.409 = 134.6 ns** |
| **Throughput** | **7.43 matrix products/µs** (one product every 21 cycles) |
| **Compute rate** | **2.55 GMAC/s** (343 MACs per product) |

##### Critical path

| Item | Value |
|---|---|
| From | `mm_pe:g_r[0].g_c[2].u_pe\|b_out[1]` (the `b` register PE(0,2) passes down) |
| To | `mm_pe:g_r[1].g_c[2].u_pe\|acc[17]` (accumulator of PE(1,2)) |
| Data delay | 6.693 ns |
| Clock skew | +0.289 ns |
| Number of logic levels | **7** |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 16 | 2.997 ns | 45 % |
| IC (routing) | 15 | 3.497 ns | 52 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 3 % |

The 10 slowest paths have data delays of 6.562–6.693 ns and come in two kinds:

- From a PE's `b_out` to the accumulator of the PE directly below: PE(0,2) → PE(1,2), and PE(1,6) → PE(2,6).
- From a column feeder register (`g_fb[1].f_r[5]`, `g_fb[4].f_r[5]`) into the accumulator of a PE in the top row: PE(0,1) and PE(0,4).

Both kinds are the same single MAC with its `b` operand coming from a register next to it.

**Interpretation.** The critical path is still exactly one MAC with 7 logic levels, as at N = 3 and N = 5. The clock period does not depend on N:

| N | PEs | Clock period | Logic levels | Cell delay | Routing delay |
|---|---|---|---|---|---|
| 3 | 9 | 6.191 ns | 7 | 2.750 ns | 3.500 ns |
| 5 | 25 | 6.441 ns | 7 | 2.512 ns | 4.019 ns |
| 7 | 49 | 6.409 ns | 7 | 2.997 ns | 3.497 ns |

The differences of ±0.25 ns are placement variation: N = 7 is faster than N = 5 despite twice the PEs. The design grew 5.6× from N = 3 (2,114 → 11,822 LEs), and Fmax changed by only 3.4 %.

**Compared with A1 at N = 7.** A1 needs 71,477 LEs (320 %) and cannot be built. A2 uses 53 % of the device and runs at 156 MHz.

##### Functional simulation

| Item | Value |
|---|---|
| Test type | 5 directed cases + 300 random matrix pairs, with `in_valid` dropped at random |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 21 cycles |
| Simulated time | 64,115 ns (≈ 305 products × 21 cycles × 10 ns) |

ModelSim transcript:

```
# N=7 DW=8 ARCH=1 FUSED=1 : 305 tests, 0 errors, latency=21 cycles -> PASS
```

### Summary: A2 Systolic array

| N | Logic elements | Registers | Memory bits | Emb. mult. | Fmax (MHz) | Latency (cycles) | Latency (ns) | Throughput (products/µs) | Compute rate (GMAC/s) | Critical path | Simulation |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 3 | 2,114 (9 %) | 456 | 0 | 0 | 161.52 | 9 | 55.7 | 17.95 | 0.48 | PE(0,0) `b_out[2]` → PE(1,0) `acc[17]` (one MAC) | PASS (305 / 305) |
| 5 | 6,033 (27 %) | 1,281 | 0 | 0 | 155.26 | 15 | 96.6 | 10.35 | 1.29 | PE(0,4) `b_out[3]` → PE(1,4) `acc[17]` (one MAC) | PASS (305 / 305) |
| 7 | 11,822 (53 %) | 2,506 | 0 | 0 | 156.03 | 21 | 134.6 | 7.43 | 2.55 | PE(0,2) `b_out[1]` → PE(1,2) `acc[17]` (one MAC) | PASS (305 / 305) |

**Observations**

1. **The clock period does not depend on N.** The critical path is always one multiply-accumulate between neighbouring PEs: Booth recoding of `b`, then a 7-row Wallace tree, then the final adder, with 7 logic levels at every N. Fmax stays at 155–162 MHz while the array grows from 9 to 49 PEs. This is the defining property of a systolic array: only neighbours are connected, so no wire or logic path grows with the array.
2. **Logic grows with N².** 2,114 → 6,033 → 11,822 LEs (×2.85, then ×1.96), following the PE count (9 → 25 → 49: ×2.78, then ×1.96). Each PE is about 212–222 LEs, of which about 180 are its MAC.
3. **Latency grows linearly with N (3N cycles).** 55.7 → 96.6 → 134.6 ns. Each cycle is short, but the data has to travel across the array: N cycles of accumulation plus 2(N − 1) cycles of skew.
4. **It fits at every N.** At 53 % of the device for N = 7, it is the only architecture with a short clock (≈ 6.4 ns) at all three sizes.
5. **Registers are cheap here.** Synthesis removed the unused `a`/`b` pass-through registers at the array's edges (right-hand column and bottom row). The register count follows the formula exactly: N²·CW + 2·N(N − 1)·8 + 2·N²·8 + 2N·8 + control.
6. **Throughput:** one product every 3N cycles, so the compute rate rises with N (0.48 → 2.55 GMAC/s). The array is only partly busy during the skew cycles, though. Overlapping consecutive products (starting the next product while the previous one drains) would raise this, at the cost of a more complex controller.

---

### A3: Dot-product engine (ARCH = 2)

**One** dot-product unit, reused over time. It computes one output element per clock cycle, in row-major order: C[0][0], C[0][1], …, C[N−1][N−1], so N² cycles per matrix product.

- **Stage 1:** select row i of A and column j of B (one-hot multiplexers driven by the indices `ii` and `jj`), then register them (`arow_r`, `bcol_r`).
- **Stage 2:** the dot product of `arow_r` and `bcol_r`, written into C[i][j]. Each C element has its own write enable.
- **Dot-product unit (FUSED):** N Booth partial-product generators → one Wallace tree of N·6 rows → one final adder. It is the same unit A1 uses N² copies of.
- **Cost:** N multipliers' worth of partial products (3 / 5 / 7), plus registers to hold A, B and C. **Latency:** N² + 2 cycles. A new pair of matrices is accepted every N² + 2 cycles.

#### N = 3 (3 × 3)

##### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 967 | 22,320 | 4 % |
| Total registers | 371 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 306 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `mm_top` | 967 (0) | 371 (0) |
| └ `mm_dot_engine:g_seq.g_dot.u_core` | 967 (371) | 371 (371) |
| &nbsp;&nbsp;&nbsp;└ `mm_dot:u_dot` (the single dot-product unit) | 610 (16) | 0 |
| &nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;├ `mm_booth_ppgen` × 3 | 68 / 63 / 65 | 0 |
| &nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;└ `mm_wallace_tree` (18 rows → 2) | 398 | 0 |

**Register count check.** A_r (72) + B_r (72) + C (9 × 18 = 162) + `arow_r` (24) + `bcol_r` (24) + indices `ii`, `jj` (2 + 2) and `idx`, `idx1` (4 + 4) + 5 control bits (`issuing`, `busy`, `done`, `v1`, `last1`) = **371**.

The 371 logic cells counted in the engine itself are essentially its registers, plus the small selection and control logic packed with them. The datapath is the 610-LE dot-product unit: 196 LEs of Booth partial-product generators, 398 of Wallace tree, and about 16 of final adder. That is almost the same as one of A1's nine dot-product units (≈ 581 LEs).

##### Timing

| Metric | Value |
|---|---|
| **Fmax** | **117.10 MHz** |
| Restricted Fmax | 117.10 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 8.540 ns |
| Setup slack at the 5 ns target | −3.540 ns (target not met) |
| Latency | **11 cycles** (N² + 2) |
| **Latency (ns)** | **11 × 8.540 = 93.9 ns** |
| **Throughput** | **10.65 matrix products/µs** (one product every 11 cycles) |
| **Compute rate** | **0.29 GMAC/s** (27 MACs per product) |

##### Critical path

| Item | Value |
|---|---|
| From | `mm_dot_engine:g_seq.g_dot.u_core\|bcol_r[3]` (bit 3 of element 0 of the selected B column) |
| To | `mm_dot_engine:g_seq.g_dot.u_core\|C[88]` (bit 16 of **C(1,1)**) |
| Data delay | 8.776 ns |
| Clock skew | +0.241 ns |
| Number of logic levels | **10** |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 21 | 3.503 ns | 40 % |
| IC (routing) | 20 | 5.074 ns | **58 %** |
| uTco (register clock-to-output) | 1 | 0.199 ns | 2 % |

All 10 slowest paths start at `bcol_r[3]`. They end in the top bits of **many different C elements**: `C[16]` = C(0,0), `C[33]`/`C[34]` = C(0,1), `C[51]` = C(1,0), `C[70]` = C(1,1), `C[88]` = C(1,1), `C[125]` = C(2,0). Data delays are 8.664–8.776 ns.

**Interpretation.** The path is the same 3-element dot product as A1's critical path: the Booth-recoded B operand → 18-row Wallace tree → 18-bit final adder. But the result `dot_y` then has to reach **all nine C registers**, each with its own write enable (`v1 && idx1 == e`). That fan-out and the enable logic add 2 logic levels (10 against 8) and extra routing, so the period is 4 % longer than A1's (8.540 against 8.193 ns).

**Compared with the other architectures at N = 3.**

| | A1 Fully parallel | A2 Systolic | **A3 Dot engine** |
|---|---|---|---|
| Logic elements | 5,412 | 2,114 | **967** |
| Clock period | 8.193 ns | 6.191 ns | 8.540 ns |
| Latency | 16.4 ns | 55.7 ns | 93.9 ns |
| Throughput (products/µs) | 122.06 | 17.95 | 10.65 |

A3 is 5.6× smaller than A1 and 2.2× smaller than A2. It pays for this with 5.7× A1's latency and 1.7× A2's.

##### Functional simulation

| Item | Value |
|---|---|
| Test type | 5 directed cases + 300 random matrix pairs, with `in_valid` dropped at random |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 11 cycles |
| Simulated time | 33,615 ns (≈ 305 products × 11 cycles × 10 ns) |

ModelSim transcript:

```
# N=3 DW=8 ARCH=2 FUSED=1 : 305 tests, 0 errors, latency=11 cycles -> PASS
```

#### N = 5 (5 × 5)

##### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 2,061 | 22,320 | 9 % |
| Total registers | 976 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 875 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `mm_top` | 2,061 (0) | 976 (0) |
| └ `mm_dot_engine:g_seq.g_dot.u_core` | 2,061 (1,004) | 976 (976) |
| &nbsp;&nbsp;&nbsp;└ `mm_dot:u_dot` (the single dot-product unit) | 1,080 (16) | 0 |
| &nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;├ `mm_booth_ppgen` × 5 | 69 / 61 / 64 / 70 / 53 (317 in total) | 0 |
| &nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;└ `mm_wallace_tree` (30 rows → 2) | 747 | 0 |

**Register count check.** A_r (200) + B_r (200) + C (25 × 19 = 475) + `arow_r` (40) + `bcol_r` (40) + indices `ii`, `jj` (3 + 3) and `idx`, `idx1` (5 + 5) + 5 control bits = **976**.

**Logic scaling.** The dot-product unit grew 1.77× (610 → 1,080 LEs) for 5/3 = 1.67× as many products. The Wallace tree grew 1.88× (398 → 747), because it is also wider: 30 rows of 19 bits against 18 rows of 18 bits. The register part (1,004 LEs) grew with N², as the stored matrices do. It is now **half the design**.

##### Timing

| Metric | Value |
|---|---|
| **Fmax** | **95.28 MHz** |
| Restricted Fmax | 95.28 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 10.495 ns |
| Setup slack at the 5 ns target | −5.495 ns (target not met) |
| Latency | **27 cycles** (N² + 2) |
| **Latency (ns)** | **27 × 10.495 = 283.4 ns** |
| **Throughput** | **3.53 matrix products/µs** (one product every 27 cycles) |
| **Compute rate** | **0.44 GMAC/s** (125 MACs per product) |

##### Critical path

| Item | Value |
|---|---|
| From | `mm_dot_engine:g_seq.g_dot.u_core\|arow_r[36]` (bit 4 of element 4 of the selected A row) |
| To | `mm_dot_engine:g_seq.g_dot.u_core\|C[246]` (bit 18, the top bit, of **C(2,2)**) |
| Data delay | 10.750 ns |
| Clock skew | +0.260 ns |
| Number of logic levels | **10** |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 21 | 4.106 ns | 38 % |
| IC (routing) | 20 | 6.445 ns | **60 %** |
| uTco (register clock-to-output) | 1 | 0.199 ns | 2 % |

The 10 slowest paths start at `arow_r[36]`, `bcol_r[18]` or `bcol_r[10]`. They end at the top bits of **four different C elements**: `C[246]` = C(2,2), `C[284]` = C(2,4), `C[340]` = C(3,2) and `C[360]` = C(3,3). Their data delays are 10.715–10.752 ns, all within 0.04 ns of each other.

**Interpretation.** The same structure as at N = 3: one dot product (Booth → now a 30-row Wallace tree → 19-bit final adder), whose result fans out to the write-enabled C registers, now **25** of them. The A and B operands arrive at almost the same time: the slowest paths start at both `arow_r` and `bcol_r`.

**Compared with N = 3.** The period grew 23 % (8.540 → 10.495 ns) with the same 10 logic levels. 70 % of the increase is routing (5.074 → 6.445 ns), against 30 % logic (3.503 → 4.106 ns). The larger tree and the wider fan-out to 25 C registers spread the path over more of the chip. Latency grew 3.0× (93.9 → 283.4 ns): 2.5× more cycles (11 → 27), each 1.23× longer.

**Compared with A2 at N = 5.**

| | A2 Systolic | **A3 Dot engine** |
|---|---|---|
| Logic elements | 6,033 | **2,061** (2.9× smaller) |
| Latency | **96.6 ns** | 283.4 ns (2.9× longer) |
| Area × latency | 583 LE·µs | 584 LE·µs |

The two architectures trade area for latency in almost exactly equal proportion. (A1 does not fit at N = 5.)

##### Functional simulation

| Item | Value |
|---|---|
| Test type | 5 directed cases + 300 random matrix pairs, with `in_valid` dropped at random |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 27 cycles |
| Simulated time | 82,415 ns (≈ 305 products × 27 cycles × 10 ns) |

ModelSim transcript:

```
# N=5 DW=8 ARCH=2 FUSED=1 : 305 tests, 0 errors, latency=27 cycles -> PASS
```

#### N = 7 (7 × 7)

##### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 3,426 | 22,320 | 15 % |
| Total registers | 1,850 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 1,715 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `mm_top` | 3,426 (0) | 1,850 (0) |
| └ `mm_dot_engine:g_seq.g_dot.u_core` | 3,426 (1,917) | 1,850 (1,850) |
| &nbsp;&nbsp;&nbsp;└ `mm_dot:u_dot` (the single dot-product unit) | 1,525 (17) | 0 |
| &nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;├ `mm_booth_ppgen` × 7 | 59–69 each (453 in total) | 0 |
| &nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;└ `mm_wallace_tree` (42 rows → 2) | 1,055 | 0 |

**Register count check.** A_r (392) + B_r (392) + C (49 × 19 = 931) + `arow_r` (56) + `bcol_r` (56) + indices `ii`, `jj` (3 + 3) and `idx`, `idx1` (6 + 6) + 5 control bits = **1,850**.

**Logic scaling.**

- **Datapath (the dot-product unit):** grew 1.41× (1,080 → 1,525 LEs) for 7/5 = 1.4× as many products. It grows linearly with N.
- **Registers, selection and control:** grew 1.91× (1,004 → 1,917 LEs), following the N² stored matrix elements (25 → 49 = 1.96×).
- **Share:** at N = 7 the stored matrices and control are **56 % of the design**, more than the datapath.

##### Timing

| Metric | Value |
|---|---|
| **Fmax** | **93.94 MHz** |
| Restricted Fmax | 93.94 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 10.645 ns |
| Setup slack at the 5 ns target | −5.645 ns (target not met) |
| Latency | **51 cycles** (N² + 2) |
| **Latency (ns)** | **51 × 10.645 = 542.9 ns** |
| **Throughput** | **1.84 matrix products/µs** (one product every 51 cycles) |
| **Compute rate** | **0.63 GMAC/s** (343 MACs per product) |

##### Critical path

| Item | Value |
|---|---|
| From | `mm_dot_engine:g_seq.g_dot.u_core\|bcol_r[14]` (bit 6 of element 1 of the selected B column) |
| To | `mm_dot_engine:g_seq.g_dot.u_core\|C[797]` (bit 18, the top bit, of **C(5,6)**) |
| Data delay | 10.890 ns |
| Clock skew | +0.250 ns |
| Number of logic levels | **12** |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 21 | 4.439 ns | 41 % |
| IC (routing) | 20 | 6.252 ns | **57 %** |
| uTco (register clock-to-output) | 1 | 0.199 ns | 2 % |

The 10 slowest paths start at `bcol_r[14]` (and `bcol_r[10]`, `bcol_r[13]`). They end in **seven different C elements**: C(5,0), C(5,2), C(5,3), C(5,4), C(5,5), C(5,6) and C(1,4). Their data delays are 10.801–10.890 ns.

**Interpretation.** The same structure as at N = 3 and 5: one dot product (Booth → 42-row Wallace tree → 19-bit final adder), whose result fans out to the write-enabled C registers, now **49** of them.

**Compared with N = 5.** The period grew only 1.4 % (10.495 → 10.645 ns). The Wallace tree has the same 8 compressor levels for 42 rows as for 30. The wider fan-out added 2 logic levels (10 → 12), while routing fell slightly (6.445 → 6.252 ns). Latency grew 1.9× (283.4 → 542.9 ns), almost entirely from the cycle count (27 → 51).

**Compared with A2 at N = 7.**

| | A2 Systolic | **A3 Dot engine** |
|---|---|---|
| Logic elements | 11,822 | **3,426** (3.45× smaller) |
| Latency | **134.6 ns** | 542.9 ns (4.03× longer) |
| Area × latency | **1,591 LE·µs** | 1,860 LE·µs |

At N = 7, A3's latency penalty is now larger than its area saving. (A1 does not fit at N = 7.)

##### Functional simulation

| Item | Value |
|---|---|
| Test type | 5 directed cases + 300 random matrix pairs, with `in_valid` dropped at random |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 51 cycles |
| Simulated time | 155,615 ns (≈ 305 products × 51 cycles × 10 ns) |

ModelSim transcript:

```
# N=7 DW=8 ARCH=2 FUSED=1 : 305 tests, 0 errors, latency=51 cycles -> PASS
```

### Summary: A3 Dot-product engine

| N | Logic elements | Registers | Memory bits | Emb. mult. | Fmax (MHz) | Latency (cycles) | Latency (ns) | Throughput (products/µs) | Compute rate (GMAC/s) | Critical path | Simulation |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 3 | 967 (4 %) | 371 | 0 | 0 | 117.10 | 11 | 93.9 | 10.65 | 0.29 | `bcol_r[3]` → `C[88]` (dot product → fan-out to 9 C registers) | PASS (305 / 305) |
| 5 | 2,061 (9 %) | 976 | 0 | 0 | 95.28 | 27 | 283.4 | 3.53 | 0.44 | `arow_r[36]` → `C[246]` (dot product → fan-out to 25 C registers) | PASS (305 / 305) |
| 7 | 3,426 (15 %) | 1,850 | 0 | 0 | 93.94 | 51 | 542.9 | 1.84 | 0.63 | `bcol_r[14]` → `C[797]` (dot product → fan-out to 49 C registers) | PASS (305 / 305) |

**Observations**

1. **The smallest architecture at every N.** 967 → 2,061 → 3,426 LEs (4–15 % of the device). The datapath is a single dot-product unit that grows linearly with N (610 → 1,080 → 1,525 LEs). The rest is the stored A, B and C matrices, which grow with N² and are already 56 % of the design at N = 7.
2. **The clock period follows the depth of the Wallace tree.** 8.540 → 10.495 → 10.645 ns. The tree has 6 compressor levels at N = 3 and 8 at both N = 5 and N = 7, so the period jumps from 3 to 5, then stays flat. On top of that, the result fans out to all N² C registers. That costs about 0.35 ns over A1's otherwise identical path at N = 3, and adds 2 logic levels at N = 7 (12 against 10). Routing is 57–60 % of the path at every N.
3. **The longest latency, growing with N².** N² + 2 cycles: 93.9 → 283.4 → 542.9 ns, because only one output element is computed per cycle.
4. **The lowest compute rate.** N MACs per cycle: 0.29 → 0.44 → 0.63 GMAC/s, against N² for A2 and N³ for A1.
5. **Possible improvements** (not implemented):
   - Register the output of the Wallace tree (before the final adder), and shift results into C instead of using write-enabled registers. This would remove the fan-out from the critical path and bring the clock closer to A2's.
   - Store A, B and C in M9K RAM instead of logic elements, which would remove most of the N² register cost.


## Final comparison of matrix multiplier architectures

All results are for the Cyclone IV E EP4CE22F17C6 (DE0-Nano), Slow 1200mV 85C model, with a 5 ns timing target, DW = 8-bit unsigned elements, FUSED = 1, virtual pins, no embedded multipliers and no `*` operator.

**Metrics used**

- **Latency (ns)** = cycles × clock period at Fmax: the time from accepting A and B to C being valid.
- **Throughput** in matrix products per µs. For A1, Fmax, since it accepts a new pair of matrices every cycle. For A2 and A3, Fmax ÷ cycles per product: a new pair every 3N and every N² + 2 cycles. The simulated times confirm both.
- **Compute rate** in GMAC/s = throughput × N³ multiply-accumulates per product.
- **Area × latency** = LEs × latency, in LE·µs. Lower is better: a combined measure of cost and speed.
- **Throughput per LE** in matrix products/µs per 1,000 LEs, and **compute rate per LE** in GMAC/s per 1,000 LEs. Higher is better.

In each table, **bold** marks the best value in the column. "est." marks values extrapolated for configurations that do not fit the device.

### N = 3 (3 × 3)

| Architecture | LEs | Fmax (MHz) | Cycles | Latency (ns) | Throughput (products/µs) | Compute rate (GMAC/s) | Area × latency (LE·µs) | Throughput per kLE | GMAC/s per kLE |
|---|---|---|---|---|---|---|---|---|---|
| A1 Fully parallel | 5,412 (24 %) | 122.06 | 2 | **16.4** | **122.06** | **3.30** | **88.8** | **22.55** | **0.61** |
| A2 Systolic array | 2,114 (9 %) | **161.52** | 9 | 55.7 | 17.95 | 0.48 | 117.8 | 8.49 | 0.23 |
| A3 Dot-product engine | **967 (4 %)** | 117.10 | 11 | 93.9 | 10.65 | 0.29 | 90.8 | 11.01 | 0.30 |

### N = 5 (5 × 5)

| Architecture | LEs | Fmax (MHz) | Cycles | Latency (ns) | Throughput (products/µs) | Compute rate (GMAC/s) | Area × latency (LE·µs) | Throughput per kLE | GMAC/s per kLE |
|---|---|---|---|---|---|---|---|---|---|
| A1 Fully parallel | does not fit (26,152, 117 %) | est. ≈ 105 | 2 | est. ≈ 19 | est. ≈ 105 | est. ≈ 13 | est. ≈ 497 | est. ≈ 4.0 | est. ≈ 0.50 |
| A2 Systolic array | 6,033 (27 %) | **155.26** | 15 | **96.6** | **10.35** | **1.29** | **582.9** | **1.72** | **0.21** |
| A3 Dot-product engine | **2,061 (9 %)** | 95.28 | 27 | 283.4 | 3.53 | 0.44 | 584.0 | 1.71 | 0.21 |

The bold values compare only the designs that fit. A2 and A3 tie on area × latency and on the per-LE rates: A3 is 2.9× smaller and 2.9× slower.

### N = 7 (7 × 7)

| Architecture | LEs | Fmax (MHz) | Cycles | Latency (ns) | Throughput (products/µs) | Compute rate (GMAC/s) | Area × latency (LE·µs) | Throughput per kLE | GMAC/s per kLE |
|---|---|---|---|---|---|---|---|---|---|
| A1 Fully parallel | does not fit (71,477, 320 %) | est. ≈ 100–105 | 2 | est. ≈ 19–20 | est. ≈ 100–105 | est. ≈ 35 | est. ≈ 1,390 | est. ≈ 1.4 | est. ≈ 0.49 |
| A2 Systolic array | 11,822 (53 %) | **156.03** | 21 | **134.6** | **7.43** | **2.55** | **1,591** | **0.63** | **0.22** |
| A3 Dot-product engine | **3,426 (15 %)** | 93.94 | 51 | 542.9 | 1.84 | 0.63 | 1,860 | 0.54 | 0.18 |

### Latency across N (ns)

| Architecture | N = 3 | N = 5 | N = 7 | Cycles | Growth |
|---|---|---|---|---|---|
| A1 Fully parallel | **16.4** | does not fit (est. ≈ 19) | does not fit (est. ≈ 19–20) | 2 | almost constant |
| A2 Systolic array | 55.7 | **96.6** | **134.6** | 3N | linear in N |
| A3 Dot-product engine | 93.9 | 283.4 | 542.9 | N² + 2 | quadratic in N |

### Logic cost across N (LEs)

| Architecture | N = 3 | N = 5 | N = 7 | Growth |
|---|---|---|---|---|
| A1 Fully parallel | 5,412 | 26,152 | 71,477 | **N³**: ≈ 200 LEs per 8 × 8 product (27 / 125 / 343 products) |
| A2 Systolic array | 2,114 | 6,033 | 11,822 | **N²**: ≈ 212–222 LEs per PE (9 / 25 / 49 PEs) |
| A3 Dot-product engine | **967** | **2,061** | **3,426** | **N** for the datapath (610 → 1,080 → 1,525) + **N²** for the stored A, B, C |

### Clock period across N (ns)

| Architecture | N = 3 | N = 5 | N = 7 | Critical path | Depends on N? |
|---|---|---|---|---|---|
| A1 Fully parallel | 8.193 | (est. ≈ 9.5) | (est. ≈ 9.5–10) | one N-element dot product (Booth → Wallace tree of N·6 rows → final adder) | slowly: tree depth ≈ log(N·6) |
| A2 Systolic array | **6.191** | **6.441** | **6.409** | one MAC between neighbouring PEs (7-row tree → final adder), 7 logic levels | **no** |
| A3 Dot-product engine | 8.540 | 10.495 | 10.645 | one dot product + fan-out to N² C registers | tree depth + fan-out |

### Rankings

| Criterion | N = 3 | N = 5 | N = 7 |
|---|---|---|---|
| Lowest latency | **A1** (16.4 ns) | **A2** (96.6 ns) | **A2** (134.6 ns) |
| Lowest cost (LEs) | **A3** (967) | **A3** (2,061) | **A3** (3,426) |
| Highest Fmax | **A2** | **A2** | **A2** |
| Best area × latency | **A1** (88.8), A3 close (90.8) | A2 = A3 (583 / 584) | **A2** (1,591) |
| Highest throughput and compute rate | **A1** | **A2** | **A2** |
| Best compute rate per LE | **A1** | A2 = A3 | **A2** |
| Fits the EP4CE22 | A1, A2, A3 | A2, A3 | A2, A3 |

Latency speed-ups of the fastest design that fits:

- N = 3: A1 is 3.4× faster than A2 and 5.7× faster than A3.
- N = 5: A2 is 2.9× faster than A3.
- N = 7: A2 is 4.0× faster than A3.

### Final Architecture Selection

**(i) For performance (latency): A2, the output-stationary systolic array.**

- **Lowest latency for N = 5 and 7:** 96.6 and 134.6 ns, 2.9–4.0× faster than A3. A1 cannot be built at these sizes.
- **Highest Fmax at every N** (155–162 MHz), and it is the only architecture whose critical path does not depend on N.
- **Fits easily** at all three sizes (9 / 27 / 53 % of the device).
- **For a fixed 3 × 3 multiplier, A1 (fully parallel) has the lowest latency:** 16.4 ns in 2 cycles, 3.4× faster than A2, using 24 % of the device. It also gives a new result every cycle (3.30 GMAC/s). But it grows with N³, so it fits only up to about N = 4 on this device. For a design that must be **configurable to 3 / 5 / 7**, A2 is the one architecture that gives the best latency wherever A1 cannot be built.

**(ii) For logic resources (cost): A3, the dot-product engine.**

- **Smallest at every N:** 967 / 2,061 / 3,426 LEs (4 / 9 / 15 %). It is 2.2–3.5× smaller than A2, and 5.6× smaller than A1 at N = 3.
- **Its datapath grows only linearly with N.** At N = 7 most of its logic holds the stored matrices.
- **Its area × latency is as good as the others' at N = 3 and 5.** At N = 7 its latency penalty (4.0×) starts to outweigh its area saving (3.45×), and A2 becomes more efficient.

### Lessons learned

1. **A path that depends only on neighbours sets the clock independently of size.** The systolic array's critical path is one MAC between neighbouring PEs. Its Fmax varied by only ±2 % while the array grew from 9 to 49 PEs, and its logic depth stayed at 7 levels. Any architecture that combines values from the whole matrix in one cycle (A1, A3) has a path that grows with N.
2. **A fused Wallace tree keeps dot products shallow.** All the partial products of a dot product go into one tree with one final adder, so its depth grows only with log(N·6): 6 compressor levels at N = 3, and 8 at both N = 5 and N = 7. That is why A3's period was almost the same at N = 5 and N = 7 (+1.4 %).
3. **Fan-out is part of the critical path.** A3 uses the same dot product as A1, but writes its result into N² registers with write enables. That made it 4 % slower at N = 3 and added 2 logic levels at N = 7.
4. **Routing dominates in multiplier trees.** Routing was 52–60 % of every path here, against about 45 % in the dividers. Wallace trees are webs of small 3-input logic cells with many long connections, and use only short carry chains (18–19 bits).
5. **Area, not timing, limits full parallelism.** A1's critical path would barely grow with N (estimated 8.2 → about 10 ns), but its N³ logic (≈ 200 LEs per product) outgrows the device between N = 3 and N = 5.
6. **Latency = cycles × period, and the cycle count usually wins.** A1's 2 cycles beat A2's faster clock at N = 3. Between the two architectures that fit at every N, A2's 3N cycles beat A3's N² + 2 cycles by a growing margin (1.7× → 2.9× → 4.0×), even though A3 is not far behind on clock period.
7. **Storage becomes significant.** In A3, the registers holding A, B and C grow with N² and are 56 % of the design at N = 7. A real design would keep them in M9K RAM (0 of 608,256 bits used here).
8. **The rules exclude the FPGA's hard multipliers.** No `*` was allowed, so every product was built from logic elements (≈ 200 LEs each), and the 132 embedded 9 × 9 multipliers stayed unused at every N.
