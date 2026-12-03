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

_Pending._

#### N = 7 (7 × 7)

_Pending._

### Summary: A1 Fully parallel

| N | Logic elements | Registers | Memory bits | Emb. mult. | Fmax (MHz) | Latency (cycles) | Latency (ns) | Throughput (products/µs) | Compute rate (GMAC/s) | Critical path | Simulation |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 3 | 5,412 | 308 | 0 | 0 | 122.06 | 2 | 16.4 | 122.06 | 3.30 | `B_r[37]` → `C[34]` (Booth → Wallace → final adder) | PASS (305 / 305) |
