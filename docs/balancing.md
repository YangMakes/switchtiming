# Reallocate dwell within a fixed rotation

Suppose a game highlights left, centre, right and centre in order. It spends one second on each stop. The centre gets two chances per rotation. Can we give the sides a bit more time without making a rotation longer?

```sh
node tools/build.mjs
node tools/audit.mjs --balance examples/balance.json
```

In [this request](../examples/balance.json) a press can be issued after 200 ms and takes 40–140 ms to arrive. We leave 50 ms clear at each edge. These are illustrative engineering assumptions. Choose values and deadlines with the people who use your interface.

| Item | Deadline | Worst before | Worst after | On-time starts before | After |
| --- | ---: | ---: | ---: | ---: | ---: |
| Left | 3040 | 3540 | 3040 | 3500 / 4000 | 4000 / 4000 |
| Centre | 2040 | 1540 | 2040 | 4000 / 4000 | 4000 / 4000 |
| Right | 3040 | 3540 | 3040 | 3500 / 4000 | 4000 / 4000 |

The suggested dwells are **1500, 500, 1500, 500 ms**. The sides gain 500 ms each. The centre loses its 500 ms cushion. A shorter focus may be harder to follow, so the minimum dwell matters. Raising each minimum to 600 ms leaves at least one deadline short by 100 ms. Requiring 1001 ms at all four stops makes a four-second rotation impossible.

## Contract

Use `@tune.Problem::solve` from the [tune package](../src/tune/pkg.generated.mbti), import `balance` from the JS engine, or add `--balance` before the [CLI](cli.md) input file or dash. The exported JS function accepts a JSON string and returns one. The request has four required keys.

- `version` is 1. All times are integer milliseconds.
- `slots` contains 2–128 appearances on one flat page. Each has an `item` label, positive original duration `ms` and inclusive limits `low` and `high` on its **new** duration. Each limit is in 1–8,000,000. The original total cannot exceed 8,000,000. Original durations may fall outside the new limits.
- `deadlines` maps each distinct item label to one nonnegative deadline, up to 2,147,483,647. Multiple appearances of an item share its deadline. Merge equal neighbours, including across the wrap, before calling this API.
- `timing` is the same object as in an [audit](cli.md). The single press never uses the repeat wait.

The solver preserves order and total duration. Every proposed appearance must have a safe press window. The original may contain unusable appearances. In that case the corresponding item's original worst time is null if **all** its appearances are blocked.

The primary objective is to minimize the maximum, over items, of worst guaranteed time minus deadline. A negative value is spare time. Among schedules with this optimum, the solver minimizes the largest absolute change to any one duration. Multiple schedules may tie. There is no claim about average speed or preference. Use the general planner separately for transitions between pages.

| Status | Exit | Report |
| --- | --- | --- |
| `pass` | 0 | All deadlines hold in the proposed schedule. |
| `miss` | 1 | Even the best schedule has a positive `max_lateness`. |
| `impossible` | 1 | A `conflict` proves no safe durations fit. |
| `invalid` | 2 | A malformed request has an `error` string. |

Both feasible results have `period`, `durations`, `max_lateness`, `peak_change`, `items`, `earlier` and `closer`. Each item includes its label, deadline and the before/after worst time and count of on-time phases. The engine checks the proof before returning it.

## Why it works

Let P be the original period. Let B be the first wait plus maximum delay. Let C be settle plus reserve plus the difference between maximum and minimum delay. At each appearance with dwell d, exactly d − C successive phases allow a safe press. We require d ≥ C + 1.

Between successive windows of the same item, the closed gap has length C plus the sum of all **intervening** dwells. Moving the first allowed press around the full cycle visits every phase. Starting just outside a window makes the caller wait the whole gap. Thus the worst guaranteed time for the item is B + C plus its largest intervening sum. This argument also covers an item that occurs just once.

Let x[i] be the prefix sum before slot i, from x[0] to x[n]. For a candidate lateness L and a peak edit E we can express every condition as a difference bound.

| Condition | Inequality |
| --- | --- |
| Constant period | x[n] − x[0] = P, encoded in both directions |
| Upper dwell | x[i+1] − x[i] ≤ min(high[i], ms[i] + E) |
| Lower dwell | x[i] − x[i+1] ≤ −max(low[i], C + 1, ms[i] − E) |
| Next occurrence j after i | x[j] − x[i+1] ≤ deadline[item[i]] + L − B − C − wrap |

Here wrap is P for j ≤ i and zero otherwise. A difference bound x[v] − x[u] ≤ b gives an edge from u to v with weight b. With all potentials initially zero, [Bellman–Ford](../src/tune/solve.mbt) either finds feasible integer potentials or extracts a negative cycle. Consecutive differences give the proposed dwell times. Increasing either allowance only relaxes constraints. Binary search first fixes the best L at E = P, then fixes the smallest E at that L. One feasibility check takes O(n²) time and O(n) storage. The algorithm uses signed 64-bit values for potentials and bounds.

## Check the proof

Each proof is an ordered array of inequalities with `rule`, zero-based `slot` (−1 for period rules), `from`, `to` and `bound`. Check each inequality against the input and the allowance below. Follow each destination into the next source, including the last back to the first. Add the weights. A negative sum implies zero is at most a negative number, a contradiction.

- `earlier` rules out L − 1 even with unrestricted edits E = P.
- `closer` rules out E − 1 while keeping the optimum L. It is null for a zero edit.
- `conflict` uses L = B + P and E = P. Any allocation with every appearance usable would meet these loose limits.

The [MoonBit verifier](../src/tune/verify.mbt) recomputes proposed timings with the general planner. The [JavaScript tests](../tests/cli.test.mjs) check the encoded proofs and independently count on-time starts from gaps. A [small exhaustive oracle](../src/tune/reference_test.mbt) explores all permitted integer schedules and simulates presses on 420 problems.
