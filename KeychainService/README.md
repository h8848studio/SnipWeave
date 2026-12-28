# Stable Keychain identity

The fixed-signature release embeds a private XPC service. Only it calls the login
Keychain for the two existing AI slots. Its version is **independent of the
app version**. Both peers require the expected identifier and certificate;
the service also checks the user. A broken channel is an error, not an excuse
to fall back to the main process or request another password. No ACL is edited.
Ad hoc and test builds use the in-process implementation and do not gain access
to this service.

A key saved by an older app may need a one-time approval for SnipWeaveKeychain
in Settings → AI. The two slots have separate permissions. Never automate
approval. A locked keychain, one-time grants, revoked access, or changes to
the helper itself may require user action again.

## Building and testing

- The release build verifies the embedded service signature and checks its
  code directory hash against `CDHash`. Keep the signed XPC from the previous
  verified release. If a toolchain change alters the hash, set
  `SNIPWEAVE_KEYCHAIN_BUNDLE` to that exact signed .xpc directory. Never
  re-sign nested code with `codesign --deep --force`. Do not bump the pin to
  work around a failed release. Intentional changes require reviewing the
  service, its protocol and the reauthorization impact.
- With the pinned `SNIPWEAVE_SIGN_IDENTITY` set, run
  `bash Scripts/test-keychain-upgrade.sh`. The signed test uses a random
  identifier and disposable dummy entries, checks process restart, a changed
  executable and version, rejection of an unexpected client, and a real
  five-minute cache expiry. It does not contact an API. It leaves build
  artifacts under ignored `local/`. The normal suite needs no private identity.
