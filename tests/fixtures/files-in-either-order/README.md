# files-in-either-order

Two clean builds of one program, driven by `cryogate incr --order`
(`make file-order-check`, a `make verify` gate): the project runner builds a
program once, and this check needs its files read in two orders.

`src/left.cryo` and `src/right.cryo` import each other, and each has an `#if`
among its declarations that is decided by what the other declares: `right`
chooses `SIDES`, with which `left` chooses `Square`, with which `right` chooses
`right_side`.  Each also has a function that an attribute gives its body, and `right` a
type that one gives its fields, for which `left` asks to choose `GIVEN`.  `src/main.cryo` imports `left` first; `other/main.cryo` imports
`right` first and is the same program otherwise.  Both must leave the same
objects and print the same, since what a file declares may not depend on when
the file was read.

The program itself is not compared: on Windows the linker writes the time into
it.
