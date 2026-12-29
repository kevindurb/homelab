# CI fixtures

`vars.yml` is passed with `-e @tests/fixtures/vars.yml` by the test workflow.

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

The advertisement *code path* is still tested, without any tailnet:
`tests/verify/services-stub.yml` re-converges svc-core with
`tailscale_enroll=true` and `tailscale_bin=/tmp/fake-tailscale` (a shell
stub that logs argv and never opens a socket), then asserts the expected
`tailscale serve --service=...` invocations were made. See the `svc-core`
leg of `.github/workflows/test.yml`.
