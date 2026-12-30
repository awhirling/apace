# APA · Two builds and one release

Design fixtures for [APA 0](apa.md). **The publisher chose [build.apa](fixtures/apa/build.apa).** The [second run](fixtures/apa/repeat.apa) produced exactly the same bytes. Can a reader tell which run was selected, even if someone supplies only the second one?

This is a simulated project. The builds ran under emulation. The example IDs and signatures were generated afterward from the observed runs. One operator controlled all three test keys. The release is fictional. No key here has authority over Apace.

## Follow the selection

Start with [release.apa](fixtures/apa/release.apa). Its last field names all 610 bytes of the signed build file. The shortened digests in this diagram are for display only.

```text
release 0.1.0 ──► build    d01125e2 ──┐
                  repeat   71c40e39 ──┼──► APB 73afd2a0 ──► ELF c89f9600
                  rebuild  ce680e05 ──┘
```

1. Match the **whole signed build**. Both build files have 610 bytes. They differ in event ID and signature. Only the first has the requested digest. Removing it leaves a missing link. Supplying the second in its place fails the byte comparison.
2. Open the [1,232-byte APB](fixtures/reverse.elf.apb) named by that build. It binds the [851-byte source](fixtures/reverse.apace), entry, tools, [817-byte plan](fixtures/reverse.plan), image and report. Compare the 1,741 binary bytes decoded from [reverse.hex](fixtures/reverse.hex). Hashing its printable text gives a different answer.
3. Follow both tool references to [seed.apa](fixtures/apa/seed.apa). Check its [manifest](../bootstrap/seed/0/sha256sums) against an independently chosen copy. The final 125,310-byte planner matches the APB's planner. The final 92,768-byte expander matches its Linux emission tool. Count one seed reproduction shared by both roles.
4. Separately inspect [rebuild.apa](fixtures/apa/rebuild.apa). It reports a fresh match for the entire APB. Its empty `via` list leaves the history of the tools used for that run open. This claim can survive loss of the original build statement.

To see why the APB matters, [rename the source label](apb-examples.md#different-recipe-identical-image). The ELF digest still begins `c89f9600`, but the new APB digest begins `49c357fa`. The original build statement cannot support a release of the renamed source.

## Supply a test policy

For this exercise request project `@65eb89387e2c0b8d3050477e1c67498f`, version `(0 1 0)`, target `linux_x86_64 0` and the original reversal recipe. Use the following bindings as test inputs. Outside this exercise the requester must supply bindings independently of the files under examination.

| Issuer ID | Allowed observations or decisions |
|---|---|
| `@beeea37475c5c92554780c6f74698e9c` | Reproduce the development seed and build the reversal program. |
| `@c82508edd24a50aa77c2f617e3e3133e` | Report a full reproduction of the reversal build. |
| `@fb45566d09b94ba2a6aceab9e6a11ffa` | Select the signed build for this test release. |

The corresponding raw public keys in the same order are below. Require exact equality. A file that names the publisher and verifies under the builder's key fails the issuer check. A correctly identified builder signing a release fails the role check.

```text
a5cd55c70c2b9e9459adb7957649d7d86ff82d79059bbcad4843fef897e3886b
2042ce45f6c82b1c6b61ec02473d1c61201a3238b12746b1ba2d5f71773c2094
c7fe6ed0227a17ff986534389e7a8ff8bf2e1ea51f6e92a310d13985c6e72186
```

Under this policy the reader can report the following answers.

| Question | Result | Reason |
|---|---|---|
| Did the test publisher select the first run? | `established` | The signed selection resolves to that exact build. |
| Does the second run match the selection? | `refuted` | Its signed file differs despite identical products. |
| Did the rebuilder report a match? | `established` | Its authorized statement names the same APB. |
| Did two independent operators perform these runs? | `refuted` | The exercise explicitly gives all keys to one operator. Without that fact, different keys alone would leave independence unknown. |
| When was the release first published? | `unknown` | There is no publication observation. |
| Who created the original seed inputs? | `unknown` | The reproduction starts from the saved inputs. The [ancestry account](../bootstrap/seed/0/readme.md#origin) describes earlier work. |

If an independent operator is mandatory, the example fails that requirement. Removing the test policy leaves verifiable signatures with no established project authority. The [trust cases](trust-examples.md) start with these bindings and follow them through key rotation and withdrawal.

## Check the five signatures

Run this from the repository root with [OpenSSL 3 or later](https://docs.openssl.org/3.5/man1/openssl-pkeyutl/) and `xxd`. The loop reconstructs the [signed bytes](apa.md#signing-and-checking-bytes) and wraps each fixture key in the [public key encoding](https://www.rfc-editor.org/rfc/rfc8410.html#section-4) OpenSSL reads. Expect five successes. This checks the signatures under the offered keys only. It assumes the fixture layout and skips the policy and subject checks above.

```sh
(
  set -eu
  work=$(mktemp -d)
  trap 'rm -f "$work/body" "$work/message" "$work/key" "$work/sig" && rmdir "$work"' EXIT
  for name in seed build repeat rebuild release
  do
    file="docs/fixtures/apa/$name.apa"
    head -n 1 "$file" > "$work/body"
    size=$(wc -c < "$work/body" | tr -d ' ')
    printf 'DSSEv1 28 application/vnd.apace.apa.v0 %s ' "$size" > "$work/message"
    cat "$work/body" >> "$work/message"
    awk 'NR == 2 { print "302a300506032b6570032100" substr($2, 2) }' "$file" | xxd -r -p > "$work/key"
    awk 'NR == 2 { print substr($3, 2, 128) }' "$file" | xxd -r -p > "$work/sig"
    printf '%s  ' "$name"
    openssl pkeyutl -verify -rawin -pubin -keyform DER -inkey "$work/key" \
      -in "$work/message" -sigfile "$work/sig"
  done
)
```

For `build.apa`, the first line occupies 404 bytes. The SHA-256 digest of the full message passed to OpenSSL is `b1e753ca4dbea9919b448d984707f6dc8c1585c245a63504c2bbb09b2d4eee15`. Use this value to diagnose a missing LF or space. The signature covers the message itself.

## Other reader cases

| Change | Expected finding |
|---|---|
| Remove the last LF, add a field or repeat a tool role | Reject the file, even with a valid signature over a malformed body. |
| Sign the same body under another payload type | The signature fails for APA 0. |
| Present a second copy of the same event | Count it once. |
| Have the builder reuse an event ID with the renamed APB | Keep both authenticated statements and report the conflict. |
| Have the publisher select the reproduction instead | Reject the link. A release requires a `built` event. |
| Supply two authorized releases selecting different runs for this version and target | Stop qualification even though the binaries agree. |
| Require evidence predating a key compromise | All five records have `(time none)` and lack independent timestamps. An issuer adding an earlier date cannot settle the question. |
| Require the original APX emitter image | The [APX recipe](fixtures/reverse.apb) names reference rules. A signed reconstruction cannot identify the original emitter. |

## What has been checked

Temporary tools checked the seed manifest and performed both rounds of tool reconstruction under x86-64 emulation with modeled Linux calls. Three fresh reversal runs regenerated the plan, ELF and complete APB. The label edit reproduced the same plan and ELF with a different APB.

The fixtures use disposable test keys. Node signed the examples and OpenSSL verified them. Temporary checks exercised the links, issuer and role restrictions, conflicting selections, malformed records and substituted objects. The example keys carry no independent evidence of identity or time. A general APA reader in Apace, a production signing service and receipt verification remain open.
