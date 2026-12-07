# Key derivation: 12-word recovery key → signing key (client and server)

Status: approved (user 2026-12-07 confirmed the HMAC-domain-separated scheme)
Reference: `aiui_services/spec_aiui_user_auth.md` §5 (this document pins the exact bytes it
leaves as "SLIP-10-style, domain-separated"); `SPEC_.md` post-quantum amendment (algos, sizes).

This is the concrete, deterministic expansion from the 12-word recovery key to the signing key
of either algorithm. The client and the server MUST implement it identically so the same
recovery key always yields the same identifier and public key. Any change to these constants
shifts every identifier and key and is a breaking wire change.

## 1. Constants

| Name | Value |
|---|---|
| PBKDF2 salt prefix | `"aiui-recovery"` |
| BIP-39 passphrase | user-supplied, default empty `""` (concatenated after the prefix) |
| PBKDF2 PRF / iterations / length | HMAC-SHA512 / 2048 / 64 bytes |
| P-384 purpose tag | `"aiui/p384"` |
| ML-DSA-65 purpose tag | `"aiui/mldsa65"` |
| P-384 curve order `n` | `FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFC7634D81F4372DDF581A0DB248B0A77AECEC196ACCC52973` |
| Identifier version byte | `0x00` |
| base58 alphabet | Bitcoin (`123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz`) |

## 2. Steps

**Step 0 — mnemonic.** The recovery key is a 12-word BIP-39 English mnemonic (128-bit entropy
+ 4-bit checksum). It is used as the PBKDF2 *password* as its space-joined UTF-8 text (ASCII
words; no additional Unicode normalization — a no-op for the ASCII wordlist).

**Step 1 — seed.**
```
seed = PBKDF2-HMAC-SHA512(password = mnemonic,
                          salt    = "aiui-recovery" ‖ passphrase,
                          iterations = 2048,
                          dklen      = 64)
```
With the default empty passphrase the salt is exactly the 13 bytes `"aiui-recovery"`.

**Step 2 — domain-separated expansion.** For the target algorithm, derive a 64-byte block with
the seed as the HMAC key and the purpose tag as the message:
```
I = HMAC-SHA512(key = seed, data = tag)      # tag ∈ {"aiui/p384", "aiui/mldsa65"}
```

**Step 3a — ECDSA P-384 (default).**
```
scalar = int(I[0:48], big-endian) mod n       # P-384 order n
if scalar == 0: scalar = 1
public_key = scalar · G                        # uncompressed 0x04 ‖ X ‖ Y, 97 bytes
```

**Step 3b — ML-DSA-65 (alternative).**
```
ξ = I[0:32]                                    # 32-byte key-generation seed
(sk, pk) = ML-DSA.KeyGen_internal(ξ)           # FIPS 204 deterministic keygen
```
`pk` is the 1952-byte ML-DSA-65 public key.

**Step 4 — identifier** (same for both algorithms, from the public key bytes):
```
hash160    = RIPEMD160(SHA256(public_key_bytes))
identifier = Base58Check(0x00 ‖ hash160)        # 4-byte SHA256d checksum
```

Wire encodings (unchanged from the specs): public keys and signatures are unpadded base64url
(hex also accepted); the ECDSA signature is the 96-byte compact `r ‖ s` with **low-S**
(`s ≤ n/2`).

## 3. Reference vector (mnemonic `abandon` × 11 + `about`)

English 12-word test mnemonic `abandon abandon abandon abandon abandon abandon abandon abandon
abandon abandon abandon about`, empty passphrase.

```
seed   = 2d75d64252081fdbc1cbd18a84209ad09ed873b8f928a009fa9e1548a1ed313827cfcc5061687ce7e514ac6510584ac079ad0f62bfb3c2b2c352e2fed82f9b3a
I_p384 = 679ba086784b85c6d149175f3b97dd0d25f328fb2898262a465433f5efca3bc8a2b549bd925afdeecc0b99ece8455403fcfab277cb9faba2047c7b28881a887f
scalar = 679ba086784b85c6d149175f3b97dd0d25f328fb2898262a465433f5efca3bc8a2b549bd925afdeecc0b99ece8455403
pubkey = 043cd641e146091f15a62dce928a93dba7cd52f5e57bd757fcb26453673b88ef49b301f4b6a7391a1383c70049c3e77fc43651f0211eb715570c71067ea3a25f7e05885fdec8657198a2916a282d1c7f2392949822ba88910a3edc6f4947960704
identifier = 1BMeexgXPw8LnbaFAeutQKi9kuNq1BFdm9
I_mldsa = 0cd85bc4a25a6ff6eea1cb26e96520fcf284d79ef1e6f723c423f5f6e03261b3b83976e8c40ea38a4aea3c775fec85c8ab7d1446831187ed658c6fd53c82d62c
ξ       = 0cd85bc4a25a6ff6eea1cb26e96520fcf284d79ef1e6f723c423f5f6e03261b3
```

Computed with Python `hashlib`/`hmac` + `cryptography` (P-384). The ML-DSA-65 public key for
`ξ` above is the FIPS 204 `KeyGen_internal` result; its raw 1952-byte key has SHA-256
`89ee779cf9db597925f6f1d4bd036d19cb3423152a34d8aa09d3c643f7b0d750`, produced identically by
the Dart `pqcrypto 0.4.5` `MlDsa.generateKeyPairSeeded` and OpenSSL 3.5.5 (`genpkey -algorithm
ML-DSA-65 -pkeyopt hexseed:<ξ>`); OpenSSL also verifies the 3309-byte deterministic signature.

## 4. Implementation notes and risks

- **Deterministic ML-DSA keygen is the main risk.** The Dart library must expose FIPS 204
  `KeyGen_internal(ξ)` (seed-driven), not only randomized `KeyGen()`. If `pqcrypto` cannot, the
  ML-DSA path needs a different pure-Dart source or an agreed fallback; do NOT silently fall
  back to a random key (it would break recovery).
- The server team should mirror this into `spec_aiui_user_auth.md` §5 (or reference this
  document) so the two sides stay byte-identical.
