#!/usr/bin/env bash
# What the GitHub App does in the tests. Each call uses only the token of
# the App, and the same API calls as the library: a tree, a commit, then the
# branch moves, never with force.
#
#   app.sh open-pr              one test contribution
#   app.sh push-commit <number> one more commit on its branch (an edit)
#   app.sh refresh <number>     a merge commit with main (the refresh)
#   app.sh open-many [count]    25 test contributions
#   app.sh refresh-all          the refresh of each open contribution
#   app.sh close-all            close them and delete their branches
set -euo pipefail

: "${REPO:?set REPO to owner/name}" "${GH_TOKEN:?set GH_TOKEN to the token of the App}"
ACTION=${1:?give an action}
ARG=${2:-}
API="repos/$REPO"

# run.sh shows only the lines that start with ">> ", and the errors of gh.
say() { echo ">> $*"; }

head_of() { gh api "$API/git/ref/heads/$1" --jq .object.sha; }
tree_of() { gh api "$API/git/commits/$1" --jq .tree.sha; }
branch_of() { gh api "$API/pulls/$1" --jq .head.ref; }
open_numbers() {
	gh api "$API/pulls?state=open&per_page=100" --paginate \
		--jq '.[] | select(.head.ref | startswith("contrib/")) | .number' | sort -n
}

# A new tree: the tree $1, with the file $2 that holds the text $3.
tree_with_file() {
	jq -n --arg b "$1" --arg p "$2" --arg c "$3" \
		'{base_tree: $b, tree: [{path: $p, mode: "100644", type: "blob", content: $c}]}' |
		gh api "$API/git/trees" --input - --jq .sha
}

# A new commit: the message $1, the tree $2, then the parents.
commit() {
	local msg=$1 tree=$2
	shift 2
	jq -n --arg m "$msg" --arg t "$tree" '{message: $m, tree: $t, parents: $ARGS.positional}' --args "$@" |
		gh api "$API/git/commits" --input - --jq .sha
}

# Move the branch $1 to the commit $2, never with force.
move() { gh api -X PATCH "$API/git/refs/heads/$1" -f sha="$2" -F force=false --silent; }

open_pr() {
	local id=$1 base tree sha
	base=$(head_of main)
	tree=$(tree_with_file "$(tree_of "$base")" "data/pr-$id.csv" $'id,value\n'"$id,1"$'\n')
	sha=$(commit "Test contribution $id" "$tree" "$base")
	gh api "$API/git/refs" -f ref="refs/heads/contrib/test-$id" -f sha="$sha" --silent
	say "$(gh api "$API/pulls" -f title="Test contribution $id" -f head="contrib/test-$id" -f base=main \
		--jq '"Opened #\(.number): \(.html_url)"')"
}

push_commit() {
	local number=$1 branch head tree sha
	branch=$(branch_of "$number")
	head=$(head_of "$branch")
	tree=$(tree_with_file "$(tree_of "$head")" "data/edit-$(date +%s).txt" "edit")
	sha=$(commit "Edit of the test contribution" "$tree" "$head")
	move "$branch" "$sha"
	say "#$number: new commit $sha on $branch"
}

refresh() {
	local number=$1 branch head base behind files entries tree sha
	branch=$(branch_of "$number")
	head=$(head_of "$branch")
	base=$(head_of main)
	behind=$(gh api "$API/compare/$head...$base" --jq .ahead_by)
	if [ "$behind" = 0 ]; then
		say "#$number: main has no new commit, nothing to do. Change main first."
		return
	fi
	# The files of the contribution, with their blob at the head of the branch.
	files=$(gh api "$API/pulls/$number/files" --paginate --jq '.[].filename' | jq -R . | jq -s .)
	entries=$(gh api "$API/git/trees/$head?recursive=1" |
		jq --argjson f "$files" '[.tree[] | select(.type == "blob" and (.path | IN($f[]))) | {path, mode, type, sha}]')
	# The tree of main, with the files of the contribution added.
	tree=$(jq -n --arg b "$(tree_of "$base")" --argjson t "$entries" '{base_tree: $b, tree: $t}' |
		gh api "$API/git/trees" --input - --jq .sha)
	# The parents: the head of the branch, then the head of main.
	sha=$(commit "Refresh of #$number on main"$'\n\n'"Refreshed-from: $head" "$tree" "$head" "$base")
	move "$branch" "$sha"
	say "#$number: refreshed, $head -> $sha"
}

case $ACTION in
open-pr) open_pr "$(date +%s)" ;;
push-commit) push_commit "${ARG:?give the number of the pull request}" ;;
refresh) refresh "${ARG:?give the number of the pull request}" ;;
open-many)
	id=$(date +%s)
	for i in $(seq 1 "${ARG:-25}"); do
		open_pr "$id-$i"
		sleep 3 # GitHub allows about 80 requests that create content per minute
	done
	;;
refresh-all)
	ok=0 failed=0 start=$SECONDS
	for n in $(open_numbers); do
		# A new process, so that set -e stops this one refresh only.
		if bash "$0" refresh "$n"; then ok=$((ok + 1)); else failed=$((failed + 1)); fi
	done
	say "Pass done in $((SECONDS - start)) s: $ok fine, $failed failed"
	say "$(gh api rate_limit --jq '"Requests left: \(.resources.core.remaining) of \(.resources.core.limit)"')"
	;;
close-all)
	for n in $(open_numbers); do
		branch=$(branch_of "$n")
		gh api -X PATCH "$API/pulls/$n" -f state=closed --silent
		gh api -X DELETE "$API/git/refs/heads/$branch" --silent
		say "#$n: closed, $branch deleted"
	done
	;;
*)
	echo "Unknown action: $ACTION" >&2
	exit 2
	;;
esac
