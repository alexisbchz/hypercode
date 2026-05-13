# Hypercode

> An open-source coding agent, written in Zig 0.16 (for educational purposes).

## Requirements

An [OpenRouter](https://openrouter.ai) API key. The Zig 0.16 compiler is vendored by `zig/download.sh` — no global install needed.

## Quick start

```sh
git clone https://github.com/alexisbchz/hypercode.git
cd hypercode
./zig/download.sh
./zig/zig build
```

Set your key, then send a prompt:

```sh
export OPENROUTER_API_KEY=sk-...
./zig-out/bin/hypercode "fix the failing test"
```

## License

[Apache License, Version 2.0](LICENSE).
