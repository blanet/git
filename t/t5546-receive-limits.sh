#!/bin/sh

test_description='check receive input limits'

TEST_PASSES_SANITIZE_LEAK=true
. ./test-lib.sh

# Let's run tests with different unpack limits: 1 and 10000
# When the limit is 1, `git receive-pack` will call `git index-pack`.
# When the limit is 10000, `git receive-pack` will call `git unpack-objects`.

validate_store_type () {
	git -C dest count-objects -v >actual &&
	case "$store_type" in
	index)
		grep "^count: 0$" actual ;;
	unpack)
		grep "^packs: 0$" actual ;;
	esac || {
		echo "store_type is $store_type"
		cat actual
		false;
	}
}

test_pack_input_limit () {
	store_type=$1

	case "$store_type" in
	index) unpack_limit=1 other_limit=10000 ;;
	unpack) unpack_limit=10000 other_limit=1 ;;
	esac

	test_expect_success 'prepare destination repository' '
		rm -fr dest &&
		git --bare init dest
	'

	test_expect_success "set unpacklimit to $unpack_limit" '
		git --git-dir=dest config receive.unpacklimit "$unpack_limit"
	'

	test_expect_success 'setting receive.maxInputSize to 512 rejects push' '
		git --git-dir=dest config receive.maxInputSize 512 &&
		test_must_fail git push dest HEAD
	'

	test_expect_success 'bumping limit to 4k allows push' '
		git --git-dir=dest config receive.maxInputSize 4k &&
		git push dest HEAD
	'

	test_expect_success 'prepare destination repository (again)' '
		rm -fr dest &&
		git --bare init dest
	'

	test_expect_success 'lifting the limit allows push' '
		git --git-dir=dest config receive.maxInputSize 0 &&
		git push dest HEAD
	'

	test_expect_success 'prepare destination repository (once more)' '
		rm -fr dest &&
		git --bare init dest
	'

	test_expect_success 'receive trumps transfer' '
		git --git-dir=dest config receive.unpacklimit "$unpack_limit" &&
		git --git-dir=dest config transfer.unpacklimit "$other_limit" &&
		git push dest HEAD &&
		validate_store_type
	'

}

test_expect_success "create known-size (1024 bytes) commit" '
	test-tool genrandom foo 1024 >one-k &&
	git add one-k &&
	test_commit one-k
'

test_pack_input_limit index
test_pack_input_limit unpack

######################### Object size limit tests #########################

test_expect_success 'index-pack can warn about large blob' '
	rm -fr dest &&
	git --bare init dest &&
	git pack-objects --all --stdout </dev/null >tmp.pack &&
	git --git-dir=dest index-pack --large-blob-size=512 --stdin <tmp.pack 2>actual &&
	blob=$(git rev-parse HEAD:one-k) &&
	echo "$blob 1024" >expect &&
	test_cmp expect actual
'

test_expect_success 'receive.largeObjectSize ban large non-blob' '
	rm -fr dest &&
	git --bare init dest &&
	git --git-dir=dest config receive.unpacklimit 1 &&
	git --git-dir=dest config receive.largeObjectSize 1 &&
	test_must_fail git push dest HEAD 2>stderr &&
	test_grep "remote: fatal: non-blob object .* exceeded size limit (1 byte)" stderr
'

test_expect_success 'receive.largeObjectSize records large blob' '
	rm -fr dest &&
	git --bare init dest &&
	git --git-dir=dest config receive.unpacklimit 1 &&
	git --git-dir=dest config receive.largeObjectSize 512 &&

	write_script dest/hooks/pre-receive <<-\EOF &&
	log="$GIT_QUARANTINE_PATH/.large-blobs"
	test -s "$log" || exit 0

	cat "$log"
	exit 1
	EOF
	test_must_fail git push dest HEAD 2>stderr &&
	blob=$(git rev-parse HEAD:one-k) &&
	test_grep "@threshold=512" stderr &&
	test_grep "remote: $blob 1024" stderr
'

test_expect_success 'receive.largeBlobSize takes effect' '
	rm -fr dest &&
	git --bare init dest &&
	git --git-dir=dest config receive.unpacklimit 1 &&
	git --git-dir=dest config receive.largeObjectSize 512 &&
	git --git-dir=dest config receive.largeBlobSize 2048 &&

	write_script dest/hooks/pre-receive <<-\EOF &&
	log="$GIT_QUARANTINE_PATH/.large-blobs"
	test -s "$log" || exit 0

	cat "$log"
	exit 1
	EOF
	git push dest HEAD
'

test_expect_success 'receive.recordNewCommits records new commits' '
	rm -fr dest &&
	git --bare init dest &&
	git --git-dir=dest config receive.unpacklimit 1 &&
	git --git-dir=dest config receive.recordnewcommits true &&

	write_script dest/hooks/pre-receive <<-\EOF &&
	log="$GIT_QUARANTINE_PATH/.new-commits"
	test -s "$log" || exit 1
	cat "$log"
	exit 0
	EOF

	test_commit new-commit-1 &&
	git push dest HEAD:refs/heads/main >actual 2>&1 &&

	commit=$(git rev-parse HEAD) &&
	grep "$commit" actual
'

test_expect_success 'receive.recordNewCommits falls through to check object size' '
	rm -fr dest &&
	git --bare init dest &&
	git --git-dir=dest config receive.unpacklimit 1 &&
	git --git-dir=dest config receive.recordnewcommits true &&
	git --git-dir=dest config receive.largeObjectSize 10 &&

	test_commit large-commit &&
	test_must_fail git push dest HEAD:refs/heads/main 2>stderr &&
	grep "fatal: non-blob object .* exceeded size limit" stderr
'

test_done
