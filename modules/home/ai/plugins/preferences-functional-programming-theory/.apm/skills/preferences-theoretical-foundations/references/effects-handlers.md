# Capability interfaces, handlers, and transformer stacks

A **capability interface** is a set of operations a program may use, such as reading the clock, saving an order or drawing a random number, without saying how they are carried out.
A **handler** (or interpreter) carries them out, and is chosen where the program is started.
The interface is the stable thing; everything that carries it out is replaceable.

## Which carrier to choose

Where the project uses an effect library (such as Effect in TypeScript), use its services and handlers.
Otherwise take the first that is enough:

| Situation | Carrier |
|---|---|
| One or two operations | Functions passed as parameters |
| The same operations are needed in many places, or must differ between production and test | One interface: a trait, a protocol, or an immutable record of functions |
| The program itself must be inspected, reordered, logged or replayed before it runs | The program as data (a free encoding), with an interpreter |
| Haskell-like code whose libraries expect it | A transformer stack of two or three layers behind a type alias, supplying the interface |

A program written directly against functions or an interface (the finally-tagless style) needs no intermediate structure and is easily extended with operations; a program as data can be looked at.
Neither is better in general, and one interface can have both.

## Why not a transformer stack as the design

These are experiences with that one carrier and not theorems, and none of them concerns capability interfaces as such:

- **The order of the layers has a meaning that is easy to miss.**
  `StateT s (ExceptT e m)` loses the state when an error is thrown, and `ExceptT e (StateT s m)` keeps it.
  Where a stack is used, write down which of the two is meant.
- An operation of a deep layer passes through every layer above it, and a new kind of layer needs an instance for every existing interface.
- Inference and error messages get worse with each layer, and other languages have hardly any library support.

A handler record has none of the last two, and makes the first a visible decision of the handler.

## What a handler owes

- **The interface states laws, and every handler satisfies them.**
  Reading a key after saving it gives the saved value; two saves of one key leave the second.
  A test handler that breaks such a law makes tests pass that would fail in production, so run one test suite of the laws against every handler.
- Errors that an operation can give are part of the interface; what goes wrong only inside one handler is an infrastructure error of that handler.
- Handlers are chosen at the outermost level, not inside the program.

## Operations that take a computation

Catching an error, a transaction, a timeout, a resource that must be released, or running two things at once takes a program as its argument.
Plain operations and a simple handler do not express these.
Use the construct of the language or of its effect library, and test what happens to state and resources when the inner program fails or is cancelled.
The theory for them is that of scoped effects and hefty algebras (`reading-map.md`).

## Protocols with an order

That a file is opened before it is read and not used after closing can be put into types: a type for each state in Rust, where using a value consumes it, or indexed monads in Haskell.
It costs annotations and inference, so keep it for protocols whose violation does harm; it is not a way to organize effects in general.
