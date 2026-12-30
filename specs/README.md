# Requirements and active work

Shared product contracts are listed in the [documentation index](../docs/knowledge-index.md). Add new agreed requirements here for their actual task. This directory does not invent product work or duplicate an issue's execution status. Internal planning and review archives are not repository prerequisites.

## Library portability acceptance

Whole-library transfer acceptance in the agreed scope is closed as completed in [issue #1](https://github.com/hawkxdev/prompt-library/issues/1). Recent-copy sorting and local usage statistics ([issue #8](https://github.com/hawkxdev/prompt-library/issues/8)) and Markdown prompt directory import ([issue #9](https://github.com/hawkxdev/prompt-library/issues/9)) were merged in [PR #10](https://github.com/hawkxdev/prompt-library/pull/10). There are no open product issues at this revision. The [transfer architecture](../docs/architecture/library-transfer.md) and [document format](../docs/data/library-document-format.md) define behavior, and the [portability verification contract](../docs/testing/library-portability.md) defines automated and live acceptance criteria.

Any future acceptance round requires verification of the exact result revision, a sanitized result record and independent review. Unverified surfaces, including macOS VoiceOver, live macOS Markdown directory import on real data, physical iPad, iOS 15 and distribution, remain recorded in [known limitations](../docs/known-limitations.md). Live testing, device installation and distribution each require their own assignment.

Repository-only contributors can read the requirements from these files. A task requiring real library data or owner-operated devices needs separately supplied inputs and permission; private handoffs and local tool configuration are not part of this repository's shared requirements.
