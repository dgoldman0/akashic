# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The core of the checker for Uroko (a prototype).

The checker reads Forth source the way KDOS reads it, infers each
definition's stack effect from its body, compares the result with the
definition's stack comment, reads the kinds that Uroko's declarations state
inside stack comments, and follows kinds through the data and return
stacks.  ``docs/language/checker.md`` describes what it does and what is not
built yet.
"""
