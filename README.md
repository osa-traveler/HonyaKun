# HonyaKun

**English** | [日本語](README.jp.md) | [简体中文](README.cn.md)

A voice recorder for iPhone with built-in translation.

> **Status: planning.** The specification is ready, and there is no app to build yet.

## Documentation

| File | Contents |
|---|---|
| [docs/SPEC.md](docs/SPEC.md) | Product specification |
| [CLAUDE.md](CLAUDE.md) | Development rules, including the language policy |

## Contributing

English is the primary language of this project: code comments, commit messages, issues, and documentation are written in English. Japanese and Simplified Chinese translations of the documentation are kept alongside the English originals.

## Temporary files (when freeing disk space)

These are build products. Git ignores them, and the next build recreates them, so they are safe to delete. None exist until the app project is added.

| Location | Contents | Typical size | After deletion |
|---|---|---|---|
| `build/` | Xcode build output | Not measured yet | The next build starts from scratch |
| `DerivedData/` | Xcode derived data stored in the repository | Not measured yet | Same as above |
| `.build/` | Swift package build output and downloaded dependencies | Not measured yet | Dependencies are downloaded again (network required) |

From the repository root:

```sh
rm -rf build DerivedData .build
```

**Do not delete:** anything not listed above.

## Backup (files that exist only locally)

**Keep (only on the development Mac):**

| Item | If lost |
|---|---|
| `docs/concepts_private/` (ignored by Git) | The original private planning notes cannot be recovered; the public specification remains on GitHub |
| Uncommitted changes, unpushed commits, and `git stash` entries | Cannot be recovered; push them before moving to another Mac |

**Outside the repository:** Claude Code's notes for this project, under `~/.claude/projects/`. They are specific to each Mac, and development can continue without them.

**Recoverable from GitHub:** everything else. Clone the repository again:

```sh
git clone https://github.com/osa-traveler/HonyaKun.git
```

## License

[MIT](LICENSE)
