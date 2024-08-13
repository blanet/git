#!/bin/sh

release="${1:-bytedance}"
target=${2:-refs/tags/v2.43.5}
remote="refs/remotes/origin"
topics="topic/0030-black-hole
	topic/0040-quiltexport
	topic/0050-git-checksum-supporter
	topic/5001-no-default-attr-tree-in-bare
	topic/0060-receive-pack-advertise-no-thin
	topic/0070-git-midx-ignore-replace-refs
	topic/0080-receive-pack-ban-large-objects
	topic/0090-dyamic-refs-support
	topic/0091-fetch-sync-remote-head
	topic/0999-git-version
"
max_count=50
width=60

die () {
	if test $# -gt 0
	then
		echo >&2 "ERROR: $@"
	fi
	exit 1
}

warning () {
	echo >&2 "WARNING: $@"
}

answer_yes () {
	read answer &&
	case $answer in
	y|Y|yes|YES)
		return 0
		;;
	*)
		;;
	esac
	return 1
}

usage () {
	cat <<-EOF
	Usage:
		bgit-release.sh <releae-branch> <taget-tag>

	Example:
		$0 master refs/tags/v2.40.1
	EOF
}

if test $# -eq 0
then
	usage
	exit 1
fi

# Worktree is clean?
count=$(git status -s -uno -- | wc -l) &&
if test $count -gt 0
then
	die "worktree is not clean: $count modifications"
fi &&

# Checking release branch.
if ! git rev-parse "$release" >/dev/null 2>&1
then
	printf >&2 "ERROR: cannot find release branch: $release\n"
	printf >&2 "Please input release branch: "
	read release
fi

case $release in
"")
	die "release branch is empty"
	;;
refs/*)
	full_release=$release
	release="${release#refs/heads/}"
	;;
*)
	full_release=refs/heads/$release
	;;
esac

if ! git rev-parse "$full_release" >/dev/null 2>&1
then
	die "invalid release: $release"
fi

# Check topic branch
for t in $topics
do
	printf >&2 "Checking topic %*s" -$width "$t..." &&
	count="$(git rev-list --oneline $target..$t -- | wc -l)" &&
	if test $count -gt $max_count
	then
		warning "more than $max_count commits in topic $t since $target" &&
		die "wrong target tag ($target)?"
	fi &&
	count="$(git rev-list --oneline $t..$remote/$t -- | wc -l)" &&
	if test $count -gt 0
	then
		die "tracking branch has $count commits ahead of topic $t"
	fi &&
	count="$(git rev-list --oneline $remote/$t..$t -- | wc -l)" &&
	if test $count -gt 0
	then
		warning "local topic branch '$t' has $count commits ahead" &&
		printf >&2 "Quilt? " &&
		if answer_yes
		then
			exit 1
		fi
	fi &&
	printf >&2 "\tdone\n"
done &&

# Switch to target commit
git checkout -q "$target^{commit}" -- 2>/dev/null &&

# Do rebase
for t in $topics
do
	printf >&2 "Rebasing topic %*s" -$width "$t..." &&
	git rebase --quiet --reapply-cherry-picks --onto HEAD HEAD "$t^{commit}" --
	if test $? -ne 0
	then
		die "fail to rebase $t"
	fi &&
	printf >&2 "\tdone\n"
done &&

# Show result of rebase.
rebased=$(git rev-parse HEAD) &&
echo "Successfully rebase all topics to commit $rebased" &&

# Update release branch
if test -z "$(git diff $rebased $full_release -- 2>&1)"
then
	echo >&2 "WARNING: rebased commit '$rebased' is the same with release '$release'"
	echo >&2 "WARNING: please check range-diff using: git range-diff $rebased...$release"
	echo >&2 "WARNING: and update release branch by hand: git update-ref $release $rebased"
else
	git update-ref $full_release $rebased -- &&
	printf "Successfully update $release to $rebased\n"

fi &&

# Checkout branch
git checkout -q $release -- &&
if test $? -ne 0
then
	die "fail to rebase all topics to $release"
fi &&

# Notes on how to export patches.
printf "NOTE: to export all patches, running:\n"
printf "    git quiltexport --patches patches/ $target..$release\n"
