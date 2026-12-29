_list:
    @just --list

# Run every check. CI runs the same recipe.
[group('ci')]
check: format-check lint test

# Check the formatting.
[group('ci')]
format-check:
    cargo fmt --check

# Run Clippy. Warnings are errors.
[group('ci')]
lint:
    cargo clippy --locked --all-targets -- -D warnings

# Run the tests, optionally only those that match a filter.
[group('ci')]
[positional-arguments]
test *ARGS:
    cargo test --locked "$@"

# Format all source files in place.
[group('dev')]
format:
    cargo fmt

# Run the program with the given arguments.
[group('dev')]
[positional-arguments]
run *ARGS:
    cargo run -- "$@"

# Build the API documentation and open it in the browser.
[group('dev')]
doc:
    cargo doc --no-deps --open
