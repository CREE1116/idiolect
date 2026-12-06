# Contributing to Idiolect

Thank you for your interest in contributing to **Idiolect (개인어)**!

## Development Setup

Requirements:
- macOS 15+ (Apple Silicon recommended)
- Xcode Command Line Tools (`swift` 6.0+)
- Rust toolchain (`cargo`)

```bash
# Run Rust core unit tests
cargo test --workspace

# Build release app bundle
./scripts/build_app.sh

# Run end-to-end Swift<->Rust self-test
./dist/Idiolect.app/Contents/MacOS/IdiolectApp --self-test
```

## Guidelines

1. **Zero external Rust crates**: Keep `crates/idiolect-core` dependency-free (`std` + system `libsqlite3`) for instant builds and minimal binary size.
2. **Local-first privacy**: Never upload user audio, transcripts, or personal dictionaries to third-party servers by default.
3. **Verify before opening a PR**: Ensure `cargo test --workspace`, `./scripts/build_app.sh`, and `--self-test` all pass locally.
