<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# The site route

`akashic/tui/applets/streams/site-route.f` serves the website: the place a
Practice binds with the role `site`, read-only, over the machine's web
listener. Streams writes the site when the person publishes, File Explorer
reads it, and this route only reads. The pages are static files, so serving
them needs neither Library nor a renderer (design decision C5 (a)).

```forth
REQUIRE tui/applets/streams/site-route.f

view set SSITE-PLACE                  ( -- place | 0 )
listener place id gen SSITE-SERVE     ( -- status )
```

## Which place, and who may serve it

`SSITE-PLACE` looks in the Practice's bindings view
(`org.akashic.practice.bindings`, `runtime/practice-binding.f`) for the
binding with the role `site` (`SSITE-ROLE$`) and answers the place of that
name in Streams' own place set, or 0 when no binding takes the role or the
set does not hold its place. A lookup grants nothing: the place reaches
Streams only when the Practice's grants give it to Streams' set, and a
binding of a resource rather than a place is not a site.

The listener reaches Streams the same way. Desk lends the service
`org.akashic.web.listener` only to the components a Practice's lending rows
name, so a Practice decides whether its site is served at all. As Streams
opens it asks Desk for the listener and the site place, and with both it
serves the place as a route of its instance; as it closes it releases the
route, and Desk releases whatever routes an instance still holds when it
goes.

## What the route answers

`SSITE-SERVE` adds one prefix route for every path and method (path `/`,
method `*`). The listener then owns the route's context, which holds the
place, and frees it once no connection can reach the route. It answers
`SSITE-S-NOMEM` when the context cannot be had and `SSITE-S-REFUSED` when the
listener refuses the route.

| Request | Answer |
| --- | --- |
| `GET` of a file | 200 with the file's bytes, its exact `Content-Length`, and the media type its name gives (`web/content-type.f`) |
| `HEAD` of a file | The same header block with no body; the file is never read |
| A path ending in `/` | That folder's `index.html`, or 404 when there is none |
| A folder named without its slash | 301 with `Location:` the path and a slash |
| Anything missing, or no file | 404 |
| Any method but `GET` and `HEAD` | 405 with `Allow: GET, HEAD` |

A request's path, its query dropped, is percent-decoded first. The request
parser has already refused, with 400, a path whose escapes stand for a
slash, a backslash, a control byte or an unreserved byte. The route answers
404 for a decoded path holding a NUL or a backslash, a `.` or `..` segment,
an empty segment but the last, or more bytes than a VFS path takes. The
place itself refuses any path or symbolic link that leads out of its folder
(`utils/fs/places.f`), while a link that stays in the place serves its file.

Each connection's operation storage holds the open file, its length and the
decoded path, `SSITE-OPERATION-SIZE` bytes; the route's cleanup closes the
file. The route opens files only to read them.
