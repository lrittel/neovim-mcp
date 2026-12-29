//! Tests the program from the outside, by running it.

use std::process::Command;

#[test]
fn prints_greeting() {
    let output = Command::new(env!("CARGO_BIN_EXE_neovim-mcp"))
        .output()
        .expect("the program should start");

    assert!(output.status.success());
    assert_eq!(output.stdout, b"Hello, world!\n");
}
