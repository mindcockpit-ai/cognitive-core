# Review: OK, with remarks

0 error, 2 warning, 1 info, 2 positive, 0 unconfirmed

## Findings

- **warning** `core/skills/project-board/providers/jira.sh:181` A body that parses as an ADF doc is sent on without looking at its nodes, so the link URL scheme whitelist used for Markdown links is skipped. A link mark with an unsafe href (for example javascript:) in a JSON body reaches the Jira request unchanged. [unverified]
  Fix: On the pass-through path, walk the document and apply the same href whitelist to every link mark, including those in card or similar URL attributes if they are allowed.
- **warning** `core/skills/project-board/providers/jira.sh:181` The check does not require or add 'version', so an input such as {"type":"doc","content":[]} is passed on as it is. ADF documents need version 1, so Jira is likely to reject the request, whereas before this change the text was wrapped as ordinary content. [unverified]
  Fix: Set parsed.setdefault('version', 1) before printing, or require version == 1 in the condition.
- **info** `tests/suites/14-project-board-providers.sh:1520` The pass-through tests cover only a complete document and a wrong 'type'. A doc without 'version', a doc whose 'content' is not a list, and a doc with an unsafe link href are not tested. [tool result]
  Fix: Add one case for each of these inputs.

## Done well

- localId is now a full UUID v4 instead of a truncated 12-character hex string, and the change is a single line.
- The test checks the number, uniqueness and v4 format of all task localIds, and further tests cover both the ADF pass-through and non-ADF JSON. The suite passes with 225 of 225.

## Not checked

- other tests: 30 without a visible link to the change
- RELATE: not searched, too large: docs/screenshots/framework-health.png, docs/screenshots/landing-full.png

Judged by: claude, claude-sonnet-5-6
