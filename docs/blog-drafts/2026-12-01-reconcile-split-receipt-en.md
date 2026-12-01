---
title: "Split a receipt without losing a cent: allocate in integer minor units"
tags: programming,testing
published: false
---

## Separate arithmetic from allocation policy

A receipt totals 1000 cents. Three diners agree on equal shares. Rounded results of 333, 333, and 333 add up to 999 cents. Financial software needs an explicit rule for allocating that remaining cent. Increasing decimal precision does not make one thousand divisible by three.

Represent the receipt amount using integer minor units. For an equal split, divide the total by the number of participants and keep both quotient and remainder. Allocate the quotient to everyone. Assign one extra unit to each of the first remainder participants. This yields 334, 333, and 333. Document the ordering rule before relying on it. A stable order may be appropriate for occasional transactions. A rotating order can distribute small rounding differences when the same group settles bills repeatedly.

## Test awkward cases using invariants

An implementation should preserve the sum, even for a one-cent receipt split among four people. Equal shares should differ by at most one cent. Reordering participants should only change the identities eligible for leftover units. Zero allocated units are legitimate for tiny totals. A zero-person allocation should produce an explicit error. Unspecified participation belongs in a pending state until someone resolves it.

Handle refunds deliberately. One option is to allocate the positive magnitude and then negate each result. That approach avoids relying on language-specific signed remainder rules. Check that the result for a negative 1000-cent transaction sums to negative 1000. When reversing a previous receipt, copying the original shares with negative signs is usually clearer than recalculating with today's participant order.

## Save what people need for reconciliation

Store the receipt identifier, total, agreed weights or order, and final shares. A rerender should show the saved allocation. It should not assign the stray cent again. During reconciliation compare the saved shares to the receipt total and report any difference. Keeping this invariant close to the storage boundary makes a rounding issue much easier to locate.

## Worked allocation cases

| Receipt (cents) | Diners | Quotient | Remainder | Result (cents) |
| ---: | ---: | ---: | ---: | --- |
| 1 | 4 | 0 | 1 | 1, 0, 0, 0 |
| 1000 | 3 | 333 | 1 | 334, 333, 333 |
| 1001 | 3 | 333 | 2 | 334, 334, 333 |
| 1002 | 3 | 334 | 0 | 334, 334, 334 |

A remainder of two means two distinct diners receive one additional cent each. Suppose Ari, Bex, and Cam agree on alphabetical order for a 1001-cent receipt. Ari owes 334 cents, Bex owes 334 cents, and Cam owes 333 cents. With rotation starting from Cam, Cam and Ari owe 334 cents while Bex owes 333 cents. Both allocations balance. A receipt record needs enough context to distinguish them during reconciliation.
