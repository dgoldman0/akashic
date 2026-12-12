# Realizing a bound resource

A Practice may bind a resource of an owner: a Library collection, a Streams
source, Daybook's document ([practice-binding.md](practice-binding.md)). The
resource must exist in the owner's own store, with what the Practice starts
it with, before anything uses it, and only the owner's code writes that
store. So when a Practice is enrolled, and when an update adds the binding,
enrollment asks the owner to realize it: to make or find the resource and to
answer the qualified locator the binding record keeps
([qualified locators](../interop/qualified-locator.md)).
`akashic/runtime/practice-realize.f` is the contract between them.

## The registry

An owner's package holds a realize module, `<package>/realize.f`, which
registers the component's realize word when it loads:

```forth
: _DBZ-COMPONENT$  ( -- a u )  S" org.akashic.daybook" ;
_DBZ-COMPONENT$ ' DAYBOOK-REALIZE PREALIZE-REGISTER
```

`PREALIZE-REGISTER ( component-a component-u xt -- )` borrows the
component's id for good, so the owner passes a string its own definition
holds. `PREALIZE-FIND ( component-a component-u -- xt | 0 )` answers the word
registered last for a component. Enrollment names no owner: it finds the
word through the component a binding names, and refuses a binding whose
component registered none. The image tool puts the realize module of each
package an image holds a module of into that image's enrollment boot
(`realize_modules` in `toolchain/image/enroll.py`), without reading the
Practice's description; the image itself does not load it.

## The request

A realize word takes a request, `( request -- status )`, of `PRQ-SIZE`
bytes:

| Field | What it holds |
|---|---|
| `PRQ.ID` | the address of the Practice's identity, `RID-SIZE` bytes |
| `PRQ.STORE` | the place set of the component's stores, as an activation's `PACT-STORE-PLACES` gives it (`PACT-STORE-SET`); `PRQ-HOME` is its home, where the owner keeps its store |
| `PRQ-NAME$`, `PRQ-LABEL$` | the binding's name and the label a person reads |
| `PRQ-OWNER$` | the owner the binding names |
| `PRQ.IMPORT`, `PRQ-PATH$` | the place and the path in it that the binding's seed imports, or 0 and an empty path |
| `PRQ.LOCATOR` | `QLOC-SIZE` bytes the owner fills with its answer |
| `PRQ-WHY!`, `PRQ-WHY$` | what a refusal says, a string that outlives the call |

The strings are enrollment's, lent for the call. The word makes or finds the
resource under the owner's own identity rule, adds what the seed imports
when it makes the resource, and fills the locator; or it answers a status:

- `PREALIZE-S-OK`, with the locator filled;
- `PREALIZE-S-REFUSED`, with what it says set through `PRQ-WHY!`;
- `PREALIZE-S-IO`, when its store could not be written;
- `PREALIZE-S-NOMEM`.

Enrollment refuses an answer that is not a valid locator of the binding's
owner, and names the binding in its outcome line for every refusal, the
owner's reason after it. A seed runs once: at enrollment, or at the update
that adds the binding; an update keeps the locator of a binding the
Practice holds and does not ask its owner again
([practice-enroll.md](practice-enroll.md)).

## Daybook

`akashic/tui/applets/daybook/realize.f` realizes Daybook's document, the
owner `org.akashic.daybook` of the component `org.akashic.daybook`. The
document is the one Daybook's resident opens inside Desk: its identity is
the SHA3-256 of the Practice's identity and `org.akashic.resource.daybook`
(`DAYBOOK-DOCUMENT-RID`), and it lives in the file `SDOC-PATH$`,
`/daybook.md`, of the home of Daybook's stores
(`akashic/tui/applets/daybook/document-name.f`, which the resident, the
owner and the realize word share). A seed that imports a file gives the
document its first content, a sample day for one, written through a checked
replacement as the owner writes it, when the home holds no document yet; a
document already there is the person's and stays. The seed's file must be
UTF-8 text of at most `SDOC-MAX-BYTES`, 32,768 bytes, as the owner's own
replacement requires. The answer is the document's identity locator.

## Qualification

`local_testing/test_practice_enroll.py` registers a test owner and checks
enrollment's side: the order (places, then owners, then records), the
request an owner gets, refusals named by their binding, and the update's
comparison. `local_testing/test_daybook_realize.py` checks Daybook's word.
`local_testing/test_image_configuration.py` builds a configuration whose
Practice binds Daybook's document with a seed imported from a folder of the
user volume, and reads the document the realize word wrote.
