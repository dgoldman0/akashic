<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# The six long-standing failures: which side was wrong

Date: 2026-12-11. Akashic branch known-failures from main ba5d37b6a, MegaPad
1a0f2f51. The test tool's closing run 20261211-152509.659-13f8 ran 368 units:
367 passed, MegaPad's test_live_net skipped all its tests, and none failed.
The dry run 20261211-173051.966-24da over da5f63b41 would run only the 40
units that always run.

Six Akashic units had failed on main in every run since before 2026-11-21:
test_block, test_contract_vm, test_lel, test_profile, test_taxonomy and
test_web_request. Their failing cases surfaced on 2026-11-09, when the
suites' checks began reading only what each program prints and failing on
KDOS's diagnostics (`library-tests-20261109.md`). Before then a check whose
expected text appeared in KDOS's echo of its own source passed either way,
so none of these cases had judged its library. Each case was settled by the
library's docs, its callers and its other tests. The language checker of
`toolchain/language` had already flagged every library defect below except
TAX-SYNONYMS's comparison, which keeps the right depth: each other defective
word was either not inferred, because its result depth varied or a loop
changed the stack depth, or inferred with an effect that did not match its
comment. All of them are now inferred and match.

## The cases

| Unit and case | Wrong side | Cause | Commit |
|---|---|---|---|
| test_block test_hash | test | Its byte loops kept no running value: they ORed bytes into a buffer address, so the non-zero check always passed and the two comparisons underflowed. | 24e63a7cc |
| test_contract_vm 08, 11, 13, 15 | test | An entry's arguments go under the contract address, since VM-CALL takes ( contract-addr entry-addr entry-len gas ) from the top; 08, 11 and 15 put them between the address and the entry name, and 13 gave VM-RETURN no ( addr len ). | acd191018 |
| test_contract_vm 11, once corrected | library | VM-ST-GET and VM-ST-HAS? left the storage pointer or the key under their results, and a second VM-ST-PUT to a key stored the key as its value. | acd191018 |
| test_lel str-empty | test | Its predicate looked for KDOS's "ok", which the checks drop. | 45b84e857 |
| test_lel substring-mid | library | _LEL-FN-SUBSTRING ran OVER before its last MIN and pushed the slice at a wrong address. | 45b84e857 |
| test_taxonomy, three cases | library | TAX-FIND, TAX-FIND-SYNONYM and _TAX-DFS-FIND-LABEL copied the label one cell too deep; TAX-SYNONYMS compared each member with itself. _TAX-SYN-LINK's same-ring path, found beside them, took two of the caller's cells. | 39e3f2528 |
| test_profile test_stacking | library | YAML-KEY kept its spent cursor under 0 0 when the text ran out before the key, so YAML-KEY? left five cells and PROF-STACK-GET read residue as its flag. | 15142129c |
| test_profile test_inline | library | _PRF-BUILD-INLINE's MOVE consumed the property length that its +! then took from the caller. | 15142129c |
| test_web_request Multiline body | test | It declared Content-Length: 11 for a twelve-byte body; REQ-PARSE-BODY gives the bytes after the blank line, as documented. | da5f63b41 |

Each library fix keeps a check that fails on the code before it:
test_contract_vm's put and get, test_lel's substring-mid, the three taxonomy
cases (and, with only the old _TAX-SYN-LINK restored, the new repeated-link
case), test_profile's two cases, and test_parser_paths's new YAML-KEY? case.

## Found on the way and left

These defects sit outside the six cases, and none was changed.

- `consensus/consensus.f` line 183, `0 1 INVERT _CON-POW-TARGET !`, stores
  -2 as the default proof-of-work target, where its comment says all bits
  set, and leaves 0 on the stack as the module loads. Every suite that loads
  consensus.f, test_contract_vm among them, starts with that cell under its
  programs.
- `utils/yaml.f` _YAML-EXTRACT-KEY returns two cells for a line with no
  colon, where its callers take four, and its header comment gives the four
  results in the opposite order to the code and to YAML-KEY's comment.
  YAML-KEY would misread such a line at the mapping's own indent.
- `knowledge/taxonomy.f` _TAX-RBUF-PUSH keeps its value on the stack once
  the result buffer is full.
