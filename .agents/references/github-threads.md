# GitHub review threads

Commands for PR `$PR`. `AGENTS.md`, section Working agreements, defines when
the writes are allowed.

```sh
# Threads with their state, IDs and comments.
gh api graphql --paginate -F pr="$PR" -f query='
  query($pr: Int!, $endCursor: String) {
    repository(owner: "StepicOrg", name: "stepik-ios") {
      pullRequest(number: $pr) {
        reviewThreads(first: 50, after: $endCursor) {
          pageInfo { hasNextPage endCursor }
          nodes {
            id isResolved isOutdated path line
            comments(first: 50) { nodes { databaseId author { login } body url } }
          }
        }
      }
    }
  }'

# Publish findings. review.json holds commit_id (the reviewed head SHA),
# event "COMMENT", body, and comments [{path, line, side: "RIGHT", body}].
# Without event GitHub keeps a pending draft that others cannot see.
gh api "repos/StepicOrg/stepik-ios/pulls/$PR/reviews" --input review.json

# Reply in a thread. COMMENT_ID is the databaseId of its first comment.
gh api "repos/StepicOrg/stepik-ios/pulls/$PR/comments/$COMMENT_ID/replies" -f body="$TEXT"

# Resolve a thread. THREAD_ID is its GraphQL id.
gh api graphql -f id="$THREAD_ID" -f query='
  mutation($id: ID!) {
    resolveReviewThread(input: {threadId: $id}) { thread { isResolved } }
  }'
```
