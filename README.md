# neovim-mcp

A MCP server for interfacing with Neovim. Mainly to make switching between a chat and Neovim instance more efficient by providing more context to the LLM.

## Development

Install [Nix](https://nixos.org) and [direnv](https://direnv.net), then run
`direnv allow`. Without Nix, install Rust, `just`, `pre-commit` and `gitlint` yourself.

```bash
just check   # run all checks, same as CI
just format  # format the code
just run     # run the program
nix build    # build the package into result/
just         # list all recipes
```

Commit messages follow [Conventional Commits](https://www.conventionalcommits.org).
A hook enforces it.

## Template

This project was created from
[template-rust](https://github.com/lrittel/template-rust). Run
`copier update --trust` to apply changes to the template.