- `store/contract-vm.f`: VM-CALL takes an image with no entry points for a
  failed load and leaves the body's two cells under its fault code. VM-SHA3
  writes its digest into _VM-ADDR-OUT, the buffer whose address VM-DEPLOY
  returns, so a contract that hashes changes the address its caller holds.
  VM-RETURN, VM-LOG and VM-SHA3 read their ( addr len ) from anywhere, not
  only the arena's data region. Out-of-bounds and storage-full faults set
  _VM-FAULT-CODE without reaching VM-CALL's result, which test_contract_vm's
  case 18 expects. VM-DEPLOY leaves two cells when it cannot allocate its
  temporary buffer. `docs/store/contract-vm.md` lists failure truth and the
  return and log semantics among the contract work still to specify.
- `web/request.f` REQ-PARSE-BODY gives every byte after the blank line and
  does not bound the body by Content-Length. The streamed request reader in
  `web/http-request-stream.f` is the path that counts it.
- The language checker still reports other words of the modules changed
  here: _LEL-COERCE-INT, _LEL-FN-TYPE-OF and _LEL-FN-CLAMP in lel.f;
  TAX-FILTER-FACET in taxonomy.f; PROF-HAS-CAP? and PROF-TO-CSL in
  profile.f; and YAML-GET-STRING, YAML-BLOCK-NEXT, YAML-COUNT, YAML-INT,
  _YAML-IS-INT? and _YU-PARSE-HEX in yaml.f.

## The found defects, fixed

Date: 2026-12-11.  Akashic branch found-defects, first from main
621ae4252 with MegaPad 1a0f2f51, where the test tool's closing run
20261211-232151.724-c45d ran 327 units over the branch's final tree: 326
passed, MegaPad's test_live_net skipped all its tests, and none failed.
The branch was then rebased onto Akashic c8e63a18d, with MegaPad
778937a3.

Every defect listed above under "Found on the way and left" is fixed,
each with a check that fails on the code before its fix.  Fixing them
exposed more in the same words, and those are fixed in the same
commits.

| Defect | Fix | Check that failed before | Commit |
|---|---|---|---|
| consensus.f stored -2 as the default PoW target and left 0 on the stack as it loaded | stores -1, all bits set | test_consensus load and default target | dfbe4ae07 |
| PoW hashes and targets compared as signed cells, where the module and its docs read them as u64 | U< in CON-POW-MINE and CON-POW-CHECK | test_consensus target 2^63 | dfbe4ae07 |
| CON-POA-CHECK and CON-POSA-CHECK dropped a caller's cell; CON-POSA-ELECT left its stake total under the address (found once the stray cell was gone) | each keeps its stack comment | test_consensus PoA check, test_consensus_5b PoSA words | dfbe4ae07 |
| _YAML-EXTRACT-KEY gave two cells for a line with no colon and scanned past the line; its header gave its results reversed, and YAML-EACH-KEY followed the header | four cells, the line's end bounds the scan, comment and YAML-EACH-KEY match the code | test_parser_paths no-colon line, YAML-EACH-KEY | efc07db90 |
| _TAX-RBUF-PUSH kept its value on the stack once the result buffer was full | drops it and sets TAX-E-FULL | test_taxonomy 257 items | e82c7d323 |
| VM-CALL left two cells for an image with no entry points | ITC-LOAD-IMAGE ends a success with -1 | test_contract_vm 20, test_itc image without entries | d117ce5f0 |
| VM-SHA3 wrote its digest over the address VM-DEPLOY returned | a digest buffer of its own | test_contract_vm 12 | d117ce5f0 |
| VM-RETURN, VM-LOG and VM-SHA3 read spans from anywhere | only the contract's own area; TYPE and VM-REVERT too | test_contract_vm 13c, 22 | d117ce5f0 |
| out-of-bounds and storage-full faults never reached VM-CALL's result | a fault ends the call and is its result | test_contract_vm 18, 18b, 23 | d117ce5f0 |
| VM-DEPLOY left two cells when its image buffer did not fit | one cell, and allocation through XMEM-ALLOT? | test_contract_vm 25 | d117ce5f0 |
| REQ-PARSE-BODY gave every byte after the blank line | bounded by Content-Length (RFC 9112) | test_web_request bounded body | 92c83088a |

Found and fixed beside them:

