# CLAUDE.md

This file is the procedure for work in this repository.  The POD and the files
named below say what the code is and how it is written.

perl-critic-policy-prohibitunusedimports is a Perl::Critic policy.  It reports
a `use` whose imports nothing else in the file uses.  Read
`lib/Perl/Critic/Policy/ProhibitUnusedImports.pm` first, and then `t/main.t`.

The policy loads each module that it checks, to read its `@EXPORT` and its
`%EXPORT_TAGS`.  A module with an `import` of its own and no `@EXPORT` gets
that `import` run into a package of the policy.  So the policy is unsafe, and
each test passes `-allow-unsafe`.  The fake modules in `t/lib` give the tests
such an `import` without a prerequisite.

## Read the code before you change it

Before you answer a question about the code here, look for something in it, or
edit it, invoke `perl-slop:reading-perl`.

Most of the code here is older than the conversation about it.  A line that
looks pointless is usually the scar of something that went wrong once.  The
reason is in the commit, not in the file.  So read before the first edit, not
after the tests fail.

The same pass asks whether the code that you want to write is already here,
under a name that you did not search for.  Two subs that do one job are a
defect, whichever one is better.

## What perl this runs on

Every module and every test says `use 5.014`, and `perl:` in `prereqs.yml`
says the same.  `.perlcriticrc` depends on it.  The header of that file names
the policies that this version of perl makes unnecessary.  So if you raise or
lower the floor, change the profile as well as the `use` lines.

A test that passes on one perl says nothing about another.  Before you say
that a change works, run the tests on a perl of the floor and on the newest
perl that you have.  perlbrew has the perls that are not on the `PATH`.
`perlbrew list` names them.  Run the tests through the perl itself:

```
~/perl5/perlbrew/perls/perl-5.14.4/bin/perl ~/perl5/perlbrew/perls/perl-5.14.4/bin/prove -lr t
```

If perlbrew has no perl of the floor, `perlbrew install` builds one.  If a
perl of perlbrew lacks a prerequisite, run `cpanm` with that perl, so that it
installs there.

In the pull request, name each perl that you ran the tests on.

## Where it is written down

| | |
|---|---|
| `perldoc Perl::Critic::Policy::ProhibitUnusedImports` | what the policy reports, and what it leaves alone |
| `.perlcriticrc` | the policies, which are the house style made enforceable |
| `.conformance.yml` | the standard that this distribution follows, and each departure from it |
| `Changes` | what changed and when, per release |
| `dist.ini` | the build, and what has to be installed to run it |
| `prereqs.yml` | what it needs at runtime and to test, read by `[PrereqsFile]` |

Do not edit `.perlcriticrc` or `dist.ini`.  `conformance update` writes both.
Declare a departure in `.conformance.yml`, with the reason in a comment.

## Finishing a changeset

Before you commit, apply these skills in this order:

1. `perl-slop:data-perl`: make sure that the data is defined, coerced,
   validated and scoped in the way that perl expects.
2. `perl-slop:testing-perl`: make sure that each behavior that you added or
   changed has a test, and that the test is the right kind.
3. `perl-slop:reviewing-perl`: read the whole diff back against it.  This pass
   finds a second copy of something that the library already does.  It also
   finds a call out to the shell, and a comment that belongs in the commit
   message.

Then run `podchecker` on each changed file.

The pre-commit hook does the rest.  It tidies the Perl that you staged, runs
perlcritic on it, and runs the tests that the commit can break, which
`tests-covering` chooses.  The post-commit, post-merge and post-rewrite hooks
keep the records of `tests-covering` up to date, in the background.  If a step
fails, the hook stops the commit and prints the reason.  Do not run `perltidy`
or `perlcritic` yourself, and do not run the tests to decide whether a change
is ready to commit.  Never use `--no-verify`.

The hook names each test that failed.  Its output does not say why.  If a test
fails, run that file yourself with `-v`, and read the output:

```
prove -lv t/<file>.t
```

Do the same to see a new test fail before you fix what it tests.

In each clone that you commit from, install the hooks once.  Git does not
install them for you.  The hub of the bot installs them before each of its
runs, so a run of the bot does not copy them.

```
cp git-hooks/pre-commit git-hooks/post-commit git-hooks/post-merge \
   git-hooks/post-rewrite git-hooks/refresh-coverage .git/hooks/
```

A file that no test loads gets its tests from `.tests-covering-map.pl`.  A
path that the map cannot place runs every test.  If a commit runs every test
but does not touch everything, the map probably needs a rule.  Add the rule in
the same change, and name the tests that read the file.

## When something is slow

Use `perl-slop:profiling-perl`.  Measure before you conclude anything, and
measure again after a change.  "It is just slow" is not a finding.  A line
number and a percentage is a finding.

## Releasing

`perl-slop:packaging-perl` explains what `dist.ini` means.  It also lists the
problems that stop `dzil release` with no clear error.  Read it before the
first release, not during it.

```
dzil authordeps --missing | cpanm --notest
dzil build && dzil test --release
```

The version and the entry in `Changes` come from git.  Do not edit either by
hand.  The version is the last release tag plus one.  The entry is the
`Changelog:` trailers of the commits since that tag.

## Commits and pull requests

Make a branch.  Do not commit to the default branch.

A commit message here says what was wrong and why the change fixes it.  Write
it in prose and in the imperative mood.  Name the behavior, not the diff.  The
message is the only thing that can tell a reader of `git blame` why, two years
from now.  For the same reason, the why goes in the message and not in a
comment.

If a user of the distribution can see the change, end the message with a
`Changelog:` trailer.  Its value is the line for `Changes`, written for that
user.  Put it in the last paragraph, directly above any `Co-Authored-By:`
line, with no blank line between them.  Git reads trailers only from the last
paragraph.

```
git commit --trailer 'Changelog: Report a use whose tag imports nothing that the file uses'
```

A commit that a user cannot see, such as a tidy or a change to a test, gets no
trailer.  If no commit since the last release has one, the release stops.

After you make sure that something works, say what you ran and what it said.
A claim that the tests pass needs the line that shows them passing.  A claim
about your own work needs its evidence too, such as the URL from `gh pr
create` or the sha from `git push`.

If the code of a branch depends on another branch, stack it on that branch.
If only a test of it depends on the other branch, do not stack it.  Open it
against the default branch, and say in the description what must merge first.
