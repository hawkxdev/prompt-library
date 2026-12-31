# Known limitations

## Product and verification boundaries

- JSON and Markdown exports are unencrypted and contain library text. Protect exported files and keep real libraries out of repository fixtures, reports and screenshots.
- Usage aggregates and the JSONL copy event log stay in local application storage, are not exported in portable JSON and are best-effort rather than an audit log.
- Transfer documents are limited to 32 MiB. This limit does not guarantee acceptable memory usage or responsiveness on every device.
- Native backups replace a library; merging two native backups is not supported. Exported Markdown is a readable export, not a restoration input; Markdown directory import reads a folder of prompt files instead of the exported document.
- Cloud synchronization, encrypted Raycast configuration import and execution of Raycast placeholders are not implemented.
- iCloud and third-party file providers are not accepted working surfaces. Local file behavior does not establish their availability or delivery guarantees.
- iPad is a compatibility target, not an optimized interface. Physical iPad, iOS 15 runtime and distribution through App Store, TestFlight or notarization remain unverified.
- The closed portability acceptance round ([issue #1](https://github.com/hawkxdev/prompt-library/issues/1)) left macOS VoiceOver waived and unverified. Live macOS Markdown folder import, usage preservation across re-import and clean Cmd+Q termination were verified on a local ad-hoc sandboxed Release build (`3269cac`); distribution signing and notarization remain unverified. See the [verification contract](testing/library-portability.md).
