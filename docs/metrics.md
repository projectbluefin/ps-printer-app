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
branch succeeded. List the runs of the `fsdk-ci.yml` workflow for one pull
request and read the conclusion of the oldest one:

```sh
PR=279
read -r branch owner < <(gh pr view "$PR" -R "$REPO" \
  --json headRefName,headRepositoryOwner \
  --jq '"\(.headRefName) \(.headRepositoryOwner.login)"')
gh api --paginate \
  "repos/$REPO/actions/workflows/fsdk-ci.yml/runs?event=pull_request&branch=$branch&per_page=100" \
  --jq ".workflow_runs[] | select(.head_repository.owner.login == \"$owner\")
        | [.created_at, .conclusion] | @tsv" \
  | sort | head -n1 | cut -f2
```

`--paginate` fetches every run, not only the newest page, so the oldest run
really is the first one. The `branch` filter matches the branch name only, and
forks often reuse names such as `main`; the `head_repository` check keeps runs
from the pull request's own repository and drops other forks' runs.

Repeat for each merged pull request in the window. The count of `success`
results divided by the number of pull requests is the first-push pass rate.

## Reading the numbers

- A falling acceptance rate or a rising median time to merge means changes are
  waiting on review or being rejected.
- A low first-push pass rate points at flaky or slow CI rather than review.
- Report the window and the query with every number, so the result can be
  reproduced.
