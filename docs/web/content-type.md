<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Media types for file names

`akashic/web/content-type.f` gives the `Content-Type` a server sends for a
file by its name's extension. It reads the name and keeps no state.

```forth
REQUIRE web/content-type.f

name-a name-u WEB-CONTENT-TYPE        ( -- type-a type-u )
name-a name-u WEB-NAME-EXTENSION      ( -- ext-a ext-u )
```

`WEB-NAME-EXTENSION` answers the text after the last dot of the name's last
segment, or an empty span when that segment has no dot. `WEB-CONTENT-TYPE`
compares the extension without regard to case:

| Extensions | Content-Type |
| --- | --- |
| `html`, `htm` | `text/html; charset=utf-8` |
| `css` | `text/css; charset=utf-8` |
| `js`, `mjs` | `text/javascript; charset=utf-8` |
| `txt` | `text/plain; charset=utf-8` |
| `md` | `text/markdown; charset=utf-8` |
| `json` | `application/json` |
| `atom` | `application/atom+xml` |
| `rss` | `application/rss+xml` |
| `xml` | `application/xml` |
| `svg` | `image/svg+xml` |
| `png` | `image/png` |
| `jpg`, `jpeg` | `image/jpeg` |
| `gif` | `image/gif` |
| `webp` | `image/webp` |
| `ico` | `image/vnd.microsoft.icon` |
| `pdf` | `application/pdf` |
| `woff2` | `font/woff2` |
| any other | `application/octet-stream` |

Text formats are served as UTF-8, the encoding the machine writes them in.
The feed formats take their registered types, so a feed reader recognizes
the Atom feed the publishing connector writes.
