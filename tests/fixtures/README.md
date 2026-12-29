# CI fixtures

`group_vars/all.yml` is linked into molecule's generated inventory as
`group_vars/all.yml` by every scenario (`molecule/*/molecule.yml`), replacing
what used to be `-e @tests/fixtures/vars.yml`. `group_vars-stubbed/` is the
same file with `tailscale_enroll: true` and `tailscale_bin: /tmp/fake-tailscale`
for the `svc-core-stubbed` scenario. Keep the two files in sync apart from
those two keys.

- Every `vault_*` name here MUST have a matching key in
  `inventory/group_vars/all/vault.yml`. When you add a secret reference in a
  role, add the dummy here in the same commit, or CI fails with an
  undefined-variable error (that failure is the feature).
- Values are dummies. Never put real secrets here.

## CI never touches the tailnet

`tailscale_enroll: false` makes the `common` role skip both `tailscale up`
and every `tailscale serve --service=...` call — CI advertises nothing,
defines nothing, joins nothing. The verify play asserts the guest is
unenrolled and that `tailscale serve status` shows no services.

The advertisement *code path* is still tested, without any tailnet: the
`svc-core-stubbed` molecule scenario converges with `tailscale_enroll=true`
and `tailscale_bin=/tmp/fake-tailscale` (a shell stub that logs argv and
never opens a socket), then asserts the expected `tailscale serve
--service=...` invocations via `tests/verify/services-stub.yml`.
