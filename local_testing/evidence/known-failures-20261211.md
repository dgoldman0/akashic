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
