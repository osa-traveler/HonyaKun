# HonyaKun development rules

HonyaKun is a voice recorder for iPhone with built-in translation. This repository is public and aims to be approachable for English-speaking readers.

## Language policy

- Write everything in the repository in English by default: documentation, code comments, identifiers, commit messages, branch names, issues, pull requests, and release notes.
- Use English as the development language (base localization) for the app's UI strings. Put other languages in localization files, not in source code.
- Text in other languages is allowed where it is the content itself, such as translations, localization files, and test data.
- This policy covers what goes into the repository. In conversation, reply in the language the user writes in.

## Translated documents

- `NAME.md` is the English original. Keep the translations next to it: `NAME.jp.md` (Japanese) and `NAME.cn.md` (Simplified Chinese).
- Provide both translations for `README.md` and for every document under `docs/`. `CLAUDE.md` is English only.
- When an English document changes, update its translations in the same commit.
- If versions disagree, the English one takes precedence.
- Start each translated set with a language switcher line that links the three versions. Within a translation, link to documents in the same language where they exist.
- If the user supplies a document in another language, write an English version as the original and keep the supplied text as the translation for its language.

## Public repository

- `docs/concepts_private/` holds private planning notes and is ignored by Git. Never commit it or quote its non-public details in public files.
- Never commit API keys, tokens, signing files, personal information, private host names, or home directory paths.
- Never commit real voice recordings or transcripts of real people. Use synthetic or clearly licensed samples for tests.

## Maintenance

- Keep the "Temporary files" and "Backup" sections of `README.md` and its translations current when build outputs or local-only files change.
