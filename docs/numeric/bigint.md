<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Signed arbitrary-precision integers

`REQUIRE numeric/bigint.f` supplies integer arithmetic for Forth callers. The caller owns the operands and the destination. For example, two limbs hold an unsigned 64-bit value. Adding one to its maximum value needs three limbs.

```forth
CREATE large 2 NBI-BYTES ALLOT
CREATE one   1 NBI-BYTES ALLOT
CREATE sum   3 NBI-BYTES ALLOT
0xFFFFFFFFFFFFFFFF large 2 NBI-U! 0= THROW
1 one 1 NBI-U! 0= THROW
large one sum 3 NBI-ADD? 0= THROW
```

A record starts with a signed count followed by its magnitude in little-endian order. Each limb occupies one MegaPad cell and holds 32 value bits. A negative count denotes a negative integer. Zero has count zero. In every other canonical record the highest used limb is nonzero. Capacity is a count of limbs and excludes the header. Even an integer with zero capacity needs one cell for the count.

| Word | Stack effect | Operation |
|---|---|---|
| `NBI-BYTES` | `( capacity -- bytes )` | Size of the entire record, or zero for an invalid or unrepresentable capacity. |
| `NBI-U!` | `( u dst capacity -- ok? )` | Initialize a record from an unsigned machine cell. |
| `NBI-COPY?` | `( src dst capacity -- ok? )` | Copy the count and used limbs. |
| `NBI-CMP` | `( a b -- order )` | Signed comparison giving −1, 0 or 1. |
| `NBI-ADD?`, `NBI-SUB?` | `( a b dst capacity -- ok? )` | Store the signed sum or the difference `a − b`. |
| `NBI-MUL?` | `( a b dst capacity -- ok? )` | Store the signed product. |
| `NBI-MULADD?` | `( factor addend n capacity -- ok? )` | For nonnegative `n` and unsigned 32-bit scalar inputs, replace `n` with `n × factor + addend`. |
| `NBI-DIVMOD?` | `( divisor n -- remainder ok? )` | Divide in place by a positive unsigned 32-bit divisor. The quotient rounds toward zero and a nonzero remainder has the dividend’s sign. An invalid divisor returns zero and false. |
| `NBI-SHL?`, `NBI-HALVE!` | `( bits n capacity -- ok? )`, `( n -- )` | Multiply by two to a nonnegative power, or divide by two toward zero. |
| `NBI-LIMBS`, `NBI-BITS` | `( n -- count )` | Count used limbs or significant bits in the magnitude. |
| `NBI-LIMB@` | `( index n -- limb )` | Read a magnitude limb, returning zero outside the used range. |
| `NBI-NEGATE!`, `NBI-NORMALIZE` | `( n -- )` | Change the sign, or trim a record after filling its limbs directly. |

Supply live storage for each record and its stated capacity. Operations accept canonical operands. A false result preserves the destination. Copy, addition and subtraction support a destination that is also an operand. Otherwise give the destination separate storage. Multiplication of two nonzero operands requires a separate destination with room for the sum of their limb counts. A zero product needs only its header.

For sums and differences, one more limb than the wider operand always suffices. A buffer as wide as the wider operand also works when the result fits. Subtracting magnitudes uses that width as workspace even when the result is shorter. Exact cancellation needs only the header. The decimal converter sizes its records for binary32 and binary64 conversion. Other callers, including the JavaScript engine, choose their own capacities.
