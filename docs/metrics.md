# Pull request acceptance metrics

Pull request acceptance shows whether review keeps up with incoming changes.
Three numbers are tracked. All of them come from public GitHub data and can be
computed with read-only `gh` commands. Set `SINCE` to the start of the window
(for example `SINCE=2026-11-01`).

```sh
REPO=projectbluefin/ps-printer-app
SINCE=2026-11-01
```

## Acceptance rate

Acceptance rate is merged pull requests divided by pull requests that were
closed in the window (merged plus closed without merging).

```sh
merged=$(gh pr list -R "$REPO" --state merged --search "merged:>=$SINCE" \
  --limit 1000 --json number --jq length)
closed=$(gh pr list -R "$REPO" --state closed --search "closed:>=$SINCE -is:merged" \
  --limit 1000 --json number --jq length)
echo "merged=$merged closed_unmerged=$closed"
```

Dependency bumps from Renovate are merged in bulk. In this repo Renovate's
pull requests are opened by `app/mergeraptor`, so to see human-driven changes
only, add `-author:app/mergeraptor` to the `--search` string of both queries.

## Time to merge

Time to merge is the time from pull request creation to merge. This prints the
median in hours:

```sh
gh pr list -R "$REPO" --state merged --search "merged:>=$SINCE" --limit 1000 \
  --json createdAt,mergedAt \
  --jq '[.[] | ((.mergedAt|fromdate) - (.createdAt|fromdate)) / 3600]
        | sort | if length == 0 then "none" else .[length/2|floor] end'
```

## CI pass rate on first push

This is the share of merged pull requests whose first CI run for the head
branch succeeded. List the first run of the `fsdk-ci.yml` workflow for one pull
request and read its conclusion:

```sh
gh pr view 279 -R "$REPO" --json headRefName --jq .headRefName
gh run list -R "$REPO" --workflow fsdk-ci.yml --branch <head-branch> \
  --event pull_request --json conclusion,createdAt \
  --jq 'sort_by(.createdAt) | .[0].conclusion'
```

Repeat for each merged pull request in the window. The count of `success`
results divided by the number of pull requests is the first-push pass rate.

## Reading the numbers

- A falling acceptance rate or a rising median time to merge means changes are
  waiting on review or being rejected.
- A low first-push pass rate points at flaky or slow CI rather than review.
- Report the window and the query with every number, so the result can be
  reproduced.