- The contract VM (d117ce5f0): VM-CALL found entries in the last-compiled
  contract's table (test_contract_vm 21); _VM-BURN took the whole gas
  used at every charge, so 1,000,000 gas lasted about 1,400 words
  (27); words charged by the hook also charged themselves, twice their
  table cost (12); lazy zeroing let a call read an earlier call's data
  (24); XMEM-ALLOT aborts, so VM-CALL and VM-ST-PUT could not report
  exhaustion (25b, 25c); ITC-COMPILE kept CONSTANT's numbers on the
  deploying code's stack (26, test_itc).
- Leader election (d5cbc4022): CON-POS-LEADER and CON-POSA-ELECT
  reduced the seed with the signed MOD, so a seed with its top bit set,
  half of all seeds, gave a negative target and the first validator
  led whatever the stakes.  Both now read the seed unsigned, as the
  docs define the target (test_consensus_5b's two leader cases, which
  check every elected leader against the documented rule).
- The language checker's other reports in these modules, item by item:
  in yaml.f, _YAML-IS-INT?, YAML-GET-STRING, _YU-PARSE-HEX,
  YAML-BLOCK-NEXT and YAML-COUNT had code defects (test_parser_paths,
  efc07db90), and YAML-INT, correct, became the alias of YAML-NUM the
  docs call it; TAX-FILTER-FACET's (e82c7d323) and PROF-TO-CSL's
  (90b353826) stack comments were wrong; and PROF-HAS-CAP?
  (test_profile, 90b353826), _LEL-COERCE-INT, _LEL-FN-CLAMP and
  _LEL-FN-TYPE-OF (test_lel, 71c960237) had code defects.  The checker
  now infers each of these words and finds it matches its comment.

Over the library the checker's counts fell: mismatches from 177 to 173,
and definitions not inferred from 1,178 to 1,160, of which "result
depth varies" went from 125 to 109, "loop changes the stack depth" from
19 to 18 and "loop changes the return stack depth" from 1 to 0.

## Found by session R2 and left

- The ITC body holds absolute addresses: its branch, loop and call
  targets and the addresses `VARIABLE` gave point into the arena the
  contract was compiled in, and ITC-SAVE-IMAGE copies the body as it
  is.  A call runs correctly only when its arena lands where the
  deploy's did, as it does while nothing else holds that memory.
  Making the body relocatable changes the image format; the ITC path
  is prototype material the sandbox runtime replaces.
  docs/utils/itc.md and docs/store/contract-vm.md now say so.
- A contract entry runs on its caller's data stack with no depth
  bound, so a contract called through a transaction can drop or push
  cells under _VM-TX-EXT's frame.  Bounding it needs an argument ABI,
  such as the sandbox runtime's copied typed values.
- The pseudo-ops (LIT, branches, loops) cost no gas, as the docs say,
  so a contract that loops on them alone, `: spin BEGIN 0 UNTIL ;`,
  never runs out.  The chain's gas schedule is still to be settled.
- Two deploys by one caller with one nonce derive the same address;
  the second registers, but VM-CALL always finds the first.  Code
  identity is still to be settled.
- CON-POW-ADJUST multiplies and divides in signed single cells and
  overflows for any target at or above 2^63 / expected, the default
  among them; KDOS has no unsigned double-cell division.  The docs say
  so.
- store/smt.f, store/state.f and store/witness.f test XMEM-ALLOT's
  result for 0, which it never returns: it aborts when ext mem runs
  out, so their failure results cannot happen.  XMEM-ALLOT? fails with
  an ior instead, as the contract VM now uses.
- net/headers.f's HDR-FIND and HDR-PARSE-CLEN match a header name
  anywhere in the header block (X-Content-Length matches
  Content-Length), need exactly one space after the colon, and
  HDR-PARSE-CLEN stops at the first non-digit ("12abc" reads as 12).
  REQ-PARSE-BODY now relies on them for Content-Length and
  Transfer-Encoding.
- YAML-NUM, and so YAML-INT, write only "-" for the most negative
  integer, whose NEGATE is itself.
- web/server.f's SRV-HANDLE reads a request with a single RECV, up to
  SRV-MAX-REQUEST bytes.  Since REQ-PARSE-BODY bounds the body by
  Content-Length (92c83088a), a body that arrives in a later TCP
  segment gets 400 Bad Request instead of a cut-short body.
  node.f, through SRV-STEP, and rpc.f's JSON-RPC endpoint serve requests
  this way.  A fix keeps receiving until the headers' blank line and
  Content-Length bytes have arrived, within SRV-MAX-REQUEST and the
  existing receive timeout.
