# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- 设置 › 服务器：显示当前服务器的证书指纹（SHA-256），大写、每 4 位一组、16 组，可一键复制。用于其他应用（如积微 WebDAV 同步）首次连接丢棒时逐组核对，防止同网中间人。指纹只取配对时固定的根证书（DER 的 SHA-256，与 TLS 链顶证书、服务端设置页显示的一致），从不使用未认证的局域网广播值；未配对时显示「连接服务器后显示」。同时注明这张根证书是扫码配对时与二维码核验过的，还是账号密码注册时首次信任的（后者可到服务端设置页核对）。重新配对或证书轮换后自动更新。

### Removed

- Legacy ENC1 credential QR, NASPAIR1/NASPAIR2 pairing formats, and build-time `Encryption_key` asset (pairing uses NASPAIR3 + TLS only)

## [1.0.1] - 2026-07-05

### Added

- MIT license and open-source README, SECURITY policy, and `Encryption_key.example` compatibility template
- CONTRIBUTING guide and GitHub CI workflow

### Changed

- Initial public release baseline at version 1.0.1
- Network debug logging enabled only in debug builds
- Sanitized example IPs and removed internal-only documentation from the public tree

### Fixed

- Relay chat: first incoming file now appears without re-entering the conversation
- Relay upload progress no longer jumps backward when merging local and WebSocket updates

## [1.0.0] - (internal)

- Pre-open-source development history on private remotes
