## Use the Gleam Core Libraries

When writing Gleam code, prefer the official Gleam core libraries over implementing functionality yourself or introducing alternative dependencies.

The Gleam core team maintains a collection of packages intended to provide a shared foundation for Gleam applications and libraries.

### Official Core Libraries

Prefer these packages when their functionality is relevant:

- `gleam_stdlib` — Standard library functionality, including collections, strings, integers, floats, results, options, and other fundamental types.
- `gleam_time` — Date, time, timestamp, and duration functionality.
- `gleam_json` — JSON encoding, decoding, and manipulation.
- `gleam_http` — HTTP request and response types and utilities.
- `gleam_erlang` — Erlang interoperability.
- `gleam_otp` — OTP and BEAM application framework functionality.
- `gleam_javascript` — JavaScript interoperability.

### Rules

1. **Prefer existing functionality.** Before implementing a utility, data structure, or abstraction, check whether an official Gleam core library already provides it.

2. **Do not reinvent core functionality.** Never introduce custom implementations of functionality already provided by the core libraries without a compelling technical reason.

3. **Reuse established types.** Prefer types provided by the core libraries over introducing equivalent custom types.

4. **Avoid unnecessary dependencies.** If an official core library already provides the required functionality, do not introduce another dependency solely to obtain that functionality.

5. **Maintain compatibility.** Using the core libraries helps ensure that different Gleam packages share compatible types and interfaces.

### Example

**Incorrect: Reimplementing an existing type**

```gleam
pub type Timestamp {
  Timestamp(seconds: Int)
}
```

**Correct: Using the official time library**

```gleam
import gleam/time/timestamp.{type Timestamp}

pub fn get_timestamp() -> Timestamp {
  timestamp.now()
}
```

The example is illustrative; use the actual API exposed by the installed library version.

### Decision Process

Before implementing functionality:

1. Identify the functionality required.
2. Check whether `gleam_stdlib` or another official Gleam core library provides it.
3. If it exists, use the existing implementation and types.
4. Only implement custom functionality when the core libraries do not satisfy the requirements.

**General principle:** Do not duplicate functionality that already exists in the Gleam core libraries. Reuse the shared ecosystem instead.
